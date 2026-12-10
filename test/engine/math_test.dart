import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';

void main() {
  test('line gross rounds half up on integer paise', () {
    expect(TxnMath.gross(10000, 30000), 300000); // 10 x 300.00
    expect(TxnMath.gross(2500, 599), 1498); // 2.5 x 5.99 = 14.975 -> 14.98
  });

  test('GST inclusive: tax is carved out of the price', () {
    final t = TxnMath.compute(
      lines: const [MathLine(1000, 10500, 500)], // 1 unit at 105.00 incl. 5% GST
      discountPaise: 0,
      pricesIncludeGst: true,
      gstEnabled: true,
    );
    expect(t.total, 10500);
    expect(t.tax, 500);
  });

  test('GST exclusive: tax is added on top', () {
    final t = TxnMath.compute(
      lines: const [MathLine(1000, 10000, 1800)],
      discountPaise: 0,
      pricesIncludeGst: false,
      gstEnabled: true,
    );
    expect(t.total, 11800);
    expect(t.tax, 1800);
  });

  test('GST disabled in settings means no tax at all', () {
    final t = TxnMath.compute(
      lines: const [MathLine(1000, 10000, 1800)],
      discountPaise: 0,
      pricesIncludeGst: false,
      gstEnabled: false,
    );
    expect(t.total, 10000);
    expect(t.tax, 0);
  });

  test('discount is shared across lines and the total adds up exactly', () {
    final t = TxnMath.compute(
      lines: const [MathLine(1000, 10000, 0), MathLine(1000, 20000, 0), MathLine(1000, 5000, 0)],
      discountPaise: 1001,
      pricesIncludeGst: true,
      gstEnabled: false,
    );
    expect(t.subtotal, 35000);
    expect(t.discount, 1001);
    expect(t.lines.fold<int>(0, (a, l) => a + l.discount), 1001);
    expect(t.total, 35000 - 1001);
  });
}
