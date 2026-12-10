import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/voice/nlp/devanagari.dart';
import 'package:nonentity/voice/nlp/numbers.dart';
import 'package:nonentity/voice/nlp/wer.dart';

void main() {
  group('phonetic keys match across Hindi and English spelling', () {
    final pairs = {
      'urea': 'यूरिया',
      'dap': 'डीएपी',
      'potash': 'पोटाश',
      'chawal': 'चावल',
    };
    pairs.forEach((latin, hindi) {
      test('$latin == $hindi', () {
        expect(Phonetics.key(latin), Phonetics.key(hindi));
      });
    });

    test('different products do not collide', () {
      expect(Phonetics.key('urea') == Phonetics.key('dap'), isFalse);
      expect(Phonetics.key('potash') == Phonetics.key('chawal'), isFalse);
    });
  });

  group('number words', () {
    List<String> t(String s) => s.split(' ').map(Deva.normalizeToken).toList();

    test('Devanagari', () {
      expect(Numbers.value(t('तीन सौ')), 300);
      expect(Numbers.value(t('तेरह सौ पचास')), 1350);
      expect(Numbers.value(t('दस')), 10);
      expect(Numbers.value(t('एक हज़ार पाँच सौ')), 1500);
      expect(Numbers.value(t('डेढ़ सौ')), 150);
    });

    test('Hinglish and English', () {
      expect(Numbers.value(t('teen sau')), 300);
      expect(Numbers.value(t('ek hazaar teen sau pachas')), 1350);
      expect(Numbers.value(t('pachas')), 50);
      expect(Numbers.value(t('two hundred')), 200);
      expect(Numbers.value(t('sadhe teen sau')), 350);
    });

    test('digits', () {
      expect(Numbers.value(['1350']), 1350);
      expect(Numbers.value(['2.5']), 2.5);
    });
  });

  group('word error rate', () {
    test('identical text is 0, one wrong word in four is 0.25', () {
      expect(Wer.rate('das bora urea becha', 'das bora urea becha'), 0);
      expect(Wer.rate('das bora urea becha', 'das bora dap becha'), 0.25);
    });

    test('counts deletions and insertions', () {
      expect(Wer.rate('a b c d', 'a b'), 0.5);
      expect(Wer.rate('a b', 'a b c d'), 1.0);
    });

    test('corpus WER weights by reference length', () {
      expect(Wer.corpus(['a b c d', 'a b'], ['a b c d', 'a x']), closeTo(1 / 6, 1e-9));
    });
  });
}
