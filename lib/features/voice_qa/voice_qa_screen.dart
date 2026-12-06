import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/audio_capture_service.dart';
import '../../services/gemini_config.dart';
import '../../services/gemini_service.dart';
import '../../services/narration_service.dart';
import '../../services/qa_engine.dart';
import '../../services/speech_service.dart';
import '../../services/tts_service.dart';
import '../home/home_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../place/place_detail_screen.dart';

/// S7: Voice and typed Q&A screen backed by curated local intents (Section 12 & 15).
class VoiceQaScreen extends ConsumerStatefulWidget {
  const VoiceQaScreen({super.key, this.siteId, this.poiId});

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
  AudioCaptureService? _audioCaptureService;

  bool _isListening = false;
  bool _isHoldRecording = false;
  bool _holdActive = false;
  bool _usingDirectAudioCapture = false;
  bool _isProcessingVoice = false;
  String _processingLabel = '';
  bool _startingMic = false;
  bool _micUnavailable = false;
  bool _micServiceDisabled = false;
  int _listenAttemptToken = 0;
  bool _attemptSubmitted = false;
  Timer? _stopFlushTimer;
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
    _audioCaptureService = ref.read(audioCaptureServiceProvider);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations && _micPulseController.isAnimating) {
      _micPulseController.stop();
    }
  }

  @override
  void dispose() {
    _stopFlushTimer?.cancel();
    _micPulseController.dispose();
    _textController.dispose();
    unawaited(_speechService?.cancelListening() ?? Future<void>.value());
    unawaited(_audioCaptureService?.cancelRecording() ?? Future<void>.value());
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
      await ref
          .read(ttsServiceProvider)
          .speak(reprompt, languageCode: lang, speed: speed);
      return;
    }

    final targetSite =
        site ??
        const Site(
          id: 'general',
          name: {'en': 'Naksha AI'},
          city: '',
          state: '',
          lat: 0,
          lng: 0,
          type: 'heritage',
        );

    _textController.clear();
    final localResult = _qaEngine.answer(
      question: trimmed,
      site: targetSite,
      activePoi: activePoi,
      languageCode: lang,
      strings: strings,
    );

    final isNavNext =
        localResult.matched &&
        (localResult.matchedEntryId?.startsWith('nav-next-') ?? false);
    final aiConfig = ref.read(aiVoiceConfigProvider);

    QaMatchResult finalResult = localResult;
    if (aiConfig.hasApiKey && !isNavNext) {
      if (mounted) {
        setState(() {
          _askedQuestion = trimmed;
          _liveTranscript = '';
          _isProcessingVoice = true;
          _processingLabel = strings.get('qa_thinking');
        });
      }
      final geminiResult = await ref
          .read(geminiServiceProvider)
          .askHeritageQuestion(
            apiKey: aiConfig.apiKey,
            question: trimmed,
            site: targetSite,
            activePoi: activePoi,
            languageCode: lang,
            useSearchGrounding: aiConfig.useSearchGrounding,
          );
      if (geminiResult != null && geminiResult.matched) {
        finalResult = geminiResult;
      }
    }

    if (!finalResult.matched) {
      unawaited(_logQaMissSafely(targetSite.id, activePoi?.id, trimmed, lang));
    }

    if (!mounted) return;
    setState(() {
      _isProcessingVoice = false;
      _processingLabel = '';
      _askedQuestion = trimmed;
      _liveTranscript = '';
      _lastResult = finalResult;
    });

    await ref
        .read(ttsServiceProvider)
        .speak(finalResult.answerText, languageCode: lang, speed: speed);
  }

  Future<void> _logQaMissSafely(
    String siteId,
    String? poiId,
    String question,
    String lang,
  ) async {
    try {
      await ref
          .read(catalogueRepoProvider)
          .logQaMiss(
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

  Future<bool> _ensureMicPermission(
    SpeechService speech,
    AppStrings strings,
  ) async {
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
      if (proceed != true || !mounted) return false;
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
        return false;
      }
    }
    return outcome == PermissionOutcome.granted && mounted;
  }

  void _submitSessionTranscript(
    int token,
    String transcript, {
    required Site? site,
    required Poi? activePoi,
  }) {
    if (token != _listenAttemptToken || _attemptSubmitted) return;
    _attemptSubmitted = true;
    _stopFlushTimer?.cancel();
    _stopFlushTimer = null;
    if (!mounted) return;
    _micPulseController.stop();
    setState(() {
      _isListening = false;
      _isHoldRecording = false;
    });
    unawaited(_submitQuestion(transcript, site: site, activePoi: activePoi));
  }

  Future<void> _beginListening({
    required Site? site,
    required Poi? activePoi,
    required bool holdMode,
  }) async {
    if (_startingMic || _isListening) return;
    _startingMic = true;
    final speech = ref.read(speechServiceProvider);
    final strings = ref.read(stringsProvider);
    final lang = strings.languageCode;

    try {
      await ref.read(narrationProvider.notifier).pause();
      await ref.read(ttsServiceProvider).stop();

      final initialPerm = await speech.checkPermission();
      if (initialPerm != PermissionOutcome.granted) {
        if (mounted && _isHoldRecording) {
          setState(() => _isHoldRecording = false);
        }
        final granted = await _ensureMicPermission(speech, strings);
        if (!granted) return;
      }
      if (!mounted) return;

      _stopFlushTimer?.cancel();
      final attemptToken = ++_listenAttemptToken;
      _attemptSubmitted = false;

      final aiConfig = ref.read(aiVoiceConfigProvider);
      final audioCapture = ref.read(audioCaptureServiceProvider);

      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      setState(() {
        _isListening = true;
        _isHoldRecording = holdMode;
        _usingDirectAudioCapture = false;
        _micUnavailable = false;
        _micServiceDisabled = false;
        _liveTranscript = '';
      });
      if (!disableAnimations) {
        _micPulseController.repeat(reverse: true);
      }

      // When Gemini API key is configured, capture direct WAV audio on mic hold/tap
      // so MIUI / broken OEM SpeechRecognizer never blocks voice input.
      if (aiConfig.hasApiKey) {
        final recorded = await audioCapture.startRecording();
        if (recorded && mounted && attemptToken == _listenAttemptToken) {
          setState(() => _usingDirectAudioCapture = true);
          if (holdMode && !_holdActive) {
            unawaited(_finishListening(site: site, activePoi: activePoi));
          }
          return;
        }
      }

      Future<bool> launch() {
        void onResult(String words, bool isFinal) {
          if (!mounted || attemptToken != _listenAttemptToken) return;
          setState(() => _liveTranscript = words);
          if (isFinal) {
            _submitSessionTranscript(
              attemptToken,
              words,
              site: site,
              activePoi: activePoi,
            );
          }
        }

        void onDone() {
          if (!mounted || attemptToken != _listenAttemptToken) return;
          _submitSessionTranscript(
            attemptToken,
            _liveTranscript,
            site: site,
            activePoi: activePoi,
          );
        }

        void onError(String err) {
          if (!mounted || attemptToken != _listenAttemptToken) return;
          _stopFlushTimer?.cancel();
          _micPulseController.stop();
          final captured = _liveTranscript.trim();
          if (captured.isNotEmpty) {
            _submitSessionTranscript(
              attemptToken,
              captured,
              site: site,
              activePoi: activePoi,
            );
            return;
          }
          final serviceDown = SpeechService.isServiceUnavailableError(err);
          setState(() {
            _isListening = false;
            _isHoldRecording = false;
            if (serviceDown) {
              _micUnavailable = true;
              _micServiceDisabled = true;
            }
          });
          if (!serviceDown && SpeechService.isNoSpeechError(err)) {
            _submitSessionTranscript(
              attemptToken,
              '',
              site: site,
              activePoi: activePoi,
            );
          }
        }

        return holdMode
            ? speech.startHoldListening(
                languageCode: lang,
                onResult: onResult,
                onDone: onDone,
                onError: onError,
              )
            : speech.startListening(
                languageCode: lang,
                onResult: onResult,
                onDone: onDone,
                onError: onError,
              );
      }

      final started = await launch();
      if (!started && mounted && attemptToken == _listenAttemptToken) {
        _micPulseController.stop();
        final err = speech.lastErrorCode ?? '';
        setState(() {
          _isListening = false;
          _isHoldRecording = false;
          _micUnavailable = true;
          _micServiceDisabled = SpeechService.isServiceUnavailableError(err);
        });
      } else if (started &&
          holdMode &&
          !_holdActive &&
          mounted &&
          attemptToken == _listenAttemptToken) {
        unawaited(_finishListening(site: site, activePoi: activePoi));
      }
    } finally {
      _startingMic = false;
    }
  }

  Future<void> _finishListening({
    required Site? site,
    required Poi? activePoi,
  }) async {
    if (!_isListening) return;
    final token = _listenAttemptToken;
    final wasDirectAudio = _usingDirectAudioCapture;
    final speech = ref.read(speechServiceProvider);
    final strings = ref.read(stringsProvider);
    _micPulseController.stop();
    setState(() {
      _isListening = false;
      _isHoldRecording = false;
      _usingDirectAudioCapture = false;
    });

    if (wasDirectAudio) {
      final audioCapture = ref.read(audioCaptureServiceProvider);
      final aiConfig = ref.read(aiVoiceConfigProvider);
      final wavPath = await audioCapture.stopRecording();
      if (!mounted || token != _listenAttemptToken) return;

      if (wavPath == null) {
        _submitSessionTranscript(token, '', site: site, activePoi: activePoi);
        return;
      }

      setState(() {
        _isProcessingVoice = true;
        _processingLabel = strings.get('qa_transcribing');
      });

      final transcript = await ref
          .read(geminiServiceProvider)
          .transcribeAudioFile(
            apiKey: aiConfig.apiKey,
            filePath: wavPath,
            languageCode: strings.languageCode,
          );
      try {
        // Delete temporary WAV capture after uploading/transcribing.
        await audioCapture.cancelRecording();
      } catch (_) {}
      if (!mounted || token != _listenAttemptToken) return;
      setState(() {
        _isProcessingVoice = false;
        _processingLabel = '';
      });
      _submitSessionTranscript(
        token,
        transcript ?? '',
        site: site,
        activePoi: activePoi,
      );
      return;
    }

    await speech.stopListening();
    if (!mounted || token != _listenAttemptToken || _attemptSubmitted) return;

    // Allow Android SpeechRecognizer a short window to flush finalResult cleanly.
    _stopFlushTimer?.cancel();
    _stopFlushTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      _submitSessionTranscript(
        token,
        _liveTranscript,
        site: site,
        activePoi: activePoi,
      );
    });
  }

  Future<void> _toggleMic({
    required Site? site,
    required Poi? activePoi,
  }) async {
    if (_isListening) {
      await _finishListening(site: site, activePoi: activePoi);
    } else {
      await _beginListening(site: site, activePoi: activePoi, holdMode: false);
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
      siteAsync = ref
          .watch(safeHomeSitesProvider)
          .whenData((list) => list.isEmpty ? null : list.first);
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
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
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.place_outlined,
                                size: 18,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  contextSubtitle,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(
                            NakshaTheme.cardRadius,
                          ),
                        ),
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
                                        final t = _micPulseController.value;
                                        final innerScale = 0.92 + (t * 0.24);
                                        final outerScale = 1.0 + (t * 0.42);
                                        return Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Transform.scale(
                                              scale: outerScale,
                                              child: Container(
                                                width: 88,
                                                height: 88,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: theme
                                                      .colorScheme
                                                      .secondary
                                                      .withValues(
                                                        alpha:
                                                            (1.0 - t) * 0.14 +
                                                            0.03,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            Transform.scale(
                                              scale: innerScale,
                                              child: Container(
                                                width: 84,
                                                height: 84,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: theme
                                                      .colorScheme
                                                      .secondary
                                                      .withValues(alpha: 0.22),
                                                ),
                                              ),
                                            ),
                                          ],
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
                                      child: RawGestureDetector(
                                        gestures: <Type, GestureRecognizerFactory>{
                                          TapGestureRecognizer:
                                              GestureRecognizerFactoryWithHandlers<
                                                TapGestureRecognizer
                                              >(TapGestureRecognizer.new, (
                                                instance,
                                              ) {
                                                instance.onTap = () =>
                                                    _toggleMic(
                                                      site: site,
                                                      activePoi: activePoi,
                                                    );
                                              }),
                                          LongPressGestureRecognizer:
                                              GestureRecognizerFactoryWithHandlers<
                                                LongPressGestureRecognizer
                                              >(
                                                () =>
                                                    LongPressGestureRecognizer(
                                                      duration: const Duration(
                                                        milliseconds: 180,
                                                      ),
                                                    ),
                                                (instance) {
                                                  instance
                                                      .onLongPressStart = (_) {
                                                    _holdActive = true;
                                                    unawaited(
                                                      HapticFeedback.mediumImpact(),
                                                    );
                                                    if (!_isListening) {
                                                      unawaited(
                                                        _beginListening(
                                                          site: site,
                                                          activePoi: activePoi,
                                                          holdMode: true,
                                                        ),
                                                      );
                                                    }
                                                  };
                                                  instance
                                                      .onLongPressEnd = (_) {
                                                    _holdActive = false;
                                                    if (_isHoldRecording &&
                                                        _isListening) {
                                                      unawaited(
                                                        HapticFeedback.lightImpact(),
                                                      );
                                                      unawaited(
                                                        _finishListening(
                                                          site: site,
                                                          activePoi: activePoi,
                                                        ),
                                                      );
                                                    }
                                                  };
                                                  instance
                                                      .onLongPressCancel = () {
                                                    _holdActive = false;
                                                    if (_isHoldRecording &&
                                                        _isListening) {
                                                      unawaited(
                                                        _finishListening(
                                                          site: site,
                                                          activePoi: activePoi,
                                                        ),
                                                      );
                                                    }
                                                  };
                                                },
                                              ),
                                        },
                                        child: Material(
                                          shape: const CircleBorder(),
                                          elevation: _isListening ? 4 : 2,
                                          color: _isListening
                                              ? theme.colorScheme.secondary
                                              : theme.colorScheme.primary,
                                          child: InkWell(
                                            customBorder: const CircleBorder(),
                                            onTap: null,
                                            child: Center(
                                              child: Icon(
                                                _isListening
                                                    ? Icons.stop
                                                    : Icons.mic,
                                                size: 32,
                                                color: _isListening
                                                    ? theme
                                                          .colorScheme
                                                          .onSecondary
                                                    : theme
                                                          .colorScheme
                                                          .onPrimary,
                                              ),
                                            ),
                                          ),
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
                                  ? (_isHoldRecording
                                        ? strings.get('qa_release_to_send')
                                        : strings.get('qa_listening'))
                                  : strings.get('qa_hold_to_talk'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onPrimaryContainer,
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
                      const SizedBox(height: 18),
                      const Divider(),
                      const SizedBox(height: 16),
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
                        children: chips
                            .map((label) {
                              return ActionChip(
                                label: Text(label),
                                onPressed: () => _submitQuestion(
                                  label,
                                  site: site,
                                  activePoi: activePoi,
                                ),
                              );
                            })
                            .toList(growable: false),
                      ),
                      const SizedBox(height: 20),
                      if (_micUnavailable) ...[
                        const SizedBox(height: 14),
                        Card(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _micServiceDisabled
                                      ? strings.get(
                                          'qa_mic_service_unavailable',
                                        )
                                      : strings.get('qa_mic_unavailable'),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _beginListening(
                                        site: site,
                                        activePoi: activePoi,
                                        holdMode: false,
                                      ),
                                      icon: const Icon(Icons.refresh, size: 18),
                                      label: Text(
                                        strings.get('qa_speech_retry'),
                                      ),
                                    ),
                                    if (_micServiceDisabled)
                                      TextButton.icon(
                                        onPressed: () =>
                                            unawaited(openAppSettings()),
                                        icon: const Icon(
                                          Icons.settings_outlined,
                                          size: 18,
                                        ),
                                        label: Text(
                                          strings.get('tab_settings'),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_isProcessingVoice) ...[
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _processingLabel,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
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
                              color: theme.colorScheme.surfaceContainerLow,
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                              borderRadius: BorderRadius.circular(
                                NakshaTheme.cardRadius,
                              ),
                            ),
                            child: Text(
                              _askedQuestion!,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                      AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : NakshaMotion.fast,
                        switchInCurve: NakshaMotion.emphasized,
                        child: _lastResult != null
                            ? Padding(
                                key: ValueKey(
                                  'qa-ans:${_lastResult!.answerText}',
                                ),
                                padding: const EdgeInsets.only(top: 12),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _lastResult!.answerText,
                                            style: theme.textTheme.bodyLarge
                                                ?.copyWith(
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
                                                    strings.get(
                                                      'qa_source_prefix',
                                                      {
                                                        'source': _lastResult!
                                                            .sourceAttribution,
                                                      },
                                                    ),
                                                    style: theme
                                                        .textTheme
                                                        .labelMedium
                                                        ?.copyWith(
                                                          color: theme
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                )
                                              else
                                                const Spacer(),
                                              IconButton.outlined(
                                                tooltip: strings.get(
                                                  'qa_replay_answer',
                                                ),
                                                onPressed: () {
                                                  unawaited(
                                                    ref
                                                        .read(
                                                          ttsServiceProvider,
                                                        )
                                                        .speak(
                                                          _lastResult!
                                                              .answerText,
                                                          languageCode: lang,
                                                          speed: ref.read(
                                                            voiceSpeedProvider,
                                                          ),
                                                        ),
                                                  );
                                                },
                                                icon: const Icon(
                                                  Icons.volume_up_outlined,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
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
        ),
      ),
    );
  }
}
