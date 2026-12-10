import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/features/txn/cart_controller.dart';
import 'package:nonentity/voice/nlp/voice_draft.dart';

void main() {
  test('changing an undecided voice draft to a mismatched party type clears the account', () {
    final cart = CartController();
    addTearDown(cart.dispose);
    final draft = VoiceDraft(transcript: 'Sharma Traders se 2 bag Urea kharida');
    draft.partyId = 'supplier-id';
    draft.partyKind = PartyKind.supplier;
    draft.spokenPartyName = 'Sharma Traders';
    cart.loadDraft(draft);

    expect(cart.partyId, 'supplier-id');
    cart.setType(TxnType.sale);
    expect(cart.partyId, isNull);
    expect(cart.partyName, isNull);
    expect(cart.partyKind, isNull);
  });

  test('changing party type keeps only candidate suggestions of the correct kind', () {
    final cart = CartController();
    addTearDown(cart.dispose);
    final draft = VoiceDraft(transcript: 'Sharma Traders');
    draft.partyId = 'supplier-id';
    draft.partyKind = PartyKind.supplier;
    draft.spokenPartyName = 'Sharma Traders';
    draft.partySuggestions = [
      const Suggestion('supplier-id', 'Sharma Traders', 0.91, partyKind: PartyKind.supplier),
      const Suggestion('customer-id', 'Sharma Traders', 0.88, partyKind: PartyKind.customer),
    ];
    cart.loadDraft(draft);

    cart.setType(TxnType.sale);
    expect(cart.partyId, isNull);
    expect(cart.partySuggestions.map((s) => s.id), ['customer-id']);
  });

  test('choosing the matching transaction type preserves the voice matched party', () {
    final cart = CartController();
    addTearDown(cart.dispose);
    final draft = VoiceDraft(transcript: 'Sharma Traders se 2 bag Urea kharida');
    draft.partyId = 'supplier-id';
    draft.partyKind = PartyKind.supplier;
    draft.spokenPartyName = 'Sharma Traders';
    cart.loadDraft(draft);

    cart.setType(TxnType.purchase);
    expect(cart.partyId, 'supplier-id');
    expect(cart.partyKind, PartyKind.supplier);
  });
}
