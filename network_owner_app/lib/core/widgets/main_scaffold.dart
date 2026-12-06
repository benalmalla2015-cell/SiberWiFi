import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/accounting/providers/acc_providers.dart';
import '../../features/accounting/providers/warmup_provider.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/notifications/presentation/screens/notifications_screen.dart';
import '../theme/app_theme.dart';

class MainScaffold extends ConsumerWidget {
  final Widget child;
  final String location;

  const MainScaffold({super.key, required this.child, required this.location});

  /// Whether the signed-in account operates an acc_agents role
  /// (admin/distributor/pos). True when the user model flags a
  /// non-owner account, or the resolved acc session already
  /// returned a non-owner role.
  bool _isAccAgent(WidgetRef ref) {
    if (ref.watch(authProvider).user?.isAccAgent ?? false) return true;
    final session = ref.watch(accSessionProvider).valueOrNull;
    return session != null && !session.isOwner;
  }

  int get _currentIndex {
    if (location == '/') return 0;
    if (location.startsWith('/networks')) return 1;
    if (location.startsWith('/payouts')) return 2;
    if (location.startsWith('/notifications')) return 3;
    if (location.startsWith('/profile')) return 4;
    return 0;
  }

  /// Back button goes up one level (or to Home) instead of exiting the app.
  /// All in-shell navigation uses context.go, so the route stack stays flat —
  /// without this, every back press kills the app.
  String get _parentRoute {
    final i = location.lastIndexOf('/');
    if (i <= 0) return '/';
    return location.substring(0, i);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Warms every read endpoint's offline snapshot in the background —
    // accounting, MikroTik, subscription and top-up screens then render
    // from cache without a prior visit while connected. Watching keeps
    // it alive; it re-fires when connectivity returns.
    ref.watch(apiWarmupProvider);

    final unreadCount = ref
            .watch(notificationsProvider)
            .valueOrNull
            ?.where(
                (n) => !(n['is_read'] == true || n['read_at'] != null))
            .length ??
        0;
    return PopScope(
      canPop: location == '/' || context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        context.go(_parentRoute);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: child,
        // acc_agents live on the accounting surface only — the owner
        // tabs point at owner-namespaced endpoints (PLAN §1). The acc
        // session is the authoritative signal; the user-model check
        // covers the window before the session first resolves.
        bottomNavigationBar: _isAccAgent(ref)
            ? null
            : Container(
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            elevation: 0,
            backgroundColor: Colors.white,
            selectedItemColor: AppColors.primary,
            unselectedItemColor: AppColors.textGray,
            selectedLabelStyle: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
            unselectedLabelStyle: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
            ),
            type: BottomNavigationBarType.fixed,
            onTap: (i) {
              switch (i) {
                case 0: context.go('/'); break;
                case 1: context.go('/networks'); break;
                case 2: context.go('/payouts'); break;
                case 3: context.go('/notifications'); break;
                case 4: context.go('/profile'); break;
              }
            },
            items: [
              _navItem(Icons.dashboard_outlined, Icons.dashboard, 'الرئيسية', 0),
              _navItem(Icons.wifi_outlined, Icons.wifi, 'شبكاتي', 1),
              _navItem(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'المدفوعات', 2),
              _navItem(Icons.notifications_outlined, Icons.notifications, 'الإشعارات', 3, badgeCount: unreadCount),
              _navItem(Icons.person_outlined, Icons.person, 'حسابي', 4),
            ],
          ),
        ),
      ),
      ),
    );
  }

  BottomNavigationBarItem _navItem(IconData off, IconData on, String label, int index,
      {int badgeCount = 0}) {
    final isActive = _currentIndex == index;
    Widget icon = Icon(off);
    Widget activeIcon = Icon(on);
    if (badgeCount > 0) {
      final badgeLabel = Text(
        badgeCount > 99 ? '99+' : '$badgeCount',
        style: const TextStyle(fontFamily: 'Cairo', fontSize: 9, color: Colors.white),
      );
      icon = Badge(backgroundColor: AppColors.accent, label: badgeLabel, child: icon);
      activeIcon = Badge(backgroundColor: AppColors.accent, label: badgeLabel, child: activeIcon);
    }
    return BottomNavigationBarItem(
      icon: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(height: 2),
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: isActive ? 18 : 0,
            height: 2.5,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
      activeIcon: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          activeIcon,
          const SizedBox(height: 2),
          Container(
            width: 18,
            height: 2.5,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
      label: label,
    );
  }
}
