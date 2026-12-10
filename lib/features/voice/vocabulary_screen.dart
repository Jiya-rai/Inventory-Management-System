import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/party_repository.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/command_parser.dart';
import '../../voice/nlp/seed_aliases.dart';
import '../../voice/nlp/vocabulary.dart';

/// Edit the names the app listens for (product names, customer names, supplier names)
/// and test how a sentence is understood.
class VocabularyScreen extends ConsumerStatefulWidget {
  const VocabularyScreen({super.key});

  @override
  ConsumerState<VocabularyScreen> createState() => _VocabularyScreenState();
}

class _VocabularyScreenState extends ConsumerState<VocabularyScreen> {
  final TextEditingController _test = TextEditingController();
  String? _result;
  List<String> _notes = const [];

  @override
  void dispose() {
    _test.dispose();
    super.dispose();
  }

  Future<void> _runTest() async {
    final text = _test.text.trim();
    if (text.isEmpty) return;
    final vocab = await VoiceVocabulary.load(ref.read(databaseProvider));
    final d = CommandParser(vocab).parse(text);
    if (!mounted) return;
    setState(() {
      _result = describeDraft(d);
      _notes = [
        ...d.notes,
        if (d.missing.isNotEmpty) '${context.t('missing')}: ${d.missing.map((f) => f.name).join(', ')}',
        if (d.uncertain.isNotEmpty) '${context.t('uncertain')}: ${d.uncertain.map((f) => f.name).join(', ')}',
      ];
    });
  }

  Future<void> _editAliases(String title, String current, Future<void> Function(String) save, {String? suggestFor}) async {
    final ctrl = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: ctrl, autofocus: true, maxLines: 3, decoration: fieldDecoration(ctx.t('voice_names'), hint: 'urea, यूरिया')),
          if (suggestFor != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  final s = SeedAliases.suggest(suggestFor);
                  final existing = ctrl.text.split(RegExp(r'[,;\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
                  for (final a in s) {
                    if (!existing.contains(a)) existing.add(a);
                  }
                  ctrl.text = existing.join(', ');
                },
                icon: const Icon(Icons.auto_fix_high),
                label: Text(ctx.t('suggest_aliases')),
              ),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('save'))),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok == true) await save(text);
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productRepositoryProvider);
    final parties = ref.watch(partyRepositoryProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.t('vocabulary')),
          bottom: TabBar(
            indicatorColor: AppColors.blue,
            labelColor: AppColors.blue,
            unselectedLabelColor: AppColors.textMuted,
            tabs: [Tab(text: context.t('products')), Tab(text: context.t('customers')), Tab(text: context.t('suppliers'))],
          ),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.t('test_phrase'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _test, decoration: fieldDecoration('10 bora urea becha 300 rupaye bora'), onSubmitted: (_) => _runTest())),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _runTest, icon: const Icon(Icons.play_arrow)),
                ]),
                if (_result != null) ...[
                  const SizedBox(height: 8),
                  Text(_result!, style: const TextStyle(fontWeight: FontWeight.w700)),
                  for (final n in _notes) Text('• $n', style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
                ],
              ]),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              StreamBuilder<List<ProductRow>>(
                stream: products.watchList(limit: 1000),
                builder: (context, snap) {
                  final rows = snap.data ?? const <ProductRow>[];
                  if (rows.isEmpty) return EmptyState(icon: Icons.inventory_2_outlined, message: context.t('no_products_yet'));
                  return ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = rows[i];
                      return ListTile(
                        tileColor: Colors.white,
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(p.aliases.isEmpty ? context.t('no_aliases') : p.aliases),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => _editAliases(p.name, p.aliases, (v) => products.updateAliases(p.id, v), suggestFor: p.name),
                      );
                    },
                  );
                },
              ),
              _partyTab(parties, PartyKind.customer),
              _partyTab(parties, PartyKind.supplier),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _partyTab(PartyRepository repo, PartyKind kind) => StreamBuilder<List<PartyRow>>(
        stream: repo.watch(kind),
        builder: (context, snap) {
          final rows = snap.data ?? const <PartyRow>[];
          if (rows.isEmpty) return EmptyState(icon: Icons.people_outline, message: context.t('no_parties'));
          return ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final p = rows[i];
              return ListTile(
                tileColor: Colors.white,
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(p.aliases.isEmpty ? context.t('no_aliases') : p.aliases),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editAliases(p.name, p.aliases, (v) => repo.updateAliases(kind, p.id, v)),
              );
            },
          );
        },
      );
}
