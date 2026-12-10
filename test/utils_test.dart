import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/core/utils/dates.dart';
import 'package:nonentity/core/utils/money.dart';
import 'package:nonentity/core/utils/qty.dart';

void main() {
  group('Money', () {
    test('formats with Indian digit grouping', () {
      expect(Money.format(12345600), '₹1,23,456.00');
      expect(Money.format(99), '₹0.99');
      expect(Money.format(100000), '₹1,000.00');
      expect(Money.format(10000000), '₹1,00,000.00');
      expect(Money.format(-2550), '-₹25.50');
      expect(Money.format(30000, trimZeros: true), '₹300');
    });

    test('parses text to paise without floating point', () {
      expect(Money.parse('300'), 30000);
      expect(Money.parse('1,350.5'), 135050);
      expect(Money.parse('₹ 0.07'), 7);
      expect(Money.parse('10.005'), 1001); // third decimal rounds half up
      expect(Money.parse(''), isNull);
      expect(Money.parse('abc'), isNull);
      expect(Money.parse('-5'), isNull);
    });
  });

  group('Qty', () {
    test('format and parse milli units', () {
      expect(Qty.format(2500), '2.5');
      expect(Qty.format(10000), '10');
      expect(Qty.format(1), '0.001');
      expect(Qty.parse('2.5'), 2500);
      expect(Qty.parse('0.001'), 1);
      expect(Qty.parse('x'), isNull);
    });

    test('converts a unit quantity to base units', () {
      // 10 bags of 50 kg = 500 kg
      expect(Qty.toBase(10000, 50000), 500000);
      // 2.5 kg
      expect(Qty.toBase(2500, 1000), 2500);
    });
  });

  test('Indian financial year label', () {
    expect(Fmt.fy(DateTime(2026, 11, 7)), '2026-27');
    expect(Fmt.fy(DateTime(2027, 3, 31)), '2026-27');
    expect(Fmt.fy(DateTime(2027, 4, 1)), '2027-28');
  });
}
