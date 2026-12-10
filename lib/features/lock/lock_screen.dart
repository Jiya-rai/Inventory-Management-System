import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

/// Wraps the whole app and shows the PIN pad on top when [lockedProvider] is true.
class LockGate extends ConsumerWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(lockedProvider);
    return Stack(children: [
      child,
      if (locked) const Positioned.fill(child: LockScreen()),
    ]);
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  int _fails = 0;
  DateTime? _lockedUntil;
  String? _error;

  Future<void> _submit() async {
    if (_lockedUntil != null && DateTime.now().isBefore(_lockedUntil!)) {
      setState(() => _error = context.t('pin_wait'));
      return;
    }
    final ok = await ref.read(pinServiceProvider).verify(_pin);
    if (!mounted) return;
    if (ok) {
      ref.read(lockedProvider.notifier).state = false;
      return;
    }
    _fails++;
    setState(() {
      _pin = '';
      _error = context.t('pin_wrong');
      if (_fails >= 5) {
        _lockedUntil = DateTime.now().add(const Duration(seconds: 30));
        _fails = 0;
      }
    });
  }

  void _tap(String d) {
    if (_pin.length >= 6) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) => Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            width: 76,
            height: 64,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(backgroundColor: Colors.white, padding: EdgeInsets.zero),
              onPressed: onTap,
              child: icon != null ? Icon(icon) : Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline, color: Colors.white, size: 44),
              const SizedBox(height: 12),
              Text(context.t('enter_pin'), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 18),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? Colors.white : Colors.transparent,
                      border: Border.all(color: Colors.white70),
                    ),
                  ),
              ]),
              SizedBox(
                height: 34,
                child: Center(child: Text(_error ?? '', style: const TextStyle(color: Color(0xFFFFB4BC), fontWeight: FontWeight.w600))),
              ),
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) key(d, onTap: () => _tap(d))]),
              Row(mainAxisSize: MainAxisSize.min, children: [
                key('', icon: Icons.backspace_outlined, onTap: () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1))),
                key('0', onTap: () => _tap('0')),
                key('', icon: Icons.check, onTap: _pin.length >= 4 ? _submit : null),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
