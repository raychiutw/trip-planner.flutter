import '../../models/display_format.dart';

/// 「由 MuseBot 產生於 …」這類來源說明；沒有 Bot 名稱就只寫產生時間。
String botSourceLabel({String? botName, String? at}) {
  final date = at == null || at.isEmpty ? null : formatUtcTimestamp(at);
  if (botName == null) return date == null ? '' : '產生於 $date';
  return date == null ? '由 $botName 產生' : '由 $botName 產生於 $date';
}
