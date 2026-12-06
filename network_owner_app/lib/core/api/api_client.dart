import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pretty_dio_logger/pretty_dio_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

class ApiClient {
  late final Dio _dio;
  final _storage = const FlutterSecureStorage();

  /// Fired when the server rejects a request because the account was
  /// suspended (HTTP 403 + code=account_suspended). Set by the app shell
  /// so the suspended screen can be shown immediately even if the FCM
  /// push was not delivered.
  static void Function()? onSuspended;

  /// Fired when the server rejects a request as unauthenticated (HTTP 401).
  /// The stored token is no longer valid (e.g. it was revoked when the same
  /// account logged in on another device), so the app shell forces a logout
  /// and returns to the login screen instead of showing endless load errors.
  static void Function()? onUnauthorized;

  static const _credentialPaths = [
    '/auth/login',
    '/auth/register',
    '/auth/register-network-owner',
    '/auth/forgot-password',
    '/auth/reset-password',
    '/auth/verify-otp',
    '/auth/logout',
  ];

  /// Snapshots bigger than this are not kept (e.g. backup downloads).
  static const _offlineCacheMaxBytes = 512 * 1024;

  ApiClient() {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.baseUrl,
        connectTimeout: AppConfig.connectTimeout,
        receiveTimeout: AppConfig.receiveTimeout,
        headers: {
          'Accept': 'application/json',
          'X-App-Type': AppConfig.appType,
          'X-App-Version': AppConfig.appVersion,
        },
      ),
    );

    if (kDebugMode) {
      _dio.interceptors.add(
        PrettyDioLogger(
          requestHeader: false,
          requestBody: true,
          responseBody: true,
          responseHeader: false,
          error: true,
          compact: true,
        ),
      );
    }

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await getToken();
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }

          options.headers['X-App-Type']    = AppConfig.appType;
          options.headers['X-App-Version'] = AppConfig.appVersion;

          if (Platform.isAndroid) {
            try {
              final deviceInfo = await DeviceInfoPlugin().androidInfo;
              options.headers['X-Device-Model'] =
                  '${deviceInfo.manufacturer} ${deviceInfo.model}'.trim();
            } catch (_) {}
          }

          return handler.next(options);
        },
        onResponse: (response, handler) async {
          if (_isOfflineCacheable(response.requestOptions)) {
            await _storeSnapshot(response.requestOptions, response.data);
          }
          return handler.next(response);
        },
        onError: (error, handler) async {
          // Connectivity failure (no response at all) on a cacheable
          // read → replay the last snapshot instead of erroring out.
          if (error.response == null &&
              _isOfflineCacheable(error.requestOptions)) {
            final snapshot = await _readSnapshot(error.requestOptions);
            if (snapshot != null) {
              error.requestOptions.extra['from_cache'] = true;
              return handler.resolve(
                Response(
                  requestOptions: error.requestOptions,
                  data: snapshot,
                  statusCode: 200,
                ),
              );
            }
          }
          if (error.response != null) {
            final data = error.response!.data;
            if (error.response!.statusCode == 403 &&
                data is Map &&
                data['code'] == 'account_suspended') {
              try { onSuspended?.call(); } catch (_) {}
            }
            if (error.response!.statusCode == 401 &&
                !_credentialPaths.any(
                  (p) => error.requestOptions.path.startsWith(p),
                )) {
              try { onUnauthorized?.call(); } catch (_) {}
            }
            if (data is Map) {
              final message = data['message'] ?? '';
              final errors = data['errors'];
              if (errors is Map && errors.isNotEmpty) {
                final firstError = errors.values.first;
                final msg = firstError is List
                    ? firstError.first
                    : firstError.toString();
                handler.reject(
                  DioException(
                    requestOptions: error.requestOptions,
                    response: error.response,
                    type: error.type,
                    error: msg,
                    message: msg,
                  ),
                );
                return;
              }
              if (message.toString().isNotEmpty) {
                handler.reject(
                  DioException(
                    requestOptions: error.requestOptions,
                    response: error.response,
                    type: error.type,
                    error: message,
                    message: message.toString(),
                  ),
                );
                return;
              }
            }
          }
          return handler.next(error);
        },
      ),
    );
  }

  Dio get dio => _dio;

  /// The token is mirrored to SharedPreferences as a resilience backup:
  /// on some devices flutter_secure_storage loses its data when the OS
  /// kills the app, which forced users back to the login screen despite
  /// a still-valid session. Reads heal the primary store on a miss.
  static const _tokenBackupKey = 'auth_token_bak';

  Future<void> setToken(String token) async {
    try {
      await _storage.write(key: AppConfig.tokenKey, value: token);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenBackupKey, token);
    } catch (_) {}
  }

  Future<void> clearToken() async {
    try {
      await _storage.delete(key: AppConfig.tokenKey);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenBackupKey);
    } catch (_) {}
  }

  Future<String?> getToken() async {
    String? token;
    try {
      token = await _storage.read(key: AppConfig.tokenKey);
    } catch (_) {}
    if (token != null && token.isNotEmpty) return token;
    try {
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString(_tokenBackupKey);
    } catch (_) {}
    if (token != null && token.isNotEmpty) {
      // Self-heal the primary store so subsequent requests stay fast.
      try {
        await _storage.write(key: AppConfig.tokenKey, value: token);
      } catch (_) {}
      return token;
    }
    return null;
  }

  Future<Response> get(String path, {Map<String, dynamic>? params}) =>
      _dio.get(path, queryParameters: params);

  Future<Response> post(String path, {dynamic data}) =>
      _dio.post(path, data: _encodeBody(data));

  /// PHP does not populate the request body for multipart/form-data on PUT
  /// requests, so plain maps must be sent urlencoded (file uploads keep
  /// using multipart POST + _method spoofing elsewhere).
  Future<Response> put(String path, {dynamic data}) {
    if (data is Map<String, dynamic>) {
      return _dio.put(
        path,
        data: Map<String, dynamic>.fromEntries(
          data.entries
              .where((e) => e.value != null)
              .map((e) => MapEntry(e.key, _formValue(e.value))),
        ),
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
    }
    return _dio.put(path, data: data);
  }

  Future<Response> delete(String path) => _dio.delete(path);

  /// The live backend expects multipart/form-data bodies for POST/PUT
  /// requests (application/json payloads are not parsed). Convert plain
  /// maps to [FormData] so Dio sends the correct Content-Type.
  dynamic _encodeBody(dynamic data) {
    if (data is Map<String, dynamic>) {
      return FormData.fromMap(
        data.map((k, v) => MapEntry(k, v is bool ? _formValue(v) : v)),
        ListFormat.multiCompatible,
      );
    }
    return data;
  }

  /// Laravel's `boolean` rule accepts only 1/0/'1'/'0' — raw Dart
  /// booleans serialize as 'true'/'false' and fail validation with 422.
  String _formValue(dynamic v) => v is bool ? (v ? '1' : '0') : '$v';

  // ── Offline read snapshots ──────────────────────────────────

  /// Every GET is snapshot-able — read screens must keep rendering
  /// offline (accounting, subscriptions, catalogues, history). Fresh
  /// responses overwrite their own snapshot, so it self-heals the
  /// moment connectivity is back.
  bool _isOfflineCacheable(RequestOptions o) => o.method == 'GET';

  /// FNV-1a — String.hashCode is salted per isolate and changes every
  /// app launch, which made persisted snapshot keys unfindable.
  int _stableHash(String s) {
    var h = 0x811c9dc5;
    for (final u in s.codeUnits) {
      h = (h ^ u) * 0x01000193 & 0xffffffff;
    }
    return h;
  }

  /// The key binds the snapshot to both the request URI and the token's
  /// tail, so switching accounts never leaks another tenant's data.
  String _snapshotKey(RequestOptions o) {
    final token = o.headers['Authorization']?.toString() ?? '';
    final tail = token.length > 10 ? token.substring(token.length - 10) : token;
    return 'apc:${_stableHash(tail)}:${_stableHash(o.uri.toString())}';
  }

  Future<void> _storeSnapshot(RequestOptions o, dynamic data) async {
    try {
      final encoded = jsonEncode({'d': data});
      if (encoded.length > _offlineCacheMaxBytes) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_snapshotKey(o), encoded);
    } catch (_) {}
  }

  Future<dynamic> _readSnapshot(RequestOptions o) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snapshotKey(o));
      if (raw == null) return null;
      return (jsonDecode(raw) as Map<String, dynamic>)['d'];
    } catch (_) {
      return null;
    }
  }
}
