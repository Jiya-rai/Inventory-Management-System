import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/domain/models.dart';
import 'package:nonentity/voice/nlp/vocabulary.dart';

List<UnitOption> _bagKg({int bag = 50}) => [
      UnitOption(name: 'Bag', factorMilli: bag * 1000, salePricePaise: 30000, costPricePaise: 26600, isDefault: true),
      const UnitOption(name: 'kg', factorMilli: 1000, salePricePaise: 600, costPricePaise: 532),
    ];

VocabProduct _p(String id, String name, List<String> aliases, {List<UnitOption>? units}) =>
    VocabProduct(id: id, name: name, baseUnit: 'kg', aliases: aliases, units: units ?? _bagKg());

/// A small shop: five fertilizer / grocery products, three customers, one supplier.
VoiceVocabulary shopVocabulary() => VoiceVocabulary(
      [
        _p('urea', 'Urea', ['यूरिया', 'yuriya']),
        _p('dap', 'DAP', ['डीएपी']),
        _p('potash', 'Potash', ['पोटाश', 'mop']),
        _p('chawal', 'Chawal', ['चावल', 'rice'], units: [
          const UnitOption(name: 'kg', factorMilli: 1000, salePricePaise: 4500, costPricePaise: 4000, isDefault: true),
          const UnitOption(name: 'Bag', factorMilli: 25000, salePricePaise: 112500, costPricePaise: 100000),
        ]),
        _p('cheeni', 'Cheeni', ['चीनी', 'sugar'], units: [
          const UnitOption(name: 'kg', factorMilli: 1000, salePricePaise: 4200, costPricePaise: 3800, isDefault: true),
        ]),
      ],
      [
        VocabParty(id: 'ramesh', name: 'Ramesh', kind: PartyKind.customer, aliases: ['रमेश']),
        VocabParty(id: 'suresh', name: 'Suresh', kind: PartyKind.customer, aliases: ['सुरेश']),
        VocabParty(id: 'geeta', name: 'Geeta Devi', kind: PartyKind.customer, aliases: ['गीता']),
      ],
      [
        VocabParty(id: 'sharma', name: 'Sharma Traders', kind: PartyKind.supplier, aliases: ['शर्मा ट्रेडर्स']),
      ],
    );

/// [base] plus one more product (used to test ambiguous names).
VoiceVocabulary shopVocabularyWith(VoiceVocabulary base, String id, String name, List<String> aliases) =>
    VoiceVocabulary(
      [...base.products, _p(id, name, aliases)],
      base.customers,
      base.suppliers,
    );
