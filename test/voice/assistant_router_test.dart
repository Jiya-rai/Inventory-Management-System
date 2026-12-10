import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/warehouse_repository.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/voice/nlp/assistant_action.dart';
import 'package:nonentity/voice/nlp/assistant_router.dart';
import 'package:nonentity/voice/nlp/vocabulary.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late VoiceVocabulary vocabulary;
  late String productId;
  late String supplierId;
  late String customerId;

  setUp(() async {
    db = memoryDb();
    productId = await addUrea(db);
    supplierId = await addSupplier(db, 'Sharma Traders');
    customerId = await addCustomer(db, 'Ramesh');
    vocabulary = await VoiceVocabulary.load(db);
  });

  tearDown(() => db.close());

  test('opens a supplier account by its exact saved name', () {
    final action = AssistantCommandRouter.parse('Sharma Traders ka account kholo', vocabulary);
    expect(action?.type, AssistantActionType.openParty);
    expect(action?.partyId, supplierId);
    expect(action?.partyKind, PartyKind.supplier);
  });

  test('answers product stock and product source questions', () {
    final stock = AssistantCommandRouter.parse('Urea kitna stock bacha hai', vocabulary);
    expect(stock?.type, AssistantActionType.productStock);
    expect(stock?.productId, productId);

    final source = AssistantCommandRouter.parse('Urea kis supplier se aaya', vocabulary);
    expect(source?.type, AssistantActionType.productSources);
    expect(source?.productId, productId);
  });

  test('product price questions open the product information result', () {
    final action = AssistantCommandRouter.parse('Urea ka rate kitna hai', vocabulary);
    expect(action?.type, AssistantActionType.productStock);
    expect(action?.productId, productId);
  });

  test('supplier purchase-history question is not mistaken for a new purchase', () {
    final action = AssistantCommandRouter.parse('Sharma Traders se kitna maal kharida', vocabulary);
    expect(action?.type, AssistantActionType.supplierPurchaseHistory);
    expect(action?.partyId, supplierId);
  });

  test('supplier payable questions are read-only, not payment drafts', () {
    final action = AssistantCommandRouter.parse('Sharma Traders ko kitna dena baaki hai', vocabulary);
    expect(action?.type, AssistantActionType.supplierBalance);
    expect(action?.partyId, supplierId);
  });

  test('customer receivable questions are read-only, not payment drafts', () {
    final action = AssistantCommandRouter.parse('Ramesh se kitna lena baaki hai', vocabulary);
    expect(action?.type, AssistantActionType.customerBalance);
    expect(action?.partyId, customerId);
  });

  test('payment creates an editable draft, not a direct write', () {
    final action = AssistantCommandRouter.parse('Sharma Traders ko 5000 rupaye diye UPI se', vocabulary);
    expect(action?.type, AssistantActionType.payment);
    expect(action?.partyId, supplierId);
    expect(action?.amountPaise, 500000);
    expect(action?.payMode, PayMode.upi);
  });

  test('new product and supplier commands open prefilled edit forms', () {
    final product = AssistantCommandRouter.parse('Naya product DAP add karo', vocabulary);
    expect(product?.type, AssistantActionType.createProduct);
    expect(product?.formName, 'DAP');

    final supplier = AssistantCommandRouter.parse('Naya supplier Mahesh Traders add karo', vocabulary);
    expect(supplier?.type, AssistantActionType.createParty);
    expect(supplier?.partyKind, PartyKind.supplier);
    expect(supplier?.formName, 'Mahesh Traders');
  });

  test('opening the payments register does not create a blank payment draft', () {
    final action = AssistantCommandRouter.parse('Payments ka page kholo', vocabulary);
    expect(action?.type, AssistantActionType.navigate);
    expect(action?.route, '/payments');
  });

  test('purchase entry voice command navigates to the purchase form', () {
    final action = AssistantCommandRouter.parse('Purchase entry kholo', vocabulary);
    expect(action?.type, AssistantActionType.navigate);
    expect(action?.route, '/txn/purchase');
  });

  test('editing a saved product opens the product edit form', () {
    final action = AssistantCommandRouter.parse('Product Urea edit karo', vocabulary);
    expect(action?.type, AssistantActionType.editProduct);
    expect(action?.productId, productId);
  });


  test('specific spoken queries take priority over generic open/navigation words', () {
    final stock = AssistantCommandRouter.parse('Urea ka stock dikhao', vocabulary);
    expect(stock?.type, AssistantActionType.productStock);

    final details = AssistantCommandRouter.parse('Urea ki details dikhao', vocabulary);
    expect(details?.type, AssistantActionType.openProduct);
    expect(details?.productId, productId);

    final supplierLots = AssistantCommandRouter.parse('Sharma Traders ka stock dikhao', vocabulary);
    expect(supplierLots?.type, AssistantActionType.supplierLots);
    expect(supplierLots?.partyId, supplierId);
  });

  test('today gross-profit question opens a read-only profit result', () {
    final action = AssistantCommandRouter.parse('Aaj ka munafa kitna hua?', vocabulary);
    expect(action?.type, AssistantActionType.profitSummary);
  });

  test('payment command variants create review actions, never a direct transaction', () {
    final action = AssistantCommandRouter.parse('Ramesh ne 1200 rupaye diye cash', vocabulary);
    expect(action?.type, AssistantActionType.payment);
    expect(action?.partyId, customerId);
    expect(action?.amountPaise, 120000);
  });


  test('expense commands create a categorized editable expense draft', () {
    final action = AssistantCommandRouter.parse('Shop ka rent 5000 rupaye diya cash', vocabulary);
    expect(action?.type, AssistantActionType.createExpense);
    expect(action?.amountPaise, 500000);
    expect(action?.expenseCategory, 'Rent');
  });

  test('simple spoken rent expense opens a review form', () {
    final action = AssistantCommandRouter.parse('rent 5000', vocabulary);
    expect(action?.type, AssistantActionType.createExpense);
    expect(action?.amountPaise, 500000);
    expect(action?.expenseCategory, 'Rent');
  });

  test('named godown stock query and active-location change are routed explicitly', () async {
    final id = await WarehouseRepository(db).create(name: 'Shop Store', aliases: 'shop, dukaan');
    final withGodown = await VoiceVocabulary.load(db);

    final stock = AssistantCommandRouter.parse('Shop Store ka stock dikhao', withGodown);
    expect(stock?.type, AssistantActionType.warehouseStock);
    expect(stock?.warehouseId, id);

    final activate = AssistantCommandRouter.parse('Shop Store ko active godown set karo', withGodown);
    expect(activate?.type, AssistantActionType.activateWarehouse);
    expect(activate?.warehouseId, id);

    final activateHindi = AssistantCommandRouter.parse('Shop Store ko active godown banao', withGodown);
    expect(activateHindi?.type, AssistantActionType.activateWarehouse);
    expect(activateHindi?.warehouseId, id);
  });

  test('spoken stock transfer resolves two saved godowns and product without saving', () async {
    final shopId = await WarehouseRepository(db).create(name: 'Shop Store', aliases: 'shop, dukaan');
    final withGodown = await VoiceVocabulary.load(db);
    final action = AssistantCommandRouter.parse(
      '2 bag Urea Main Godown se Shop Store bhejo', withGodown,
    );
    expect(action?.type, AssistantActionType.startStockTransfer);
    expect(action?.productId, productId);
    expect(action?.warehouseFromId, 'default-main-godown');
    expect(action?.warehouseToId, shopId);
  });

  test('godown create command opens a prefilled editable godown form', () {
    final action = AssistantCommandRouter.parse('Naya godown Shop Store banao', vocabulary);
    expect(action?.type, AssistantActionType.createWarehouse);
    expect(action?.formName, 'Shop Store');
  });

  test('same spoken name in supplier and customer lists is treated as ambiguous', () async {
    await addCustomer(db, 'Sharma Traders');
    final both = await VoiceVocabulary.load(db);
    final action = AssistantCommandRouter.parse('Sharma Traders ko 1000 rupaye diye', both);
    expect(action?.type, AssistantActionType.payment);
    expect(action?.partyId, isNull);
    expect(action?.partyKind, isNull);
  });
}
