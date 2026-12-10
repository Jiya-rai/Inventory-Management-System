import '../../domain/enums.dart';
import 'assistant_action.dart';
import '../../core/utils/qty.dart';
import 'command_parser.dart';
import 'devanagari.dart';
import 'numbers.dart';
import 'vocabulary.dart';

/// Deterministic offline intent router for navigation, read-only questions,
/// payment drafts and opening editable master-data forms. It deliberately does
/// not write to the database. Unhandled transaction sentences fall back to the
/// existing CommandParser, which also requires explicit confirmation.
class AssistantCommandRouter {
  const AssistantCommandRouter._();

  static AssistantAction? parse(String transcript, VoiceVocabulary vocab) {
    final tokens = _tokens(transcript);
    if (tokens.isEmpty) return null;
    final phrase = ' ${tokens.join(' ')} ';
    bool has(Iterable<String> words) => words.any((w) => _hasPhrase(phrase, w));

    final product = _matchProduct(phrase, vocab);
    final supplier = _matchParty(phrase, vocab.suppliers);
    final customer = _matchParty(phrase, vocab.customers);
    final ambiguousParty = supplier != null && customer != null;
    final edit = has(const ['edit', 'change', 'update', 'modify', 'badlo', 'badal', 'sudhar', 'बदलो', 'सुधारो', 'संपादित']);
    final open = has(const ['kholo', 'khol', 'open', 'dikhao', 'dikha', 'jao', 'show', 'देखो', 'खोलो', 'दिखाओ']);

    // Create master records by opening their normal editable forms. Nothing is
    // inserted until the user reviews the fields and taps Save.
    final isCreate = has(const ['add', 'create', 'new', 'naya', 'nayi', 'banao', 'jodo', 'जोड़ो', 'बनाओ', 'नया', 'नई']);
    if (isCreate && has(const ['supplier', 'suppliers', 'vendor', 'trader', 'व्यापारी', 'सप्लायर'])) {
      return AssistantAction(type: AssistantActionType.createParty, transcript: transcript,
        partyKind: PartyKind.supplier,
        formName: _cleanFormName(transcript, const {'supplier', 'suppliers', 'vendor', 'trader', 'व्यापारी', 'सप्लायर'}));
    }
    if (isCreate && has(const ['customer', 'ग्राहक', 'कस्टमर'])) {
      return AssistantAction(type: AssistantActionType.createParty, transcript: transcript,
        partyKind: PartyKind.customer,
        formName: _cleanFormName(transcript, const {'customer', 'ग्राहक', 'कस्टमर'}));
    }
    if (isCreate && has(const ['product', 'item', 'maal', 'प्रोडक्ट', 'सामान'])) {
      return AssistantAction(type: AssistantActionType.createProduct, transcript: transcript,
        formName: _cleanFormName(transcript, const {'product', 'item', 'maal', 'प्रोडक्ट', 'सामान'}));
    }

    // Existing master-data changes open the normal editable form. Speech never
    // silently overwrites a field.
    if (edit && product != null) {
      return AssistantAction(type: AssistantActionType.editProduct, transcript: transcript,
        productId: product.id, productName: product.name);
    }
    if (edit && !ambiguousParty && supplier != null) {
      return AssistantAction(type: AssistantActionType.editParty, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (edit && !ambiguousParty && customer != null) {
      return AssistantAction(type: AssistantActionType.editParty, transcript: transcript,
        partyId: customer.id, partyName: customer.name, partyKind: PartyKind.customer);
    }

    final expenseCategory = _expenseCategory(tokens);
    final expenseWords = has(const ['expense', 'expenses', 'kharcha', 'kharch', 'व्यय', 'खर्चा', 'खर्च', 'rent', 'kiraya', 'salary', 'bijli', 'electricity', 'transport', 'petrol', 'diesel', 'packaging', 'maintenance', 'repair', 'marketing', 'वेतन', 'किराया', 'बिजली']);
    final amountSpoken = _moneyAmount(tokens);
    final recordExpense = has(const ['add', 'record', 'save', 'note', 'jama', 'likho', 'entry', 'darj', 'kiya', 'hua', 'diya', 'diye', 'paid', 'pay', 'kharch hua', 'खर्च हुआ', 'लिखो', 'दर्ज', 'दिया', 'दिए']);
    if (expenseWords && amountSpoken != null && (recordExpense || expenseCategory != null)) {
      return AssistantAction(type: AssistantActionType.createExpense, transcript: transcript,
        amountPaise: amountSpoken, expenseCategory: expenseCategory ?? 'Other');
    }
    if (expenseWords && has(const ['today', 'aaj', 'आज', 'kitna', 'कितना', 'total', 'summary', 'batao', 'dikhao', 'खर्च'])) {
      return AssistantAction(type: AssistantActionType.expenseSummary, transcript: transcript);
    }
    if (has(const ['transfer stock', 'stock transfer', 'transfer maal', 'maal bhejo', 'maal bhej do', 'godown se', 'warehouse to', 'shift stock', 'stock shift', 'स्टॉक ट्रांसफर', 'माल भेजो']) ||
        (has(const ['transfer', 'shift', 'bhejo', 'bhej', 'भेजो', 'स्थानांतरण']) && product != null)) {
      final mentionedWarehouses = _mentionedWarehouses(phrase, vocab.warehouses);
      final parsedLine = CommandParser(vocab).parse(transcript);
      final qtyIsUncertain = parsedLine.uncertain.contains(DraftField.quantity);
      final productIsUncertain = parsedLine.uncertain.contains(DraftField.product);
      final qtyBase = qtyIsUncertain || parsedLine.qtyMilli == null || parsedLine.qtyMilli! <= 0
          ? null
          : Qty.toBase(parsedLine.qtyMilli!, parsedLine.unitFactorMilli);
      final parsedProductId = productIsUncertain ? product?.id : (parsedLine.productId ?? product?.id);
      final parsedProduct = vocab.productById(parsedProductId ?? '');
      final from = mentionedWarehouses.length >= 2 ? mentionedWarehouses[0] : null;
      final to = mentionedWarehouses.length >= 2 ? mentionedWarehouses[1] : null;
      return AssistantAction(type: AssistantActionType.startStockTransfer, transcript: transcript,
        productId: parsedProductId, productName: parsedProduct?.name ?? product?.name,
        warehouseFromId: from?.id, warehouseFromName: from?.name,
        warehouseToId: to?.id,
        // A single spoken godown name does not reveal whether it is the source
        // or destination. Keep the destination unselected for manual review.
        warehouseToName: to?.name ?? (mentionedWarehouses.length == 1 ? mentionedWarehouses.single.name : null),
        quantityBaseMilli: qtyBase);
    }
    final namedWarehouses = _mentionedWarehouses(phrase, vocab.warehouses);
    final asksActiveLocation = has(const ['active', 'activate', 'select', 'set as active', 'current godown', 'active godown', 'चालू गोदाम', 'सक्रिय']);
    if (isCreate && !asksActiveLocation && has(const ['godown', 'warehouse', 'गोदाम', 'गोडाउन'])) {
      return AssistantAction(type: AssistantActionType.createWarehouse, transcript: transcript,
        formName: _cleanFormName(transcript, const {'godown', 'warehouse', 'गोदाम', 'गोडाउन'}));
    }
    if (namedWarehouses.length == 1 && asksActiveLocation) {
      return AssistantAction(type: AssistantActionType.activateWarehouse, transcript: transcript,
        warehouseId: namedWarehouses.single.id, warehouseToName: namedWarehouses.single.name);
    }
    if (namedWarehouses.length == 1 && has(const ['stock', 'maal', 'inventory', 'quantity', 'kitna', 'bacha', 'कितना', 'बचा', 'माल'])) {
      return AssistantAction(type: AssistantActionType.warehouseStock, transcript: transcript,
        warehouseId: namedWarehouses.single.id, warehouseToName: namedWarehouses.single.name);
    }
    if (has(const ['godown', 'warehouse', 'godowns', 'warehouses', 'गोदाम', 'गोडाउन'])) {
      return AssistantAction(type: AssistantActionType.navigate, transcript: transcript, route: '/warehouses');
    }
    if (expenseWords && (open || has(const ['show', 'list', 'history', 'खोलो', 'दिखाओ']))) {
      return AssistantAction(type: AssistantActionType.navigate, transcript: transcript, route: '/expenses');
    }

    // Opening the payment register is navigation, not a payment instruction.
    // Without this guard, "payments dikhao" could open a blank payment draft.
    if (open && supplier == null && customer == null && _moneyAmount(tokens) == null &&
        has(const ['payment', 'payments', 'payment history', 'भुगतान'])) {
      return AssistantAction(type: AssistantActionType.navigate, transcript: transcript, route: '/payments');
    }
    if (open && !ambiguousParty && supplier != null && _moneyAmount(tokens) == null &&
        has(const ['payment history', 'payments', 'payment', 'ledger', 'khata', 'हिसाब'])) {
      return AssistantAction(type: AssistantActionType.openParty, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (open && !ambiguousParty && customer != null && _moneyAmount(tokens) == null &&
        has(const ['payment history', 'payments', 'payment', 'ledger', 'khata', 'हिसाब'])) {
      return AssistantAction(type: AssistantActionType.openParty, transcript: transcript,
        partyId: customer.id, partyName: customer.name, partyKind: PartyKind.customer);
    }

    // Interrogative balance questions must win over payment verbs such as
    // 'dena/dene'. Without this guard, 'kitna dena hai?' could open a payment
    // form instead of showing the supplier's payable balance.
    final explicitBalanceWord = has(const [
      'balance', 'baaki', 'payable', 'receivable', 'udhar', 'hisaab',
      'खाता', 'बाकी', 'उधार',
    ]);
    final amountQuestion = has(const ['kitna', 'kitne', 'kitni', 'कितना', 'कितने', 'कितनी']);
    final asksPayableOrReceivable = amountQuestion && has(const [
      'dena', 'dene', 'lena', 'lene', 'due', 'payable', 'receivable',
      'देना', 'लेना',
    ]);
    final asksBalance = explicitBalanceWord || asksPayableOrReceivable;
    if (asksBalance && !ambiguousParty && supplier != null) {
      return AssistantAction(type: AssistantActionType.supplierBalance, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (asksBalance && !ambiguousParty && customer != null) {
      return AssistantAction(type: AssistantActionType.customerBalance, transcript: transcript,
        partyId: customer.id, partyName: customer.name, partyKind: PartyKind.customer);
    }

    // Standalone money transfer. Never intercept sale/purchase bills or returns.
    final isBillCommand = has(const [
      'becha', 'bechi', 'बेचा', 'बेची', 'kharida', 'kharidi', 'खरीदा', 'खरीदी',
      'purchase', 'sale', 'bill', 'invoice', 'return', 'wapas', 'वापस', 'stock adjustment'
    ]);
    final isPaymentCommand = !isBillCommand && has(const [
      'payment', 'pay', 'paid', 'diya', 'diye', 'di', 'de diya', 'jama', 'receive',
      'received', 'receive', 'mila', 'mili', 'liya', 'liye', 'lia', 'bheja', 'bheje', 'bhej do', 'de do', 'dena', 'dene', 'paid', 'pay karo', 'jama karwa', 'prapt', 'भुगतान', 'दिए', 'दिया', 'जमा', 'मिले', 'लिए'
    ]);
    if (isPaymentCommand) {
      final party = ambiguousParty ? null : (supplier ?? customer);
      final kind = party?.kind ?? (has(const ['supplier', 'vendor', 'trader', 'ko diya', 'सप्लायर'])
          ? PartyKind.supplier
          : has(const ['customer', 'grahak', 'ग्राहक'])
              ? PartyKind.customer
              : null);
      return AssistantAction(type: AssistantActionType.payment, transcript: transcript,
        partyKind: kind, partyId: party?.id, partyName: party?.name,
        amountPaise: _moneyAmount(tokens),
        payMode: has(const ['upi', 'यूपीआई']) ? PayMode.upi
          : has(const ['bank', 'बैंक', 'transfer']) ? PayMode.bank
          : has(const ['card', 'कार्ड']) ? PayMode.card : PayMode.cash);
    }

    // Direct entity open commands.
    if (open && product != null && (
        has(const ['product', 'item', 'detail', 'details', 'प्रोडक्ट']) ||
        !has(const ['stock', 'quantity', 'available', 'supplier', 'source', 'kis se', 'kahan se', 'kitna', 'कितना', 'बचा']))) {
      return AssistantAction(type: AssistantActionType.openProduct, transcript: transcript,
        productId: product.id, productName: product.name);
    }
    if (open && !ambiguousParty && supplier != null && has(const ['account', 'khata', 'ledger', 'supplier', 'हिसाब', 'खाता'])) {
      return AssistantAction(type: AssistantActionType.openParty, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (open && !ambiguousParty && customer != null && has(const ['account', 'khata', 'ledger', 'customer', 'हिसाब', 'खाता'])) {
      return AssistantAction(type: AssistantActionType.openParty, transcript: transcript,
        partyId: customer.id, partyName: customer.name, partyKind: PartyKind.customer);
    }

    // Read-only questions.
    if (has(const ['expiry', 'expire', 'expiring', 'expired', 'समाप्त', 'एक्सपायरी', 'मियाद'])) {
      return AssistantAction(type: AssistantActionType.expiryAlerts, transcript: transcript);
    }
    if (has(const ['low stock', 'kam stock', 'कम स्टॉक', 'stock kam', 'khatam hone'])) {
      return AssistantAction(type: AssistantActionType.lowStock, transcript: transcript);
    }
    if (has(const ['profit', 'munafa', 'मुनाफा', 'लाभ']) &&
        (has(const ['aaj', 'today', 'आज', 'kitna', 'कितना', 'batao', 'dikhao', 'रहा']))) {
      return AssistantAction(type: AssistantActionType.profitSummary, transcript: transcript);
    }
    if (has(const ['aaj', 'today', 'आज']) && has(const ['sale', 'sales', 'bikri', 'बिक्री', 'कुल बिक्री'])) {
      return AssistantAction(type: AssistantActionType.salesSummary, transcript: transcript);
    }
    if (has(const ['aaj', 'today', 'आज']) && has(const ['purchase', 'purchases', 'kharidi', 'खरीद'])) {
      return AssistantAction(type: AssistantActionType.purchaseSummary, transcript: transcript);
    }
    if (!ambiguousParty && supplier != null && has(const ['kharida', 'kharidi', 'purchase history', 'purchases', 'kitna maal kharida', 'maal aaya', 'supply kiya', 'supplied', 'received goods', 'कितना खरीदा', 'खरीद इतिहास', 'माल आया'])) {
      return AssistantAction(type: AssistantActionType.supplierPurchaseHistory, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (!ambiguousParty && supplier != null && has(const ['kitna dena', 'kitne dene', 'dene', 'dena', 'payable', 'balance', 'baaki', 'paise baaki', 'pay karna', 'बाकी', 'देना', 'हिसाब'])) {
      return AssistantAction(type: AssistantActionType.supplierBalance, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (!ambiguousParty && customer != null && has(const ['kitna lena', 'kitne lene', 'lene', 'lena', 'receivable', 'balance', 'baaki', 'paise lene', 'udhar', 'उधार', 'बाकी', 'लेना'])) {
      return AssistantAction(type: AssistantActionType.customerBalance, transcript: transcript,
        partyId: customer.id, partyName: customer.name, partyKind: PartyKind.customer);
    }
    if (!ambiguousParty && supplier != null && has(const ['stock', 'maal', 'product', 'samaan', 'kitna bacha', 'कितना बचा', 'कौनसा माल'])) {
      return AssistantAction(type: AssistantActionType.supplierLots, transcript: transcript,
        partyId: supplier.id, partyName: supplier.name, partyKind: PartyKind.supplier);
    }
    if (product != null && has(const ['supplier', 'source', 'kis se', 'kahan se', 'किससे', 'किस से'])) {
      return AssistantAction(type: AssistantActionType.productSources, transcript: transcript,
        productId: product.id, productName: product.name);
    }
    if (product != null && has(const ['price', 'rate', 'daam', 'dam', 'keemat', 'bhav', 'भाव', 'दाम', 'कीमत', 'रेट'])) {
      return AssistantAction(type: AssistantActionType.productStock, transcript: transcript,
        productId: product.id, productName: product.name);
    }
    if (product != null && has(const ['stock', 'kitna bacha', 'kitna hai', 'available', 'quantity', 'bacha', 'बचा', 'कितना है', 'मौजूद'])) {
      return AssistantAction(type: AssistantActionType.productStock, transcript: transcript,
        productId: product.id, productName: product.name);
    }

    // Generic navigation is deliberately last so a query such as
    // "Urea ka stock dikhao" returns stock rather than opening the inventory tab.
    if (open || has(const ['page', 'screen', 'tab', 'entry', 'form'])) {
      final route = _navigationRoute(phrase);
      if (route != null) return AssistantAction(type: AssistantActionType.navigate, transcript: transcript, route: route);
    }

    return null;
  }
  static String? _expenseCategory(List<String> tokens) {
    final set = tokens.toSet();
    bool hasAny(List<String> words) => words.any(set.contains);
    if (hasAny(['rent', 'kiraya', 'किराया'])) return 'Rent';
    if (hasAny(['salary', 'wages', 'vetan', 'वेतन', 'तनख्वाह'])) return 'Salary';
    if (hasAny(['electricity', 'bijli', 'light', 'बिजली'])) return 'Electricity';
    if (hasAny(['transport', 'petrol', 'diesel', 'freight', 'परिवहन'])) return 'Transport';
    if (hasAny(['packaging', 'packing', 'पैकिंग'])) return 'Packaging';
    if (hasAny(['maintenance', 'repair', 'मरम्मत'])) return 'Maintenance';
    if (hasAny(['food', 'meal', 'खाना'])) return 'Food';
    if (hasAny(['marketing', 'advertising', 'ads', 'विज्ञापन'])) return 'Marketing';
    return null;
  }

  static List<VocabWarehouse> _mentionedWarehouses(
    String phrase, List<VocabWarehouse> warehouses,
  ) {
    final found = <({int index, VocabWarehouse warehouse, int length})>[];
    const genericLocationAliases = {
      'godown', 'godowns', 'warehouse', 'warehouses', 'stockroom',
      'storage', 'गोदाम', 'गोडाउन',
    };
    for (final warehouse in warehouses) {
      var bestIndex = -1;
      var bestLength = 0;
      for (final alias in [warehouse.name, ...warehouse.aliases]) {
        final normalized = _tokens(alias).join(' ');
        // Generic nouns describe a location; they must not match a specific
        // warehouse merely because the command contains the word "godown".
        // Otherwise "Shop Store ko active godown set karo" also matches the
        // default Main Godown alias "godown" and becomes ambiguous.
        if (normalized.isEmpty || genericLocationAliases.contains(normalized)) continue;
        final index = phrase.indexOf(' $normalized ');
        if (index >= 0 && normalized.length > bestLength) {
          bestIndex = index;
          bestLength = normalized.length;
        }
      }
      if (bestIndex >= 0) found.add((index: bestIndex, warehouse: warehouse, length: bestLength));
    }
    found.sort((a, b) => a.index.compareTo(b.index));
    final unique = <({int index, int length, VocabWarehouse warehouse})>[];
    for (final match in found) {
      if (unique.every((w) => w.warehouse.id != match.warehouse.id)) {
        unique.add((index: match.index, length: match.length, warehouse: match.warehouse));
      }
    }
    if (unique.length >= 2) {
      final first = unique[0];
      final second = unique[1];
      final overlaps = second.index < first.index + first.length;
      if (overlaps) return const [];
    }
    return unique.take(2).map((e) => e.warehouse).toList();
  }

  static List<String> _tokens(String text) => Deva.normalize(text)
      .replaceAll(RegExp(r'[.,!?;:()\[\]{}"“”।]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  static bool _hasPhrase(String padded, String phrase) {
    final p = _tokens(phrase).join(' ');
    return p.isNotEmpty && padded.contains(' $p ');
  }

  static VocabProduct? _matchProduct(String phrase, VoiceVocabulary vocab) {
    VocabProduct? best;
    var bestLen = 0;
    var tied = false;
    for (final p in vocab.products) {
      final aliases = [p.name, ...p.aliases];
      for (final alias in aliases) {
        final a = _tokens(alias).join(' ');
        if (a.isEmpty || !phrase.contains(' $a ')) continue;
        final len = a.length;
        if (len > bestLen) {
          best = p;
          bestLen = len;
          tied = false;
        } else if (len == bestLen && best?.id != p.id) {
          tied = true;
        }
      }
    }
    return tied ? null : best;
  }

  static VocabParty? _matchParty(String phrase, List<VocabParty> parties) {
    VocabParty? best;
    var bestLen = 0;
    var tied = false;
    for (final p in parties) {
      for (final alias in [p.name, ...p.aliases]) {
        final a = _tokens(alias).join(' ');
        if (a.isEmpty || !phrase.contains(' $a ')) continue;
        if (a.length > bestLen) {
          best = p;
          bestLen = a.length;
          tied = false;
        } else if (a.length == bestLen && best?.id != p.id) {
          tied = true;
        }
      }
    }
    return tied ? null : best;
  }

  static int? _moneyAmount(List<String> tokens) {
    var best = 0.0;
    for (var i = 0; i < tokens.length;) {
      if (!Numbers.isDigits(tokens[i]) && !Numbers.isNumberWord(tokens[i])) {
        i++;
        continue;
      }
      final start = i;
      var end = i;
      while (end + 1 < tokens.length &&
          (Numbers.isDigits(tokens[end + 1]) || Numbers.isNumberWord(tokens[end + 1]))) {
        end++;
      }
      final value = Numbers.value(tokens.sublist(start, end + 1));
      if (value != null && value > best) best = value;
      i = end + 1;
    }
    if (best <= 0) return null;
    return (best * 100).round();
  }

  static String? _navigationRoute(String phrase) {
    bool has(Iterable<String> words) => words.any((w) => _hasPhrase(phrase, w));
    if (has(const ['purchase return', 'purchase-return', 'supplier return', 'माल वापस'])) return '/txn/purchaseReturn';
    if (has(const ['sale return', 'sales return', 'customer return'])) return '/txn/saleReturn';
    if (has(const ['opening stock', 'initial stock', 'शुरुआती स्टॉक'])) return '/txn/opening';
    if (has(const ['damage stock', 'damaged stock', 'damage', 'नुकसान'])) return '/txn/damage';
    if (has(const ['expired stock', 'write off expired', 'expiry writeoff'])) return '/txn/expired';
    if (has(const ['stock in', 'adjust stock in', 'adjustment in', 'stock add'])) return '/txn/adjustIn';
    if (has(const ['stock out', 'adjust stock out', 'adjustment out', 'stock reduce'])) return '/txn/adjustOut';
    if (has(const ['purchase entry', 'new purchase', 'purchase', 'purchases', 'खरीद'])) return '/txn/purchase';
    if (has(const ['sale entry', 'new sale', 'billing', 'bill', 'sale', 'बिलिंग'])) return '/billing';
    if (has(const ['home', 'dashboard', 'ghar', 'होम'])) return '/home';
    if (has(const ['inventory', 'stock', 'my stock', 'products', 'माल'])) return '/inventory';
    if (has(const ['supplier', 'suppliers', 'vendor', 'व्यापारी', 'सप्लायर'])) return '/suppliers';
    if (has(const ['customer', 'customers', 'ग्राहक', 'कस्टमर'])) return '/parties/customer';
    if (has(const ['reports', 'report', 'रिपोर्ट'])) return '/reports';
    if (has(const ['payments', 'payment', 'भुगतान'])) return '/payments';
    if (has(const ['alerts', 'expiry', 'एक्सपायरी'])) return '/alerts';
    if (has(const ['settings', 'सेटिंग'])) return '/settings';
    if (has(const ['backup', 'restore', 'बैकअप'])) return '/backup';
    if (has(const ['ledger', 'stock movement', 'लेजर'])) return '/ledger';
    if (has(const ['voice names', 'vocabulary', 'aliases', 'आवाज के नाम'])) return '/vocabulary';
    if (has(const ['expenses', 'expense', 'kharcha', 'खर्च', 'व्यय'])) return '/expenses';
    if (has(const ['godown', 'warehouse', 'गोदाम', 'गोडाउन'])) return '/warehouses';
    if (has(const ['transfer stock', 'stock transfer', 'maal bhejo', 'स्टॉक ट्रांसफर'])) return '/warehouse-transfer';
    return null;
  }
  static String _cleanFormName(String transcript, Set<String> entityWords) {
    const removable = {
      'add', 'create', 'new', 'naya', 'nayi', 'banao', 'jodo', 'karo', 'kar', 'do',
      'please', 'a', 'an', 'the', 'mujhe', 'de',
      'मुझे', 'नया', 'नई', 'बनाओ', 'जोड़ो', 'करो', 'दे',
    };
    final rawTokens = transcript
        .replaceAll(RegExp(r'[.,!?;:()\[\]{}"“”।]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.trim().isNotEmpty);
    final out = rawTokens.where((raw) {
      final normalized = Deva.normalize(raw.trim());
      return !entityWords.contains(normalized) && !removable.contains(normalized);
    }).toList();
    return out.join(' ').trim();
  }
}
