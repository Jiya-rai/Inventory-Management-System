import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/data/db/app_database.dart';

import '../support/helpers.dart';

void main() {
  test('app restart: data written to the database file is still there after reopening', () async {
    final dir = await Directory.systemTemp.createTemp('nonentity_restart');
    final file = File('${dir.path}/test.sqlite');
    try {
      var db = AppDatabase(NativeDatabase(file));
      final pid = await addUrea(db);
      await buyBags(TransactionEngine(db), pid, 3);
      expect(await stockOf(db, pid), 150000);
      await db.close();

      db = AppDatabase(NativeDatabase(file)); // "restart"
      expect(await stockOf(db, pid), 150000);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), AppDatabase.currentSchema);
      await db.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
