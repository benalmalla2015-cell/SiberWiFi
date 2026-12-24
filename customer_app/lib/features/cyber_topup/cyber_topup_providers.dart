import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cache/hive_service.dart';
import '../../core/utils/json_helpers.dart';
import 'cyber_topup_api.dart';

/// CyberNet package catalog — prices double as preset charge amounts.
/// Cached so the chips still render offline with the last synced list.
final cyberPackagesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  const cacheKey = 'cyber_packages';
  final cached = HiveService.transactionsBox.get(cacheKey);
  try {
    final list = await ref.read(cyberTopupApiProvider).packages();
    await HiveService.transactionsBox.put(cacheKey, list);
    return list;
  } catch (_) {
    if (cached != null) return toMapList(cached);
    rethrow;
  }
});

/// The grocery's agent profile — carries `commission_percent` which the
/// screen uses to show «ستكسب X ريال» before confirmation.
final cyberAgentProfileProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  return ref.read(cyberTopupApiProvider).agentProfile();
});
