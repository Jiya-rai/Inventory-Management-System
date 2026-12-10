# Transaction rules (implemented in `lib/application/transaction_engine.dart`)

`TransactionEngine.post` runs in ONE SQLite transaction. If anything fails, nothing is written (not even the invoice number).

## Steps
1. **Idempotency**: if a transaction with the same UUID exists, return it (`duplicate = true`), write nothing.
2. **Validate**: at least one line; qty > 0; rate >= 0, and > 0 for money types; discount <= subtotal; party kind matches the type
   (sale/sale return -> customer, purchase/purchase return -> supplier, others -> none); product exists and is active.
3. **Amounts** (`TxnMath`): line gross = qty x rate rounded half-up to paise; discount shared across lines proportionally (remainder to the last line);
   GST per line (included in price or added on top, per setting; zero when GST is off).
4. **Payments** (money types): each amount > 0; total paid <= bill total; if paid < total a party is REQUIRED (the rest is credit/udhar or payable).
5. **Invoice number**: `PREFIX-FY-00001` (INV, PUR, SRN, PRN, ADI, ADO, DMG, EXP, OPN), counter per prefix per Indian financial year.
6. **Insert** transaction, items, stock movements, payments, audit log.

## Stock movements
| Type | Effect | Batch handling |
|---|---|---|
| SALE | out | FEFO: earliest non-expired expiry first; FIFO by received date is the tie-breaker and the fallback for batches without expiry |
| PURCHASE, OPENING | in | new batch (batch no., expiry, cost = line amount) |
| SALE_RETURN | in | restores the exact original batch sold to that customer; quantity is capped by the still-returnable sold quantity |
| ADJUST_IN | in | new batch at the product's weighted-average purchase cost |
| PURCHASE_RETURN | out | only stock from the selected supplier's original purchase lots; the UI requires an exact lot when more than one exists |
| DAMAGE | out | FIFO across batches, including expired stock |
| ADJUST_OUT | out | FIFO, non-expired |
| EXPIRED | out | only expired batches |

Quantity in base units = qty x unit factor (integer arithmetic). Selling 2.5 kg from a 50 kg bag batch takes 2.5 kg.

## Negative stock
Refused (`INSUFFICIENT_STOCK`) unless the owner turns on "Allow selling more than stock". Then the shortfall is a ledger row without batch and zero cost, tagged `NEGATIVE_STOCK`.
If only expired stock remains: `ONLY_EXPIRED_STOCK`.

## Money
- Sale: payments IN. Purchase: payments OUT. Sale return: refund = payments OUT. Purchase return: refund = payments IN.
- Standalone payments (clearing old udhar) are `postPayment` rows with no bill.
- Overpayment is refused.

## Immutability
Completed rows cannot be updated or deleted (triggers). A mistake is fixed with a return / adjustment entry.

## Voice
The engine does not know about voice. Voice only fills a draft; the same `post` is called after explicit confirmation, with `source = VOICE` and the transcript saved.
