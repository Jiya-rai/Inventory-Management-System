import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/settings_repository.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final s = await ref.read(settingsRepositoryProvider).load();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    context.go(s.onboarded ? '/home' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: AppColors.navy,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.inventory_2, color: Colors.white, size: 64),
            SizedBox(height: 16),
            Text('Smart Inventory', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 2)),
            SizedBox(height: 4),
            Text('Smart Inventory & Billing', style: TextStyle(color: Colors.white70, fontSize: 15)),
          ]),
        ),
      );
}

const Map<String, List<String>> kStarterCategories = {
  'agri': ['Fertilizer', 'Seeds', 'Pesticide', 'Farm tools', 'Other'],
  'grocery': ['Grains & Pulses', 'Oil & Ghee', 'Spices', 'Snacks', 'Beverages', 'Household', 'Other'],
  'hardware': ['Pipes & Fittings', 'Electrical', 'Paint', 'Tools', 'Fasteners', 'Other'],
  'general': ['General', 'Other'],
};

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _pin = TextEditingController();
  String _type = 'agri';
  bool _gst = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _gstin, _pin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _finish() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = context.t('shop_name_required'));
      return;
    }
    final pin = _pin.text.trim();
    if (pin.isNotEmpty && (pin.length < 4 || pin.length > 6 || int.tryParse(pin) == null)) {
      setState(() => _error = context.t('pin_rules'));
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setAll({
      SettingKeys.shopName: _name.text.trim(),
      SettingKeys.shopPhone: _phone.text.trim(),
      SettingKeys.shopAddress: _address.text.trim(),
      SettingKeys.shopGstin: _gstin.text.trim().toUpperCase(),
      SettingKeys.shopType: _type,
      SettingKeys.gstEnabled: _gst ? '1' : '0',
      SettingKeys.onboarded: '1',
    });
    await repo.seedCategories(kStarterCategories[_type] ?? const ['General']);
    if (pin.isNotEmpty) await ref.read(pinServiceProvider).setPin(pin);
    if (mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(appSettingsProvider).valueOrNull?.language ?? 'hi';
    return Scaffold(
      appBar: AppBar(title: Text(context.t('welcome'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(context.t('language'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'hi', label: Text('हिंदी')),
            ButtonSegment(value: 'en', label: Text('English')),
          ],
          selected: {lang},
          onSelectionChanged: (v) => ref.read(settingsRepositoryProvider).set(SettingKeys.language, v.first),
        ),
        const SizedBox(height: 18),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context.t('shop_name'))),
        const SizedBox(height: 12),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: fieldDecoration(context.t('phone'))),
        const SizedBox(height: 12),
        TextField(controller: _address, decoration: fieldDecoration(context.t('address'))),
        const SizedBox(height: 18),
        Text(context.t('shop_type'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in const {'agri': 'type_agri', 'grocery': 'type_grocery', 'hardware': 'type_hardware', 'general': 'type_general'}.entries)
            ChoiceChip(label: Text(context.t(e.value)), selected: _type == e.key, onSelected: (_) => setState(() => _type = e.key)),
        ]),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.t('use_gst')),
          subtitle: Text(context.t('use_gst_sub')),
          value: _gst,
          onChanged: (v) => setState(() => _gst = v),
        ),
        if (_gst) TextField(controller: _gstin, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration('GSTIN')),
        const SizedBox(height: 12),
        TextField(
          controller: _pin,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: fieldDecoration(context.t('set_pin_optional')),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600))),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 56)),
          onPressed: _busy ? null : _finish,
          child: Text(context.t('start')),
        ),
      ]),
    );
  }
}
