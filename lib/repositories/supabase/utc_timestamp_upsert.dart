import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/record_timestamp.dart';

/// `timestamps_are_utc` が無い環境では、旧形式の壁時計で送り直す。
Future<T> upsertWithTimestampFlagFallback<T>({
  required Future<T> Function() sendUtc,
  required Future<T> Function() sendLegacy,
}) async {
  try {
    return await sendUtc();
  } on PostgrestException catch (error) {
    if (!isMissingTimestampFlagColumn(error)) {
      rethrow;
    }
    return sendLegacy();
  }
}

List<Map<String, dynamic>> legacyTimestampRows(
  List<Map<String, dynamic>> rows, {
  required List<String> timestampKeys,
}) {
  return [
    for (final row in rows)
      withoutUtcTimestampFlag(row, timestampKeys: timestampKeys),
  ];
}
