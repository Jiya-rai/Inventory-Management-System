import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/voice/nlp/command_parser.dart';
import 'package:nonentity/voice/nlp/voice_draft.dart';
import 'package:nonentity/voice/nlp/voice_guard.dart';

import '../support/voice_fixtures.dart';

void main() {
  final parser = CommandParser(shopVocabulary());
  VoiceDraft parse(String s) => parser.parse(s);

  group('the five commands from the product brief', () {
    test('"10 bora urea becha 300 rupaye bora"', () {
      final d = parse('10 bora urea becha 300 rupaye bora');
      expect(d.type, TxnType.sale);
      expect(d.productId, 'urea');
      expect(d.qtyMilli, 10000);
      expect(d.unitName, 'Bag');
      expect(d.ratePaise, 30000);
      expect(d.missing, isEmpty);
      expect(d.uncertain, isEmpty);
    });

    test('"50 kilo DAP kharida 1350 rupaye": amount without per-unit is NOT guessed', () {
      final d = parse('50 kilo DAP kharida 1350 rupaye');
      expect(d.type, TxnType.purchase);
      expect(d.productId, 'dap');
      expect(d.qtyMilli, 50000);
      expect(d.unitName, 'kg');
      expect(d.ratePaise, isNull);
      expect(d.ambiguousAmountPaise, 135000);
      expect(d.uncertain, contains(DraftField.rate));
      expect(d.missing, contains(DraftField.rate));
    });

    test('"Ramesh ko 5 bag becha udhar mein": product and rate are missing, credit to Ramesh', () {
      final d = parse('Ramesh ko 5 bag becha udhar mein');
      expect(d.type, TxnType.sale);
      expect(d.partyId, 'ramesh');
      expect(d.credit, isTrue);
      expect(d.qtyMilli, 5000);
      expect(d.spokenUnit, 'bag');
      expect(d.productId, isNull);
      expect(d.missing, containsAll([DraftField.product, DraftField.rate]));
    });

    test('"2 bora wapas aaye": a sales return, product and rate missing', () {
      final d = parse('2 bora wapas aaye');
      expect(d.type, TxnType.saleReturn);
      expect(d.qtyMilli, 2000);
      expect(d.productId, isNull);
      expect(d.missing, contains(DraftField.product));
    });

    test('"20 kilo chawal ka stock adjust kar": direction is NOT guessed', () {
      final d = parse('20 kilo chawal ka stock adjust kar');
      expect(d.type, isNull);
      expect(d.typeOptions, [TxnType.adjustIn, TxnType.adjustOut]);
      expect(d.productId, 'chawal');
      expect(d.qtyMilli, 20000);
      expect(d.unitName, 'kg');
      expect(d.hasBlocking, isTrue);
      // adjustments have no rate, so a missing rate must not be reported
      expect(d.missing, isNot(contains(DraftField.rate)));
    });
  });

  group('Devanagari output (what Shruti writes for Hindi speech)', () {
    test('दस बोरा यूरिया बेचा तीन सौ रुपये बोरा', () {
      final d = parse('दस बोरा यूरिया बेचा तीन सौ रुपये बोरा');
      expect(d.type, TxnType.sale);
      expect(d.productId, 'urea');
      expect(d.qtyMilli, 10000);
      expect(d.unitName, 'Bag');
      expect(d.ratePaise, 30000);
    });

    test('पचास किलो डीएपी खरीदा तेरह सौ पचास रुपये', () {
      final d = parse('पचास किलो डीएपी खरीदा तेरह सौ पचास रुपये');
      expect(d.type, TxnType.purchase);
      expect(d.productId, 'dap');
      expect(d.qtyMilli, 50000);
      expect(d.ambiguousAmountPaise, 135000);
    });

    test('रमेश को पाँच बोरा पोटाश बेचा उधार', () {
      final d = parse('रमेश को पाँच बोरा पोटाश बेचा उधार');
      expect(d.partyId, 'ramesh');
      expect(d.productId, 'potash');
      expect(d.qtyMilli, 5000);
      expect(d.credit, isTrue);
    });

    test('digits and "d a p" spelled letters', () {
      final d = parse('d a p 20 kilo kharida');
      expect(d.productId, 'dap');
      expect(d.qtyMilli, 20000);
    });
  });

  group('never guess silently', () {
    test('total said explicitly: the rate is worked out and flagged', () {
      final d = parse('50 kilo DAP kharida kul 1350 rupaye');
      expect(d.ratePaise, 2700); // 1350.00 / 50 kg = 27.00 per kg
      expect(d.uncertain, contains(DraftField.rate));
    });

    test('rate said per bag while quantity is in kg is converted', () {
      final d = parse('100 kilo urea becha 300 rupaye bora');
      expect(d.unitName, 'kg');
      expect(d.ratePaise, 600); // 300 per 50 kg bag = 6.00 per kg
    });

    test('unknown unit for the product is flagged, not silently converted', () {
      final d = parse('3 bora cheeni becha 40 rupaye kilo');
      expect(d.productId, 'cheeni');
      expect(d.uncertain, contains(DraftField.unit));
    });

    test('two products with the same spoken name are ambiguous', () {
      final v = shopVocabulary();
      final twin = CommandParser(
        // same vocabulary plus a second product that is also called "urea"
        // (e.g. different pack sizes)
        shopVocabularyWith(v, 'urea45', 'Urea 45kg', ['urea']),
      );
      final d = twin.parse('5 bora urea becha 300 rupaye bora');
      expect(d.uncertain, contains(DraftField.product));
      expect(d.productSuggestions.length, greaterThanOrEqualTo(2));
    });

    test('a customer that is not in the list is flagged', () {
      final d = parse('Mahesh ko 2 bora urea becha 300 rupaye bora');
      expect(d.partyId, isNull);
      expect(d.spokenPartyName, 'mahesh');
      expect(d.uncertain, contains(DraftField.party));
    });

    test('credit without any name is blocked', () {
      final d = parse('2 bora urea becha 300 rupaye bora udhar');
      expect(d.credit, isTrue);
      expect(d.missing, contains(DraftField.party));
    });

    test('nothing recognised: everything is missing', () {
      final d = parse('hello kya haal hai');
      expect(d.type, isNull);
      expect(d.missing, containsAll([DraftField.product, DraftField.quantity]));
      expect(d.hasBlocking, isTrue);
    });

    test('empty transcript', () {
      final d = parse('   ');
      expect(d.hasBlocking, isTrue);
    });

    test('misrecognised product by similar sound is flagged, not accepted silently', () {
      final d = parse('10 bora yuria becha 300 rupaye bora'); // "yuria" instead of "urea"
      expect(d.productId, 'urea');
      expect(d.uncertain, contains(DraftField.product));
    });
  });

  group('duplicate voice command', () {
    test('the same sentence within 90 seconds is reported as a possible duplicate', () {
      VoiceGuard.reset();
      final t0 = DateTime(2026, 11, 7, 10, 0, 0);
      expect(VoiceGuard.isDuplicate('10 bora urea becha', now: t0), isFalse);
      VoiceGuard.remember('10 bora urea becha', now: t0);
      expect(VoiceGuard.isDuplicate('10 Bora UREA becha', now: t0.add(const Duration(seconds: 30))), isTrue);
      expect(VoiceGuard.isDuplicate('10 bora urea becha', now: t0.add(const Duration(minutes: 5))), isFalse);
      expect(VoiceGuard.isDuplicate('5 bora urea becha', now: t0.add(const Duration(seconds: 30))), isFalse);
      VoiceGuard.reset();
    });
  });
}
