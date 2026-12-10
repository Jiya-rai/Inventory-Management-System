# Offline voice architecture

## Pipeline

`Microphone → Android AudioRecord (mono 16 kHz PCM16) → Float32 PCM → Cactus 4.1.0 / Shruti Hindi → transcript → local command parser → editable draft → explicit user confirmation → transaction engine`

## Privacy and lifecycle

- Inference is intended to run entirely on-device.
- No online speech endpoint, API key, network permission or audio upload is part of this integration.
- Microphone permission is requested only after the user starts voice entry.
- Recording is foreground-only, limited to 30 seconds and stopped when the app leaves the foreground.
- The engine and model load once per process on a worker thread.
- Audio remains in memory and is wiped from the mutable capture buffer after inference samples are copied. Optional WAV retention is off by default and controlled by Settings.
- The Cactus process-global model has no unload API; replacement requires an app restart.

## Transaction safety

Speech recognition has no database write capability. ASR text is passed to the local Hindi/Hinglish parser, resolved against known supplier/customer/product vocabulary, shown as a draft and only persisted after an explicit confirmation in the transaction UI.

## Command coverage and confirmation UI

The local router handles app navigation, opening/editing product and customer/supplier forms, product stock and supplier/customer account questions, supplier purchase/lot history, product purchase sources, expiry/low-stock alerts and daily sale/purchase/profit summaries. Standalone customer receipts and supplier payments open an editable payment draft. Expense phrases open a prefilled expense draft; transfer phrases open a batch-specific transfer form; named godown stock questions are read-only; changing active godown opens a separate confirmation prompt.

Transaction speech is parsed into one or more line drafts. Each line retains its own product match, quantity, spoken unit and amount/rate. The confirmation screen loads a locally stored product photo where one exists, shows a neutral placeholder when it does not, exposes line editing and totals/payment controls, and requires a separate final save tap. Unknown products, ambiguous units/rates, missing party names and uncertain matches stay visible for correction.

Sale-return drafts require the original customer and original sold batch. Purchase-return drafts require the original supplier and purchase batch. Both are revalidated in the transaction engine before stock or ledger writes.

## Known limitations

- Accuracy can fall with shop noise, rare product names, accented speech and spoken numbers. Users must review the transcript and draft.
- The app's microphone and Cactus Android integration still requires compilation and testing on a physical ARM64 phone. The upstream authors report testing their sherpa-onnx sample on Android, but not a complete Cactus C-library Android app.
- Speech benchmarking and transaction parser accuracy are separate measurements. A good transcript does not guarantee the correct financial interpretation. Benchmark logs contain metrics only; recognized text is not copied into the benchmark CSV.

## Spoken command examples

### Transaction drafts (always review and confirm)

- `Ramesh ko 2 bag Urea 300 rupaye bag aur 3 kg DAP 50 rupaye kg becha` — one multi-line sale draft; each line keeps its own unit and rate.
- `Sharma Traders se 10 bag Urea 270 rupaye bag aur 5 bag DAP 50 rupaye bag kharida` — multi-line purchase draft.
- `Ramesh se 1 bag Urea wapas aaya` — sale-return draft; choose the original customer sale lot in the preview.
- `Sharma Traders ko 1 bag Urea wapas bheja` — purchase-return draft; choose the original supplier lot.
- `Sharma Traders ko 5000 rupaye diye UPI se` — standalone supplier-payment draft with editable party, amount and method.

### Questions and navigation

- `Urea kitna stock bacha hai` / `Urea ka rate kitna hai`
- `Urea kis supplier se aaya`
- `Sharma Traders ka stock dikhao` / `Sharma Traders se kitna maal kharida`
- `Ramesh ka balance kitna hai`
- `Kaunse products ki expiry paas hai` / `Low stock dikhao`
- `Aaj ki total sale batao` / `Aaj ki purchase batao` / `Aaj ka munafa kitna hua` / `Aaj kitna kharcha hua`
- `Shop Store ka stock dikhao` / `Shop Store ko active godown set karo`
- `2 bag Urea Main Godown se Shop Store bhejo` — opens a reviewable transfer draft with source, destination, exact lot and quantity; ambiguous source/destination is deliberately left for selection
- `Urea ke 10 bag stock mein add karo` / `5 kg Urea damage ho gaya` / `2 bag Urea expire ho gaya` — opens the existing opening/adjustment/damage/expiry transaction draft; review the type, quantity and selected godown before saving
- `Naya godown Shop Store banao` — opens the prefilled godown form; `Shop Store ko active godown set karo` asks for confirmation before changing the active location
- `Shop ka rent 5000 rupaye diya` — opens an expense draft; check amount/category/mode before saving
- `Purchase entry kholo`, `Supplier page kholo`, `Reports kholo`, `Backup kholo`
- `Naya product DAP banao`, `Naya supplier Mahesh Traders banao`, `Product Urea edit karo` — opens the regular editable form; save remains manual.

Add common local pronunciations and shorthand in **More → Voice vocabulary**. If speech recognition hears an unfamiliar product or party name, select the correct saved record in the draft instead of accepting a guessed match.
