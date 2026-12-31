import 'package:ayg/models/alcohol_entry.dart';
import 'package:ayg/models/exercise_entry.dart';
import 'package:ayg/models/food_entry.dart';
import 'package:ayg/models/health_profile_data.dart';
import 'package:ayg/models/weight_entry.dart';
import 'package:ayg/repositories/supabase/exercise_entry_row_mapper.dart';
import 'package:ayg/repositories/supabase/food_master_row_mapper.dart';
import 'package:ayg/utils/local_date.dart';
import 'package:ayg/utils/record_timestamp.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/isar_test_helper.dart';

void main() {
  final localMorning = DateTime(2026, 12, 20, 8, 57, 53, 375, 69);

  test('UTC encode keeps the same instant through timestamptz storage', () {
    final sent = encodeTimestamptz(localMorning);
    expect(sent.endsWith('Z'), isTrue);

    final stored = simulateTimestamptzStorage(sent);
    expect(stored.toUtc(), localMorning.toUtc());
    expect(stored.toLocal().hour, localMorning.hour);
    expect(stored.toLocal().minute, localMorning.minute);
    expect(stored.toLocal().day, localMorning.day);
  });

  test('naive local ISO is stored as UTC and shifts by the device offset', () {
    final naive = localMorning.toIso8601String();
    expect(naive.contains('Z'), isFalse);

    final stored = simulateTimestamptzStorage(naive);
    if (localMorning.timeZoneOffset == Duration.zero) {
      expect(stored.toUtc(), localMorning.toUtc());
      return;
    }
    expect(stored.toUtc(), isNot(localMorning.toUtc()));
    expect(
      stored.toLocal().difference(localMorning),
      localMorning.timeZoneOffset,
    );
  });

  test('food mapper round trip keeps the local clock after timestamptz', () {
    final entry = FoodEntry(
      id: 'food-1',
      name: 'チョコパイ',
      quantity: 1,
      loggedAt: localMorning,
    );
    final row = FoodMasterRowMapper.foodEntryToRow(entry, userId: 'user-1');
    expect(row[timestampsAreUtcColumn], isTrue);
    expect((row['logged_at'] as String).endsWith('Z'), isTrue);

    final stored = simulateTimestamptzStorage(row['logged_at'] as String);
    final pulled = FoodMasterRowMapper.foodEntryFromRow({
      ...row,
      'logged_at': stored.toIso8601String(),
    });

    expect(pulled.loggedAt.toUtc(), localMorning.toUtc());
    expect(pulled.loggedAt.toLocal().hour, 8);
    expect(pulled.loggedAt.toLocal().minute, 57);
    expect(isSameLocalDay(pulled.loggedAt, localMorning), isTrue);
  });

  test('legacy food rows keep the original wall clock', () {
    final pulled = FoodMasterRowMapper.foodEntryFromRow({
      'entry_id': 'legacy-1',
      'name': 'チョコパイ',
      'quantity': 1,
      'logged_at': '2026-12-20T08:57:53.375069+00:00',
      timestampsAreUtcColumn: false,
    });

    expect(pulled.loggedAt.isUtc, isFalse);
    expect(pulled.loggedAt.hour, 8);
    expect(pulled.loggedAt.minute, 57);
    expect(pulled.loggedAt.day, 20);
  });

  test('legacy rows without the flag column keep the original wall clock', () {
    final pulled = FoodMasterRowMapper.foodEntryFromRow({
      'entry_id': 'legacy-2',
      'name': 'パスタ',
      'quantity': 1,
      'logged_at': '2026-12-20T12:00:00+00:00',
    });

    expect(pulled.loggedAt.hour, 12);
    expect(pulled.loggedAt.minute, 0);
  });

  test('exercise, alcohol, and weight round trips keep the local clock', () {
    final exercise = ExerciseEntry(
      id: 'ex-1',
      name: '歩く',
      durationMin: 20,
      burnedKcal: 80,
      loggedAt: DateTime(2026, 12, 20, 10, 46, 6, 102, 735),
    );
    final exerciseRow = ExerciseEntryRowMapper.toRow(exercise, userId: 'user-1');
    final exerciseStored = simulateTimestamptzStorage(
      exerciseRow['logged_at'] as String,
    );
    final exercisePulled = ExerciseEntryRowMapper.fromRow({
      ...exerciseRow,
      'logged_at': exerciseStored.toIso8601String(),
    });
    expect(exercisePulled.loggedAt.toUtc(), exercise.loggedAt.toUtc());
    expect(exercisePulled.loggedAt.toLocal().hour, 10);
    expect(exercisePulled.loggedAt.toLocal().minute, 46);

    final alcohol = AlcoholEntry(
      id: 'al-1',
      beverageName: 'ビール',
      amount: 350,
      unit: 'ml',
      alcoholPercentage: 5,
      totalCalories: 140,
      pureAlcoholGrams: 14,
      alcoholCalories: 98,
      consumedAt: DateTime(2026, 12, 20, 19, 30),
    );
    final alcoholRow = FoodMasterRowMapper.alcoholEntryToRow(
      alcohol,
      userId: 'user-1',
    );
    final alcoholStored = simulateTimestamptzStorage(
      alcoholRow['consumed_at'] as String,
    );
    final alcoholPulled = FoodMasterRowMapper.alcoholEntryFromRow({
      ...alcoholRow,
      'consumed_at': alcoholStored.toIso8601String(),
    });
    expect(alcoholPulled.consumedAt.toUtc(), alcohol.consumedAt.toUtc());
    expect(alcoholPulled.consumedAt.toLocal().hour, 19);

    final weight = WeightEntry(
      id: 'wt-1',
      weightKg: 64.2,
      recordedAt: DateTime(2026, 12, 20, 7, 19),
      source: WeightSource.manual,
    );
    final sent = encodeTimestamptz(weight.recordedAt);
    final stored = simulateTimestamptzStorage(sent);
    final pulled = decodeRecordTimestamp(
      stored.toIso8601String(),
      timestampsAreUtc: true,
    );
    expect(pulled.toUtc(), weight.recordedAt.toUtc());
    expect(pulled.toLocal().hour, 7);
    expect(pulled.toLocal().minute, 19);
  });

  test('legacy decode does not apply the offset twice', () {
    final legacyRemote = '2026-12-20T18:00:00+00:00';
    final first = decodeRecordTimestamp(legacyRemote, timestampsAreUtc: false);
    expect(first.hour, 18);
    expect(first.day, 20);

    final rewritten = encodeTimestamptz(first);
    final stored = simulateTimestamptzStorage(rewritten);
    final second = decodeRecordTimestamp(
      stored.toIso8601String(),
      timestampsAreUtc: true,
    );
    expect(second.toLocal().hour, 18);
    expect(second.toLocal().day, 20);
    expect(second.toUtc(), first.toUtc());
  });

  test('Isar round trip keeps the local instant', () async {
    final harness = await setUpIsarHarness();
    await harness.foodRepository.save(
      FoodEntry(
        id: 'food-isar',
        name: 'ポタージュ',
        quantity: 1,
        loggedAt: localMorning,
      ),
    );
    await harness.weightRepository.save(
      WeightEntry(
        id: 'weight-isar',
        weightKg: 64.2,
        recordedAt: DateTime(2026, 12, 20, 8, 39, 47),
        source: WeightSource.manual,
      ),
    );

    final food = (await harness.foodRepository.loadAll()).single;
    final weight = (await harness.weightRepository.loadAll()).single;
    expect(food.loggedAt.toUtc(), localMorning.toUtc());
    expect(food.loggedAt.toLocal().hour, 8);
    expect(food.loggedAt.toLocal().minute, 57);
    expect(weight.recordedAt.toLocal().hour, 8);
    expect(weight.recordedAt.toLocal().minute, 39);
  });

  test('device, server, and reinstall keep time, content, and count', () async {
    final harness = await setUpIsarHarness();
    final foodAt = DateTime(2026, 12, 20, 8, 57);
    final exerciseAt = DateTime(2026, 12, 20, 10, 46);
    final weightAt = DateTime(2026, 12, 20, 7, 19);
    await harness.foodRepository.save(
      FoodEntry(id: 'food-keep', name: 'チョコパイ', quantity: 1, loggedAt: foodAt),
    );
    await harness.exerciseRepository.save(
      ExerciseEntry(
        id: 'ex-keep',
        name: '歩く',
        durationMin: 20,
        burnedKcal: 80,
        loggedAt: exerciseAt,
      ),
    );
    await harness.weightRepository.save(
      WeightEntry(
        id: 'wt-keep',
        weightKg: 64.2,
        recordedAt: weightAt,
        source: WeightSource.manual,
      ),
    );

    final localFood = (await harness.foodRepository.loadAll()).single;
    final localExercise = (await harness.exerciseRepository.loadAll()).single;
    final localWeight = (await harness.weightRepository.loadAll()).single;
    expect(localFood.loggedAt.toLocal().hour, 8);
    expect(localFood.name, 'チョコパイ');
    expect(localExercise.loggedAt.toLocal().hour, 10);
    expect(localWeight.recordedAt.toLocal().hour, 7);

    final foodRow = FoodMasterRowMapper.foodEntryToRow(
      localFood,
      userId: 'user-1',
    );
    final exerciseRow = ExerciseEntryRowMapper.toRow(
      localExercise,
      userId: 'user-1',
    );
    final weightSent = encodeTimestamptz(localWeight.recordedAt);
    final serverFood = {
      ...foodRow,
      'logged_at': simulateTimestamptzStorage(
        foodRow['logged_at'] as String,
      ).toIso8601String(),
    };
    final serverExercise = {
      ...exerciseRow,
      'logged_at': simulateTimestamptzStorage(
        exerciseRow['logged_at'] as String,
      ).toIso8601String(),
    };
    final serverWeight = {
      'entry_id': localWeight.id,
      'weight_kg': localWeight.weightKg,
      'recorded_at': simulateTimestamptzStorage(weightSent).toIso8601String(),
      'source': localWeight.source.storageValue,
      timestampsAreUtcColumn: true,
    };

    await harness.foodRepository.clearAll();
    await harness.exerciseRepository.clearAll();
    await harness.weightRepository.clearAll();
    // 再インストール相当。端末を空にして、サーバ行だけから戻す。
    final pulledFood = FoodMasterRowMapper.foodEntryFromRow(serverFood);
    final pulledExercise = ExerciseEntryRowMapper.fromRow(serverExercise);
    final pulledWeightAt = decodeRecordTimestamp(
      serverWeight['recorded_at'],
      timestampsAreUtc: true,
    );
    await harness.foodRepository.save(pulledFood);
    await harness.exerciseRepository.save(pulledExercise);
    await harness.weightRepository.save(
      WeightEntry(
        id: serverWeight['entry_id'] as String,
        weightKg: (serverWeight['weight_kg'] as num).toDouble(),
        recordedAt: pulledWeightAt,
        source: WeightSource.manual,
      ),
    );

    final foods = await harness.foodRepository.loadAll();
    final exercises = await harness.exerciseRepository.loadAll();
    final weights = await harness.weightRepository.loadAll();
    expect(foods, hasLength(1));
    expect(exercises, hasLength(1));
    expect(weights, hasLength(1));
    expect(foods.single.name, 'チョコパイ');
    expect(foods.single.quantity, 1);
    expect(_displayHm(foods.single.loggedAt), '08:57');
    expect(exercises.single.name, '歩く');
    expect(exercises.single.durationMin, 20);
    expect(_displayHm(exercises.single.loggedAt), '10:46');
    expect(weights.single.weightKg, 64.2);
    expect(_displayHm(weights.single.recordedAt), '07:19');
    expect(isSameLocalDay(foods.single.loggedAt, foodAt), isTrue);
  });

  test('legacy rows stay on the original wall clock after a new-app read', () {
    final food = FoodMasterRowMapper.foodEntryFromRow({
      'entry_id': 'legacy-food',
      'name': 'みそ汁',
      'quantity': 1,
      'logged_at': '2026-12-20T08:57:00+00:00',
      timestampsAreUtcColumn: false,
    });
    final exercise = ExerciseEntryRowMapper.fromRow({
      'entry_id': 'legacy-ex',
      'name': '歩く',
      'duration_min': 20,
      'burned_kcal': 80,
      'logged_at': '2026-12-20T10:46:00+00:00',
      timestampsAreUtcColumn: false,
    });
    final weightAt = decodeRecordTimestamp(
      '2026-12-20T07:19:00+00:00',
      timestampsAreUtc: false,
    );
    expect(food.name, 'みそ汁');
    expect(_displayHm(food.loggedAt), '08:57');
    expect(_displayHm(exercise.loggedAt), '10:46');
    expect(_displayHm(weightAt), '07:19');
    expect(food.loggedAt.isUtc, isFalse);
  });

  test('missing flag column keeps the legacy wall clock on write and read', () {
    final localMorning = DateTime(2026, 12, 20, 8, 57);
    final row = FoodMasterRowMapper.foodEntryToRow(
      FoodEntry(
        id: 'food-fallback',
        name: 'チョコパイ',
        quantity: 1,
        loggedAt: localMorning,
      ),
      userId: 'user-1',
    );
    final fallback = withoutUtcTimestampFlag(
      row,
      timestampKeys: const ['logged_at'],
    );
    expect(fallback.containsKey(timestampsAreUtcColumn), isFalse);
    expect((fallback['logged_at'] as String).contains('Z'), isFalse);

    final stored = simulateTimestamptzStorage(fallback['logged_at'] as String);
    final pulled = FoodMasterRowMapper.foodEntryFromRow({
      ...fallback,
      'logged_at': stored.toIso8601String(),
    });
    expect(_displayHm(pulled.loggedAt), '08:57');
    expect(pulled.name, 'チョコパイ');
    expect(_displayHm(_build13WallClockFromDb(stored.toIso8601String())), '08:57');
  });

  test('build 13 wall clock read shifts a new UTC row', () {
    final localMorning = DateTime(2026, 12, 20, 8, 57);
    final sent = encodeTimestamptz(localMorning);
    final stored = simulateTimestamptzStorage(sent).toIso8601String();
    final newApp = decodeRecordTimestamp(stored, timestampsAreUtc: true);
    final oldApp = _build13WallClockFromDb(stored);
    expect(_displayHm(newApp), '08:57');
    if (localMorning.timeZoneOffset == Duration.zero) {
      expect(_displayHm(oldApp), '08:57');
      return;
    }
    // 公開中の 1.0.0 (13) はフラグを見ず、UTC の時分をそのまま壁時計にする。
    expect(_displayHm(oldApp), isNot('08:57'));
    expect(oldApp.hour, DateTime.parse(stored).toUtc().hour);
  });

  test('calendar dates stay on the same local day', () {
    final birth = DateTime(1990, 1, 1);
    expect(encodeCalendarDate(birth), '1990-01-01');
    expect(decodeCalendarDate('1990-01-01'), DateTime(1990, 1, 1));
    expect(
      decodeCalendarDate('1990-01-01T00:00:00+00:00'),
      DateTime(1990, 1, 1),
    );
  });
}

String _displayHm(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// 公開中 1.0.0 (13) の wallClockFromDb と同じ読み方。
DateTime _build13WallClockFromDb(String raw) {
  final parsed = DateTime.parse(raw);
  if (!parsed.isUtc) {
    return parsed;
  }
  return DateTime(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}
