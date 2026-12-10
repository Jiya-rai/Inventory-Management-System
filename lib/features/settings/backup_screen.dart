import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/backup_service.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/common.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  List<BackupInfo> _items = const [];
  bool _busy = false;

  BackupService get _svc => ref.read(backupServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await _svc.list();
    if (mounted) setState(() => _items = l);
  }

  Future<String?> _askPassword(String title, {bool confirm = false}) async {
    final a = TextEditingController();
    final b = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(title),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: a, autofocus: true, obscureText: true, decoration: fieldDecoration(ctx.t('password'))),
            if (confirm) ...[
              const SizedBox(height: 10),
              TextField(controller: b, obscureText: true, decoration: fieldDecoration(ctx.t('repeat_password'))),
            ],
            if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: AppColors.error))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
            FilledButton(
              onPressed: () {
                if (confirm && (a.text.length < 6 || a.text != b.text)) {
                  setS(() => err = ctx.t(a.text.length < 6 ? 'password_short' : 'password_mismatch'));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(ctx.t('done')),
            ),
          ],
        ),
      ),
    );
    final v = a.text;
    a.dispose();
    b.dispose();
    return ok == true ? v : null;
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } on BackupException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _createManual() async {
    final pw = await _askPassword(context.t('backup_password'), confirm: true);
    if (pw == null) return;
    await _run(() async {
      final f = await _svc.createManual(password: pw);
      if (mounted) {
        toast(context, context.t('backup_created'));
        await ref.read(exportServiceProvider).shareFile(f);
      }
    });
  }

  Future<void> _createAuto() => _run(() async {
        await _svc.createAuto();
        if (mounted) toast(context, context.t('backup_created'));
      });

  Future<void> _verify(BackupInfo b) async {
    String? pw;
    if (b.kdf == 'pbkdf2') {
      pw = await _askPassword(context.t('enter_backup_password'));
      if (pw == null) return;
    }
    await _run(() async {
      await _svc.verify(b.file, password: pw);
      if (mounted) toast(context, context.t('backup_ok'));
    });
  }

  Future<void> _restore(BackupInfo b) async {
    String? pw;
    if (b.kdf == 'pbkdf2') {
      pw = await _askPassword(context.t('enter_backup_password'));
      if (pw == null) return;
    }
    if (!mounted) return;
    final sure = await confirmDialog(
      context,
      title: context.t('restore'),
      message: '${context.t('restore_warning')}\n\n${b.createdAt == null ? '' : Fmt.dateTime(b.createdAt!)}',
      yes: context.t('restore'),
      danger: true,
    );
    if (!sure) return;
    await _run(() async {
      await _svc.stageRestore(b.file, password: pw);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.t('restore_ready')),
          content: Text(ctx.t('restore_restart')),
          actions: [FilledButton(onPressed: () => SystemNavigator.pop(), child: Text(ctx.t('close_app')))],
        ),
      );
    });
  }

  Future<void> _restoreFromFile() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = r?.files.single.path;
    if (path == null) return;
    final info = await _svc.inspect(File(path));
    if (!info.headerOk) {
      if (mounted) toast(context, info.error ?? context.t('backup_invalid'), error: true);
      return;
    }
    if (mounted) await _restore(info);
  }

  Future<void> _delete(BackupInfo b) async {
    if (!await confirmDialog(context, title: context.t('delete'), message: context.t('delete_backup_q'), danger: true)) return;
    await b.file.delete();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.t('backup'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.t('backup_help'), style: const TextStyle(color: AppColors.textMuted)),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 54)),
              onPressed: _busy ? null : _createManual,
              icon: const Icon(Icons.lock_outline),
              label: Text(context.t('backup_now_password')),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _busy ? null : _createAuto, child: Text(context.t('backup_now_local')))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: _busy ? null : _restoreFromFile, child: Text(context.t('restore_from_file')))),
            ]),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ]),
        ),
        SectionTitle(context.t('saved_backups')),
        if (_items.isEmpty)
          Panel(child: Text(context.t('no_backups'), style: const TextStyle(color: AppColors.textMuted)))
        else
          for (final b in _items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                borderColor: b.headerOk ? AppColors.border : AppColors.error,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(b.createdAt == null ? b.file.path.split('/').last : Fmt.dateTime(b.createdAt!), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                    Pill(b.kdf == 'device' ? context.t('auto') : context.t('manual'), color: b.kdf == 'device' ? AppColors.blue : AppColors.navy),
                    const SizedBox(width: 6),
                    Pill(b.headerOk ? context.t('header_ok') : context.t('damaged'), color: b.headerOk ? AppColors.emerald : AppColors.error),
                  ]),
                  Text('${(b.size / 1024).toStringAsFixed(0)} KB', style: const TextStyle(color: AppColors.textMuted)),
                  if (b.error != null) Text(b.error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    if (b.headerOk) TextButton(onPressed: _busy ? null : () => _verify(b), child: Text(context.t('verify'))),
                    if (b.headerOk) TextButton(onPressed: _busy ? null : () => _restore(b), child: Text(context.t('restore'))),
                    TextButton(onPressed: () => ref.read(exportServiceProvider).shareFile(b.file), child: Text(context.t('share'))),
                    TextButton(onPressed: () => _delete(b), child: Text(context.t('delete'), style: const TextStyle(color: AppColors.error))),
                  ]),
                ]),
              ),
            ),
      ]),
    );
  }
}
