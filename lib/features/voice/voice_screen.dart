import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../voice/nlp/assistant_action.dart';
import '../../voice/nlp/assistant_router.dart';
import '../../voice/nlp/multi_line_command_parser.dart';
import '../../voice/nlp/vocabulary.dart';
import '../../voice/nlp/voice_guard.dart';
import '../../voice/speech/shruti_provider.dart';
import '../../voice/speech/speech_provider.dart';

enum _Phase { idle, listening, transcribing }

class VoiceScreen extends ConsumerStatefulWidget {
  const VoiceScreen({super.key});

  @override
  ConsumerState<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends ConsumerState<VoiceScreen> with WidgetsBindingObserver {
  final TextEditingController _text = TextEditingController();
  _Phase _phase = _Phase.idle;
  SpeechStatus? _status;
  String? _error;
  String? _info;
  Timer? _timer;
  double _rms = 0;
  int _elapsedMs = 0;

  static const List<String> _examples = [
    'Urea kitna stock bacha hai?',
    'Sharma Traders ko kitna dena baaki hai?',
    'Ramesh ko 2 bag Urea 300 rupaye bag becha',
    'Aaj ki total sale batao',
  ];

  SpeechRecognitionProvider get _speech => ref.read(speechProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      if (_phase == _Phase.listening) {
        _phase = _Phase.idle;
        unawaited(_speech.cancel());
        if (mounted) {
          setState(() => _error = 'Recording stopped because the app left the foreground.');
        }
      }
    }
  }

  Future<void> _checkStatus() async {
    try {
      final s = await _speech.status();
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = SpeechStatus.engineMissing;
          _error = 'Voice engine could not be checked: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_speech.cancel());
    _text.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_phase == _Phase.transcribing) return;
    if (_phase == _Phase.listening) {
      await _stop();
      return;
    }
    setState(() {
      _error = null;
      _info = null;
    });
    try {
      await _speech.startListening();
    } on SpeechException catch (e) {
      if (mounted) setState(() => _error = e.message);
      _checkStatus();
      return;
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _phase = _Phase.listening;
      _rms = 0;
      _elapsedMs = 0;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      try {
        final lv = await _speech.level();
        if (!mounted || _phase != _Phase.listening) return;
        setState(() {
          _rms = lv.rms;
          _elapsedMs = lv.elapsedMs;
        });
        if (lv.error != null) {
          _timer?.cancel();
          await _speech.cancel();
          if (mounted) {
            setState(() {
              _phase = _Phase.idle;
              _error = lv.error;
            });
          }
          return;
        }
        if (lv.full || (lv.speechDetected && lv.silenceMs > 1300) || lv.elapsedMs > 29500) {
          await _stop();
        }
      } catch (_) {}
    });
  }

  Future<void> _stop() async {
    _timer?.cancel();
    if (_phase != _Phase.listening) return;
    setState(() => _phase = _Phase.transcribing);
    try {
      final db = ref.read(databaseProvider);
      final settings = await ref.read(settingsRepositoryProvider).load();
      final vocab = await VoiceVocabulary.load(db);
      final r = await _speech.stopAndTranscribe(keywords: vocab.keywordsForAsr(), retainAudio: settings.retainAudio);
      final provider = _speech;
      if (provider is ShrutiSpeechProvider) {
        try {
          await provider.logBenchmark(r);
        } catch (_) {
          // A metrics-file failure must not hide a successful transcript.
        }
      }
      if (!mounted) return;
      setState(() {
        _text.text = r.text;
        _info = '${context.t('heard_in')} ${(r.latencyMs / 1000).toStringAsFixed(1)} s';
        if (r.text.isEmpty) _error = context.t('nothing_heard');
      });
    } on SpeechException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  Future<void> _continue() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      toast(context, context.t('nothing_heard'), error: true);
      return;
    }
    try {
      final vocab = await VoiceVocabulary.load(ref.read(databaseProvider));
      final action = AssistantCommandRouter.parse(text, vocab);
      if (!mounted) return;
      if (action != null) {
        switch (action.type) {
          case AssistantActionType.navigate:
            if (action.route != null) context.push(action.route!);
            break;
          case AssistantActionType.openProduct:
            if (action.productId != null) context.push('/product/${action.productId}');
            break;
          case AssistantActionType.editProduct:
            if (action.productId != null) context.push('/product/${action.productId}/edit');
            break;
          case AssistantActionType.openParty:
            if (action.partyId != null && action.partyKind != null) {
              context.push('/party/${action.partyKind!.name}/${action.partyId}');
            }
            break;
          case AssistantActionType.editParty:
            if (action.partyId != null && action.partyKind != null) {
              context.push('/party/${action.partyKind!.name}/${action.partyId}/edit');
            }
            break;
          case AssistantActionType.createProduct:
            context.push('/product/new', extra: action.formName);
            break;
          case AssistantActionType.createParty:
            if (action.partyKind != null) {
              context.push('/parties/${action.partyKind!.name}', extra: action.formName);
            }
            break;
          case AssistantActionType.payment:
            context.push('/voice/payment', extra: action);
            break;
          case AssistantActionType.createExpense:
            context.push('/expenses', extra: action);
            break;
          case AssistantActionType.startStockTransfer:
            context.push('/warehouse-transfer', extra: action);
            break;
          case AssistantActionType.createWarehouse:
            context.push('/warehouses', extra: action.formName);
            break;
          case AssistantActionType.activateWarehouse:
            context.push('/warehouses', extra: action);
            break;
          case AssistantActionType.warehouseStock:
            context.push('/voice/answer', extra: action);
            break;
          case AssistantActionType.expenseSummary:
            context.push('/voice/answer', extra: action);
            break;
          case AssistantActionType.productStock:
          case AssistantActionType.supplierBalance:
          case AssistantActionType.customerBalance:
          case AssistantActionType.supplierLots:
          case AssistantActionType.supplierPurchaseHistory:
          case AssistantActionType.productSources:
          case AssistantActionType.expiryAlerts:
          case AssistantActionType.lowStock:
          case AssistantActionType.salesSummary:
          case AssistantActionType.purchaseSummary:
          case AssistantActionType.profitSummary:
            context.push('/voice/answer', extra: action);
            break;
        }
        return;
      }
      final draft = MultiLineCommandParser(vocab).parse(text);
      draft.possibleDuplicate = VoiceGuard.isDuplicate(text);
      if (mounted) context.push('/confirm', extra: draft);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not understand this command: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final listening = _phase == _Phase.listening;
    final busy = _phase == _Phase.transcribing;
    final ready = _status == SpeechStatus.ready;
    final stateText = listening
        ? 'Listening — speak now'
        : busy
            ? 'Understanding your command…'
            : ready
                ? 'Tap the microphone and speak'
                : _status == null ? 'Loading offline voice engine…' : 'Voice engine setup required';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Assistant'),
        actions: [
          IconButton(tooltip: 'Voice vocabulary', onPressed: () => context.push('/vocabulary'), icon: const Icon(Icons.tune_rounded)),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 7, 14, 26),
        children: [
          if (_status != null && !ready) _setupCard(context),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.graphic_eq_rounded, color: AppColors.emerald, size: 19),
                const SizedBox(width: 7),
                const Expanded(child: Text('OFFLINE VOICE', style: TextStyle(color: AppColors.navy, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.4))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(color: ready ? AppColors.successBg : AppColors.warningBg, borderRadius: BorderRadius.circular(20)),
                  child: Text(ready ? 'Ready' : 'Setup needed', style: TextStyle(color: ready ? AppColors.emerald : AppColors.warning, fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 19),
              GestureDetector(
                onTap: ready ? _toggle : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  width: 108.0 + (listening ? math.min(_rms * 70, 12.0).toDouble() : 0.0),
                  height: 108.0 + (listening ? math.min(_rms * 70, 12.0).toDouble() : 0.0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: listening ? AppColors.error : AppColors.emerald,
                    boxShadow: [BoxShadow(color: (listening ? AppColors.error : AppColors.emerald).withAlpha(45), blurRadius: 22, spreadRadius: 2)],
                  ),
                  child: Center(
                    child: busy
                        ? const SizedBox(width: 29, height: 29, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))
                        : Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 43),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              Text(
                listening ? 'Listening…' : busy ? 'Understanding…' : 'Tap and speak',
                style: const TextStyle(color: AppColors.navy, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.3),
              ),
              const SizedBox(height: 5),
              Text(stateText, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('Hindi • Hinglish • English', style: TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w600)),
              if (listening) ...[
                const SizedBox(height: 12),
                ClipRRect(borderRadius: BorderRadius.circular(30), child: LinearProgressIndicator(value: math.min(1.0, _rms * 8).toDouble(), minHeight: 7, backgroundColor: AppColors.successBg, color: AppColors.emerald)),
                const SizedBox(height: 6),
                Text('${(_elapsedMs / 1000).toStringAsFixed(0)} sec • Tap to stop', style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
          const SectionTitle('Try saying', icon: Icons.graphic_eq_rounded),
          Wrap(spacing: 7, runSpacing: 7, children: [
            for (final e in _examples.take(4))
              ActionChip(
                avatar: const Icon(Icons.mic_none_rounded, size: 15, color: AppColors.blue),
                label: Text(e, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                onPressed: () => setState(() => _text.text = e),
              ),
          ]),
          const SectionTitle('What I heard', icon: Icons.subtitles_rounded),
          TextField(
            controller: _text,
            minLines: 2,
            maxLines: 4,
            decoration: fieldDecoration('Command transcript', hint: 'Speak above or type your command here'),
          ),
          if (_info != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_info!, style: const TextStyle(color: AppColors.textMuted, fontSize: 11))),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w700))),
          const SizedBox(height: 13),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 54)),
            onPressed: (listening || busy) ? null : _continue,
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Review command'),
          ),
          const SizedBox(height: 8),
          const Text('Works best with product and party names saved in your app. Correct anything misheard before continuing.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 10, height: 1.35, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('No transaction is saved until you review and confirm it.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.emerald, fontSize: 10, fontWeight: FontWeight.w800)),
          Center(child: TextButton.icon(onPressed: () => context.push('/vocabulary'), icon: const Icon(Icons.spellcheck_rounded, size: 18), label: const Text('Manage voice names & aliases'))),
        ],
      ),
    );
  }

  Widget _setupCard(BuildContext context) {
    final String msgKey;
    switch (_status) {
      case SpeechStatus.engineMissing:
        msgKey = 'voice_engine_missing';
      case SpeechStatus.modelMissing:
        msgKey = 'voice_model_missing';
      case SpeechStatus.permissionDenied:
        msgKey = 'voice_permission';
      default:
        msgKey = 'voice_not_ready';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        color: AppColors.warningBg,
        borderColor: AppColors.warning.withAlpha(100),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.info_outline_rounded, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(child: Text(context.t(msgKey), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy))),
          ]),
          const SizedBox(height: 6),
          Text(context.t('voice_typed_ok'), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 8),
          Row(children: [
            OutlinedButton(onPressed: () => context.push('/settings'), child: Text(context.t('settings'))),
            const SizedBox(width: 8),
            TextButton(onPressed: _checkStatus, child: Text(context.t('check_again'))),
          ]),
        ]),
      ),
    );
  }
}
