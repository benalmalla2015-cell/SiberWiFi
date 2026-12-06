import 'dart:io';

/// Maps a thrown API/error object to a short, user-friendly Arabic
/// message. Network failures read as "no internet"; anything else keeps
/// a trimmed server/exception message instead of leaking raw
/// DioException text to the UI.
String friendlyApiError(Object e) {
  final s = e.toString();
  final offline = e is SocketException ||
      s.contains('SocketException') ||
      s.contains('Failed host lookup') ||
      s.contains('Network is unreachable') ||
      s.contains('Connection refused') ||
      s.contains('Connection timed out') ||
      s.contains('connection error') ||
      s.contains('Connection closed');
  if (offline) {
    return 'لا يوجد اتصال بالإنترنت — تحقق من الشبكة ثم أعد المحاولة';
  }
  final m = RegExp(r'"message"\s*:\s*"([^"]+)"').firstMatch(s);
  if (m != null) return m.group(1)!;
  final dm = RegExp(r'message:\s*([^\n,}]+)').firstMatch(s);
  if (dm != null) return dm.group(1)!.trim();
  return 'تعذّر إتمام العملية — حاول مرة أخرى';
}
