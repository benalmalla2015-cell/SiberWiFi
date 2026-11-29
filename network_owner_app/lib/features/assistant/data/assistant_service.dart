import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/utils/connectivity_service.dart';

final assistantServiceProvider = Provider<AssistantService>(
  (ref) => AssistantService(ref.read(apiClientProvider)),
);

/// Team member the backend assigned to this session (PLAN §6 — personas).
/// The server injects the persona into its system prompt; the app only
/// displays it and derives the TTS voice from [gender].
class AssistantPersona {
  final String name;
  final String role;
  final String avatarKey;
  final String gender; // 'f' | 'm' | '' (unknown → neutral voice)

  const AssistantPersona({
    required this.name,
    required this.role,
    this.avatarKey = '',
    this.gender = '',
  });

  factory AssistantPersona.fromJson(Map<String, dynamic> json) =>
      AssistantPersona(
        name: json['name']?.toString() ?? '',
        role: json['role']?.toString() ?? '',
        avatarKey: json['avatar_key']?.toString() ?? '',
        gender: json['gender']?.toString() ?? '',
      );

  /// Shown until the server assigns a persona (or forever, if it never does).
  static const fallback = AssistantPersona(
    name: 'سايبر',
    role: 'مساعد صاحب الشبكة',
  );
}

/// One assistant turn — covers both text chat replies and voice replies
/// ([transcript] carries what Whisper heard the owner say).
class AssistantReply {
  final String reply;
  final String? spoken;
  final String? audioUrl;
  final String? transcript;
  final String? model;
  final int? remainingToday;
  final AssistantPersona? persona;

  const AssistantReply({
    required this.reply,
    this.spoken,
    this.audioUrl,
    this.transcript,
    this.model,
    this.remainingToday,
    this.persona,
  });
}

/// Parsed receipt fields (PLAN §2 — "يقترح لا يقرر"): every field is a
/// suggestion the user reviews, never an auto-submitted value.
class OcrResult {
  final String? amount;
  final String? reference;
  final String? senderName;
  final String rawText;

  const OcrResult({
    this.amount,
    this.reference,
    this.senderName,
    required this.rawText,
  });

  bool get hasFields =>
      amount != null || reference != null || senderName != null;
}

class AssistantDisabledException implements Exception {
  const AssistantDisabledException();
  @override
  String toString() => 'assistant_disabled';
}

class AssistantService {
  final ApiClient _api;
  AssistantService(this._api);

  static const _offline = 'لا يوجد اتصال بالإنترنت';
  static const _unavailable = 'مساعد سايبر غير متاح حالياً — حاول بعد قليل';

  /// Health check before opening the screen — a `disabled` flag must show a
  /// friendly state, never a crash (PLAN §0.4).
  Future<bool> isEnabled() async {
    try {
      final res = await _api.get('/ai/health');
      final data = res.data;
      if (data is Map) {
        final flag = data['enabled'] ?? data['assistant_enabled'];
        return flag == true || flag == 1 || flag == '1';
      }
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) return false;
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        return false;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<AssistantReply> chat(String message) async {
    if (!await ConnectivityService.isConnected()) throw _offline;
    try {
      final res = await _api.post('/ai/chat', data: {
        'message': message,
        // The backend validates context as a plain string — an object
        // payload fails 422 and the reply never happens.
        'context': 'قناة: تطبيق صاحب الشبكة',
      });
      return _parseReply(res.data);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  /// Sends a recorded m4a/aac file — the server transcribes it with Whisper
  /// and answers in one round trip.
  Future<AssistantReply> voice(String audioPath) async {
    if (!await ConnectivityService.isConnected()) throw _offline;
    try {
      final res = await _api.post(
        '/ai/voice',
        data: FormData.fromMap({
          'audio': await MultipartFile.fromFile(audioPath),
        }),
      );
      return _parseReply(res.data);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<OcrResult> readReceipt(String imagePath) async {
    if (!await ConnectivityService.isConnected()) throw _offline;
    try {
      final res = await _api.post(
        '/ai/ocr',
        data: FormData.fromMap({
          'image': await MultipartFile.fromFile(imagePath),
        }),
      );
      final data = res.data is Map ? res.data as Map : const {};
      final fields = data['fields'] is Map ? data['fields'] as Map : const {};
      return OcrResult(
        amount: fields['amount']?.toString(),
        reference: (fields['ref'] ?? fields['reference'])?.toString(),
        senderName: (fields['name'] ?? fields['sender_name'])?.toString(),
        rawText: data['raw_text']?.toString() ?? '',
      );
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  AssistantReply _parseReply(dynamic data) {
    final map = data is Map ? data : const {};
    final usage = map['usage'] is Map ? map['usage'] as Map : const {};
    final remaining = usage['remaining'] ??
        usage['remaining_today'] ??
        usage['daily_remaining'] ??
        map['remaining'] ??
        map['remaining_today'];
    final persona = map['persona'] is Map
        ? AssistantPersona.fromJson(
            Map<String, dynamic>.from(map['persona'] as Map))
        : null;
    return AssistantReply(
      reply: map['reply']?.toString() ?? '',
      spoken: map['spoken']?.toString(),
      audioUrl: map['audio_url']?.toString(),
      transcript: map['transcript']?.toString(),
      model: map['model']?.toString(),
      remainingToday: remaining is num
          ? remaining.toInt()
          : int.tryParse(remaining?.toString() ?? ''),
      persona: persona,
    );
  }

  Object _mapError(DioException e) {
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return _offline;
    }
    final code = e.response?.statusCode ?? 0;
    if (code == 503) return const AssistantDisabledException();
    // A 4xx/5xx body usually carries the real reason («جرّب صورة أوضح»,
    // «وصلت لحد…») — surface it instead of the generic unavailable text.
    final body = e.response?.data;
    final msg = body is Map ? body['message']?.toString() : null;
    if (msg != null && msg.isNotEmpty) return msg;
    return _unavailable;
  }
}
