import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'application/backup_service.dart';
import 'application/pin_service.dart';
import 'core/providers.dart';
import 'data/db/app_database.dart';
import 'data/db/db_providers.dart';
import 'data/repositories/settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A staged restore is applied here, BEFORE the database is opened.
  await RestoreCoordinator.applyPendingRestore();

  final db = AppDatabase(await openAppConnection());
  final hasPin = await PinService().hasPin();

  runApp(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      lockedProvider.overrideWith((ref) => hasPin),
    ],
    child: const NonentityApp(),
  ));

  // Automatic local backup at most once a day (does not block start-up).
  unawaited(_autoBackup(db));
}

Future<void> _autoBackup(AppDatabase db) async {
  try {
    final repo = SettingsRepository(db);
    final s = await repo.load();
    if (!s.onboarded || !s.autoBackup) return;
    final last = s.lastAutoBackup;
    if (last != null && DateTime.now().difference(last).inHours < 20) return;
    await BackupService(db).createAuto();
    await repo.set(SettingKeys.lastAutoBackup, DateTime.now().toIso8601String());
  } catch (_) {
    // a failed automatic backup must never stop the app
  }
}
