/// 記録時刻と Supabase `timestamptz` の変換。
///
/// 以前はローカルの [DateTime.toIso8601String] をオフセット無しで送っていた。
/// PostgreSQL はオフセットの無い文字列を UTC として解釈するため、
/// 日本時間の 08:57 が `08:57+00` になり、読み戻すと 9 時間先に見える。
///
/// 新しい行は UTC の瞬間として保存し、[timestampsAreUtcColumn] を true にする。
/// フラグが false または列が無い行は、UTC の壁時計を記録時のローカル時刻として読む。
library;

const timestampsAreUtcColumn = 'timestamps_are_utc';

/// `timestamptz` へ送る UTC の ISO-8601。必ず `Z` が付く。
String encodeTimestamptz(DateTime value) => value.toUtc().toIso8601String();

/// 旧形式。ローカルの壁時計をオフセット無しで返す。
String encodeLegacyNaiveLocal(DateTime value) =>
    value.toLocal().toIso8601String();

/// リモートの `timestamptz` を、端末で扱うローカル時刻にする。
DateTime decodeRecordTimestamp(
  Object? raw, {
  bool? timestampsAreUtc,
}) {
  if (raw == null) {
    throw const FormatException('timestamp is null');
  }
  final parsed = raw is DateTime ? raw : DateTime.parse(raw as String);
  if (timestampsAreUtc == true) {
    return parsed.toLocal();
  }
  return wallClockAsLocal(parsed);
}

DateTime? decodeOptionalRecordTimestamp(
  Object? raw, {
  bool? timestampsAreUtc,
}) {
  if (raw == null) {
    return null;
  }
  return decodeRecordTimestamp(raw, timestampsAreUtc: timestampsAreUtc);
}

/// 行の [timestampsAreUtcColumn]。列が無ければ null。
bool? readTimestampsAreUtc(Map<String, dynamic> row) {
  if (!row.containsKey(timestampsAreUtcColumn)) {
    return null;
  }
  final value = row[timestampsAreUtcColumn];
  if (value is bool) {
    return value;
  }
  return null;
}

/// UTC として返った壁時計を、オフセットを足さずにローカル時刻へ戻す。
DateTime wallClockAsLocal(DateTime value) {
  final utc = value.toUtc();
  return DateTime(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
    utc.millisecond,
    utc.microsecond,
  );
}

/// 書き込み行へ UTC フラグを付ける。
Map<String, dynamic> withUtcTimestampFlag(Map<String, dynamic> row) {
  return {...row, timestampsAreUtcColumn: true};
}

/// 列が無い環境向けに、UTC の瞬間を旧形式の壁時計へ戻す。
Map<String, dynamic> withoutUtcTimestampFlag(
  Map<String, dynamic> row, {
  required List<String> timestampKeys,
}) {
  final next = Map<String, dynamic>.from(row)..remove(timestampsAreUtcColumn);
  for (final key in timestampKeys) {
    final raw = next[key];
    if (raw is! String || raw.isEmpty) {
      continue;
    }
    next[key] = encodeLegacyNaiveLocal(DateTime.parse(raw));
  }
  return next;
}

bool isMissingTimestampFlagColumn(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains(timestampsAreUtcColumn) &&
      (text.contains('could not find') ||
          text.contains('column') ||
          text.contains('schema cache'));
}

/// 誕生日・目標日など、カレンダー日だけを `timestamptz` に載せる。
String encodeCalendarDate(DateTime value) {
  final local = value.toLocal();
  final year = local.year.toString().padLeft(4, '0');
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// `timestamptz` の日付を、端末のカレンダー日として読む。
DateTime decodeCalendarDate(String raw) {
  final parsed = DateTime.parse(raw);
  final utc = parsed.isUtc ? parsed : parsed.toUtc();
  if (raw.length <= 10) {
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
  return DateTime(utc.year, utc.month, utc.day);
}

/// Postgres がオフセット無し文字列を UTC として読んだ結果を再現する。
DateTime simulateTimestamptzStorage(String sent) {
  final hasZone = sent.endsWith('Z') ||
      sent.contains('+') ||
      _hasNegativeOffset(sent);
  if (hasZone) {
    return DateTime.parse(sent).toUtc();
  }
  final naive = DateTime.parse(sent);
  return DateTime.utc(
    naive.year,
    naive.month,
    naive.day,
    naive.hour,
    naive.minute,
    naive.second,
    naive.millisecond,
    naive.microsecond,
  );
}

bool _hasNegativeOffset(String sent) {
  final tIndex = sent.indexOf('T');
  if (tIndex < 0) {
    return false;
  }
  return sent.indexOf('-', tIndex) >= 0;
}
