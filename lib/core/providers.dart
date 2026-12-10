import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/backup_service.dart';
import '../application/export_service.dart';
import '../application/invoice_service.dart';
import '../application/pin_service.dart';
import '../data/db/db_providers.dart';
import '../data/repositories/warehouse_repository.dart';
import '../data/repositories/expense_repository.dart';
import '../voice/speech/shruti_provider.dart';
import '../voice/speech/speech_provider.dart';

final pinServiceProvider = Provider((ref) => PinService());
final invoiceServiceProvider = Provider((ref) => const InvoiceService());
final exportServiceProvider = Provider((ref) => const ExportService());
final backupServiceProvider = Provider((ref) => BackupService(ref.watch(databaseProvider)));
final warehouseRepositoryProvider = Provider((ref) => WarehouseRepository(ref.watch(databaseProvider)));
final expenseRepositoryProvider = Provider((ref) => ExpenseRepository(ref.watch(databaseProvider)));

/// The speech engine. Swap this provider to try a different engine.
final speechProvider = Provider<SpeechRecognitionProvider>((ref) => ShrutiSpeechProvider());
final shrutiProvider = Provider<ShrutiSpeechProvider>((ref) => ref.watch(speechProvider) as ShrutiSpeechProvider);

/// true = the PIN lock screen is showing.
final lockedProvider = StateProvider<bool>((ref) => false);
