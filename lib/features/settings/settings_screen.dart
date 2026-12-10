import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/settings_repository.dart';
import '../../voice/speech/speech_provider.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SpeechStatus? _voice;
  int _audioCount = 0;
  bool _hasPin = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final shruti = ref.read(shrutiProvider);
    final s = await shruti.status();
    final n = await shruti.savedAudioCount();
    final pin = await ref.read(pinServiceProvider).hasPin();
    if (mounted) {
      setState(() {
        _voice = s;
        _audioCount = n;
        _hasPin = pin;
      });
    }
  }

  SettingsRepository get _repo => ref.read(settingsRepositoryProvider);

  Future<void> _editText(String key, String title, String current, {TextInputType? type}) async {
    final c = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, keyboardType: type, decoration: fieldDecoration(title)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('save'))),
        ],
      ),
    );
    final v = c.text.trim();
    c.dispose();
    if (ok == true) await _repo.set(key, v);
  }

  Future<String?> _askPin(String title) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, decoration: fieldDecoration('PIN')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('done'))),
        ],
      ),
    );
    final v = c.text.trim();
    c.dispose();
    return ok == true ? v : null;
  }

  Future<void> _setPin() async {
    final pins = ref.read(pinServiceProvider);
    if (_hasPin) {
      final old = await _askPin(context.t('current_pin'));
      if (old == null) return;
      if (!await pins.verify(old)) {
        if (mounted) toast(context, context.t('pin_wrong'), error: true);
        return;
      }
    }
    if (!mounted) return;
    final a = await _askPin(context.t('new_pin'));
    if (a == null) return;
    if (a.length < 4 || int.tryParse(a) == null) {
      if (mounted) toast(context, context.t('pin_rules'), error: true);
      return;
    }
    if (!mounted) return;
    final b = await _askPin(context.t('repeat_pin'));
    if (b != a) {
      if (mounted) toast(context, context.t('pin_mismatch'), error: true);
      return;
    }
    await pins.setPin(a);
    await _refresh();
    if (mounted) toast(context, context.t('saved'));
  }

  Future<void> _removePin() async {
    final pins = ref.read(pinServiceProvider);
    final cur = await _askPin(context.t('current_pin'));
    if (cur == null) return;
    if (!await pins.verify(cur)) {
      if (mounted) toast(context, context.t('pin_wrong'), error: true);
      return;
    }
    await pins.clear();
    await _refresh();
  }

  Future<void> _importModel() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = r?.files.single.path;
    if (path == null) return;
    try {
      await ref.read(shrutiProvider).importModel(File(path));
      await _refresh();
      if (mounted) toast(context, context.t('model_imported'));
    } on SpeechException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    }
  }

  Future<void> _exportBenchmark() async {
    final f = await ref.read(shrutiProvider).benchmarkFile();
    if (!await f.exists()) {
      if (mounted) toast(context, context.t('no_benchmark'));
      return;
    }
    await ref.read(exportServiceProvider).shareFile(f);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appSettingsProvider).valueOrNull ?? const AppSettings();
    Widget group(String titleKey, List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionTitle(context.t(titleKey)),
          Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(height: 1), children[i]]
            ]),
          ),
        ]);

    Widget textTile(String labelKey, String key, String value, {TextInputType? type}) => ListTile(
          title: Text(context.t(labelKey)),
          subtitle: Text(value.isEmpty ? '-' : value),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: () => _editText(key, context.t(labelKey), value, type: type),
        );

    final voiceText = switch (_voice) {
      SpeechStatus.ready => context.t('voice_ready'),
      SpeechStatus.engineMissing => context.t('voice_engine_missing'),
      SpeechStatus.modelMissing => context.t('voice_model_missing'),
      SpeechStatus.permissionDenied => context.t('voice_permission'),
      SpeechStatus.error => context.t('voice_not_ready'),
      null => '...',
    };

    return Scaffold(
      appBar: AppBar(title: Text(context.t('settings'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 30), children: [
        group('shop', [
          textTile('shop_name', SettingKeys.shopName, s.shopName),
          textTile('phone', SettingKeys.shopPhone, s.shopPhone, type: TextInputType.phone),
          textTile('address', SettingKeys.shopAddress, s.shopAddress),
          textTile('GSTIN', SettingKeys.shopGstin, s.shopGstin),
        ]),
        group('language', [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'hi', label: Text('हिंदी')), ButtonSegment(value: 'en', label: Text('English'))],
              selected: {s.language},
              onSelectionChanged: (v) => _repo.set(SettingKeys.language, v.first),
            ),
          ),
        ]),
        group('billing', [
          SwitchListTile(title: Text(context.t('use_gst')), subtitle: Text(context.t('use_gst_sub')), value: s.gstEnabled, onChanged: (v) => _repo.setBool(SettingKeys.gstEnabled, v)),
          SwitchListTile(title: Text(context.t('prices_include_gst')), value: s.pricesIncludeGst, onChanged: (v) => _repo.setBool(SettingKeys.pricesIncludeGst, v)),
          SwitchListTile(
            title: Text(context.t('allow_negative')),
            subtitle: Text(context.t('allow_negative_sub')),
            value: s.allowNegativeStock,
            onChanged: (v) => _repo.setBool(SettingKeys.allowNegativeStock, v),
          ),
          ListTile(
            title: Text(context.t('paper')),
            subtitle: Wrap(spacing: 8, children: [
              for (final p in const {'a4': 'A4', '80': '80 mm', '58': '58 mm'}.entries)
                ChoiceChip(label: Text(p.value), selected: s.paperWidth == p.key, onSelected: (_) => _repo.set(SettingKeys.paperWidth, p.key)),
            ]),
          ),
        ]),
        group('security', [
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(context.t(_hasPin ? 'change_pin' : 'set_pin')),
            onTap: _setPin,
          ),
          if (_hasPin) ListTile(leading: const Icon(Icons.lock_open, color: AppColors.error), title: Text(context.t('remove_pin')), onTap: _removePin),
        ]),
        group('voice', [
          ListTile(
            leading: Icon(_voice == SpeechStatus.ready ? Icons.check_circle : Icons.info_outline, color: _voice == SpeechStatus.ready ? AppColors.emerald : AppColors.warning),
            title: const Text('Shruti Hindi'),
            subtitle: Text(voiceText),
            trailing: IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
          ),
          ListTile(leading: const Icon(Icons.file_download_outlined), title: Text(context.t('import_model')), subtitle: const Text('shruti.cact'), onTap: _importModel),
          SwitchListTile(
            title: Text(context.t('keep_audio')),
            subtitle: Text(context.t('keep_audio_sub')),
            value: s.retainAudio,
            onChanged: (v) => _repo.setBool(SettingKeys.retainAudio, v),
          ),
          if (_audioCount > 0)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppColors.error),
              title: Text('${context.t('delete_audio')} ($_audioCount)'),
              onTap: () async {
                if (await confirmDialog(context, title: context.t('delete_audio'), message: context.t('delete_audio_q'), danger: true)) {
                  await ref.read(shrutiProvider).clearSavedAudio();
                  await _refresh();
                }
              },
            ),
          ListTile(leading: const Icon(Icons.speed), title: Text(context.t('export_benchmark')), onTap: _exportBenchmark),
          ListTile(leading: const Icon(Icons.spellcheck), title: Text(context.t('vocabulary')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/vocabulary')),
        ]),
        group('backup', [
          ListTile(leading: const Icon(Icons.backup_outlined), title: Text(context.t('backup')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/backup')),
          SwitchListTile(title: Text(context.t('auto_backup')), value: s.autoBackup, onChanged: (v) => _repo.setBool(SettingKeys.autoBackup, v)),
        ]),
        const SizedBox(height: 16),
        Panel(
          color: AppColors.successBg,
          borderColor: AppColors.emerald,
          child: Row(children: [
            const Icon(Icons.shield_outlined, color: AppColors.emerald),
            const SizedBox(width: 10),
            Expanded(child: Text(context.t('privacy_note'), style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        ),
      ]),
    );
  }
}
