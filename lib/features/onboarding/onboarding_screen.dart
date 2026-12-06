import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/naksha_crest.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../l10n/strings.dart';
import '../../services/tts_service.dart';

/// S1: First-launch language picker with TTS audio samples + 2-card intro.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _showHowItWorks = false;
  String? _playingSampleCode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _speakWelcomeIfFirstRun(),
    );
  }

  Future<void> _speakWelcomeIfFirstRun() async {
    if (!mounted) return;
    final done = ref.read(onboardingCompleteProvider);
    if (done) return;
    final lang = ref.read(languageProvider);
    final strings = await AppStrings.load(lang);
    if (!mounted) return;
    await ref
        .read(ttsServiceProvider)
        .speak(
          strings.get('welcome_first'),
          languageCode: lang,
          speed: ref.read(voiceSpeedProvider),
        );
  }

  Future<void> _playSample(SupportedLanguage lang) async {
    setState(() => _playingSampleCode = lang.code);
    await ref
        .read(ttsServiceProvider)
        .speak(
          lang.samplePhrase,
          languageCode: lang.code,
          speed: ref.read(voiceSpeedProvider),
          onComplete: () {
            if (mounted) {
              setState(() => _playingSampleCode = null);
            }
          },
        );
    if (mounted && _playingSampleCode == lang.code) {
      setState(() => _playingSampleCode = null);
    }
  }

  Future<void> _selectLanguage(SupportedLanguage lang) async {
    await ref.read(languageProvider.notifier).setLanguage(lang.code);
    final strings = await AppStrings.load(lang.code);
    if (!mounted) return;

    setState(() => _showHowItWorks = true);

    await ref
        .read(ttsServiceProvider)
        .speak(
          strings.get('language_confirm'),
          languageCode: lang.code,
          speed: ref.read(voiceSpeedProvider),
        );
  }

  Future<void> _finishOnboarding() async {
    await ref.read(ttsServiceProvider).stop();
    try {
      await ref
          .read(appDatabaseProvider)
          .setSetting('onboarding_complete', 'true');
    } catch (_) {
      // Safe in isolated widget tests without SQLite.
    }
    ref.read(onboardingCompleteProvider.notifier).markCompleted();
    if (mounted) {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final activeLang = ref.watch(languageProvider);
    final theme = Theme.of(context);

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final page = _showHowItWorks
        ? _HowItWorksView(
            key: const ValueKey('onboarding-how'),
            strings: strings,
            onBackToLanguages: () => setState(() => _showHowItWorks = false),
            onStart: _finishOnboarding,
          )
        : Scaffold(
            key: const ValueKey('onboarding-languages'),
            appBar: AppBar(
              title: Row(
                children: [
                  const NakshaCrest(size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      strings.get('route_onboarding_title'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final useGrid =
                                constraints.maxWidth >= 600 &&
                                MediaQuery.textScalerOf(context).scale(16) <=
                                    19;
                            if (!useGrid) {
                              return ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  16,
                                ),
                                itemCount: kSupportedLanguages.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (context, index) =>
                                    _buildLanguageTile(
                                      theme,
                                      strings,
                                      kSupportedLanguages[index],
                                      activeLang,
                                    ),
                              );
                            }
                            return GridView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    mainAxisExtent: 86,
                                  ),
                              itemCount: kSupportedLanguages.length,
                              itemBuilder: (context, index) =>
                                  _buildLanguageTile(
                                    theme,
                                    strings,
                                    kSupportedLanguages[index],
                                    activeLang,
                                  ),
                            );
                          },
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          border: Border(
                            top: BorderSide(color: theme.colorScheme.outline),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.offline_pin_outlined,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                strings.get('onboarding_subtitle'),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

    return AnimatedSwitcher(
      duration: disableAnimations ? Duration.zero : NakshaMotion.medium,
      switchInCurve: NakshaMotion.emphasized,
      switchOutCurve: Curves.easeInCubic,
      child: page,
    );
  }

  Widget _buildLanguageTile(
    ThemeData theme,
    AppStrings strings,
    SupportedLanguage lang,
    String activeLang,
  ) {
    final isSelected = lang.code == activeLang;
    final isPlaying = _playingSampleCode == lang.code;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${lang.nativeName}, ${lang.englishName}. Tap to choose language.',
      child: NakshaScaleTap(
        child: Card(
          color: isSelected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
            side: BorderSide(
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
            onTap: () => _selectLanguage(lang),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 45,
                      child: Text(
                        lang.code.toUpperCase(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lang.nativeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            color: isSelected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                        if (lang.englishName != lang.nativeName)
                          Text(
                            lang.englishName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: strings.get('onboarding_listen_sample', {
                      'language': lang.englishName,
                    }),
                    iconSize: 26,
                    icon: Icon(
                      isPlaying ? Icons.graphic_eq : Icons.volume_up_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () => _playSample(lang),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    isSelected ? Icons.check_circle : Icons.chevron_right,
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HowItWorksView extends StatelessWidget {
  const _HowItWorksView({
    super.key,
    required this.strings,
    required this.onBackToLanguages,
    required this.onStart,
  });

  final AppStrings strings;
  final VoidCallback onBackToLanguages;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.get('route_onboarding_title'),
          icon: const Icon(Icons.arrow_back),
          onPressed: onBackToLanguages,
        ),
        title: Text(strings.get('onboarding_how_title')),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            NakshaTheme.cardRadius,
                          ),
                          child: Image.asset(
                            'assets/images/meenakshi.jpg',
                            height: 144,
                            fit: BoxFit.cover,
                            semanticLabel: 'Meenakshi Amman Temple, Madurai',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Madurai · எஸ்ஸார் · CC BY 3.0',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        NakshaEntrance(
                          child: _IntroCard(
                            icon: Icons.qr_code_scanner,
                            title: strings.get('onboarding_step1_title'),
                            body: strings.get('onboarding_step1_body'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        NakshaEntrance(
                          delay: const Duration(milliseconds: 90),
                          child: _IntroCard(
                            icon: Icons.headphones_outlined,
                            title: strings.get('onboarding_step2_title'),
                            body: strings.get('onboarding_step2_body'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: NakshaScaleTap(
                    child: FilledButton.icon(
                      onPressed: onStart,
                      icon: const Icon(Icons.arrow_forward),
                      label: Text(strings.get('onboarding_start')),
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: theme.colorScheme.onPrimary,
                        minimumSize: const Size.fromHeight(56),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
              ),
              child: Icon(
                icon,
                size: 32,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(body, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable compact language picker modal invoked from Home (S2) and Map (S4).
Future<void> showQuickLanguagePicker(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.9,
      builder: (context, scrollController) =>
          _QuickLanguageSheet(scrollController: scrollController),
    ),
  );
}

class _QuickLanguageSheet extends ConsumerWidget {
  const _QuickLanguageSheet({required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeLang = ref.watch(languageProvider);
    final strings = ref.watch(stringsProvider);
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  strings.get('route_onboarding_title'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            controller: scrollController,
            itemCount: kSupportedLanguages.length,
            itemBuilder: (context, index) {
              final lang = kSupportedLanguages[index];
              final selected = lang.code == activeLang;
              return ListTile(
                minVerticalPadding: 12,
                leading: Icon(
                  selected ? Icons.check_circle : Icons.translate,
                  color: selected ? theme.colorScheme.primary : null,
                ),
                title: Text(
                  lang.nativeName,
                  style: theme.textTheme.titleMedium?.copyWith(fontSize: 19),
                ),
                subtitle: lang.englishName != lang.nativeName
                    ? Text(lang.englishName)
                    : null,
                trailing: IconButton(
                  tooltip: strings.get('onboarding_listen_sample', {
                    'language': lang.englishName,
                  }),
                  icon: const Icon(Icons.volume_up_outlined),
                  onPressed: () => ref
                      .read(ttsServiceProvider)
                      .speak(
                        lang.samplePhrase,
                        languageCode: lang.code,
                        speed: ref.read(voiceSpeedProvider),
                      ),
                ),
                onTap: () async {
                  await ref
                      .read(languageProvider.notifier)
                      .setLanguage(lang.code);
                  if (context.mounted) Navigator.of(context).pop();
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
