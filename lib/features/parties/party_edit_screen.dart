import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import 'parties_screen.dart';

/// Dedicated route for a voice-requested party edit. It opens the existing
/// editable form and returns without writing anything when the form is closed.
class PartyEditScreen extends ConsumerStatefulWidget {
  const PartyEditScreen({super.key, required this.kind, required this.partyId});
  final PartyKind kind;
  final String partyId;

  @override
  ConsumerState<PartyEditScreen> createState() => _PartyEditScreenState();
}

class _PartyEditScreenState extends ConsumerState<PartyEditScreen> {
  bool _started = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openForm());
  }

  Future<void> _openForm() async {
    final party = await ref.read(partyRepositoryProvider).get(widget.kind, widget.partyId);
    if (!mounted) return;
    if (party == null) {
      setState(() => _error = 'This account could not be found. It may have been archived.');
      return;
    }
    await showPartyForm(context, ref, widget.kind, existing: party);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.kind == PartyKind.supplier ? 'Edit supplier' : 'Edit customer')),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, color: AppColors.error, size: 36),
                    const SizedBox(height: 8),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => context.pop(), child: const Text('Go back')),
                  ]),
                ),
        ),
      );
}
