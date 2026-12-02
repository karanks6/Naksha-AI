import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';

/// Loads a hydrated [Site] (with POIs, segments, QA) by ID, falling back to
/// bundled seed pack JSON if SQLite is not active in isolated tests.
final siteDetailProvider = FutureProvider.family<Site?, String>((
  ref,
  siteId,
) async {
  try {
    final repo = ref.watch(catalogueRepoProvider);
    final site = await repo.getSiteById(siteId);
    if (site != null) return site;
  } catch (_) {
    // Fallback for widget tests without SQLite initialization.
  }
  try {
    final raw = await rootBundle.loadString(
      'assets/seed/sites/$siteId/pack.json',
    );
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final siteJson = (decoded['site'] as Map<String, dynamic>?) ?? decoded;
    return Site.fromJson(siteJson, installed: true);
  } catch (_) {
    return null;
  }
});

/// S5: POI Detail / Place Page with photo attribution, facts, and narration text.
class PlaceDetailScreen extends ConsumerWidget {
  const PlaceDetailScreen({
    super.key,
    required this.siteId,
    required this.poiId,
  });

  final String siteId;
  final String poiId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final lang = ref.watch(languageProvider);
    final siteAsync = ref.watch(siteDetailProvider(siteId));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('route_place_title')),
      ),
      body: SafeArea(
        child: siteAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: Text(strings.get('error_generic'))),
          data: (site) {
            if (site == null || site.pois.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_off_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(strings.get('error_generic')),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => context.go('/home'),
                        child: Text(strings.get('scanner_back_home')),
                      ),
                    ],
                  ),
                ),
              );
            }

            final poiIndex = site.pois.indexWhere((p) => p.id == poiId);
            final currentIndex = poiIndex >= 0 ? poiIndex : 0;
            final poi = site.pois[currentIndex];
            final nextPoi = currentIndex + 1 < site.pois.length
                ? site.pois[currentIndex + 1]
                : null;

            final imageFile = poi.images.isNotEmpty
                ? poi.images.first.file
                : site.thumbnail;
            final imageAttribution = poi.images.isNotEmpty
                ? poi.images.first.attribution
                : site.imageAttribution;

            final feeIndian = site.entryFeeInr['indian'] ?? 0;
            final feeForeigner = site.entryFeeInr['foreigner'] ?? 0;
            final feeLabel = (feeIndian == 0 && feeForeigner == 0)
                ? strings.get('place_fee_free')
                : strings.get('place_fee_detail', {
                    'indian': feeIndian,
                    'foreigner': feeForeigner,
                  });

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (imageFile.isNotEmpty) ...[
                  SiteImage(
                    path: imageFile,
                    height: 210,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
                  ),
                  if (imageAttribution.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      imageAttribution,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                ],

                Text(
                  '${poi.order} / ${site.pois.length} · ${site.nameFor(lang)}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  poi.nameFor(lang),
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 10),

                if (poi.shortFactFor(lang).isNotEmpty)
                  Card(
                    color: theme.colorScheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        poi.shortFactFor(lang),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),

                // Primary actions: Listen + Ask about this place
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => context.push(
                          '/site/${site.id}/narrator/${poi.id}',
                        ),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(strings.get('place_listen')),
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.secondary,
                          foregroundColor: theme.colorScheme.onSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.push(
                          '/ask?siteId=${site.id}&poiId=${poi.id}',
                        ),
                        icon: const Icon(Icons.mic_none),
                        label: Text(strings.get('place_ask')),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(
                            NakshaTheme.primaryButtonHeight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Facts strip (only fields present in places.json; omit missing)
                _FactsStrip(
                  poi: poi,
                  site: site,
                  feeLabel: feeLabel,
                  strings: strings,
                ),
                const SizedBox(height: 20),

                Text(
                  strings.get('place_narration_heading'),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < poi.segments.length; i++) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Text(
                              '${i + 1}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              poi.segments[i].textFor(lang),
                              style: theme.textTheme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),

                if (nextPoi != null)
                  FilledButton.tonalIcon(
                    onPressed: () => context.pushReplacement(
                      '/site/${site.id}/poi/${nextPoi.id}',
                    ),
                    icon: const Icon(Icons.arrow_forward),
                    label: Text(
                      '${strings.get('place_next_stop')}: ${nextPoi.nameFor(lang)}',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        NakshaTheme.primaryButtonHeight,
                      ),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => context.go('/site/${site.id}'),
                    icon: const Icon(Icons.map_outlined),
                    label: Text(strings.get('route_map_title')),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        NakshaTheme.primaryButtonHeight,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FactsStrip extends StatelessWidget {
  const _FactsStrip({
    required this.poi,
    required this.site,
    required this.feeLabel,
    required this.strings,
  });

  final Poi poi;
  final Site site;
  final String feeLabel;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final rows = <MapEntry<String, String>>[
      if ((poi.facts['builtBy'] ?? '').isNotEmpty)
        MapEntry(strings.get('place_built_by'), poi.facts['builtBy']!),
      if ((poi.facts['period'] ?? '').isNotEmpty)
        MapEntry(strings.get('place_period'), poi.facts['period']!),
      if ((poi.facts['style'] ?? '').isNotEmpty)
        MapEntry(strings.get('place_style'), poi.facts['style']!),
      if (site.timings.isNotEmpty)
        MapEntry(strings.get('place_timings'), site.timings),
      MapEntry(strings.get('place_entry_fee'), feeLabel),
      if ((poi.facts['source'] ?? '').isNotEmpty)
        MapEntry(
          strings.get('qa_source_prefix', {'source': ''})
              .replaceAll(':', '')
              .trim(),
          poi.facts['source']!,
        ),
    ];

    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(
                      rows[i].key,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      rows[i].value,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              if (i + 1 < rows.length) const Divider(height: 18),
            ],
          ],
        ),
      ),
    );
  }
}
