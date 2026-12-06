import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/motion.dart';
import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/nearby_discovery_service.dart';
import '../../services/site_registry_service.dart';

/// Shared cache of live-discovered places before/after full Wikipedia hydration.
class DiscoveredSitesNotifier extends Notifier<Map<String, Site>> {
  @override
  Map<String, Site> build() => const <String, Site>{};

  void putAll(Iterable<Site> sites) {
    final next = Map<String, Site>.from(state);
    var changed = false;
    for (final site in sites) {
      final existing = next[site.id];
      // Preserve richer hydrated record if already populated with POIs.
      if (existing != null && existing.pois.isNotEmpty && site.pois.isEmpty) {
        continue;
      }
      next[site.id] = site;
      changed = true;
    }
    if (changed) {
      state = Map.unmodifiable(next);
    }
  }

  void put(Site site) => putAll([site]);
}

final discoveredSitesCacheProvider =
    NotifierProvider<DiscoveredSitesNotifier, Map<String, Site>>(
      DiscoveredSitesNotifier.new,
    );

/// Loads a hydrated [Site] (with POIs, segments, Q&A) by ID, checking SQLite,
/// live discovery hydration, bundled seed packs, and the Pan-India catalog.
final siteDetailProvider = FutureProvider.family<Site?, String>((
  ref,
  siteId,
) async {
  Site? candidate;
  CatalogueRepo? repo;

  try {
    final resolvedRepo = ref.watch(catalogueRepoProvider);
    repo = resolvedRepo;
    final dbSite = await resolvedRepo.getSiteById(siteId);
    if (dbSite != null) {
      if (dbSite.pois.isNotEmpty || !dbSite.id.startsWith('live-')) {
        return dbSite;
      }
      candidate = dbSite;
    }
  } catch (_) {
    // Fallback for widget tests without SQLite initialization.
  }

  candidate ??= ref.read(discoveredSitesCacheProvider)[siteId];

  if (candidate != null &&
      candidate.pois.isEmpty &&
      candidate.id.startsWith('live-')) {
    try {
      final lang = ref.read(languageProvider);
      final hydrated = await ref
          .read(nearbyDiscoveryServiceProvider)
          .hydrateSite(candidate, languageCode: lang);
      if (repo != null) {
        try {
          await repo.saveDiscoveredSite(hydrated);
        } catch (_) {}
      }
      ref.read(discoveredSitesCacheProvider.notifier).put(hydrated);
      return hydrated;
    } catch (_) {
      return candidate;
    }
  }

  if (candidate != null) {
    return candidate;
  }

  try {
    final raw = await rootBundle.loadString(
      'assets/seed/sites/$siteId/pack.json',
    );
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final siteJson = (decoded['site'] as Map<String, dynamic>?) ?? decoded;
    return Site.fromJson(siteJson, installed: true);
  } catch (_) {}

  final indiaSites = await CatalogueRepo.loadIndiaHeritageCatalogFromAsset();
  for (final s in indiaSites) {
    if (s.id == siteId) return s;
  }

  // Fallback to live Admin-approved Naksha AI Register entry.
  try {
    final remote = await ref
        .read(siteRegistryServiceProvider)
        .fetchApprovedSite(siteId);
    if (remote != null) {
      ref.read(discoveredSitesCacheProvider.notifier).put(remote);
      if (repo != null) {
        try {
          await repo.saveDiscoveredSite(remote);
        } catch (_) {}
      }
      return remote;
    }
  } catch (_) {}

  return null;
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
      appBar: AppBar(title: Text(strings.get('route_place_title'))),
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

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    NakshaEntrance(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              NakshaTheme.cardRadius,
                            ),
                            child: ColoredBox(
                              color: theme.colorScheme.primaryContainer,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AspectRatio(
                                    aspectRatio: 1.95,
                                    child: SiteImage(
                                      path: imageFile,
                                      fallbackQuery:
                                          poi.nameFor('en').isNotEmpty
                                          ? poi.nameFor('en')
                                          : site.nameFor('en'),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      18,
                                      14,
                                      18,
                                      16,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${poi.order} / ${site.pois.length} · ${site.nameFor(lang)}',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          poi.nameFor(lang),
                                          style: theme.textTheme.headlineMedium
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (poi.shortFactFor(lang).isNotEmpty)
                      Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(
                            NakshaTheme.cardRadius,
                          ),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                width: 3.5,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  poi.shortFactFor(lang),
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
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
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(strings.get('place_listen')),
                            style: FilledButton.styleFrom(
                              backgroundColor: theme.colorScheme.primary,
                              foregroundColor: theme.colorScheme.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => context.push(
                              '/ask?siteId=${site.id}&poiId=${poi.id}',
                            ),
                            icon: Icon(
                              Icons.mic_none,
                              color: theme.colorScheme.secondary,
                            ),
                            label: Text(strings.get('place_ask')),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: theme.colorScheme.surface,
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
                                backgroundColor:
                                    theme.colorScheme.primaryContainer,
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
                ),
              ),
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
          strings
              .get('qa_source_prefix', {'source': ''})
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
