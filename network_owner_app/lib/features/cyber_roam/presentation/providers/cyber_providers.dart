import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../data/cyber_api.dart';
import '../../data/cyber_join_state.dart';

final cyberApiProvider =
    Provider<CyberApi>((ref) => CyberApi(ref.watch(apiClientProvider)));

/// Join state for one network card (key = local network id as string).
final cyberJoinProvider = FutureProvider.autoDispose
    .family<CyberJoinState?, String>(
        (ref, networkKey) => CyberJoinStore.load(networkKey));

/// Live-or-stub earnings for a joined cyber network id.
final cyberEarningsProvider = FutureProvider.autoDispose
    .family<CyberEarnings, int>(
        (ref, cyberNetworkId) =>
            ref.watch(cyberApiProvider).earnings(cyberNetworkId));
