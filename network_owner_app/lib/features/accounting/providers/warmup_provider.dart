import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/utils/connectivity_service.dart';
import '../../fiber_topup/presentation/providers/fiber_topup_provider.dart';
import '../../mikrotik/data/subscription_service.dart';
import '../../mikrotik/presentation/providers/entitlement_provider.dart';
import '../../mikrotik/presentation/providers/mikrotik_provider.dart';
import 'acc_entitlement_provider.dart';
import 'acc_providers.dart';
import 'dist_providers.dart';
import 'loyalty_providers.dart';
import 'money_providers.dart';
import 'pos_app_providers.dart';
import 'pos_orders_providers.dart';
import 'reports_providers.dart';
import 'sync_providers.dart';

/// Background cache warmer for the whole owner app.
///
/// Fires every read provider the accounting, MikroTik, subscription and
/// top-up surfaces depend on — including every filter/tab variant each
/// screen offers — so each endpoint's response snapshot is populated
/// before the user ever goes offline. Re-runs automatically when
/// connectivity comes back ([isOnlineProvider] flips to true).
final apiWarmupProvider = FutureProvider<void>((ref) async {
  if (!ref.watch(isOnlineProvider)) return;

  Future<bool> attempt(Future<dynamic> Function() t) =>
      t().then((_) => true).catchError((_) => false);

  // Shared hosting (LiteSpeed) rate-limits bursts — a single wave of
  // ~60 parallel GETs trips it and random endpoints 429/503, leaving
  // holes in the cache. Small batches keep every call under the limit.
  Future<List<Future<dynamic> Function()>> runBatches(
      List<Future<dynamic> Function()> tasks) async {
    const batch = 6;
    final failed = <Future<dynamic> Function()>[];
    for (var i = 0; i < tasks.length; i += batch) {
      final chunk = tasks.sublist(i, (i + batch).clamp(0, tasks.length));
      final results = await Future.wait(chunk.map(attempt));
      for (var j = 0; j < results.length; j++) {
        if (!results[j]) failed.add(chunk[j]);
      }
    }
    return failed;
  }

  // ── Wave 1: single-call reads + every static filter variant ──
  final api = ref.read(apiClientProvider);
  final billing = ref.read(accBillingApiProvider);
  final wave1 = <Future<dynamic> Function()>[
    // Accounting home: every tile
    () => ref.read(accSessionProvider.future),
    () => ref.read(accAgentsProvider.future),
    () => ref.read(accPosAgentsProvider.future),
    () => ref.read(accPosPointsProvider.future),
    () => ref.read(accCategoriesProvider.future),
    () => ref.read(accStockProvider.future),
    () => ref.read(accCurrenciesProvider.future),
    () => ref.read(accCashBoxesProvider.future),
    () => ref.read(accTransfersProvider.future),
    () => ref.read(accExpenseCategoriesProvider.future),
    () => ref.read(accDiscountTiersProvider.future),
    () => ref.read(accDebtDueProvider.future),
    () => ref.read(accWebhookEventsProvider.future),
    () => ref.read(distHomeProvider.future),
    () => ref.read(posHomeProvider.future),
    () => ref.read(posLedgerProvider.future),
    () => ref.read(posWithdrawalsProvider.future),
    () => ref.read(posExchangesProvider.future),
    () => ref.read(posCollectionsProvider.future),
    () => ref.read(myPosOrdersProvider.future),
    () => ref.read(accSummaryProvider.future),
    () => ref.read(accCommissionsProvider.future),
    () => ref.read(accCollectionsDayProvider(null).future),
    () => ref.read(accSalesReportProvider((from: null, to: null)).future),
    () => ref.read(accJournalProvider((docType: null, from: null, to: null))
        .future),
    () => ref.read(accSyncPendingProvider.future),
    () => ref.read(accBackupsProvider.future),
    () => ref.read(accDocHeaderProvider.future),

    // Filter variants — كل تبويب/حالة تعرضها الشاشات
    for (final s in const [null, 'open', 'partial', 'paid'])
      () => ref.read(accDebtsProvider(s).future),
    for (final p in const [null, 'pos', 'distributor', 'customer', 'person'])
      () => ref.read(accCollectionsProvider(p).future),
    for (final p
        in const [null, 'pos', 'distributor', 'customer', 'box', 'supplier'])
      () => ref.read(accBalancesProvider(p).future),
    for (final s in const [null, 'pending', 'approved', 'rejected'])
      () => ref.read(posOrdersProvider(s).future),
    for (final s in const [null, 'pending', 'approved', 'rejected'])
      () => ref.read(accWithdrawalsProvider(s).future),
    for (final k in const [null, 'cash', 'credit', 'partial'])
      () => ref.read(distSalesProvider(k).future),
    for (final e in const [
      null,
      'acc_journal_entries',
      'acc_collections',
      'acc_sales',
      'acc_expenses',
      'acc_debts',
      'acc_cash_transfers',
      'acc_pos_orders',
      'acc_withdrawals',
    ])
      () => ref.read(accAuditProvider((entity: e, agentId: null)).future),
    for (final d in const [
      null,
      'sale',
      'pos_sale',
      'collection',
      'expense',
      'purchase',
      'transfer',
      'adjustment',
      'withdrawal',
    ])
      () => ref.read(
          accJournalProvider((docType: d, from: null, to: null)).future),
    for (final days in const [7, 30, 90]) ...[
      () => ref.read(accPosPerfProvider(days).future),
      () => ref.read(accTrendProvider(days).future),
    ],
    for (final s in const [null, 'needs_review'])
      () => ref.read(accSyncQueueProvider(s).future),

    // MikroTik
    () => ref.read(routersProvider.future),

    // Fiber / fixed-line catalog + history
    () => ref.read(fiberServiceProvider.future),
    () => ref.read(fiberOrdersProvider.future),

    // Subscription screens' providers are file-private — warm their
    // endpoints through the same service/billing calls they make.
    () => SubscriptionService.entitlements(api),
    () => SubscriptionService.plans(api),
    () => SubscriptionService.paymentRequests(api),
    () => SubscriptionService.bankAccounts(api),
    () => SubscriptionService.walletBalance(api),
    () => billing.entitlements(),
    () => billing.plans(),
    () => billing.paymentRequests(),
  ];

  // Entitlement notifiers refresh their own state (GET → snapshot).
  unawaited(ref.read(accEntitlementProvider.notifier).refresh());
  unawaited(ref.read(entitlementProvider.notifier).refresh());

  final failed1 = await runBatches(wave1);

  // ── Wave 2: variants that depend on loaded lists ─────────────
  final wave2 = <Future<dynamic> Function()>[];

  // حركات المخزون لكل فئة — كل بطاقة في المخزون تفتح حركاتها
  final cats = ref.read(accCategoriesProvider).valueOrNull ?? const [];
  for (final c in cats) {
    wave2.add(() => ref.read(accMovementsProvider(c.id).future));
  }
  wave2.add(() => ref.read(accMovementsProvider(null).future));

  // مصروفات لكل فئة — تبويبات الرواتب/الإيجار/الوقود… ديناميكية
  final expCats =
      ref.read(accExpenseCategoriesProvider).valueOrNull ?? const [];
  for (final c in expCats) {
    wave2.add(() => ref.read(accExpensesProvider(c.id).future));
  }
  wave2.add(() => ref.read(accExpensesProvider(null).future));

  // تفاصيل قيود اليومية — أول 25 قيداً تكفي لجلسة تصفح كاملة
  final journal = ref
      .read(accJournalProvider((docType: null, from: null, to: null)))
      .valueOrNull;
  if (journal != null) {
    for (final e in journal.entries.take(25)) {
      wave2.add(() => ref.read(accJournalEntryProvider(e.id).future));
    }
  }

  final failed2 = await runBatches(wave2);

  // One retry pass for stragglers — a cool-down first so a brief
  // throttle/offline flap doesn't leave permanent holes in the cache.
  final failed = [...failed1, ...failed2];
  if (failed.isNotEmpty && ref.read(isOnlineProvider)) {
    await Future.delayed(const Duration(seconds: 4));
    await runBatches(failed);
  }
});
