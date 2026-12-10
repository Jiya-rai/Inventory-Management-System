import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 112),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(2, 2, 2, 12),
            child: Text('Customers, reports, payments and app settings', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          const SectionTitle('Business management', icon: Icons.store_mall_directory_outlined),
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 9,
            mainAxisSpacing: 9,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.75,
            children: [
              _MoreCard(icon: Icons.bar_chart_rounded, title: 'Reports', sub: 'Sales & profit', tint: AppColors.blue, onTap: () => context.push('/reports')),
              _MoreCard(icon: Icons.payments_rounded, title: 'Payments', sub: 'Money in / out', tint: AppColors.emerald, onTap: () => context.push('/payments')),
              _MoreCard(icon: Icons.people_alt_rounded, title: 'Customers', sub: 'Udhaar & ledger', tint: AppColors.violet, onTap: () => context.push('/parties/customer')),
              _MoreCard(icon: Icons.warehouse_outlined, title: 'Godowns', sub: 'Locations & transfers', tint: AppColors.emerald, onTap: () => context.push('/warehouses')),
              _MoreCard(icon: Icons.money_off_csred_rounded, title: 'Expenses', sub: 'Operating costs', tint: AppColors.warning, onTap: () => context.push('/expenses')),
            ],
          ),
          const SectionTitle('Stock & transactions', icon: Icons.inventory_2_outlined),
          _ToolGroup(children: [
            _ToolRow(icon: Icons.add_shopping_cart_rounded, title: 'New purchase', subtitle: 'Add stock from supplier', tint: AppColors.blue, onTap: () => context.push('/txn/purchase')),
            _ToolRow(icon: Icons.assignment_return_rounded, title: 'Sales return', subtitle: 'Record returned goods', tint: AppColors.warning, onTap: () => context.push('/txn/saleReturn')),
            _ToolRow(icon: Icons.keyboard_return_rounded, title: 'Purchase return', subtitle: 'Return goods to supplier', tint: AppColors.warning, onTap: () => context.push('/txn/purchaseReturn')),
            _ToolRow(icon: Icons.history_rounded, title: 'Stock ledger', subtitle: 'Movement history by product', tint: AppColors.blue, onTap: () => context.push('/ledger')),
            _ToolRow(icon: Icons.notifications_active_outlined, title: 'Alerts & reminders', subtitle: 'Low, expiring and expired stock', tint: AppColors.error, onTap: () => context.push('/alerts')),
            _ToolRow(icon: Icons.qr_code_scanner_rounded, title: 'Scan barcode', subtitle: 'Find a product quickly', tint: AppColors.violet, onTap: () => context.push('/scan')),
          ]),
          const SectionTitle('Inventory corrections', icon: Icons.tune_rounded),
          _ToolGroup(children: [
            _ToolRow(icon: Icons.move_to_inbox_rounded, title: 'Opening stock', subtitle: 'Enter starting quantity', tint: AppColors.emerald, onTap: () => context.push('/txn/opening')),
            _ToolRow(icon: Icons.add_circle_outline_rounded, title: 'Stock adjustment in', subtitle: 'Increase a stock balance', tint: AppColors.emerald, onTap: () => context.push('/txn/adjustIn')),
            _ToolRow(icon: Icons.remove_circle_outline_rounded, title: 'Stock adjustment out', subtitle: 'Decrease a stock balance', tint: AppColors.warning, onTap: () => context.push('/txn/adjustOut')),
            _ToolRow(icon: Icons.broken_image_outlined, title: 'Damage / expired', subtitle: 'Write off unusable stock', tint: AppColors.error, onTap: () => context.push('/txn/damage')),
          ]),
          const SectionTitle('App & data', icon: Icons.settings_suggest_outlined),
          _ToolGroup(children: [
            _ToolRow(icon: Icons.spellcheck_rounded, title: 'Voice vocabulary', subtitle: 'Teach product and party names', tint: AppColors.violet, onTap: () => context.push('/vocabulary')),
            _ToolRow(icon: Icons.backup_rounded, title: 'Backup & restore', subtitle: 'Protect your business data', tint: AppColors.blue, onTap: () => context.push('/backup')),
            _ToolRow(icon: Icons.settings_rounded, title: 'Settings', subtitle: 'Shop, tax, language, printer and PIN', tint: AppColors.textMuted, onTap: () => context.push('/settings')),
          ]),
          const SizedBox(height: 20),
          const Center(child: Text('Smart Inventory  •  Billing & Stock', style: TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }
}

class _MoreCard extends StatelessWidget {
  const _MoreCard({required this.icon, required this.title, required this.sub, required this.tint, required this.onTap});
  final IconData icon;
  final String title;
  final String sub;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        padding: const EdgeInsets.all(12),
        color: Colors.white,
        child: Row(children: [
          IconBadge(icon: icon, color: tint, background: tint.withAlpha(18), size: 40),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.navy)),
            const SizedBox(height: 3),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          ])),
        ]),
      );
}

class _ToolGroup extends StatelessWidget {
  const _ToolGroup({required this.children});
  final List<_ToolRow> children;

  @override
  Widget build(BuildContext context) => Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 13, endIndent: 13),
            children[i],
          ],
        ]),
      );
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.icon, required this.title, required this.subtitle, required this.tint, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
        leading: IconBadge(icon: icon, color: tint, background: tint.withAlpha(18), size: 38, iconSize: 20, radius: 12),
        title: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20),
      );
}
