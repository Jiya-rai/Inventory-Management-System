# Third-party software and model notices

The optional offline voice feature uses these separately licensed upstream assets:

- **Shruti Hindi model (`shruti.cact`)** — Udgam Labs, Apache License 2.0. Source and model card: https://github.com/udgamlabs/shruti and https://huggingface.co/udgamlabs/Shruti. The upstream repository contains `LICENSE` and `NOTICE` files.
- **Cactus Android ARM64 runtime (`libcactus.a`, `cactus.h`)** — Cactus Compute, Apache License 2.0. Pinned runtime release: https://huggingface.co/Cactus-Compute/cactus/tree/main/releases/4.1.0/android-arm64. The Cactus repository contains its `LICENSE` file.

For any redistributed APK, include the full upstream Apache-2.0 licence/notice texts with the distribution and retain required copyright/attribution notices. The local setup script downloads binaries only; it does not replace the upstream licence files. Review the linked upstream files before publishing the app.
