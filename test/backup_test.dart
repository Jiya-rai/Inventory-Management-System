import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor, Variable;
import 'package:drift/native.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/backup_service.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/data/db/app_database.dart';

import 'support/helpers.dart';

class _MemoryStore implements SecretStore {
  final Map<String, String> _m = {};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
}

void main() {
  late Directory dir;
  late AppDatabase db;
  late BackupService svc;
  late String pid;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nonentity_backup');
    db = memoryDb();
    svc = BackupService(db, store: _MemoryStore(), docsDir: () async => dir, tempDir: () async => dir, kdfIterations: 1000);
    pid = await addUrea(db);
    await buyBags(TransactionEngine(db), pid, 4);
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('manual backup is encrypted, verifies with the right password', () async {
    final f = await svc.createManual(password: 'secret123');
    final bytes = await f.readAsBytes();
    expect(String.fromCharCodes(bytes.sublist(0, 5)), 'NEBK1');
    // the plain SQLite header must NOT be visible inside the file
    expect(String.fromCharCodes(bytes).contains('SQLite format 3'), isFalse);
    final info = await svc.inspect(f);
    expect(info.headerOk, isTrue);
    expect(info.kdf, 'pbkdf2');
    expect(info.schema, AppDatabase.currentSchema);
    expect(info.createdAt, isNotNull);
    await svc.verify(f, password: 'secret123'); // does not throw
  });

  test('wrong password is rejected', () async {
    final f = await svc.createManual(password: 'secret123');
    await expectLater(svc.verify(f, password: 'wrong-one'), throwsA(isA<BackupException>()));
    await expectLater(svc.verify(f), throwsA(isA<BackupException>()));
  });

  test('a short password is refused when creating a backup', () async {
    await expectLater(svc.createManual(password: '123'), throwsA(isA<BackupException>()));
  });

  test('corrupted backup (one flipped byte) fails verification', () async {
    final f = await svc.createManual(password: 'secret123');
    final bytes = await f.readAsBytes();
    bytes[bytes.length - 40] ^= 0xFF;
    await f.writeAsBytes(bytes);
    await expectLater(svc.verify(f, password: 'secret123'), throwsA(isA<BackupException>()));
  });

  test('truncated or foreign files are reported as invalid', () async {
    final f = await svc.createManual(password: 'secret123');
    final bytes = await f.readAsBytes();
    final cut = File('${dir.path}/cut.nebak')..writeAsBytesSync(bytes.sublist(0, 30));
    expect((await svc.inspect(cut)).headerOk, isFalse);
    final junk = File('${dir.path}/junk.nebak')..writeAsStringSync('this is not a backup');
    expect((await svc.inspect(junk)).headerOk, isFalse);
    await expectLater(svc.verify(junk), throwsA(isA<BackupException>()));
  });

  test('automatic backup uses the device key (no password) and keeps only the newest ones', () async {
    final a = await svc.createAuto(keep: 2);
    expect((await svc.inspect(a)).kdf, 'device');
    await svc.verify(a);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await svc.createAuto(keep: 2);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await svc.createAuto(keep: 2);
    final autos = (await svc.autoDir()).listSync().whereType<File>().where((f) => f.path.endsWith('.nebak'));
    expect(autos.length, 2);
  });

  test('restore is staged, validated, applied at next start, and the old data is kept', () async {
    final f = await svc.createManual(password: 'secret123');

    // Put a live database file in place that has DIFFERENT data (a new product only).
    final liveFile = File('${dir.path}/$kDbFileName');
    final live = AppDatabase(await _fileExecutor(liveFile));
    final other = await addUrea(live, name: 'Other product');
    await live.close();

    await svc.stageRestore(f, password: 'secret123');
    expect(File('${dir.path}/${BackupService.pendingName}').existsSync(), isTrue);

    await RestoreCoordinator.applyPendingRestore(docsDir: dir);
    expect(File('${dir.path}/${BackupService.pendingName}').existsSync(), isFalse);
    expect(RestoreCoordinator.lastMessage, contains('restored'));

    // live file now holds the backup's data (stock 4 bags), not the "other" product
    final restored = AppDatabase(await _fileExecutor(liveFile));
    expect(await stockOf(restored, pid), 200000);
    final names = await restored.customSelect('SELECT id FROM products WHERE id = ?', variables: [_v(other)]).get();
    expect(names, isEmpty);
    await restored.close();

    // nothing was silently destroyed: the previous live database was copied first
    final safe = Directory('${dir.path}/backups/pre_restore');
    expect(safe.listSync().whereType<File>(), isNotEmpty);
  });

  test('a damaged staged restore is cancelled and the live database is untouched', () async {
    final liveFile = File('${dir.path}/$kDbFileName');
    final live = AppDatabase(await _fileExecutor(liveFile));
    final keep = await addUrea(live);
    await live.close();
    File('${dir.path}/${BackupService.pendingName}').writeAsStringSync('garbage, not sqlite');

    await RestoreCoordinator.applyPendingRestore(docsDir: dir);
    expect(RestoreCoordinator.lastMessage, contains('cancelled'));
    final again = AppDatabase(await _fileExecutor(liveFile));
    expect(await stockOf(again, keep), 0); // still opens, product still there
    await again.close();
  });
}

Future<QueryExecutor> _fileExecutor(File f) async => NativeDatabase(f);

Variable<String> _v(String s) => Variable.withString(s);
