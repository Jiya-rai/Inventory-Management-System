# Voice benchmark protocol

Run these checks on the target Android ARM64 phone after installing the Cactus 4.1.0 runtime and Shruti Hindi model.

1. Measure time from opening the Voice screen until model status becomes ready.
2. Record 10-second, 20-second and 29-second samples; capture engine latency and process PSS in the local benchmark CSV.
3. Test Hindi, Hinglish, English product names, supplier names, numerals, uncommon brands and noisy shop-floor speech.
4. Test silence-only input, immediate speech after tapping, manual stop, silence auto-stop, max-length stop and repeated recordings.
5. Compare recognition output against a human-corrected reference; compute word error rate separately from the parser's exact-field accuracy.
6. Measure battery and temperature during a fixed set of recordings.
7. Confirm airplane-mode recognition and review/confirm gating for all financial actions.

The benchmark CSV is stored in app-private storage and contains only timestamp, audio duration, engine latency and process PSS. It does not store transcript text. WAV audio retention is a separate setting and is off by default.

The upstream Shruti documentation lists its Cactus C-library route for Android, but explicitly says an Android app built on that route has not yet been run by the authors. All local measurements remain provisional until validated on the target phone.
