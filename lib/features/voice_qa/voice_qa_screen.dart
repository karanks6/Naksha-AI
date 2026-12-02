import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/narration_service.dart';
import '../../services/qa_engine.dart';
import '../../services/speech_service.dart';
import '../../services/tts_service.dart';
import '../home/home_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../place/place_detail_screen.dart';

/// S7: Voice and typed Q&A screen backed by curated local intents (Section 12 & 15).
class VoiceQaScreen extends ConsumerStatefulWidget {
  const VoiceQaScreen({
    super.key,
    this.siteId,
    this.poiId,
  });

  final String? siteId;
  final String? poiId;

  @override
  ConsumerState<VoiceQaScreen> createState() => _VoiceQaScreenState();
}

class _VoiceQaScreenState extends ConsumerState<VoiceQaScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _textController = TextEditingController();
  late final AnimationController _micPulseController;
  final QaEngine _qaEngine = const QaEngine();
  SpeechService? _speechService;

  bool _isListening = false;
  bool _micUnavailable = false;
  String _liveTranscript = '';
  String? _askedQuestion;
  QaMatchResult? _lastResult;

  @override
  void initState() {
    super.initState();
    _micPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _speechService = ref.read(speechServiceProvider);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations && _micPulseController.isAnimating) {
      _micPulseController.stop();
    }
  }

  @override
  void dispose() {
    _micPulseController.dispose();
    _textController.dispose();
    unawaited(_speechService?.cancelListening() ?? Future<void>.value());
    super.dispose();
  }

  Poi? _resolvePoi(Site? site) {
    if (site == null || widget.poiId == null || widget.poiId!.isEmpty) {
      return null;
    }
    for (final poi in site.pois) {
      if (poi.id == widget.poiId) return poi;
    }
    return null;
  }

  Future<void> _submitQuestion(
    String rawQuestion, {
    required Site? site,
    required Poi? activePoi,
  }) async {
    final trimmed = rawQuestion.trim();
    final strings = ref.read(stringsProvider);
    final lang = strings.languageCode;
    final speed = ref.read(voiceSpeedProvider);

    if (trimmed.isEmpty) {
      final reprompt = strings.get('reprompt_silence');
      setState(() {
        _askedQuestion = null;
        _lastResult = QaMatchResult(
          matched: false,
          answerText: reprompt,
          sourceAttribution: '',
        );
      });
      await ref.read(ttsServiceProvider).speak(
            reprompt,
            languageCode: lang,
            speed: speed,
          );
      return;
    }

    final targetSite = site ??
        const Site(
          id: 'general',
          name: {'en': 'Naksha AI'},
          city: '',
          state: '',
          lat: 0,
          lng: 0,
          type: 'heritage',
        );

    final result = _qaEngine.answer(
      question: trimmed,
      site: targetSite,
      activePoi: activePoi,
      languageCode: lang,
      strings: strings,
    );

    if (!result.matched) {
      unawaited(_logQaMissSafely(targetSite.id, activePoi?.id, trimmed, lang));
    }

    _textController.clear();
    if (!mounted) return;
    setState(() {
      _askedQuestion = trimmed;
      _liveTranscript = '';
      _lastResult = result;
    });

    await ref.read(ttsServiceProvider).speak(
          result.answerText,
          languageCode: lang,
          speed: speed,
        );
  }

  Future<void> _logQaMissSafely(
    String siteId,
    String? poiId,
    String question,
    String lang,
  ) async {
    try {
      await ref.read(catalogueRepoProvider).logQaMiss(
            QaMiss(
              id: '$siteId-${DateTime.now().millisecondsSinceEpoch}',
              siteId: siteId,
              poiId: poiId,
              question: question,
              language: lang,
              createdAt: DateTime.now(),
            ),
          );
    } catch (_) {
      // Safe when DB is omitted in isolated widget tests.
    }
  }

  Future<void> _toggleMic({
    required Site? site,
    required Poi? activePoi,
  }) async {
    final speech = ref.read(speechServiceProvider);
    final strings = ref.read(stringsProvider);
    final lang = strings.languageCode;

    if (_isListening) {
      await speech.stopListening();
      if (!mounted) return;
      _micPulseController.stop();
      setState(() => _isListening = false);
      if (_liveTranscript.trim().isNotEmpty) {
        await _submitQuestion(
          _liveTranscript,
          site: site,
          activePoi: activePoi,
        );
      }
      return;
    }

    await ref.read(narrationProvider.notifier).pause();
    await ref.read(ttsServiceProvider).stop();

    var outcome = await speech.checkPermission();
    if (outcome != PermissionOutcome.granted && mounted) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.mic_none),
          title: Text(strings.get('route_qa_title')),
          content: Text(strings.get('permission_mic_reason')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(strings.get('packs_cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(strings.get('onboarding_start')),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      outcome = await speech.requestPermission();
      if (outcome == PermissionOutcome.permanentlyDenied && mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(strings.get('route_qa_title')),
            content: Text(strings.get('permission_mic_reason')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(strings.get('map_close')),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  unawaited(openAppSettings());
                },
                child: Text(strings.get('tab_settings')),
              ),
            ],
          ),
        );
        return;
      }
    }

    if (outcome != PermissionOutcome.granted || !mounted) return;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _isListening = true;
      _micUnavailable = false;
      _liveTranscript = '';
    });
    if (!disableAnimations) {
      _micPulseController.repeat(reverse: true);
    }

    var submittedFromFinal = false;
    final started = await speech.startListening(
      languageCode: lang,
      onResult: (words, isFinal) {
        if (!mounted) return;
        setState(() => _liveTranscript = words);
        if (isFinal && !submittedFromFinal) {
          submittedFromFinal = true;
          _micPulseController.stop();
          setState(() => _isListening = false);
          unawaited(
            _submitQuestion(words, site: site, activePoi: activePoi),
          );
        }
      },
      onDone: () {
        if (!mounted) return;
        _micPulseController.stop();
        if (_isListening) {
          setState(() => _isListening = false);
          if (!submittedFromFinal && _liveTranscript.trim().isEmpty) {
            unawaited(
              _submitQuestion('', site: site, activePoi: activePoi),
            );
          }
        }
      },
      onError: (_) {
        if (!mounted) return;
        _micPulseController.stop();
        setState(() => _isListening = false);
      },
    );

    if (!started && mounted) {
      _micPulseController.stop();
      setState(() {
        _isListening = false;
        _micUnavailable = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final lang = strings.languageCode;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final AsyncValue<Site?> siteAsync;
    if (widget.siteId != null && widget.siteId!.isNotEmpty) {
      siteAsync = ref.watch(siteDetailProvider(widget.siteId!));
    } else {
      siteAsync = ref.watch(safeHomeSitesProvider).whenData(
            (list) => list.isEmpty ? null : list.first,
          );
    }

    final site = siteAsync.asData?.value;
    final activePoi = _resolvePoi(site);
    final contextSubtitle = [
      if (site != null) site.nameFor(lang),
      if (activePoi != null) '${activePoi.order}. ${activePoi.nameFor(lang)}',
    ].join(' • ');

    final chips = [
      strings.get('qa_chip_who_built'),
      strings.get('qa_chip_how_old'),
      strings.get('qa_chip_what_next'),
    ];

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        title: Text(strings.get('route_qa_title')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => showQuickLanguagePicker(context),
              icon: const Icon(Icons.translate, size: 20),
              label: Text(lang.toUpperCase()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (contextSubtitle.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 18,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              contextSubtitle,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    strings.get('qa_prompt_title'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: chips.map((label) {
                      return ActionChip(
                        avatar: const Icon(Icons.help_outline, size: 18),
                        label: Text(label),
                        onPressed: () => _submitQuestion(
                          label,
                          site: site,
                          activePoi: activePoi,
                        ),
                      );
                    }).toList(growable: false),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Column(
                      children: [
                        SizedBox(
                          width: 96,
                          height: 96,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (_isListening && !reduceMotion)
                                AnimatedBuilder(
                                  animation: _micPulseController,
                                  builder: (context, _) {
                                    final scale =
                                        0.9 + (_micPulseController.value * 0.28);
                                    return Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: 88,
                                        height: 88,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: theme.colorScheme.secondary
                                              .withValues(alpha: 0.25),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              SizedBox(
                                width: 72,
                                height: 72,
                                child: Semantics(
                                  button: true,
                                  label: _isListening
                                      ? strings.get('qa_tap_to_stop')
                                      : strings.get('qa_hold_to_talk'),
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      shape: const CircleBorder(),
                                      backgroundColor: _isListening
                                          ? theme.colorScheme.error
                                          : theme.colorScheme.secondary,
                                      foregroundColor:
                                          theme.colorScheme.onSecondary,
                                    ),
                                    onPressed: () => _toggleMic(
                                      site: site,
                                      activePoi: activePoi,
                                    ),
                                    child: Icon(
                                      _isListening ? Icons.stop : Icons.mic,
                                      size: 34,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _isListening
                              ? strings.get('qa_listening')
                              : strings.get('qa_hold_to_talk'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _isListening
                                ? theme.colorScheme.secondary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (_liveTranscript.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '"$_liveTranscript"',
                            style: theme.textTheme.titleMedium,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_micUnavailable) ...[
                    const SizedBox(height: 14),
                    Card(
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(strings.get('qa_mic_unavailable')),
                      ),
                    ),
                  ],
                  if (_askedQuestion != null) ...[
                    const SizedBox(height: 18),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius:
                              BorderRadius.circular(NakshaTheme.cardRadius),
                        ),
                        child: Text(
                          _askedQuestion!,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_lastResult != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _lastResult!.answerText,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: 18,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  if (_lastResult!.matched &&
                                      _lastResult!
                                          .sourceAttribution
                                          .isNotEmpty)
                                    Expanded(
                                      child: Text(
                                        strings.get('qa_source_prefix', {
                                          'source':
                                              _lastResult!.sourceAttribution,
                                        }),
                                        style:
                                            theme.textTheme.labelMedium?.copyWith(
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    )
                                  else
                                    const Spacer(),
                                  IconButton.outlined(
                                    tooltip: strings.get('qa_replay_answer'),
                                    onPressed: () {
                                      unawaited(
                                        ref.read(ttsServiceProvider).speak(
                                              _lastResult!.answerText,
                                              languageCode: lang,
                                              speed:
                                                  ref.read(voiceSpeedProvider),
                                            ),
                                      );
                                    },
                                    icon: const Icon(Icons.volume_up_outlined),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Material(
            elevation: 6,
            color: theme.colorScheme.surface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (val) => _submitQuestion(
                          val,
                          site: site,
                          activePoi: activePoi,
                        ),
                        decoration: InputDecoration(
                          hintText: strings.get('qa_type_hint'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: NakshaTheme.minTouchTarget,
                      child: FilledButton(
                        onPressed: () => _submitQuestion(
                          _textController.text,
                          site: site,
                          activePoi: activePoi,
                        ),
                        child: Text(strings.get('qa_send')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
