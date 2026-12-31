import 'dart:io';

import 'package:ayg/database/schemas.dart';
import 'package:ayg/models/alcohol_entry.dart';
import 'package:ayg/models/exercise_entry.dart';
import 'package:ayg/models/food_entry.dart';
import 'package:ayg/models/health_profile_data.dart';
import 'package:ayg/models/weight_entry.dart';
import 'package:ayg/repositories/isar/exercise_repository.dart';
import 'package:ayg/repositories/isar/food_repository.dart';
import 'package:ayg/repositories/isar/weight_repository.dart';
import 'package:ayg/repositories/supabase/exercise_entry_row_mapper.dart';
import 'package:ayg/repositories/supabase/food_master_row_mapper.dart';
import 'package:ayg/utils/local_date.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';

/// Postgres の timestamptz と同じく、オフセット無しの文字列は UTC として受け取り、
/// PostgREST と同じ `+00:00` 付きで返す。
String _storeAsTimestamptz(String sent) {
  final hasOffset = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(sent);
  final utc = DateTime.parse(hasOffset ? sent : '${sent}Z').toUtc();
  final text = utc.toIso8601String();
  return '${text.substring(0, 19)}+00:00';
}

void main() {
  late Directory dir;
  late Isar isar;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wall_clock_sync');
    isar = await Isar.open(
      [
        FoodEntryEntitySchema,
        ExerciseEntryEntitySchema,
        WeightEntryEntitySchema,
      ],
      directory: dir.path,
      name: 'wall_clock_${DateTime.now().microsecondsSinceEpoch}',
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    await dir.delete(recursive: true);
  });

  test('DB の壁時計は端末の壁時計として読み、同じ文字列で送り返す', () {
    final parsed = wallClockFromDb('2026-10-08T01:17:18+00:00');
    expect(parsed.isUtc, isFalse);
    expect(
      [parsed.year, parsed.month, parsed.day, parsed.hour, parsed.minute],
      [2026, 10, 8, 1, 17],
    );
    expect(wallClockToDb(parsed), '2026-10-08T01:17:18.000');
    // 端末 DB（Isar）は UTC で保存し toLocal() で返す。その往復でも変わらない。
    final viaIsar = DateTime.fromMicrosecondsSinceEpoch(
      parsed.toUtc().microsecondsSinceEpoch,
      isUtc: true,
    ).toLocal();
    expect(wallClockToDb(viaIsar), '2026-10-08T01:17:18.000');
    // 古い経路の UTC 値も、年月日時刻をそのまま壁時計として送る。
    expect(
      wallClockToDb(DateTime.utc(2026, 10, 8, 1, 17, 18)),
      '2026-10-08T01:17:18.000',
    );
  });

  test('再インストール後の復元と同期を何度繰り返しても食事の日時がずれない', () async {
    final repo = FoodRepository(isar);
    var serverValue = '2026-10-08T01:17:18+00:00';
    for (var round = 0; round < 3; round++) {
      await repo.clearAll();
      final pulled = FoodMasterRowMapper.foodEntryFromRow({
        'entry_id': 'f1',
        'name': '朝ごはん',
        'kcal_per_unit': 300,
        'quantity': 1,
        'logged_at': serverValue,
      });
      await repo.saveAll([pulled]);
      final local = (await repo.loadAll()).single;
      expect(
        [local.loggedAt.day, local.loggedAt.hour, local.loggedAt.minute],
        [8, 1, 17],
        reason: 'round $round',
      );
      final row = FoodMasterRowMapper.foodEntryToRow(local, userId: 'u1');
      serverValue = _storeAsTimestamptz(row['logged_at'] as String);
      expect(serverValue, '2026-10-08T01:17:18+00:00', reason: 'round $round');
    }
  });

  test('端末で記録した食事は送信・取得・再送信で同じ日時のまま', () async {
    final repo = FoodRepository(isar);
    final entry = FoodEntry(
      id: 'f2',
      name: '豚の生姜焼き弁当',
      kcalPerBase: 650,
      loggedAt: DateTime(2026, 10, 8, 22, 13),
    );
    await repo.save(entry);
    final first = FoodMasterRowMapper.foodEntryToRow(
      (await repo.loadAll()).single,
      userId: 'u1',
    );
    final stored = _storeAsTimestamptz(first['logged_at'] as String);
    expect(stored, '2026-10-08T22:13:00+00:00');
    await repo.clearAll();
    await repo.saveAll([
      FoodMasterRowMapper.foodEntryFromRow({...first, 'logged_at': stored}),
    ]);
    final again = FoodMasterRowMapper.foodEntryToRow(
      (await repo.loadAll()).single,
      userId: 'u1',
    );
    expect(_storeAsTimestamptz(again['logged_at'] as String), stored);
    final shown = (await repo.loadAll()).single.loggedAt;
    expect(isLoggedOnLocalDay(shown, DateTime(2026, 10, 8)), isTrue);
    expect(isLoggedOnLocalDay(shown, DateTime(2026, 10, 9)), isFalse);
  });

  test('運動と体重も同期の往復で日時がずれない', () async {
    final exercises = ExerciseRepository(isar);
    final weights = WeightRepository(isar);
    var exerciseValue = '2026-10-08T08:20:40+00:00';
    var weightValue = '2026-10-08T07:05:00+00:00';
    for (var round = 0; round < 3; round++) {
      await exercises.clearAll();
      await exercises.saveAll([
        ExerciseEntryRowMapper.fromRow({
          'entry_id': 'x1',
          'name': 'ウォーキング',
          'duration_min': 30,
          'burned_kcal': 120,
          'logged_at': exerciseValue,
        }),
      ]);
      final exercise = (await exercises.loadAll()).single;
      exerciseValue = _storeAsTimestamptz(
        ExerciseEntryRowMapper.toRow(exercise, userId: 'u1')['logged_at']
            as String,
      );
      expect(
        exerciseValue,
        '2026-10-08T08:20:40+00:00',
        reason: 'round $round',
      );

      await weights.clearAll();
      await weights.save(
        WeightEntry(
          id: 'w1',
          weightKg: 70,
          recordedAt: wallClockFromDb(weightValue),
          source: WeightSource.manual,
        ),
      );
      final weight = (await weights.loadAll()).single;
      weightValue = _storeAsTimestamptz(wallClockToDb(weight.recordedAt));
      expect(weightValue, '2026-10-08T07:05:00+00:00', reason: 'round $round');
    }
  });

  test('1.0.0 の書き方はオフセット無しで、UTC の印を付けない', () {
    final loggedAt = DateTime(2026, 12, 20, 8, 57);
    final foodRow = FoodMasterRowMapper.foodEntryToRow(
      FoodEntry(
        id: 'f-clock',
        name: '味噌汁',
        kcalPerBase: 40,
        loggedAt: loggedAt,
      ),
      userId: 'u1',
    );
    final exerciseRow = ExerciseEntryRowMapper.toRow(
      ExerciseEntry(
        id: 'x-clock',
        name: '散歩',
        durationMin: 10,
        burnedKcal: 30,
        loggedAt: loggedAt,
      ),
      userId: 'u1',
    );
    final alcoholRow = FoodMasterRowMapper.alcoholEntryToRow(
      AlcoholEntry(
        id: 'a-clock',
        beverageName: 'ビール',
        amount: 350,
        unit: 'ml',
        alcoholPercentage: 5,
        totalCalories: 140,
        pureAlcoholGrams: 14,
        alcoholCalories: 98,
        consumedAt: loggedAt,
      ),
      userId: 'u1',
    );

    for (final sent in [
      foodRow['logged_at'] as String,
      exerciseRow['logged_at'] as String,
      alcoholRow['consumed_at'] as String,
      wallClockToDb(loggedAt),
    ]) {
      expect(sent.contains('Z'), isFalse);
      expect(sent.contains('+'), isFalse);
      expect(sent.startsWith('2026-12-20T08:57:00'), isTrue);
    }
    expect(foodRow.containsKey('timestamps_are_utc'), isFalse);
    expect(exerciseRow.containsKey('timestamps_are_utc'), isFalse);
    expect(alcoholRow.containsKey('timestamps_are_utc'), isFalse);
  });

  test('端末内・サーバー・再インストールの往復で時刻と内容と件数が変わらない', () async {
    final foods = FoodRepository(isar);
    final exercises = ExerciseRepository(isar);
    final weights = WeightRepository(isar);
    final loggedAt = DateTime(2026, 12, 20, 8, 57);
    final exercisedAt = DateTime(2026, 12, 20, 10, 46);
    final weighedAt = DateTime(2026, 12, 20, 7, 19);

    await foods.save(
      FoodEntry(
        id: 'f-round',
        name: '焼き鮭',
        kcalPerBase: 180,
        loggedAt: loggedAt,
      ),
    );
    await exercises.save(
      ExerciseEntry(
        id: 'x-round',
        name: 'ウォーキング',
        durationMin: 30,
        burnedKcal: 120,
        loggedAt: exercisedAt,
      ),
    );
    await weights.save(
      WeightEntry(
        id: 'w-round',
        weightKg: 62.5,
        recordedAt: weighedAt,
        source: WeightSource.manual,
      ),
    );

    final localFood = (await foods.loadAll()).single;
    final localExercise = (await exercises.loadAll()).single;
    final localWeight = (await weights.loadAll()).single;
    expect(await foods.loadAll(), hasLength(1));
    expect(await exercises.loadAll(), hasLength(1));
    expect(await weights.loadAll(), hasLength(1));
    expect(localFood.name, '焼き鮭');
    expect(localFood.totalKcal, 180);
    expect([localFood.loggedAt.hour, localFood.loggedAt.minute], [8, 57]);
    expect(localExercise.name, 'ウォーキング');
    expect(
      [localExercise.loggedAt.hour, localExercise.loggedAt.minute],
      [10, 46],
    );
    expect(localWeight.weightKg, 62.5);
    expect(
      [localWeight.recordedAt.hour, localWeight.recordedAt.minute],
      [7, 19],
    );

    var foodServer = _storeAsTimestamptz(
      FoodMasterRowMapper.foodEntryToRow(localFood, userId: 'u1')['logged_at']
          as String,
    );
    var exerciseServer = _storeAsTimestamptz(
      ExerciseEntryRowMapper.toRow(localExercise, userId: 'u1')['logged_at']
          as String,
    );
    var weightServer = _storeAsTimestamptz(
      wallClockToDb(localWeight.recordedAt),
    );
    expect(foodServer, '2026-12-20T08:57:00+00:00');
    expect(exerciseServer, '2026-12-20T10:46:00+00:00');
    expect(weightServer, '2026-12-20T07:19:00+00:00');

    // 旧版 1.0.0 と同じ読み方で、サーバーの行を端末の時計に戻す。
    final legacyFood = FoodMasterRowMapper.foodEntryFromRow({
      'entry_id': 'f-round',
      'name': '焼き鮭',
      'kcal_per_unit': 180,
      'quantity': 1,
      'logged_at': foodServer,
    });
    final legacyExercise = ExerciseEntryRowMapper.fromRow({
      'entry_id': 'x-round',
      'name': 'ウォーキング',
      'duration_min': 30,
      'burned_kcal': 120,
      'logged_at': exerciseServer,
    });
    final legacyWeight = wallClockFromDb(weightServer);
    expect([legacyFood.loggedAt.hour, legacyFood.loggedAt.minute], [8, 57]);
    expect(
      [legacyExercise.loggedAt.hour, legacyExercise.loggedAt.minute],
      [10, 46],
    );
    expect([legacyWeight.hour, legacyWeight.minute], [7, 19]);
    expect(legacyFood.name, '焼き鮭');

    // 再インストール相当。端末を空にして、同じサーバー行から戻す。
    await foods.clearAll();
    await exercises.clearAll();
    await weights.clearAll();
    expect(await foods.loadAll(), isEmpty);
    await foods.saveAll([legacyFood]);
    await exercises.saveAll([legacyExercise]);
    await weights.save(
      WeightEntry(
        id: 'w-round',
        weightKg: 62.5,
        recordedAt: legacyWeight,
        source: WeightSource.manual,
      ),
    );

    final restoredFood = (await foods.loadAll()).single;
    final restoredExercise = (await exercises.loadAll()).single;
    final restoredWeight = (await weights.loadAll()).single;
    expect(await foods.loadAll(), hasLength(1));
    expect(restoredFood.name, '焼き鮭');
    expect(restoredFood.totalKcal, 180);
    expect(
      [
        restoredFood.loggedAt.day,
        restoredFood.loggedAt.hour,
        restoredFood.loggedAt.minute,
      ],
      [20, 8, 57],
    );
    expect(restoredExercise.name, 'ウォーキング');
    expect(restoredExercise.burnedKcal, 120);
    expect(
      [restoredExercise.loggedAt.hour, restoredExercise.loggedAt.minute],
      [10, 46],
    );
    expect(restoredWeight.weightKg, 62.5);
    expect(
      [restoredWeight.recordedAt.hour, restoredWeight.recordedAt.minute],
      [7, 19],
    );

    foodServer = _storeAsTimestamptz(
      FoodMasterRowMapper.foodEntryToRow(
            restoredFood,
            userId: 'u1',
          )['logged_at']
          as String,
    );
    exerciseServer = _storeAsTimestamptz(
      ExerciseEntryRowMapper.toRow(restoredExercise, userId: 'u1')['logged_at']
          as String,
    );
    weightServer = _storeAsTimestamptz(
      wallClockToDb(restoredWeight.recordedAt),
    );
    expect(foodServer, '2026-12-20T08:57:00+00:00');
    expect(exerciseServer, '2026-12-20T10:46:00+00:00');
    expect(weightServer, '2026-12-20T07:19:00+00:00');
  });

  test('ヘルスケアの体重時刻とテンプレートの最終利用は、壁時計のまま日付がずれない', () {
    const stored = '2026-12-20T20:15:00+00:00';
    final measuredAt = wallClockFromDb(stored);
    final viaIsar = DateTime.fromMicrosecondsSinceEpoch(
      measuredAt.toUtc().microsecondsSinceEpoch,
      isUtc: true,
    ).toLocal();
    expect(wallClockToDb(viaIsar), '2026-12-20T20:15:00.000');
    expect([viaIsar.day, viaIsar.hour, viaIsar.minute], [20, 20, 15]);

    final template = FoodMasterRowMapper.mealTemplateFromRow({
      'template_id': 't1',
      'user_id': 'u1',
      'name': '朝食',
      'normalized_name': '朝食',
      'created_at': '2026-12-01T00:00:00+00:00',
      'updated_at': '2026-12-20T11:15:00+00:00',
      'last_used_at': stored,
    });
    final shown = template.lastUsedAt!.toLocal();
    expect([shown.year, shown.month, shown.day], [2026, 12, 20]);
    expect(
      FoodMasterRowMapper.mealTemplateToRow(
        template,
        userId: 'u1',
      )['last_used_at'],
      '2026-12-20T20:15:00.000',
    );

    if (DateTime.now().timeZoneOffset == const Duration(hours: 9)) {
      final drifted = DateTime.parse(stored).toLocal();
      expect([drifted.day, drifted.hour], [21, 5]);
    }
  });
}
