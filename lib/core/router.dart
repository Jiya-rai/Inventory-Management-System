import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/enums.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/expenses/expenses_screen.dart';
import '../features/warehouses/warehouse_screen.dart';
import '../features/warehouses/warehouse_transfer_screen.dart';
import '../features/inventory/alerts_screen.dart';
import '../features/inventory/inventory_screen.dart';
import '../features/inventory/product_detail_screen.dart';
import '../features/inventory/product_edit_screen.dart';
import '../features/inventory/stock_ledger_screen.dart';
import '../features/more/more_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/parties/parties_screen.dart';
import '../features/parties/party_edit_screen.dart';
import '../features/parties/party_ledger_screen.dart';
import '../features/parties/supplier_stock_screen.dart';
import '../features/parties/payments_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/scan/scan_screen.dart';
import '../features/settings/backup_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/shell_screen.dart';
import '../features/txn/receipt_screen.dart';
import '../features/txn/txn_entry_screen.dart';
import '../features/voice/vocabulary_screen.dart';
import '../features/voice/voice_screen.dart';
import '../features/voice/voice_answer_screen.dart';
import '../features/voice/voice_payment_screen.dart';
import '../voice/nlp/assistant_action.dart';
import '../voice/nlp/voice_draft.dart';

TxnType _typeFrom(String s) =>
    TxnType.values.firstWhere((t) => t.name == s, orElse: () => TxnType.purchase);

PartyKind _kindFrom(String s) => s == 'supplier' ? PartyKind.supplier : PartyKind.customer;

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(path: '/splash', builder: (c, s) => const SplashScreen()),
      GoRoute(path: '/onboarding', builder: (c, s) => const OnboardingScreen()),
      StatefulShellRoute.indexedStack(
        builder: (c, s, shell) => ShellScreen(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (c, s) => const DashboardScreen())]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/billing', builder: (c, s) => const TxnEntryScreen(type: TxnType.sale, embedded: true))
          ]),
          StatefulShellBranch(routes: [GoRoute(path: '/inventory', builder: (c, s) => const InventoryScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/suppliers', builder: (c, s) => const PartiesScreen(kind: PartyKind.supplier))]),
          StatefulShellBranch(routes: [GoRoute(path: '/more', builder: (c, s) => const MoreScreen())]),
        ],
      ),
      GoRoute(path: '/reports', builder: (c, s) => const ReportsScreen()),
      GoRoute(path: '/warehouses', builder: (c, s) => WarehouseScreen(initialName: s.extra is String ? s.extra as String : null, initialActiveId: s.extra is AssistantAction ? (s.extra as AssistantAction).warehouseId : null)),
      GoRoute(path: '/warehouse-transfer', builder: (c, s) => WarehouseTransferScreen(transcript: s.extra is AssistantAction ? (s.extra as AssistantAction).transcript : s.extra is String ? s.extra as String : null, action: s.extra is AssistantAction ? s.extra as AssistantAction : null)),
      GoRoute(path: '/expenses', builder: (c, s) {
        final action = s.extra is AssistantAction ? s.extra as AssistantAction : null;
        return ExpensesScreen(initialAmountPaise: action?.amountPaise, initialCategory: action?.expenseCategory, transcript: action?.transcript);
      }),
      GoRoute(path: '/product/new', builder: (c, s) => ProductEditScreen(initialName: s.extra is String ? s.extra as String : null)),
      GoRoute(path: '/product/:id', builder: (c, s) => ProductDetailScreen(productId: s.pathParameters['id']!)),
      GoRoute(path: '/product/:id/edit', builder: (c, s) => ProductEditScreen(productId: s.pathParameters['id'])),
      GoRoute(path: '/ledger', builder: (c, s) => const StockLedgerScreen()),
      GoRoute(path: '/alerts', builder: (c, s) => const AlertsScreen()),
      GoRoute(path: '/txn/:type', builder: (c, s) => TxnEntryScreen(type: _typeFrom(s.pathParameters['type']!))),
      GoRoute(path: '/confirm', builder: (c, s) => TxnEntryScreen(draft: s.extra as VoiceDraft?)),
      GoRoute(path: '/receipt/:id', builder: (c, s) => ReceiptScreen(txnId: s.pathParameters['id']!)),
      GoRoute(path: '/parties/:kind', builder: (c, s) => PartiesScreen(kind: _kindFrom(s.pathParameters['kind']!), initialName: s.extra is String ? s.extra as String : null)),
      GoRoute(
          path: '/party/:kind/:id',
          builder: (c, s) => PartyLedgerScreen(kind: _kindFrom(s.pathParameters['kind']!), partyId: s.pathParameters['id']!)),
      GoRoute(path: '/party/:kind/:id/edit', builder: (c, s) => PartyEditScreen(kind: _kindFrom(s.pathParameters['kind']!), partyId: s.pathParameters['id']!)),
      GoRoute(path: '/payments', builder: (c, s) => const PaymentsScreen()),
      GoRoute(path: '/supplier/:id/stock', builder: (c, s) => SupplierStockScreen(supplierId: s.pathParameters['id']!)),
      GoRoute(path: '/voice', builder: (c, s) => const VoiceScreen()),
      GoRoute(path: '/voice/answer', builder: (c, s) => VoiceAnswerScreen(action: s.extra as AssistantAction)),
      GoRoute(path: '/voice/payment', builder: (c, s) => VoicePaymentScreen(action: s.extra as AssistantAction)),
      GoRoute(path: '/vocabulary', builder: (c, s) => const VocabularyScreen()),
      GoRoute(path: '/backup', builder: (c, s) => const BackupScreen()),
      GoRoute(path: '/settings', builder: (c, s) => const SettingsScreen()),
      GoRoute(path: '/scan', builder: (c, s) => const ScanScreen()),
    ],
    errorBuilder: (c, s) => Scaffold(body: Center(child: Text('Page not found: ${s.uri}'))),
  );
});
