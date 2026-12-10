import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../data/db/app_database.dart';

/// Where the automatic-backup key lives. Production uses Android Keystore-backed storage.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecureSecretStore implements SecretStore {
  SecureSecretStore([FlutterSecureStorage? s])
      : _s = s ??
            const FlutterSecureStorage(
                aOptions: AndroidOptions(encryptedSharedPreferences: true));
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
}

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupInfo {
  const BackupInfo({
    required this.file,
    required this.headerOk,
    required this.size,
    this.createdAt,
    this.schema,
    this.kdf,
    this.error,
  });

  final File file;
  final bool headerOk;
  final int size;
  final DateTime? createdAt;
  final int? schema;

  /// 'pbkdf2' = needs the password, 'device' = automatic backup (this phone only)
  final String? kdf;
  final String? error;
}

/// Encrypted backups (AES-256-GCM). File layout:
/// "NEBK1" | uint32 header length | header JSON (authenticated, plain) | ciphertext | 16-byte tag
/// The header holds schema version, creation time, SHA-256 of the database and KDF parameters.
class BackupService {
  BackupService(
    this.db, {
    SecretStore? store,
    Future<Directory> Function()? docsDir,
    Future<Directory> Function()? tempDir,
    int kdfIterations = 100000,
  })  : _iters = kdfIterations,
        _store = store ?? SecureSecretStore(),
        _docs = docsDir ?? getApplicationDocumentsDirectory,
        _temp = tempDir ?? getTemporaryDirectory;

  final AppDatabase db;
  final int _iters;
  final SecretStore _store;
  final Future<Directory> Function() _docs;
  final Future<Directory> Function() _temp;

  static const String _magic = 'NEBK1';
  static const String pendingName = 'restore_pending.sqlite';
  final AesGcm _aes = AesGcm.with256bits();

  // ------------------------------------------------------------ locations
  Future<Directory> _dir(String sub) async {
    final base = await _docs();
    final d = Directory(p.join(base.path, 'backups', sub));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Directory> manualDir() => _dir('manual');
  Future<Directory> autoDir() => _dir('auto');

  // ------------------------------------------------------------ create
  Future<File> _snapshot() async {
    final tmp = await _temp();
    final f = File(p.join(tmp.path, 'snap_${DateTime.now().microsecondsSinceEpoch}.sqlite'));
    // VACUUM INTO writes a consistent copy while the app keeps running
    await db.customStatement("VACUUM INTO '${f.path.replaceAll("'", "''")}'");
    return f;
  }

  Uint8List _u32(int v) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.big);

  List<int> _random(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }

  Future<SecretKey> _deriveKey(String password, List<int> salt, int iters) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iters, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);

  Future<SecretKey> _deviceKey() async {
    var v = await _store.read('backup_device_key');
    if (v == null) {
      v = base64Encode(_random(32));
      await _store.write('backup_device_key', v);
    }
    return SecretKey(base64Decode(v));
  }

  Future<File> _write({
    required Directory dir,
    required String prefix,
    String? password,
  }) async {
    final snap = await _snapshot();
    try {
      final plain = await snap.readAsBytes();
      final nonce = _random(12);
      final header = <String, dynamic>{
        'v': 1,
        'app': 'nonentity',
        'schema': AppDatabase.currentSchema,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'sha256': crypto.sha256.convert(plain).toString(),
        'size': plain.length,
        'nonce': base64Encode(nonce),
      };
      SecretKey key;
      if (password != null) {
        final salt = _random(16);
        header['kdf'] = 'pbkdf2';
        header['iters'] = _iters;
        header['salt'] = base64Encode(salt);
        key = await _deriveKey(password, salt, _iters);
      } else {
        header['kdf'] = 'device';
        key = await _deviceKey();
      }
      final headerBytes = utf8.encode(jsonEncode(header));
      final box = await _aes.encrypt(plain, secretKey: key, nonce: nonce, aad: headerBytes);
      final out = BytesBuilder()
        ..add(utf8.encode(_magic))
        ..add(_u32(headerBytes.length))
        ..add(headerBytes)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      final file = File(p.join(dir.path, '${prefix}_$stamp.nebak'));
      await file.writeAsBytes(out.toBytes(), flush: true);
      return file;
    } finally {
      if (await snap.exists()) await snap.delete();
    }
  }

  /// Password-protected backup that can be restored on any phone.
  Future<File> createManual({required String password}) async {
    if (password.length < 6) {
      throw BackupException('Use a password of at least 6 characters');
    }
    return _write(dir: await manualDir(), prefix: 'nonentity', password: password);
  }

  /// Automatic backup, encrypted with a key held in Android Keystore (restorable on this phone only).
  Future<File> createAuto({int keep = 7}) async {
    final f = await _write(dir: await autoDir(), prefix: 'auto');
    final files = (await (await autoDir()).list().toList())
        .whereType<File>()
        .where((x) => x.path.endsWith('.nebak'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in files.skip(keep)) {
      await old.delete();
    }
    return f;
  }

  // ------------------------------------------------------------ inspect / verify
  Future<List<BackupInfo>> list() async {
    final out = <BackupInfo>[];
    for (final dir in [await manualDir(), await autoDir()]) {
      await for (final e in dir.list()) {
        if (e is File && e.path.endsWith('.nebak')) out.add(await inspect(e));
      }
    }
    out.sort((a, b) =>
        (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
    return out;
  }

  ({Map<String, dynamic> header, Uint8List headerBytes, Uint8List body})? _parse(Uint8List all) {
    if (all.length < 9 + 16) return null;
    if (utf8.decode(all.sublist(0, 5), allowMalformed: true) != _magic) return null;
    final hl = all.buffer.asByteData(all.offsetInBytes + 5, 4).getUint32(0, Endian.big);
    if (hl <= 0 || 9 + hl + 16 > all.length) return null;
    final hb = Uint8List.sublistView(all, 9, 9 + hl);
    try {
      final h = jsonDecode(utf8.decode(hb)) as Map<String, dynamic>;
      return (header: h, headerBytes: hb, body: Uint8List.sublistView(all, 9 + hl));
    } catch (_) {
      return null;
    }
  }

  Future<BackupInfo> inspect(File f) async {
    final size = await f.length();
    try {
      final parsed = _parse(await f.readAsBytes());
      if (parsed == null) {
        return BackupInfo(file: f, headerOk: false, size: size, error: 'Not a Smart Inventory backup or the file is damaged');
      }
      final h = parsed.header;
      return BackupInfo(
        file: f,
        headerOk: true,
        size: size,
        createdAt: DateTime.tryParse(h['createdAt'] as String? ?? '')?.toLocal(),
        schema: h['schema'] as int?,
        kdf: h['kdf'] as String?,
      );
    } catch (e) {
      return BackupInfo(file: f, headerOk: false, size: size, error: '$e');
    }
  }

  /// Decrypts and fully validates a backup. Returns the raw database bytes.
  /// Throws [BackupException] with a clear reason if anything is wrong.
  Future<Uint8List> _decryptAndValidate(File f, String? password) async {
    final parsed = _parse(await f.readAsBytes());
    if (parsed == null) {
      throw BackupException('This file is not a Smart Inventory backup, or it is damaged');
    }
    final h = parsed.header;
    final schema = h['schema'] as int? ?? 0;
    if (schema > AppDatabase.currentSchema) {
      throw BackupException('This backup was made by a newer version of the app. Update the app first.');
    }
    final kdf = h['kdf'] as String?;
    SecretKey key;
    if (kdf == 'pbkdf2') {
      if (password == null || password.isEmpty) {
        throw BackupException('Enter the backup password');
      }
      key = await _deriveKey(password, base64Decode(h['salt'] as String), h['iters'] as int);
    } else if (kdf == 'device') {
      key = await _deviceKey();
    } else {
      throw BackupException('Unknown backup format');
    }
    final body = parsed.body;
    final cipher = Uint8List.sublistView(body, 0, body.length - 16);
    final mac = Uint8List.sublistView(body, body.length - 16);
    Uint8List plain;
    try {
      final clear = await _aes.decrypt(
        SecretBox(cipher, nonce: base64Decode(h['nonce'] as String), mac: Mac(mac)),
        secretKey: key,
        aad: parsed.headerBytes,
      );
      plain = Uint8List.fromList(clear);
    } catch (_) {
      throw BackupException('Wrong password, or the backup file is corrupted');
    }
    if (crypto.sha256.convert(plain).toString() != h['sha256']) {
      throw BackupException('Backup is corrupted (checksum does not match)');
    }
    final tmp = File(p.join((await _temp()).path, 'verify_${DateTime.now().microsecondsSinceEpoch}.sqlite'));
    try {
      await tmp.writeAsBytes(plain, flush: true);
      final err = checkSqliteFile(tmp.path);
      if (err != null) throw BackupException(err);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
    return plain;
  }

  Future<void> verify(File f, {String? password}) async {
    await _decryptAndValidate(f, password);
  }

  /// SQLite integrity + required tables. Returns an error text or null when fine.
  static String? checkSqliteFile(String path) {
    sql.Database? d;
    try {
      d = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
      final r = d.select('PRAGMA integrity_check');
      if (r.isEmpty || r.first.values.first != 'ok') {
        return 'The database inside this backup is damaged';
      }
      final names = d
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((x) => x['name'] as String)
          .toSet();
      for (final t in ['products', 'transactions', 'stock_ledger', 'payments', 'settings']) {
        if (!names.contains(t)) return 'This backup is missing the "$t" table';
      }
      return null;
    } catch (e) {
      return 'Cannot read the database inside this backup ($e)';
    } finally {
      d?.dispose();
    }
  }

  /// Validates the backup and stages it. It is applied at the NEXT app start (before the database
  /// is opened); the current database is kept as backups/pre_restore_*.sqlite. Nothing is
  /// overwritten silently.
  Future<void> stageRestore(File f, {String? password}) async {
    final plain = await _decryptAndValidate(f, password);
    final docs = await _docs();
    final pending = File(p.join(docs.path, pendingName));
    await pending.writeAsBytes(plain, flush: true);
  }
}

class RestoreCoordinator {
  RestoreCoordinator._();

  /// Message to show after start-up (success or failure of a staged restore).
  static String? lastMessage;

  /// Call in main() BEFORE the database is opened.
  static Future<void> applyPendingRestore({Directory? docsDir}) async {
    final docs = docsDir ?? await getApplicationDocumentsDirectory();
    final pending = File(p.join(docs.path, BackupService.pendingName));
    if (!await pending.exists()) return;
    try {
      final err = BackupService.checkSqliteFile(pending.path);
      if (err != null) {
        await pending.delete();
        lastMessage = 'Restore cancelled: $err';
        return;
      }
      final live = File(p.join(docs.path, kDbFileName));
      if (await live.exists()) {
        final safe = Directory(p.join(docs.path, 'backups', 'pre_restore'));
        await safe.create(recursive: true);
        final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
        await live.copy(p.join(safe.path, 'before_restore_$stamp.sqlite'));
        await live.delete();
      }
      for (final ext in ['-wal', '-shm', '-journal']) {
        final x = File('${p.join(docs.path, kDbFileName)}$ext');
        if (await x.exists()) await x.delete();
      }
      await pending.rename(p.join(docs.path, kDbFileName));
      lastMessage = 'Backup restored. Your previous data was kept in backups/pre_restore.';
    } catch (e) {
      lastMessage = 'Restore failed: $e';
    }
  }
}
