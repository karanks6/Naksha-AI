import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/permissions.dart';
import '../../core/site_image.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/speech_service.dart';
import '../onboarding/onboarding_screen.dart';

/// Home filter chip categories (Section 12 S2).
enum HomeSiteFilter { all, temples, forts, unesco, downloaded }

/// Safe wrapper that reads SQLite sites first and falls back to bundled JSON in tests.
final safeHomeSitesProvider = FutureProvider<List<Site>>((ref) async {
  try {
    final repo = ref.watch(catalogueRepoProvider);
    final dbSites = await repo.getAllSites();
    if (dbSites.isNotEmpty) return dbSites;
  } catch (_) {
    // Isolated widget test path without overridden AppDatabase.
  }
  final bundleEntries = await CatalogueRepo.loadBundledCatalogueFromAsset();
  return bundleEntries
      .map(
        (e) => Site(
          id: e.id,
          name: e.name,
          city: e.city,
          state: e.state,
          lat: e.lat,
          lng: e.lng,
          radiusM: e.radiusM,
          type: e.type,
          unesco: e.unesco,
          durationMin: e.durationMin,
          summary: e.summary,
          thumbnail: e.thumbnail,
          imageAttribution: e.imageAttribution,
          packVersion: e.packVersion,
          installed: e.bundled,
        ),
      )
      .toList(growable: false);
});

/// S2: Home / Discover screen — map-first entry, QR primary CTA, nearby & search.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  HomeSiteFilter _filter = HomeSiteFilter.all;
  String _query = '';
  Position? _lastPosition;
  DateTime? _lastLocationCheck;
  String? _dismissedBannerSiteId;
  bool _locationPermissionGranted = false;
  bool _isVoiceSearching = false;

  @override
  void initState() {
    super.initState();
    _checkPassiveLocation();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _toggleVoiceSearch(AppStrings strings) async {
    final speech = ref.read(speechServiceProvider);
    if (_isVoiceSearching) {
      await speech.stopListening();
      if (mounted) setState(() => _isVoiceSearching = false);
      return;
    }

    var outcome = await speech.checkPermission();
    if (outcome != PermissionOutcome.granted && mounted) {
      final allow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.mic_none),
          title: Text(strings.get('home_voice_search')),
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
      if (allow != true || !mounted) return;
      outcome = await speech.requestPermission();
    }
    if (outcome != PermissionOutcome.granted || !mounted) return;

    setState(() => _isVoiceSearching = true);
    final started = await speech.startListening(
      languageCode: strings.languageCode,
      onResult: (words, isFinal) {
        if (!mounted) return;
        _searchController.text = words;
        setState(() {
          _query = words;
          if (isFinal) _isVoiceSearching = false;
        });
      },
      onDone: () {
        if (mounted) setState(() => _isVoiceSearching = false);
      },
      onError: (_) {
        if (mounted) setState(() => _isVoiceSearching = false);
      },
    );

    if (!started && mounted) {
      setState(() => _isVoiceSearching = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('qa_mic_unavailable'))),
      );
    }
  }

  /// Checks GPS only if permission is already granted (no unsolicited dialog on boot).
  Future<void> _checkPassiveLocation({bool requestIfNeeded = false}) async {
    final now = DateTime.now();
    if (!requestIfNeeded &&
        _lastLocationCheck != null &&
        now.difference(_lastLocationCheck!) <
            AppConstants.homeSiteBannerCheckInterval) {
      return;
    }
    _lastLocationCheck = now;

    try {
      var outcome = await AppPermissions.check(AppPermissionType.location);
      if (outcome != PermissionOutcome.granted && requestIfNeeded) {
        outcome = await AppPermissions.request(AppPermissionType.location);
      }
      if (!mounted) return;
      if (outcome != PermissionOutcome.granted) {
        setState(() => _locationPermissionGranted = false);
        return;
      }
      setState(() => _locationPermissionGranted = true);

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (mounted) {
        setState(() => _lastPosition = pos);
      }
    } catch (_) {
      // Location unavailable (e.g., indoors, GPS off, or widget test): keep Home working.
    }
  }

  double? _distanceMeters(Site site) {
    final pos = _lastPosition;
    if (pos == null) return null;
    return Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      site.lat,
      site.lng,
    );
  }

  Site? _detectCurrentSite(List<Site> sites) {
    if (_lastPosition == null) return null;
    Site? closest;
    double? bestDistance;
    for (final site in sites) {
      final d = _distanceMeters(site);
      if (d != null && d <= site.radiusM) {
        if (bestDistance == null || d < bestDistance) {
          closest = site;
          bestDistance = d;
        }
      }
    }
    if (closest != null && closest.id == _dismissedBannerSiteId) {
      return null;
    }
    return closest;
  }

  List<Site> _applyFilters(List<Site> sites) {
    return sites
        .where((site) {
          final matchesFilter = switch (_filter) {
            HomeSiteFilter.all => true,
            HomeSiteFilter.temples => site.type == 'temple',
            HomeSiteFilter.forts => site.type == 'fort',
            HomeSiteFilter.unesco => site.unesco,
            HomeSiteFilter.downloaded => site.installed,
          };
          if (!matchesFilter) return false;
          return site.matchesQuery(_query);
        })
        .toList(growable: false);
  }

  List<Site> _sortByDistance(List<Site> sites) {
    final copy = List<Site>.of(sites);
    if (_lastPosition != null) {
      copy.sort((a, b) {
        final da = _distanceMeters(a) ?? double.infinity;
        final db = _distanceMeters(b) ?? double.infinity;
        return da.compareTo(db);
      });
    }
    return copy;
  }

  String _formatDistance(AppStrings strings, double meters) {
    if (meters < 1000) {
      return strings.get('home_distance_m', {'m': meters.round()});
    }
    final km = (meters / 1000).toStringAsFixed(1);
    return strings.get('home_distance_km', {'km': km});
  }

  Future<void> _showLocationReasonAndRequest(AppStrings strings) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.my_location),
        title: Text(strings.get('home_near_you')),
        content: Text(strings.get('permission_location_reason')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
    if (proceed == true) {
      await _checkPassiveLocation(requestIfNeeded: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final lang = ref.watch(languageProvider);
    final sitesAsync = ref.watch(safeHomeSitesProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          strings.get('route_home_title'),
          style: theme.textTheme.titleLarge,
        ),
        actions: [
          Semantics(
            button: true,
            label: strings.get('settings_language'),
            child: TextButton.icon(
              onPressed: () => showQuickLanguagePicker(context),
              icon: const Icon(Icons.translate),
              label: Text(languageByCode(lang).nativeName),
            ),
          ),
          IconButton(
            tooltip: strings.get('tab_settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: sitesAsync.when(
          loading: () => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Text(strings.get('home_preparing_guide')),
              ],
            ),
          ),
          error: (_, __) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    strings.get('error_generic'),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          data: (allSites) {
            final detectedSite = _detectCurrentSite(allSites);
            final nearbySites = _sortByDistance(allSites);
            final filteredSites = _applyFilters(nearbySites);

            return RefreshIndicator(
              onRefresh: () async {
                await _checkPassiveLocation();
                ref.invalidate(safeHomeSitesProvider);
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // F3: GPS site auto-detection banner
                  if (detectedSite != null) ...[
                    Card(
                      color: theme.colorScheme.primaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(
                              Icons.place,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                strings.get('home_at_site_banner', {
                                  'site': detectedSite.nameFor(lang),
                                }),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () =>
                                  context.push('/site/${detectedSite.id}'),
                              child: Text(strings.get('onboarding_start')),
                            ),
                            IconButton(
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).closeButtonTooltip,
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(
                                () => _dismissedBannerSiteId = detectedSite.id,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Dominant primary entry point: Scan QR (>= 64dp tall)
                  Semantics(
                    button: true,
                    label: strings.get('home_scan_qr'),
                    child: FilledButton.icon(
                      onPressed: () => context.push('/scanner'),
                      icon: const Icon(Icons.qr_code_scanner, size: 28),
                      label: Text(strings.get('home_scan_qr')),
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.secondary,
                        foregroundColor: theme.colorScheme.onSecondary,
                        minimumSize: const Size.fromHeight(66),
                        textStyle: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Near you header + optional contextual GPS button
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.get('home_near_you'),
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      if (!_locationPermissionGranted)
                        TextButton.icon(
                          onPressed: () =>
                              _showLocationReasonAndRequest(strings),
                          icon: const Icon(Icons.my_location, size: 18),
                          label: Text(strings.get('home_near_you')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 212,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: nearbySites.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final site = nearbySites[index];
                        final distanceM = _distanceMeters(site);
                        return _NearbySiteCard(
                          site: site,
                          lang: lang,
                          strings: strings,
                          distanceLabel: distanceM != null
                              ? _formatDistance(strings, distanceM)
                              : null,
                          onTap: () => context.push('/site/${site.id}'),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 24),
                  Text(
                    strings.get('home_all_sites'),
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),

                  // Search field matching across all languages, city, state
                  TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: strings.get('home_search_hint'),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_query.isNotEmpty)
                            IconButton(
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).deleteButtonTooltip,
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                          IconButton(
                            tooltip: strings.get('home_voice_search'),
                            icon: Icon(
                              _isVoiceSearching ? Icons.mic : Icons.mic_none,
                              color: _isVoiceSearching
                                  ? theme.colorScheme.secondary
                                  : null,
                            ),
                            onPressed: () => _toggleVoiceSearch(strings),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Filter chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip(
                          HomeSiteFilter.all,
                          strings.get('home_filter_all'),
                        ),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                          HomeSiteFilter.temples,
                          strings.get('home_filter_temples'),
                        ),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                          HomeSiteFilter.forts,
                          strings.get('home_filter_forts'),
                        ),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                          HomeSiteFilter.unesco,
                          strings.get('home_filter_unesco'),
                        ),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                          HomeSiteFilter.downloaded,
                          strings.get('home_filter_downloaded'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  if (filteredSites.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off,
                              size: 40,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              strings.get('home_empty_sites'),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _query = '';
                                  _filter = HomeSiteFilter.all;
                                });
                              },
                              child: Text(strings.get('home_filter_all')),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final site in filteredSites) ...[
                      _SiteListCard(
                        site: site,
                        lang: lang,
                        strings: strings,
                        distanceLabel: _distanceMeters(site) != null
                            ? _formatDistance(strings, _distanceMeters(site)!)
                            : null,
                        onTap: () => context.push('/site/${site.id}'),
                      ),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterChip(HomeSiteFilter value, String label) {
    final selected = _filter == value;
    return FilterChip(
      selected: selected,
      label: Text(label),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) => setState(() => _filter = value),
    );
  }
}

class _NearbySiteCard extends StatelessWidget {
  const _NearbySiteCard({
    required this.site,
    required this.lang,
    required this.strings,
    required this.distanceLabel,
    required this.onTap,
  });

  final Site site;
  final String lang;
  final AppStrings strings;
  final String? distanceLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizedName = site.nameFor(lang);
    final englishName = site.nameFor('en');

    return SizedBox(
      width: 248,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SiteImage(
                path: site.thumbnail,
                height: 104,
                width: double.infinity,
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      localizedName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (lang != 'en' && englishName != localizedName)
                      Text(
                        englishName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (site.installed) ...[
                          Icon(
                            Icons.check_circle,
                            size: 16,
                            color: theme.colorScheme.tertiary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            distanceLabel ??
                                strings.get('home_duration_min', {
                                  'mins': site.durationMin,
                                }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SiteListCard extends StatelessWidget {
  const _SiteListCard({
    required this.site,
    required this.lang,
    required this.strings,
    required this.distanceLabel,
    required this.onTap,
  });

  final Site site;
  final String lang;
  final AppStrings strings;
  final String? distanceLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizedName = site.nameFor(lang);
    final englishName = site.nameFor('en');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SiteImage(
                path: site.thumbnail,
                width: 92,
                height: 92,
                borderRadius: BorderRadius.circular(10),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      localizedName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (lang != 'en' && englishName != localizedName)
                      Text(
                        englishName,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '${site.city}, ${site.state}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (site.installed)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle,
                                size: 16,
                                color: theme.colorScheme.tertiary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                strings.get('home_downloaded_badge'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.tertiary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        Text(
                          strings.get('home_duration_min', {
                            'mins': site.durationMin,
                          }),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (distanceLabel != null)
                          Text(
                            distanceLabel!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
