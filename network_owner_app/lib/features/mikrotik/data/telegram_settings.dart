import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Telegram bot integration — credentials live in secure storage
/// (same store family as router credentials). The test-send goes
/// straight from the app to api.telegram.org — no server needed.
///
/// Router-side alerting (a /system/script that /tool/fetch's the bot
/// URL on a scheduler) lands as a follow-up once owners confirm the
/// flow; the wiring here already supports it.
class TelegramSettings {
  TelegramSettings._();

  static const _storage = FlutterSecureStorage();
  static const _kToken = 'mikrotik_tg_token';
  static const _kChatId = 'mikrotik_tg_chat';

  String _token = '';
  String _chatId = '';

  static final TelegramSettings instance = TelegramSettings._();

  bool get configured => _token.isNotEmpty && _chatId.isNotEmpty;
  String get token => _token;
  String get chatId => _chatId;

  Future<void> load() async {
    _token = await _storage.read(key: _kToken) ?? '';
    _chatId = await _storage.read(key: _kChatId) ?? '';
  }

  Future<void> save(String token, String chatId) async {
    _token = token.trim();
    _chatId = chatId.trim();
    await _storage.write(key: _kToken, value: _token);
    await _storage.write(key: _kChatId, value: _chatId);
  }

  /// Telegram bot tokens always look like `<bot_id>:<secret>` —
  /// owners sometimes paste only the secret half, which Telegram
  /// rejects with a bare 404 "Not Found".
  static bool isValidTokenFormat(String token) =>
      RegExp(r'^\d{5,}:[A-Za-z0-9_-]{20,}$').hasMatch(token.trim());

  static bool isValidChatIdFormat(String chatId) =>
      RegExp(r'^-?\d+$').hasMatch(chatId.trim());

  /// The bot's own numeric id = the token's part before ':'.
  /// Owners often paste it into Chat ID by mistake.
  String get _botId => _token.split(':').first;

  static const _botIdAsChatErr =
      'Chat ID هو معرّف البوت نفسه — يجب أن يكون معرّف حسابك الشخصي '
      '(اضغط «جلب Chat ID تلقائياً» بعد مراسلة البوت)';

  /// A chat the bot has seen recently via getUpdates.
  /// `id` = chat_id to send to, `name` = a human label.
  Future<({List<({int id, String name})> chats, String? error})>
      fetchRecentChats() async {
    if (_token.isEmpty) {
      return (
        chats: const <({int id, String name})>[],
        error: 'أدخل Token أولاً'
      );
    }
    if (!isValidTokenFormat(_token)) {
      return (
        chats: const <({int id, String name})>[],
        error: 'صيغة التوكن غير صحيحة — انسخه كاملاً من @BotFather'
      );
    }
    try {
      final res = await Dio().get(
          'https://api.telegram.org/bot$_token/getUpdates',
          queryParameters: {'limit': 100});
      final updates = res.data?['result'] as List? ?? const [];
      // Last-write-wins dedupe by chat id; skip the bot's own id.
      final byId = <int, String>{};
      for (final u in updates.reversed) {
        final msg = (u['message'] ?? u['edited_message'] ??
            u['channel_post']) as Map?;
        final chat = msg?['chat'] as Map?;
        final id = chat?['id'];
        if (id is! int || id.toString() == _botId) continue;
        final name = (chat?['title'] ?? chat?['first_name'] ??
                chat?['username'] ?? 'محادثة $id')
            .toString();
        byId.putIfAbsent(id, () => name);
      }
      return (
        chats: [
          for (final e in byId.entries) (id: e.key, name: e.value)
        ],
        error: null
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      final desc = data is Map ? data['description'] as String? : null;
      return (
        chats: const <({int id, String name})>[],
        error: 'تعذّر الجلب: ${desc ?? e.message}'
      );
    }
  }

  /// Sends a message; returns null on success or the error text.
  Future<String?> sendMessage(String text) async {
    if (!configured) return 'أدخل Token و Chat ID أولاً';
    if (!isValidTokenFormat(_token)) {
      return 'صيغة التوكن غير صحيحة — انسخه كاملاً من @BotFather (يبدأ برقم ثم نقطتين :)';
    }
    if (_chatId.trim() == _botId) return _botIdAsChatErr;
    try {
      final dio = Dio();
      final res = await dio.get(
        'https://api.telegram.org/bot$_token/sendMessage',
        queryParameters: {'chat_id': _chatId, 'text': text},
      );
      return res.data?['ok'] == true ? null : 'فشل الإرسال';
    } on DioException catch (e) {
      final data = e.response?.data;
      final desc = data is Map ? data['description'] as String? : null;
      switch (e.response?.statusCode) {
        case 401:
        case 404:
          return 'التوكن غير صحيح — انسخه كاملاً من @BotFather';
        case 400:
          return desc == 'chat not found'
              ? 'Chat ID غير صحيح — راسِل البوت من حسابك ثم استخدم «جلب Chat ID تلقائياً»'
              : 'تعذّر الإرسال: ${desc ?? e.message}';
        case 403:
          if (desc != null && desc.contains("can't send messages to the bot")) {
            return _botIdAsChatErr;
          }
          return desc != null && desc.contains('blocked')
              ? 'البوت محظور من حسابك — ألغِ الحظر في تيليجرام ثم أعد المحاولة'
              : 'تعذّر الإرسال: ${desc ?? e.message}';
        default:
          return 'تعذّر الإرسال: ${desc ?? e.message}';
      }
    }
  }
}
