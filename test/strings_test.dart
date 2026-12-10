import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/core/l10n/app_strings.dart';
import 'package:nonentity/domain/enums.dart';

void main() {
  test('every English string also exists in Hindi', () {
    final missing = AppStrings.englishKeys.difference(AppStrings.hindiKeys);
    expect(missing, isEmpty, reason: 'missing Hindi: $missing');
  });

  test('every transaction type and payment mode has a label', () {
    final s = AppStrings('en');
    for (final t in TxnType.values) {
      expect(s(t.labelKey), isNot(t.labelKey), reason: t.labelKey);
    }
    for (final m in PayMode.values) {
      expect(s(m.labelKey), isNot(m.labelKey), reason: m.labelKey);
    }
  });

  test('Hindi lookup falls back to English, then to the key', () {
    expect(AppStrings('hi')('save_bill'), 'बिल सेव करें');
    expect(AppStrings('en')('save_bill'), 'Save bill');
    expect(AppStrings('hi')('no_such_key'), 'no_such_key');
  });
}
