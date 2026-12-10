# Implementation roadmap (and where each phase stands)

| Phase | Scope | State in this zip |
|---|---|---|
| 1 | Flutter setup, design system, navigation, local database | Written (not compiled): theme, GoRouter shell, Drift schema + triggers + migrations scaffold |
| 2 | Products, inventory, stock ledger | Written: product CRUD, units, batches, ledger views, alerts |
| 3 | Billing, payments, receipts | Written: one entry screen for all transaction types, payments, PDF/thermal receipts |
| 4 | Offline voice AI + transaction parser | Cactus 4.1.0 JNI bridge, Shruti provider, Hindi/Hinglish intent router, multi-product draft parser and review/confirm flow are written. **Real-phone transcription and shop-noise validation still required** |
| 5 | Reports, backup/restore, security | Written: reports + Excel, encrypted backup/restore, PIN lock |
| 6 | Performance + production testing | **Open**: run `flutter analyze` + tests after the latest patch, then validate every workflow and measure voice latency/RAM/battery on the phone (see docs/voice_benchmark.md) |

## Next steps, in order
1. `flutter analyze`, fix compile errors; `flutter test` (Linux/Mac) or run on device.
2. Download Cactus/Shruti with the setup script, build the ARM64 app and test five voice commands in the shop.
3. Test multi-item sale/purchase/return commands, record 200+ real commands, measure WER and parser accuracy, extend the vocabulary.
4. Measure latency / RAM / battery on your real phones.
5. Add what was left out if you need it: SQLCipher database encryption, Google Drive backup, Bluetooth ESC/POS, local notifications.
