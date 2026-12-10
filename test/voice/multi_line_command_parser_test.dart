import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/voice/nlp/multi_line_command_parser.dart';
import 'package:nonentity/voice/nlp/vocabulary.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late VoiceVocabulary vocabulary;
  late String ureaId;
  late String dapId;
  late String customerId;

  setUp(() async {
    db = memoryDb();
    ureaId = await addUrea(db);
    dapId = await addUrea(db, name: 'DAP');
    customerId = await addCustomer(db, 'Ramesh');
    vocabulary = await VoiceVocabulary.load(db);
  });

  tearDown(() => db.close());

  test('parses two voice sale lines with independent units and rates', () {
    final draft = MultiLineCommandParser(vocabulary).parse(
      'Ramesh ko 2 bag Urea 300 rupaye bag aur 3 kg DAP 50 rupaye kg becha',
    );

    expect(draft.type, TxnType.sale);
    expect(draft.partyId, customerId);
    expect(draft.lines, hasLength(2));
    expect(draft.lines[0].productId, ureaId);
    expect(draft.lines[0].qtyMilli, 2000);
    expect(draft.lines[0].ratePaise, 30000);
    expect(draft.lines[0].unitName?.toLowerCase(), 'bag');
    expect(draft.lines[1].productId, dapId);
    expect(draft.lines[1].qtyMilli, 3000);
    expect(draft.lines[1].ratePaise, 5000);
    expect(draft.lines[1].unitName?.toLowerCase(), 'kg');
  });

  test('preserves multiple item lines when transaction type must be chosen manually', () {
    final draft = MultiLineCommandParser(vocabulary).parse(
      '2 bag Urea 300 rupaye bag aur 3 kg DAP 50 rupaye kg',
    );
    expect(draft.type, isNull);
    expect(draft.typeOptions, isNotEmpty);
    expect(draft.lines, hasLength(2));
    expect(draft.lines[0].productId, ureaId);
    expect(draft.lines[1].productId, dapId);
  });

  test('keeps an unrecognised second item visible for manual correction', () {
    final draft = MultiLineCommandParser(vocabulary).parse(
      '2 bag Urea 300 rupaye bag aur 3 kg UnknownProduct 50 rupaye kg becha',
    );
    expect(draft.type, TxnType.sale);
    expect(draft.lines, hasLength(2));
    expect(draft.lines.first.productId, ureaId);
    expect(draft.lines.last.productId, isNull);
    expect(draft.lines.last.missing, contains(DraftField.product));
    expect(draft.lines.last.qtyMilli, 3000);
  });

  test('keeps the existing single-line parser for a single item', () {
    final draft = MultiLineCommandParser(vocabulary).parse(
      '2 bag Urea 300 rupaye bag becha',
    );
    expect(draft.lines, isEmpty);
    expect(draft.productId, ureaId);
  });

  test('keeps ambiguous mixed transaction types out of one invoice', () {
    final draft = MultiLineCommandParser(vocabulary).parse(
      '2 bag Urea kharida aur 1 bag DAP becha',
    );
    expect(draft.lines, isEmpty);
    expect(draft.notes.any((n) => n.contains('different transaction types')), isTrue);
  });
}
