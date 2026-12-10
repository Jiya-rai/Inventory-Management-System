import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/voice/nlp/command_parser.dart';

import '../support/voice_fixtures.dart';

/// One labelled shop command: the text a speech engine would return and what must come out.
class Case {
  Case(this.text, {this.type, this.typeOptions, this.product, this.qtyMilli, this.unit, this.rate, this.ambiguous, this.party, this.credit = false});
  final String text;
  final TxnType? type;
  final List<TxnType>? typeOptions;
  final String? product;
  final int? qtyMilli;
  final String? unit;
  final int? rate;
  final int? ambiguous;
  final String? party;
  final bool credit;
}

class _P {
  const _P(this.id, this.latin, this.deva, this.hasBag);
  final String id;
  final String latin;
  final String deva;
  final bool hasBag;
}

/// ~250 commands generated from templates. IMPORTANT: this is a TEXT-level regression set
/// for the parser (what comes AFTER speech recognition). It does not measure Shruti's
/// recognition accuracy; for that, record real clips (Settings > Voice > keep clips) and
/// score them with the WER tool, see docs/voice_benchmark.md.
List<Case> generate() {
  const products = [
    _P('urea', 'urea', 'यूरिया', true),
    _P('dap', 'DAP', 'डीएपी', true),
    _P('potash', 'potash', 'पोटाश', true),
    _P('chawal', 'chawal', 'चावल', true),
  ];
  const qtys = [
    (1, 'ek', 'एक'),
    (2, 'do', 'दो'),
    (5, 'paanch', 'पांच'),
    (10, 'das', 'दस'),
    (20, 'bees', 'बीस'),
    (50, 'pachas', 'पचास'),
  ];
  const customers = [('ramesh', 'Ramesh', 'रमेश'), ('suresh', 'Suresh', 'सुरेश')];
  const rates = [(300, '300', 'तीन सौ'), (1350, '1350', 'तेरह सौ पचास'), (266, '266', 'दो सौ छियासठ')];

  final out = <Case>[];
  var n = 0;
  for (final p in products) {
    for (final q in qtys) {
      for (final useDeva in [false, true]) {
        n++;
        final r = rates[n % rates.length];
        final qty = useDeva ? q.$3 : (n % 2 == 0 ? q.$1.toString() : q.$2);
        final name = useDeva ? p.deva : p.latin;
        final unitW = useDeva ? 'बोरा' : 'bora';
        final kiloW = useDeva ? 'किलो' : 'kilo';
        final rate = useDeva ? r.$3 : r.$2;
        final rupaye = useDeva ? 'रुपये' : 'rupaye';
        final sold = useDeva ? 'बेचा' : 'becha';
        final bought = useDeva ? 'खरीदा' : 'kharida';
        final c = customers[n % customers.length];
        final cust = useDeva ? c.$3 : c.$2;
        final ko = useDeva ? 'को' : 'ko';
        final udhar = useDeva ? 'उधार' : 'udhar mein';
        final qtyMilli = q.$1 * 1000;

        // 1. sale, rate per unit (needs the product to have the spoken unit)
        if (p.id != 'chawal') {
          out.add(Case('$qty $unitW $name $sold $rate $rupaye $unitW',
              type: TxnType.sale, product: p.id, qtyMilli: qtyMilli, unit: 'Bag', rate: r.$1 * 100));
        } else {
          out.add(Case('$qty $kiloW $name $sold $rate $rupaye $kiloW',
              type: TxnType.sale, product: p.id, qtyMilli: qtyMilli, unit: 'kg', rate: r.$1 * 100));
        }
        // 2. purchase, amount without "per": must stay ambiguous
        out.add(Case('$qty $kiloW $name $bought $rate $rupaye',
            type: TxnType.purchase, product: p.id, qtyMilli: qtyMilli, unit: 'kg', ambiguous: r.$1 * 100));
        // 3. credit sale to a named customer
        out.add(Case('$cust $ko $qty $kiloW $name $sold $udhar',
            type: TxnType.sale, product: p.id, qtyMilli: qtyMilli, unit: 'kg', party: c.$1, credit: true));
        // 4. return from a customer
        out.add(Case(useDeva ? '$qty $kiloW $name वापस आए' : '$qty $kiloW $name wapas aaye',
            type: TxnType.saleReturn, product: p.id, qtyMilli: qtyMilli, unit: 'kg'));
        // 5. stock adjustment, direction unknown
        if (q.$1 <= 10) {
          out.add(Case(useDeva ? '$qty $kiloW $name का स्टॉक एडजस्ट कर' : '$qty $kiloW $name ka stock adjust kar',
              typeOptions: [TxnType.adjustIn, TxnType.adjustOut], product: p.id, qtyMilli: qtyMilli, unit: 'kg'));
        }
        // 6. damaged stock
        if (q.$1 <= 5) {
          out.add(Case(useDeva ? '$qty $kiloW $name खराब हो गया' : '$qty $kiloW $name kharab ho gaya',
              type: TxnType.damage, product: p.id, qtyMilli: qtyMilli, unit: 'kg'));
        }
      }
    }
  }
  return out;
}

void main() {
  final cases = generate();
  final parser = CommandParser(shopVocabulary());

  test('dataset has at least 200 commands', () {
    expect(cases.length, greaterThanOrEqualTo(200));
  });

  test('parser accuracy on the command dataset', () {
    var intent = 0, product = 0, qty = 0, unit = 0, rate = 0, party = 0, e2e = 0;
    var intentN = 0, rateN = 0, partyN = 0, unitN = 0;
    final failures = <String>[];

    for (final c in cases) {
      final d = parser.parse(c.text);
      final okIntent = c.type != null ? d.type == c.type : (d.type == null && _sameList(d.typeOptions, c.typeOptions));
      final okProduct = d.productId == c.product;
      final okQty = d.qtyMilli == c.qtyMilli;
      final okUnit = c.unit == null || d.unitName == c.unit;
      bool okRate = true;
      if (c.rate != null) {
        okRate = d.ratePaise == c.rate;
        rateN++;
      } else if (c.ambiguous != null) {
        okRate = d.ratePaise == null && d.ambiguousAmountPaise == c.ambiguous;
        rateN++;
      }
      bool okParty = true;
      if (c.party != null) {
        okParty = d.partyId == c.party && d.credit == c.credit;
        partyN++;
      }
      intentN++;
      unitN++;
      if (okIntent) intent++;
      if (okProduct) product++;
      if (okQty) qty++;
      if (okUnit) unit++;
      if (c.rate != null || c.ambiguous != null) {
        if (okRate) rate++;
      }
      if (c.party != null && okParty) party++;
      final all = okIntent && okProduct && okQty && okUnit && okRate && okParty;
      if (all) {
        e2e++;
      } else if (failures.length < 12) {
        failures.add('"${c.text}" -> ${describeDraft(d)} party=${d.partyId} credit=${d.credit} options=${d.typeOptions}');
      }
    }

    double pct(int a, int b) => b == 0 ? 1 : a / b;
    // ignore: avoid_print
    print('--- parser dataset (${cases.length} commands, text level) ---\n'
        'intent  ${(pct(intent, intentN) * 100).toStringAsFixed(1)}%\n'
        'product ${(pct(product, cases.length) * 100).toStringAsFixed(1)}%\n'
        'qty     ${(pct(qty, cases.length) * 100).toStringAsFixed(1)}%\n'
        'unit    ${(pct(unit, unitN) * 100).toStringAsFixed(1)}%\n'
        'rate    ${(pct(rate, rateN) * 100).toStringAsFixed(1)}%\n'
        'party   ${(pct(party, partyN) * 100).toStringAsFixed(1)}%\n'
        'end-to-end ${(pct(e2e, cases.length) * 100).toStringAsFixed(1)}%');

    final msg = failures.join('\n');
    expect(pct(intent, intentN), greaterThanOrEqualTo(0.97), reason: msg);
    expect(pct(product, cases.length), greaterThanOrEqualTo(0.97), reason: msg);
    expect(pct(qty, cases.length), greaterThanOrEqualTo(0.97), reason: msg);
    expect(pct(rate, rateN), greaterThanOrEqualTo(0.97), reason: msg);
    expect(pct(party, partyN), greaterThanOrEqualTo(0.97), reason: msg);
    expect(pct(e2e, cases.length), greaterThanOrEqualTo(0.95), reason: msg);
  });
}

bool _sameList(List<TxnType> a, List<TxnType>? b) {
  if (b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
