import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/cache/hive_service.dart';
import '../../../../core/utils/json_helpers.dart';
import '../../../wallet/presentation/providers/wallet_provider.dart';
import '../../data/topup_models.dart';

/// List of enabled top-up services (server-driven catalog). Cached so the
/// bills screen renders offline with the last synced list — same pattern
/// as networks/transactions.
final topupServicesProvider = FutureProvider<List<TopupService>>((ref) async {
  final cached = HiveService.transactionsBox.get('topup_services');
  try {
    final api = ref.read(apiClientProvider);
    final res = await api.get('/topup/services');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.transactionsBox.put('topup_services', list);
    return list.map((j) => TopupService.fromJson(j)).toList();
  } catch (_) {
    if (cached != null) {
      return toMapList(cached)
          .map((j) => TopupService.fromJson(j))
          .toList();
    }
    rethrow;
  }
});

/// Order history — cached for offline viewing like purchase invoices.
final topupOrdersProvider =
    FutureProvider<List<TopupOrder>>((ref) async {
  final cached = HiveService.transactionsBox.get('topup_orders');
  try {
    final api = ref.read(apiClientProvider);
    final res = await api.get('/topup/orders');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.transactionsBox.put('topup_orders', list);
    return list.map((j) => TopupOrder.fromJson(j)).toList();
  } catch (_) {
    if (cached != null) {
      return toMapList(cached)
          .map((j) => TopupOrder.fromJson(j))
          .toList();
    }
    rethrow;
  }
});

/// Number/subscriber look-up (free provider query).
/// Key is the request body encoded once — callers use `.read(...).future`.
final topupQueryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, Map<String, dynamic>>((ref, args) async {
  final api = ref.read(apiClientProvider);
  final res = await api.post('/topup/query', data: args);
  return toMap(res.data['data'] ?? {});
});

/// Offers list for a service/number. The family key is a record so Riverpod
/// caches on VALUE equality — a fresh Map per rebuild would refetch forever.
final topupOffersProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>,
        ({String service, String num, String account})>((ref, args) async {
  final api = ref.read(apiClientProvider);
  final res = await api.get('/topup/offers', params: {
    'service': args.service,
    'account': args.account,
    if (args.num.isNotEmpty) 'num': args.num,
  });
  return toMap(res.data['data'] ?? {});
});

/// Fee + currency-conversion preview for a pending operation.
/// Record key so Riverpod caches on value equality.
final topupQuoteProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, ({String service, double amount, String account})>(
        (ref, args) async {
  final api = ref.read(apiClientProvider);
  final res = await api.get('/topup/quote', params: {
    'service': args.service,
    'amount': args.amount,
    'account': args.account,
  });
  return toMap(res.data['data'] ?? {});
});

/// Submit + status actions.
class TopupNotifier extends StateNotifier<AsyncValue<void>> {
  final ApiClient _api;
  final Ref _ref;
  TopupNotifier(this._api, this._ref) : super(const AsyncData(null));

  void _refreshMoney() {
    _ref.invalidate(walletBalanceProvider);
    _ref.invalidate(walletTransactionsProvider);
    _ref.invalidate(topupOrdersProvider);
  }

  /// Generic payable call — returns the created order map.
  Future<Map<String, dynamic>> _submit(String path, Map<String, dynamic> body) async {
    state = const AsyncLoading();
    try {
      final res = await _api.post(path, data: body);
      _refreshMoney();
      state = const AsyncData(null);
      return toMap(res.data['data'] ?? res.data);
    } on DioException catch (e) {
      state = const AsyncData(null);
      final msg = e.message ?? 'فشلت العملية، حاول مجدداً';
      throw msg;
    } catch (_) {
      state = const AsyncData(null);
      throw 'فشلت العملية، حاول مجدداً';
    }
  }

  Future<Map<String, dynamic>> pay(Map<String, dynamic> body) =>
      _submit('/topup/pay', body);

  Future<Map<String, dynamic>> game(Map<String, dynamic> body) =>
      _submit('/topup/game', body);

  Future<Map<String, dynamic>> activateOffer(Map<String, dynamic> body) =>
      _submit('/topup/offer/activate', body);

  /// Poll an order's live status (also triggers server-side refund on ban).
  Future<TopupOrder> refreshStatus(int orderId) async {
    try {
      final res = await _api.get('/topup/orders/$orderId/status');
      _ref.invalidate(topupOrdersProvider);
      _ref.invalidate(walletBalanceProvider);
      return TopupOrder.fromJson(toMap(res.data['data'] ?? {}));
    } catch (_) {
      rethrow;
    }
  }
}

final topupProvider =
    StateNotifierProvider<TopupNotifier, AsyncValue<void>>((ref) {
  return TopupNotifier(ref.read(apiClientProvider), ref);
});
