import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/utils/json_helpers.dart';

final cyberTopupApiProvider = Provider<CyberTopupApi>(
  (ref) => CyberTopupApi(ref.read(apiClientProvider)),
);

/// Backend calls for «شحن سايبرنت» (session E / RG-6 grocery side):
/// lookup  → GET /cyber/subscribers/{sim_no}          (sanctum)
/// topup   → POST /cyber/topup                      (idempotent by key)
/// catalog → GET /cyber/packages                    (public)
/// commission → GET /cyber/agent/profile            (sanctum)
class CyberTopupApi {
  final ApiClient _api;
  CyberTopupApi(this._api);

  /// Subscriber identity for the confirm step — 404 body carries
  /// «رقم الشريحة غير موجود» which the screen surfaces as-is.
  Future<Map<String, dynamic>> lookupSubscriber(String simNo) async {
    final res = await _api.get('/cyber/subscribers/$simNo');
    return toMap(res.data['data']);
  }

  /// Active packages — their prices are the preset charge amounts.
  Future<List<Map<String, dynamic>>> packages() async {
    final res = await _api.get('/cyber/packages');
    return toMapList(res.data['data']);
  }

  /// The commission gate — `commission_percent` is what the grocery
  /// earns on each charge; the backend calculates it, we only show it.
  Future<Map<String, dynamic>> agentProfile() async {
    final res = await _api.get('/cyber/agent/profile');
    return toMap(res.data['data']);
  }

  /// Credits the subscriber wallet. [idempotencyKey] makes a network
  /// retry safe — the server returns the original record, never a
  /// second charge. When [packageId] is set the server also activates
  /// that package on the number in the same call («شحن وتفعيل»).
  Future<Map<String, dynamic>> topup({
    required String simNo,
    required double amount,
    required String idempotencyKey,
    int? packageId,
  }) async {
    final res = await _api.post('/cyber/topup', data: {
      'sim_no': simNo,
      'amount': amount,
      'idempotency_key': idempotencyKey,
      if (packageId != null) 'package_id': packageId,
    });
    return toMap(res.data['data']);
  }
}

/// Arabic error mapping for the cyber top-up flow. The ApiClient
/// interceptor already lifts the server's own `message` (رقم الشريحة
/// غير موجود، رصيد غير كافٍ، …) into DioException.message; what remains
/// is transport failures, which we translate here.
String cyberErrorMessage(Object e) {
  if (e is DioException) {
    if (e.response == null) {
      return 'تعذر الاتصال بالخادم — تحقق من اتصالك بالإنترنت وحاول مجدداً';
    }
    final msg = e.message?.toString() ?? '';
    if (msg.isNotEmpty) return msg;
  }
  return 'تعذرت العملية، حاول مجدداً';
}
