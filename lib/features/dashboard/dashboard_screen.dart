import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/backup_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';

final dashboardProvider = StreamProvider.autoDispose<DashboardData>(
  (ref) => ref.watch(reportRepositoryProvider).watchDashboard(),
);

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    final msg = RestoreCoordinator.lastMessage;
    if (msg != null) {
      RestoreCoordinator.lastMessage = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) toast(context, msg);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider).valueOrNull;
    final async = ref.watch(dashboardProvider);
    final shop = settings?.shopName.trim().isNotEmpty == true
        ? settings!.shopName.trim()
        : 'Your shop';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: AsyncBody<DashboardData>(
          value: async,
          builder: (data) => RefreshIndicator(
            color: AppColors.blue,
            onRefresh: () async => ref.invalidate(dashboardProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
              children: [
                _HomeHeader(shopName: shop, onAlerts: () => context.push('/alerts')),
                const SizedBox(height: 16),
                _TodaySalesCard(data: data),
                const SizedBox(height: 14),
                _VoiceEntry(onTap: () => context.push('/voice')),
                const SizedBox(height: 18),
                const SectionTitle('Quick actions'),
                _QuickActionGrid(),
                const SizedBox(height: 18),
                _DuesCard(data: data),
                const SizedBox(height: 18),
                _StockAlerts(data: data),
                const SizedBox(height: 18),
                _RecentActivity(rows: data.recent),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    'Your records stay on this device',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.shopName, required this.onAlerts});
  final String shopName;
  final VoidCallback onAlerts;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: AppColors.blueBg, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.storefront_rounded, color: AppColors.blue, size: 25),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Good day', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
              Text(shopName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.navy, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: -0.3)),
            ]),
          ),
          IconButton(
            tooltip: 'Alerts',
            onPressed: onAlerts,
            style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.navy, minimumSize: const Size(44, 44)),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
            style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.navy, minimumSize: const Size(44, 44)),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      );
}

class _TodaySalesCard extends StatelessWidget {
  const _TodaySalesCard({required this.data});
  final DashboardData data;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.navy,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: AppColors.navy.withAlpha(22), blurRadius: 16, offset: const Offset(0, 7))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text("Today's sales", style: TextStyle(color: Color(0xFFDCE7F7), fontSize: 13, fontWeight: FontWeight.w700))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(color: Colors.white.withAlpha(18), borderRadius: BorderRadius.circular(30)),
              child: Text('${data.billsToday} bills', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 7),
          MoneyText(data.salesTodayPaise, size: 30, color: Colors.white),
          const SizedBox(height: 15),
          Row(children: [
            Expanded(child: _PaymentMini(icon: Icons.payments_outlined, label: 'Cash', amount: data.cashToday)),
            Container(width: 1, height: 34, color: Colors.white24),
            Expanded(child: _PaymentMini(icon: Icons.qr_code_2_rounded, label: 'Digital', amount: data.digitalToday)),
          ]),
        ]),
      );
}

class _PaymentMini extends StatelessWidget {
  const _PaymentMini({required this.icon, required this.label, required this.amount});
  final IconData icon;
  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Row(children: [
          Icon(icon, color: const Color(0xFFBFD2F0), size: 17),
          const SizedBox(width: 7),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Color(0xFFBFD2F0), fontSize: 10, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(Money.format(amount, trimZeros: true), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
          ])),
        ]),
      );
}

class _VoiceEntry extends StatelessWidget {
  const _VoiceEntry({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.successBg,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(17),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(color: AppColors.emerald, borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.mic_rounded, color: Colors.white, size: 23)),
              const SizedBox(width: 11),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Speak to your assistant', style: TextStyle(color: AppColors.navy, fontSize: 14, fontWeight: FontWeight.w900)),
                SizedBox(height: 3),
                Text('Ask about stock, create a bill or record a payment', maxLines: 2, style: TextStyle(color: AppColors.textMuted, fontSize: 10, height: 1.3)),
              ])),
              const Icon(Icons.chevron_right_rounded, color: AppColors.emerald, size: 23),
            ]),
          ),
        ),
      );
}

class _QuickActionGrid extends StatelessWidget {
  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.5,
        children: [
          _QuickAction(icon: Icons.add_shopping_cart_rounded, title: 'New purchase', subtitle: 'Add stock', color: AppColors.blue, onTap: () => context.push('/txn/purchase')),
          _QuickAction(icon: Icons.person_add_alt_1_rounded, title: 'Add customer', subtitle: 'Customer account', color: AppColors.emerald, onTap: () => context.push('/parties/customer')),
          _QuickAction(icon: Icons.add_box_outlined, title: 'Add product', subtitle: 'Create item', color: AppColors.blue, onTap: () => context.push('/product/new')),
          _QuickAction(icon: Icons.payments_outlined, title: 'Payments', subtitle: 'Receive / pay', color: AppColors.warning, onTap: () => context.push('/payments')),
        ],
      );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.subtitle, required this.color, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            child: Row(children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 9),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.text)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
              ])),
            ]),
          ),
        ),
      );
}

class _DuesCard extends StatelessWidget {
  const _DuesCard({required this.data});
  final DashboardData data;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle('Outstanding balances'),
        Row(children: [
          Expanded(child: _BalanceTile(label: 'To collect', amount: data.receivablePaise, icon: Icons.call_received_rounded, color: AppColors.warning, onTap: () => context.push('/parties/customer'))),
          const SizedBox(width: 10),
          Expanded(child: _BalanceTile(label: 'To pay suppliers', amount: data.payablePaise, icon: Icons.call_made_rounded, color: AppColors.error, onTap: () => context.go('/suppliers'))),
        ]),
      ]);
}

class _BalanceTile extends StatelessWidget {
  const _BalanceTile({required this.label, required this.amount, required this.icon, required this.color, required this.onTap});
  final String label;
  final int amount;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: color, size: 19),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              MoneyText(amount, size: 17, color: AppColors.navy),
            ]),
          ),
        ),
      );
}

class _StockAlerts extends StatelessWidget {
  const _StockAlerts({required this.data});
  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final total = data.lowStockCount + data.expiringCount + data.expiredCount;
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Stock alerts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy))),
          TextButton(onPressed: () => context.push('/alerts'), child: const Text('View all')),
        ]),
        Row(children: [
          Expanded(child: _AlertCount(label: 'Low stock', count: data.lowStockCount, color: AppColors.warning)),
          Expanded(child: _AlertCount(label: 'Expiring', count: data.expiringCount, color: AppColors.error)),
          Expanded(child: _AlertCount(label: 'Expired', count: data.expiredCount, color: AppColors.error)),
        ]),
        if (total == 0) const Padding(padding: EdgeInsets.only(top: 7), child: Text('No stock alerts right now.', style: TextStyle(color: AppColors.textMuted, fontSize: 11))),
      ]),
    );
  }
}

class _AlertCount extends StatelessWidget {
  const _AlertCount({required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: count > 0 ? color : AppColors.border, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$count', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: count > 0 ? color : AppColors.textMuted)),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        ])),
      ]);
}

class _RecentActivity extends StatelessWidget {
  const _RecentActivity({required this.rows});
  final List<TxnListRow> rows;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle('Recent activity', trailing: TextButton(onPressed: () => context.push('/reports'), child: const Text('Reports'))),
        Panel(
          padding: EdgeInsets.zero,
          child: rows.isEmpty
              ? const Padding(padding: EdgeInsets.all(18), child: Text('No activity yet. Your sales and purchases will appear here.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)))
              : Column(children: [
                  for (var i = 0; i < rows.take(5).length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
                    _ActivityRow(row: rows[i]),
                  ],
                ]),
        ),
      ]);
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.row});
  final TxnListRow row;

  @override
  Widget build(BuildContext context) {
    final sale = row.type == TxnType.sale;
    final returned = row.type == TxnType.saleReturn || row.type == TxnType.purchaseReturn;
    final bill = row.type == TxnType.sale || row.type == TxnType.purchase;
    final paid = row.paidPaise >= row.totalPaise;
    final label = switch (row.type) {
      TxnType.sale => 'Sale',
      TxnType.purchase => 'Purchase',
      TxnType.saleReturn => 'Sales return',
      TxnType.purchaseReturn => 'Purchase return',
      TxnType.adjustIn => 'Stock added',
      TxnType.adjustOut => 'Stock removed',
      TxnType.damage => 'Damage',
      TxnType.expired => 'Expired stock',
      TxnType.opening => 'Opening stock',
    };
    return ListTile(
      dense: true,
      onTap: () => context.push('/receipt/${row.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      leading: Icon(sale ? Icons.point_of_sale_rounded : Icons.inventory_2_outlined, color: sale ? AppColors.blue : AppColors.emerald),
      title: Text(row.partyName ?? label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
      subtitle: Text('${row.invoiceNo} • ${Fmt.dateTime(row.createdAt)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('${returned ? '−' : ''}${Money.format(row.totalPaise, trimZeros: true)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: returned ? AppColors.error : AppColors.text)),
        if (bill) Text(paid ? 'Paid' : 'Due', style: TextStyle(fontSize: 9, color: paid ? AppColors.emerald : AppColors.warning, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
