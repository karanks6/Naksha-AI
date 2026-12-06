import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/narration_service.dart';
import '../onboarding/onboarding_screen.dart';
import '../place/place_detail_screen.dart';

/// S6: Full-screen glanceable audio narrator with synced captions,
/// speed selector (`0.75x`, `1.0x`, `1.25x`), fallback banner, and Ask button.
class NarratorScreen extends ConsumerStatefulWidget {
  const NarratorScreen({
    super.key,
    required this.siteId,
    required this.poiId,
    this.autoPlay = true,
  });

  final String siteId;
  final String poiId;
  final bool autoPlay;

  @override
  ConsumerState<NarratorScreen> createState() => _NarratorScreenState();
}

class _NarratorScreenState extends ConsumerState<NarratorScreen> {
  String? _loadedKey;

  void _ensurePoiLoaded(Site site, Poi poi) {
    final key = '${site.id}::${poi.id}';
    if (_loadedKey == key) return;
    _loadedKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(narrationProvider.notifier)
            .loadPoi(site: site, poi: poi, autoPlay: widget.autoPlay),
      );
    });
  }

  Poi? _resolvePoi(Site site) {
    if (site.pois.isEmpty) return null;
    for (final poi in site.pois) {
      if (poi.id == widget.poiId) return poi;
    }
    return site.pois.first;
  }

  Poi? _findNextPoi(Site site, Poi current) {
    final sorted = [...site.pois]..sort((a, b) => a.order.compareTo(b.order));
    final idx = sorted.indexWhere((p) => p.id == current.id);
    if (idx < 0 || idx + 1 >= sorted.length) return null;
    return sorted[idx + 1];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(languageProvider, (_, next) {
      unawaited(ref.read(narrationProvider.notifier).syncLanguage(next));
    });

    final strings = ref.watch(stringsProvider);
    final lang = strings.languageCode;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final siteAsync = ref.watch(siteDetailProvider(widget.siteId));
    final narration = ref.watch(narrationProvider);
    final notifier = ref.read(narrationProvider.notifier);

    return siteAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(strings.get('route_narrator_title'))),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(title: Text(strings.get('route_narrator_title'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(strings.get('error_generic'), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/home'),
                  child: Text(strings.get('nav_home')),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (site) {
        final poi = site == null ? null : _resolvePoi(site);
        if (site == null || poi == null) {
          return Scaffold(
            appBar: AppBar(title: Text(strings.get('route_narrator_title'))),
            body: Center(
              child: FilledButton(
                onPressed: () => context.go('/home'),
                child: Text(strings.get('nav_home')),
              ),
            ),
          );
        }

        _ensurePoiLoaded(site, poi);

        final orderedSegments = [...poi.segments]
          ..sort((a, b) => a.order.compareTo(b.order));
        final activeMatchesPoi = narration.poi?.id == poi.id;
        final total = orderedSegments.length;
        final currentIndex = activeMatchesPoi && total > 0
            ? narration.currentSegmentIndex.clamp(0, total - 1)
            : 0;
        final currentSegment = total > 0 ? orderedSegments[currentIndex] : null;
        final caption = currentSegment?.textFor(lang) ?? poi.shortFactFor(lang);
        final nextPoi = _findNextPoi(site, poi);
        final imagePath = poi.images.isNotEmpty
            ? poi.images.first.file
            : site.thumbnail;
        final imageAttribution = poi.images.isNotEmpty
            ? poi.images.first.attribution
            : site.imageAttribution;
        final isPlaying = activeMatchesPoi && narration.isPlaying;
        final hasPrev = activeMatchesPoi && narration.hasPrevious;
        final hasNext = activeMatchesPoi
            ? narration.hasNext
            : currentIndex + 1 < total;
        final showFallback = activeMatchesPoi && narration.showFallbackNotice;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/site/${site.id}');
                }
              },
            ),
            title: Text(
              '${poi.order}. ${poi.nameFor(lang)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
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
                          NakshaEntrance(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                NakshaTheme.cardRadius,
                              ),
                              child: AspectRatio(
                                aspectRatio: 2.45,
                                child: SiteImage(
                                  path: imagePath,
                                  fallbackQuery: poi.nameFor('en').isNotEmpty
                                      ? poi.nameFor('en')
                                      : site.nameFor('en'),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                          if (imageAttribution.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              imageAttribution,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          if (showFallback) ...[
                            const SizedBox(height: 12),
                            Material(
                              borderRadius: BorderRadius.circular(
                                NakshaTheme.cardRadius,
                              ),
                              color: isDark
                                  ? const Color(0xFF2C2318)
                                  : const Color(0xFFF4EAD8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.info_outline,
                                      size: 20,
                                      color: isDark
                                          ? const Color(0xFFDCC39C)
                                          : const Color(0xFF6B471C),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        strings.get('audio_fallback_note', {
                                          'language': languageByCode(
                                            lang,
                                          ).englishName,
                                        }),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: isDark
                                                  ? const Color(0xFFDCC39C)
                                                  : const Color(0xFF6B471C),
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          if (total > 0) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  strings.get('narrator_segment_of', {
                                    'current': '${currentIndex + 1}',
                                    'total': '$total',
                                  }),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    site.nameFor(lang),
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: (currentIndex + 1) / total,
                              minHeight: 4,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            const SizedBox(height: 16),
                          ],
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(
                                  NakshaTheme.cardRadius,
                                ),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: AnimatedSwitcher(
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : NakshaMotion.fast,
                                switchInCurve: NakshaMotion.emphasized,
                                child: Text(
                                  caption,
                                  key: ValueKey('caption:$currentIndex:$lang'),
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        fontSize: 21,
                                        height: 1.45,
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                            ),
                          ),
                          if (!hasNext && nextPoi != null) ...[
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: () {
                                context.pushReplacement(
                                  '/site/${site.id}/narrator/${nextPoi.id}',
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(
                                  NakshaTheme.minTouchTarget,
                                ),
                              ),
                              icon: const Icon(Icons.arrow_forward),
                              label: Text(
                                '${strings.get('place_next_stop')}: '
                                '${nextPoi.order}. ${nextPoi.nameFor(lang)}',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  _NarratorControlsDeck(
                    strings: strings,
                    isPlaying: isPlaying,
                    hasPrevious: hasPrev,
                    hasNext: hasNext,
                    speed: narration.speed,
                    onPrevious: hasPrev ? notifier.previousSegment : null,
                    onTogglePlayPause: () {
                      if (!activeMatchesPoi) {
                        unawaited(
                          notifier.loadPoi(
                            site: site,
                            poi: poi,
                            autoPlay: true,
                          ),
                        );
                      } else {
                        unawaited(notifier.togglePlayPause());
                      }
                    },
                    onNext: hasNext
                        ? () {
                            if (!activeMatchesPoi) {
                              unawaited(
                                notifier
                                    .loadPoi(
                                      site: site,
                                      poi: poi,
                                      autoPlay: false,
                                    )
                                    .then((_) => notifier.playSegment(1)),
                              );
                            } else {
                              unawaited(notifier.nextSegment());
                            }
                          }
                        : null,
                    onSelectSpeed: notifier.setSpeed,
                    onAskQuestion: () async {
                      await notifier.pause();
                      if (!context.mounted) return;
                      context.push('/ask?siteId=${site.id}&poiId=${poi.id}');
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NarratorControlsDeck extends StatelessWidget {
  const _NarratorControlsDeck({
    required this.strings,
    required this.isPlaying,
    required this.hasPrevious,
    required this.hasNext,
    required this.speed,
    required this.onPrevious,
    required this.onTogglePlayPause,
    required this.onNext,
    required this.onSelectSpeed,
    required this.onAskQuestion,
  });

  final AppStrings strings;
  final bool isPlaying;
  final bool hasPrevious;
  final bool hasNext;
  final double speed;
  final VoidCallback? onPrevious;
  final VoidCallback onTogglePlayPause;
  final VoidCallback? onNext;
  final ValueChanged<double> onSelectSpeed;
  final VoidCallback onAskQuestion;

  static const List<double> _speedOptions = [0.75, 1.0, 1.25];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 0,
      shape: Border(top: BorderSide(color: theme.colorScheme.outline)),
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Semantics(
                    button: true,
                    label: strings.get('narrator_prev'),
                    child: IconButton.outlined(
                      iconSize: 28,
                      constraints: const BoxConstraints(
                        minWidth: 52,
                        minHeight: 52,
                      ),
                      tooltip: strings.get('narrator_prev'),
                      onPressed: onPrevious,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 68,
                    height: 68,
                    child: Semantics(
                      button: true,
                      label: isPlaying
                          ? strings.get('narrator_pause')
                          : strings.get('narrator_play'),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          shape: const CircleBorder(),
                        ),
                        onPressed: onTogglePlayPause,
                        child: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Semantics(
                    button: true,
                    label: strings.get('narrator_next'),
                    child: IconButton.outlined(
                      iconSize: 28,
                      constraints: const BoxConstraints(
                        minWidth: 52,
                        minHeight: 52,
                      ),
                      tooltip: strings.get('narrator_next'),
                      onPressed: onNext,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(
                    strings.get('settings_voice_speed'),
                    style: theme.textTheme.labelLarge,
                  ),
                  ..._speedOptions.map((option) {
                    final selected = (speed - option).abs() < 0.05;
                    final label = option == 1.0
                        ? '1.0x'
                        : option == 0.75
                        ? '0.75x'
                        : '1.25x';
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      onSelected: (_) => onSelectSpeed(option),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: NakshaTheme.primaryButtonHeight,
                child: OutlinedButton.icon(
                  onPressed: onAskQuestion,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: theme.colorScheme.surfaceContainerLow,
                    side: BorderSide(color: theme.colorScheme.outline),
                  ),
                  icon: Icon(
                    Icons.mic_none,
                    color: theme.colorScheme.secondary,
                  ),
                  label: Text(strings.get('narrator_ask')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
