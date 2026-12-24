import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/cache/hive_service.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/utils/connectivity_service.dart';
import '../../../../core/utils/json_helpers.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

enum NetworkFilterMode {
  all,
  governorates,
  directorates,
  nearest,
  mostSelling,
  loan,
  favorite,
}

extension NetworkFilterModeX on NetworkFilterMode {
  bool get isLocation => this == NetworkFilterMode.governorates || this == NetworkFilterMode.directorates;
}

final networkSearchProvider = StateProvider<String>((ref) => '');
final networkFilterModeProvider = StateProvider<NetworkFilterMode>((ref) => NetworkFilterMode.all);
final networkRegionIdProvider = StateProvider<int?>((ref) => null);
final networkGovernorateIdProvider = StateProvider<int?>((ref) => null);
final networkDirectorateIdProvider = StateProvider<int?>((ref) => null);

final networksProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async {
    final search = ref.watch(networkSearchProvider);
    final mode = ref.watch(networkFilterModeProvider);
    final regionId = ref.watch(networkRegionIdProvider);
    final governorateId = ref.watch(networkGovernorateIdProvider);
    final directorateId = ref.watch(networkDirectorateIdProvider);
    final user = ref.watch(authProvider).user;

    final online = await ConnectivityService.isConnected();
    final cached = HiveService.networksBox.get('list');
    List<Map<String, dynamic>> list;

    if (online) {
      try {
        final api = ref.read(apiClientProvider);
        final res = await api.get('/networks', params: {'all': 1, 'scope': 'all'});
        list = toMapList(res.data['data'] ?? []);
        await HiveService.networksBox.put('list', list);
      } catch (_) {
        list = cached != null ? toMapList(cached) : [];
      }
    } else {
      list = cached != null ? toMapList(cached) : [];
    }

    return _applyClientFilters(
      list,
      mode,
      search,
      regionId: regionId,
      governorateId: governorateId,
      directorateId: directorateId,
      user: user,
    );
  },
);

List<Map<String, dynamic>> _applyClientFilters(
  List<Map<String, dynamic>> list,
  NetworkFilterMode mode,
  String search, {
  int? regionId,
  int? governorateId,
  int? directorateId,
  UserModel? user,
}) {
  var result = list;

  if (search.trim().isNotEmpty) {
    final s = search.trim().toLowerCase();
    result = result.where((n) => n['name'].toString().toLowerCase().contains(s) || n['code'].toString().toLowerCase().contains(s)).toList();
  }

  switch (mode) {
    case NetworkFilterMode.governorates:
      if (governorateId != null) {
        result = result.where((n) => (n['directorate_id'] as num?)?.toInt() == governorateId).toList();
      }
      break;
    case NetworkFilterMode.directorates:
      if (directorateId != null) {
        result = result.where((n) => (n['sub_directorate_id'] as num?)?.toInt() == directorateId).toList();
      }
      break;
    case NetworkFilterMode.nearest:
      if (user != null) {
        final candidates = <Map<String, dynamic>>[];
        if (user.subDirectorateId != null) {
          candidates.addAll(result.where((n) => (n['sub_directorate_id'] as num?)?.toInt() == user.subDirectorateId));
        }
        if (candidates.isEmpty && user.directorateId != null) {
          candidates.addAll(result.where((n) => (n['directorate_id'] as num?)?.toInt() == user.directorateId));
        }
        if (candidates.isEmpty && user.regionId != null) {
          candidates.addAll(result.where((n) => (n['region_id'] as num?)?.toInt() == user.regionId));
        }
        result = candidates;
      }
      break;
    case NetworkFilterMode.loan:
      result = result.where((n) => n['supports_credit'] == true).toList();
      break;
    case NetworkFilterMode.favorite:
      result = result.where((n) => n['is_favorite'] == true).toList();
      break;
    case NetworkFilterMode.mostSelling:
      result = result
          .where((n) => ((n['sales_count'] ?? 0) as num) > 0)
          .toList()
        ..sort(
          (a, b) => ((b['sales_count'] ?? 0) as num).compareTo((a['sales_count'] ?? 0) as num),
        );
      break;
    case NetworkFilterMode.all:
      break;
  }

  return result;
}

final networkDetailProvider = FutureProvider.family<Map<String, dynamic>, int>((
  ref,
  networkId,
) async {
  final cacheKey = 'network_detail_$networkId';
  try {
    final api = ref.read(apiClientProvider);
    final res = await api.get('/networks/$networkId');
    final data = res.data['data'];
    if (data is! Map<String, dynamic>) return toMap(data);
    await HiveService.networksBox.put(cacheKey, data);
    return data;
  } catch (_) {
    final online = await ConnectivityService.isConnected();
    if (!online) {
      final cached = HiveService.networksBox.get(cacheKey);
      if (cached != null) {
        if (cached is Map<String, dynamic>) return cached;
        return toMap(cached);
      }
    }
    rethrow;
  }
});

final networkCardsProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((
  ref,
  networkId,
) async {
  final cacheKey = 'cards_$networkId';
  final cached = HiveService.networksBox.get(cacheKey);
  try {
    final api = ref.read(apiClientProvider);
    final res = await api.get('/networks/$networkId/categories');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put(cacheKey, list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    rethrow;
  }
});

final favoriteNetworksProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final cached = HiveService.networksBox.get('favorites');
  try {
    final api = ref.read(apiClientProvider);
    final res = await api.get('/favorites');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put('favorites', list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    rethrow;
  }
});

Future<bool> toggleNetworkFavorite(WidgetRef ref, int networkId) async {
  final res = await ref.read(apiClientProvider).post('/networks/$networkId/favorite');
  ref.invalidate(networksProvider);
  ref.invalidate(favoriteNetworksProvider);
  return res.data['success'] == true;
}

Future<List<Map<String, dynamic>>> loadRegions(WidgetRef ref) async {
  final cached = HiveService.networksBox.get('regions');
  try {
    final res = await ref.read(apiClientProvider).get('/regions');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put('regions', list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    return [];
  }
}

Future<List<Map<String, dynamic>>> loadGovernoratesByRegion(WidgetRef ref, int regionId) async {
  final cacheKey = 'governorates_$regionId';
  final cached = HiveService.networksBox.get(cacheKey);
  try {
    final res = await ref.read(apiClientProvider).get('/regions/$regionId/directorates');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put(cacheKey, list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    return [];
  }
}

Future<List<Map<String, dynamic>>> loadSubDirectoratesByGovernorate(WidgetRef ref, int governorateId) async {
  final cacheKey = 'sub_directorates_$governorateId';
  final cached = HiveService.networksBox.get(cacheKey);
  try {
    final res = await ref.read(apiClientProvider).get('/directorates/$governorateId/sub-directorates');
    final list = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put(cacheKey, list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    return [];
  }
}

final _warmConnectivityProvider = StreamProvider<bool>(
  (_) => ConnectivityService.statusChanges,
);

/// Background warmer for the location pickers — fetches every region,
/// governorate and sub-directorate and stores each under the same Hive
/// keys the `load*` helpers read, so المحافظات/المديريات render offline
/// without a prior visit. Re-runs automatically when connectivity
/// returns.
final regionsWarmupProvider = FutureProvider<void>((ref) async {
  final online =
      ref.watch(_warmConnectivityProvider).valueOrNull ?? true;
  if (!online) return;

  final api = ref.read(apiClientProvider);
  try {
    final res = await api.get('/regions');
    final regions = toMapList(res.data['data'] ?? []);
    await HiveService.networksBox.put('regions', regions);

    // Governorates — small batches stay under the shared-host rate limit.
    for (var i = 0; i < regions.length; i += 4) {
      await Future.wait(regions.skip(i).take(4).map((r) async {
        final id = (r['id'] as num?)?.toInt();
        if (id == null) return;
        try {
          final g = await api.get('/regions/$id/directorates');
          await HiveService.networksBox.put(
              'governorates_$id', toMapList(g.data['data'] ?? []));
        } catch (_) {}
      }));
    }

    // Sub-directorates for every governorate just cached.
    for (final r in regions) {
      final id = (r['id'] as num?)?.toInt();
      if (id == null) continue;
      final govs =
          toMapList(HiveService.networksBox.get('governorates_$id') ?? []);
      for (var i = 0; i < govs.length; i += 4) {
        await Future.wait(govs.skip(i).take(4).map((g) async {
          final gid = (g['id'] as num?)?.toInt();
          if (gid == null) return;
          try {
            final s =
                await api.get('/directorates/$gid/sub-directorates');
            await HiveService.networksBox.put('sub_directorates_$gid',
                toMapList(s.data['data'] ?? []));
          } catch (_) {}
        }));
      }
    }
  } catch (_) {}
});

/// Background warmer for خدمات العميل — fetches referral/earnings, the
/// top-up service catalog, order history and charging points, storing each
/// under the same Hive keys the screen providers read so they render
/// offline without a prior visit. Re-runs when connectivity returns.
final servicesWarmupProvider = FutureProvider<void>((ref) async {
  final online =
      ref.watch(_warmConnectivityProvider).valueOrNull ?? true;
  if (!online) return;

  final api = ref.read(apiClientProvider);
  await Future.wait([
    api.get('/profile/referral').then((res) => HiveService.dashboardBox
        .put('referral', toMap(res.data['data']))),
    api.get('/charging-points').then((res) => HiveService.dashboardBox
        .put('charging_points', toMapList(res.data['data'] ?? []))),
    api.get('/topup/services').then((res) => HiveService.transactionsBox
        .put('topup_services', toMapList(res.data['data'] ?? []))),
    api.get('/topup/orders').then((res) => HiveService.transactionsBox
        .put('topup_orders', toMapList(res.data['data'] ?? []))),
  ]).catchError((_) => <void>[]);
});
