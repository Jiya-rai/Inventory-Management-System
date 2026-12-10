import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/transaction_engine.dart';
import '../repositories/party_repository.dart';
import '../repositories/product_repository.dart';
import '../repositories/report_repository.dart';
import '../repositories/settings_repository.dart';
import 'app_database.dart';

/// Overridden in main() with the opened database (and in tests with an in-memory one).
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden');
});

final settingsRepositoryProvider =
    Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));

final productRepositoryProvider =
    Provider((ref) => ProductRepository(ref.watch(databaseProvider)));

final partyRepositoryProvider =
    Provider((ref) => PartyRepository(ref.watch(databaseProvider)));

final reportRepositoryProvider =
    Provider((ref) => ReportRepository(ref.watch(databaseProvider)));

final transactionEngineProvider =
    Provider((ref) => TransactionEngine(ref.watch(databaseProvider)));

final appSettingsProvider = StreamProvider<AppSettings>(
    (ref) => ref.watch(settingsRepositoryProvider).watch());
