import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/product_repository.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late ProductRepository repo;

  setUp(() {
    db = memoryDb();
    repo = ProductRepository(db);
  });

  tearDown(() => db.close());

  test('product photo is stored in SQLite and can be removed', () async {
    final productId = await addUrea(db);
    final bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0x01, 0x02, 0x03]);

    await repo.saveImageBytes(productId, bytes);
    expect(await repo.imageBytesOf(productId), bytes);

    await repo.removeImage(productId);
    expect(await repo.imageBytesOf(productId), isNull);
  });
}
