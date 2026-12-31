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
