import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/api/api_client.dart';
import 'assistant_models.dart';

class AssistantUnavailableException implements Exception {
  final String message;
  const AssistantUnavailableException([this.message = 'المساعد غير متاح حالياً']);
  @override
  String toString() => message;
}

class AssistantService {
  final ApiClient _api;
  AssistantService(this._api);

  Future<AssistantHealth> health() async {
    try {
      final res = await _api.get('/ai/health');
      return AssistantHealth.fromResponse(res.data);
    } on DioException catch (e) {
      throw AssistantUnavailableException(_friendly(e));
    }
  }

  Future<AssistantReply> chat(String message) async {
    try {
      final res = await _api.post('/ai/chat', data: {'message': message});
      final reply = AssistantReply.fromResponse(res.data);
      if (reply.reply.isEmpty) throw const AssistantUnavailableException();
      return reply;
    } on DioException catch (e) {
      throw AssistantUnavailableException(_friendly(e));
    }
  }

  Future<AssistantReply> voice(File audio) async {
    try {
      final form = FormData.fromMap({
        'audio': await MultipartFile.fromFile(
          audio.path,
          filename: 'voice.m4a',
        ),
      });
      final res = await _api.post('/ai/voice', data: form);
      final reply = AssistantReply.fromResponse(res.data);
      if (reply.reply.isEmpty) throw const AssistantUnavailableException();
      return reply;
    } on DioException catch (e) {
      throw AssistantUnavailableException(_friendly(e));
    }
  }

  Future<OcrResult> ocr(File image) async {
    try {
      final form = FormData.fromMap({
        'image': await MultipartFile.fromFile(
          image.path,
          filename: 'receipt.jpg',
        ),
      });
      final res = await _api.post('/ai/ocr', data: form);
      return OcrResult.fromResponse(res.data);
    } on DioException catch (e) {
      throw AssistantUnavailableException(_friendly(e));
    }
  }

  String _friendly(DioException e) {
    final code = e.response?.statusCode;
    if (code == 503) return 'المساعد غير متاح حالياً';
    if (code == 429) return 'وصلت لحد الرسائل اليوم — جرّب بكرة';
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return 'تعذر الاتصال بالمساعد — تحقق من الإنترنت';
    }
    return 'المساعد غير متاح حالياً';
  }
}
