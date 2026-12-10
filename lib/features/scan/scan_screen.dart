import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/widgets/common.dart';

/// Barcode / QR scanner. Pops with the scanned text.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final MobileScannerController _ctl = MobileScannerController();
  bool _done = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('scan')),
        actions: [IconButton(icon: const Icon(Icons.flashlight_on_outlined), onPressed: () => _ctl.toggleTorch())],
      ),
      body: Stack(children: [
        MobileScanner(
          controller: _ctl,
          onDetect: (capture) {
            if (_done) return;
            for (final b in capture.barcodes) {
              final v = b.rawValue;
              if (v != null && v.isNotEmpty) {
                _done = true;
                context.pop(v);
                return;
              }
            }
          },
        ),
        Center(
          child: Container(
            width: 260,
            height: 160,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(8)),
          ),
        ),
        Positioned(
          bottom: 32,
          left: 0,
          right: 0,
          child: Text(context.t('scan_hint'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, shadows: [Shadow(blurRadius: 6)])),
        ),
      ]),
    );
  }
}
