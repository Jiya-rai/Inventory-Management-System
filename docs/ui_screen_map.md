# UI screen map — simplified mobile navigation

Persistent bottom navigation: **Home | Billing | Stock | Suppliers | More**. A compact microphone action is shown above the dock on the non-billing main tabs; Billing keeps its fixed total/confirm bar unobstructed and offers the voice-entry action inside the screen. Reports are opened from More or Home.

| Screen | Route | File |
|---|---|---|
| Splash + onboarding (language, shop, type, GST, optional PIN) | /splash, /onboarding | features/onboarding |
| PIN lock | - | features/lock |
| Home dashboard (today's sales, cash/UPI, quick actions, balances, stock alerts, recent activity) | /home | features/dashboard |
| Billing / POS (search, scan, cart, discount, payment modes, credit and partial payment) | /billing | features/txn/txn_entry_screen |
| Voice entry and transcript review | /voice | features/voice/voice_screen |
| Transaction confirmation | /confirm | features/txn/txn_entry_screen |
| Receipt / print / PDF / share | /receipt/:id | features/txn/receipt_screen |
| Inventory list (search, low/out filters, local product thumbnails) | /inventory | features/inventory |
| Product details (overview, batches, stock ledger) | /product/:id | features/inventory |
| Add/edit product (compact photo, visible voice aliases, units/prices, optional barcode, GST, low-stock and opening-stock sections) | /product/new, /product/:id/edit | features/inventory |
| Stock ledger | /ledger | features/inventory |
| Supplier list (primary bottom tab) | /suppliers | features/parties |
| Customers | /parties/customer | features/parties |
| Customer / supplier ledger and receive/pay action | /party/:kind/:id | features/parties |
| Supplier-wise current lots | /supplier/:id/stock | features/parties |
| Supplier purchase history | /voice/answer (supplier purchase history action) | features/voice |
| Payments (money in / money out) | /payments | features/parties |
| Sales / purchase / gross-profit reports (date ranges, chart, Excel export) | /reports | features/reports |
| Backup & restore | /backup | features/settings |
| Settings (shop, language, GST, negative stock, paper, PIN, voice, audio retention) | /settings | features/settings |
| Purchase entry, sales return, purchase return | /txn/:type | features/txn |
| Stock adjustments, damage, expired, opening stock | /txn/:type | features/txn |
| Alerts (low stock, expiring, expired) | /alerts | features/inventory |
| Voice vocabulary + sentence tester | /vocabulary | features/voice |
| Barcode scanner | /scan | features/scan |

## UX decisions

- Suppliers is a primary tab because supplier purchases, balances and remaining supplier lots are core daily workflows.
- The Home screen prioritizes today's sales, the four common actions, money to collect/pay, stock alerts and recent activity. The long chart/metrics stack was removed from the first screen; detailed analysis remains in Reports.
- The microphone is compact and consistently placed above the dock. On the Billing tab it is hidden so it cannot cover the fixed bill-total/confirm bar; voice billing is available within Billing and from Home.
- Stock rows show saved local photos when present and a neutral product icon when no photo exists.
- Purple AI-style gradients were removed in favor of a restrained white/navy/blue/teal business UI.
