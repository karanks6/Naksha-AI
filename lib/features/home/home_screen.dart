import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/naksha_crest.dart';
import '../../core/permissions.dart';
import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/location_service.dart';
import '../../services/nearby_discovery_service.dart';
import '../../services/site_registry_service.dart';
import '../../services/speech_service.dart';
import '../../services/tile_cache.dart';
import '../onboarding/onboarding_screen.dart';
import '../place/place_detail_screen.dart';

/// Home filter chip categories (Section 12 S2 + live/monument extensions).
enum HomeSiteFilter {
  all,
  nearbyLive,
  temples,
  forts,
  monuments,
  museums,
  unesco,
  downloaded,
}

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
  final MapController _explorerMapController = MapController();
  late final NakshaTileProvider _explorerTileProvider;
  HomeSiteFilter _filter = HomeSiteFilter.all;
  String _query = '';
  Position? _lastPosition;
  Position? _lastDiscoveryPosition;
  DateTime? _lastLocationCheck;
  String? _dismissedBannerSiteId;
  bool _locationPermissionGranted = false;
  PermissionOutcome _permissionOutcome = PermissionOutcome.denied;
  bool _locationServiceDisabled = false;
  bool _isLocatingGps = false;
  bool _isVoiceSearching = false;
  bool _isDiscoveringNearby = false;
  bool _showExplorerMap = false;
  bool _showIntroBanner = true;
  int _liveDiscoveredCount = 0;
  Site? _selectedMapSite;

  @override
  void initState() {
    super.initState();
    _explorerTileProvider = NakshaTileProvider(siteId: 'home-explorer');
    _checkPassiveLocation();
    unawaited(_syncLiveApprovedRegistry());
  }

  Future<void> _syncLiveApprovedRegistry() async {
    try {
      final registrySites = await ref
          .read(siteRegistryServiceProvider)
          .fetchApprovedCatalogue();
      if (!mounted || registrySites.isEmpty) return;
      ref.read(discoveredSitesCacheProvider.notifier).putAll(registrySites);
      try {
        final repo = ref.read(catalogueRepoProvider);
        for (final site in registrySites.take(20)) {
          await repo.saveDiscoveredSite(site);
        }
        ref.invalidate(safeHomeSitesProvider);
      } catch (_) {}
    } catch (_) {}
  }

  @override
  void dispose() {
    _explorerMapController.dispose();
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
      onError: (err) {
        if (!mounted) return;
        setState(() => _isVoiceSearching = false);
        if (SpeechService.isServiceUnavailableError(err)) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.get('qa_mic_service_unavailable'))),
          );
        }
      },
    );

    if (!started && mounted) {
      setState(() => _isVoiceSearching = false);
      final err = speech.lastErrorCode ?? '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            SpeechService.isServiceUnavailableError(err)
                ? strings.get('qa_mic_service_unavailable')
                : strings.get('qa_mic_unavailable'),
          ),
        ),
      );
    }
  }

  /// Resolves live GPS position (seeded immediately with last-known fix if cached).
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
      final locationService = ref.read(locationServiceProvider);
      final outcome = await locationService.resolveLivePosition(
        requestPermission: requestIfNeeded,
        onAcquiringLiveFix: () {
          if (mounted && _lastPosition == null) {
            setState(() => _isLocatingGps = true);
          }
        },
        onCachedFix: (cached) {
          if (!mounted) return;
          if (_lastPosition == null) {
            setState(() {
              _lastPosition = cached;
              _locationPermissionGranted = true;
              _permissionOutcome = PermissionOutcome.granted;
              _locationServiceDisabled = false;
              _showExplorerMap = true;
            });
            unawaited(_discoverNearbyPlaces(cached, force: true));
          }
        },
      );
      if (!mounted) return;

      final granted = outcome.permission == PermissionOutcome.granted;
      setState(() {
        _isLocatingGps = false;
        _permissionOutcome = outcome.permission;
        _locationPermissionGranted = granted;
        _locationServiceDisabled = granted && !outcome.serviceEnabled;
      });

      final pos = outcome.position;
      if (pos != null) {
        final previous = _lastPosition;
        final movedFar =
            previous == null ||
            Geolocator.distanceBetween(
                  previous.latitude,
                  previous.longitude,
                  pos.latitude,
                  pos.longitude,
                ) >
                120;
        setState(() {
          _lastPosition = pos;
          _showExplorerMap = true;
        });
        if (movedFar || requestIfNeeded) {
          try {
            _explorerMapController.move(
              LatLng(pos.latitude, pos.longitude),
              13,
            );
          } catch (_) {}
        }
        unawaited(
          _discoverNearbyPlaces(
            pos,
            force: requestIfNeeded || _liveDiscoveredCount == 0,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLocatingGps = false);
      }
    }
  }

  Future<void> _discoverNearbyPlaces(Position pos, {bool force = false}) async {
    if (_isDiscoveringNearby) return;
    final last = _lastDiscoveryPosition;
    if (!force && last != null) {
      final movedM = Geolocator.distanceBetween(
        last.latitude,
        last.longitude,
        pos.latitude,
        pos.longitude,
      );
      if (movedM < 350) return;
    }

    if (mounted) {
      setState(() => _isDiscoveringNearby = true);
    }

    try {
      final lang = ref.read(languageProvider);
      final knownSites =
          ref.read(safeHomeSitesProvider).asData?.value ?? const <Site>[];
      final discovered = await ref
          .read(nearbyDiscoveryServiceProvider)
          .discoverNearby(
            lat: pos.latitude,
            lng: pos.longitude,
            languageCode: lang,
            knownSites: knownSites,
          );
      if (!mounted) return;
      _lastDiscoveryPosition = pos;
      if (discovered.isNotEmpty) {
        ref.read(discoveredSitesCacheProvider.notifier).putAll(discovered);
        try {
          final repo = ref.read(catalogueRepoProvider);
          for (final site in discovered.take(15)) {
            await repo.saveDiscoveredSite(site);
          }
          ref.invalidate(safeHomeSitesProvider);
        } catch (_) {
          // Safe in tests or when SQLite isn't wired.
        }
      }
      if (mounted) {
        setState(() {
          _liveDiscoveredCount = discovered.length;
        });
      }
    } catch (_) {
      // Offline or rate-limited: preserve existing local and cached places.
    } finally {
      if (mounted) {
        setState(() => _isDiscoveringNearby = false);
      }
    }
  }

  List<Site> _mergeKnownAndLiveSites(
    List<Site> baseSites,
    Map<String, Site> liveCache,
  ) {
    final byId = <String, Site>{for (final s in baseSites) s.id: s};
    for (final entry in liveCache.entries) {
      final existing = byId[entry.key];
      if (existing == null ||
          (existing.pois.isEmpty && entry.value.pois.isNotEmpty)) {
        byId[entry.key] = entry.value;
      }
    }
    return byId.values.toList(growable: false);
  }

  void _zoomExplorerMap(double delta) {
    try {
      final cam = _explorerMapController.camera;
      final nextZoom = (cam.zoom + delta).clamp(4.0, 18.0);
      _explorerMapController.move(cam.center, nextZoom);
    } catch (_) {}
  }

  void _centerExplorerMap(List<Site> sites) {
    try {
      if (_lastPosition != null) {
        _explorerMapController.move(
          LatLng(_lastPosition!.latitude, _lastPosition!.longitude),
          13.0,
        );
      } else if (sites.isNotEmpty) {
        _explorerMapController.move(
          LatLng(sites.first.lat, sites.first.lng),
          6.0,
        );
      }
    } catch (_) {}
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
            HomeSiteFilter.nearbyLive => site.id.startsWith('live-'),
            HomeSiteFilter.temples => site.type == 'temple',
            HomeSiteFilter.forts => site.type == 'fort',
            HomeSiteFilter.monuments => site.type == 'monument',
            HomeSiteFilter.museums =>
              site.type == 'museum' || site.type == 'park',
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

  Future<void> _handleEnableLiveLocation(AppStrings strings) async {
    if (_locationServiceDisabled) {
      await ref.read(locationServiceProvider).openLocationSettings();
      await _checkPassiveLocation(requestIfNeeded: true);
      return;
    }
    if (_permissionOutcome == PermissionOutcome.permanentlyDenied) {
      await AppPermissions.openSettings();
      await _checkPassiveLocation(requestIfNeeded: true);
      return;
    }
    await _showLocationReasonAndRequest(strings);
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
        titleSpacing: 16,
        title: Row(
          children: [
            const NakshaCrest(size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                strings.get('route_home_title'),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (!_showIntroBanner)
            IconButton(
              tooltip: strings.get('home_show_intro'),
              icon: const Icon(Icons.info_outline),
              onPressed: () => setState(() => _showIntroBanner = true),
            ),
          Semantics(
            button: true,
            label: strings.get('settings_language'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: OutlinedButton.icon(
                onPressed: () => showQuickLanguagePicker(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(44, 36),
                  shape: const StadiumBorder(),
                  side: BorderSide(color: theme.colorScheme.outline),
                ),
                icon: const Icon(Icons.translate, size: 16),
                label: Text(
                  languageByCode(lang).nativeName,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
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
          data: (baseSites) {
            final liveCache = ref.watch(discoveredSitesCacheProvider);
            final allSites = _mergeKnownAndLiveSites(baseSites, liveCache);
            final hasLiveSites = allSites.any((s) => s.id.startsWith('live-'));
            final detectedSite = _detectCurrentSite(allSites);
            final nearbySites = _sortByDistance(allSites);
            final filteredSites = _applyFilters(nearbySites);

            return RefreshIndicator(
              onRefresh: () async {
                await Future.wait<void>([
                  _checkPassiveLocation(),
                  _syncLiveApprovedRegistry(),
                ]);
                final pos = _lastPosition;
                if (pos != null) {
                  await _discoverNearbyPlaces(pos, force: true);
                }
                ref.invalidate(safeHomeSitesProvider);
              },
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 640;
                  final horizontalPad = constraints.maxWidth > 840
                      ? (constraints.maxWidth - 840) / 2 + 16
                      : 16.0;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      8,
                      horizontalPad,
                      28,
                    ),
                    children: [
                      if (_showIntroBanner) ...[
                        _HomeIntroductionCard(
                          strings: strings,
                          onDismiss: () =>
                              setState(() => _showIntroBanner = false),
                        ),
                        const SizedBox(height: 10),
                      ],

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
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: theme
                                              .colorScheme
                                              .onPrimaryContainer,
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
                                    () => _dismissedBannerSiteId =
                                        detectedSite.id,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Editorial split quick-action dock: Scan QR (primary) + Ask guide (voice Q&A)
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Semantics(
                              button: true,
                              label: strings.get('home_scan_qr'),
                              child: FilledButton.icon(
                                onPressed: () => context.push('/scanner'),
                                icon: const Icon(
                                  Icons.qr_code_scanner,
                                  size: 20,
                                ),
                                label: Text(
                                  strings.get('home_scan_qr'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: theme.colorScheme.onPrimary,
                                  minimumSize: const Size.fromHeight(48),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  textStyle: theme.textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: OutlinedButton.icon(
                              onPressed: () => context.push('/ask'),
                              icon: Icon(
                                Icons.mic_none,
                                size: 20,
                                color: theme.colorScheme.secondary,
                              ),
                              label: Text(
                                strings.get('home_ask_guide'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: theme.colorScheme.surface,
                                minimumSize: const Size.fromHeight(48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                textStyle: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Near you header + Explorer Map toggle + Find near me CTA
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.get('home_near_you'),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() {
                              _showExplorerMap = !_showExplorerMap;
                            }),
                            icon: Icon(
                              _showExplorerMap ? Icons.map : Icons.map_outlined,
                              size: 18,
                            ),
                            label: Text(
                              strings.get(
                                _showExplorerMap
                                    ? 'home_hide_map'
                                    : 'home_explore_map',
                              ),
                            ),
                          ),
                          if (!_locationPermissionGranted)
                            IconButton(
                              tooltip: strings.get('home_find_nearby'),
                              onPressed: () =>
                                  _showLocationReasonAndRequest(strings),
                              icon: const Icon(Icons.my_location),
                            )
                          else
                            IconButton(
                              tooltip: strings.get('home_find_nearby'),
                              onPressed: _isDiscoveringNearby
                                  ? null
                                  : () async {
                                      final pos = _lastPosition;
                                      if (pos != null) {
                                        await _discoverNearbyPlaces(
                                          pos,
                                          force: true,
                                        );
                                      } else {
                                        await _checkPassiveLocation(
                                          requestIfNeeded: true,
                                        );
                                      }
                                    },
                              icon: _isDiscoveringNearby
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.refresh),
                            ),
                        ],
                      ),
                      if (_isLocatingGps && _lastPosition == null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.get('home_gps_locating'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else if (!_showExplorerMap &&
                          (_lastPosition == null ||
                              _locationServiceDisabled ||
                              _permissionOutcome ==
                                  PermissionOutcome.permanentlyDenied)) ...[
                        const SizedBox(height: 8),
                        _LiveLocationPromptCard(
                          strings: strings,
                          serviceDisabled: _locationServiceDisabled,
                          permanentlyDenied:
                              _permissionOutcome ==
                              PermissionOutcome.permanentlyDenied,
                          onAction: () => _handleEnableLiveLocation(strings),
                        ),
                      ],
                      if (_isDiscoveringNearby) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.get('home_discovering'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else if (_liveDiscoveredCount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          strings.get('home_nearby_found', {
                            'count': '$_liveDiscoveredCount',
                          }),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                      if (_showExplorerMap) ...[
                        const SizedBox(height: 10),
                        _HomeExplorerMapCard(
                          sites: nearbySites,
                          lang: lang,
                          strings: strings,
                          userPosition: _lastPosition,
                          selectedSite: _selectedMapSite,
                          mapController: _explorerMapController,
                          tileProvider: _explorerTileProvider,
                          onSelectSite: (site) =>
                              setState(() => _selectedMapSite = site),
                          onOpenSite: (site) =>
                              context.push('/site/${site.id}'),
                          onZoomIn: () => _zoomExplorerMap(1.0),
                          onZoomOut: () => _zoomExplorerMap(-1.0),
                          onRecenter: () => _centerExplorerMap(nearbySites),
                          formatDistance: (s) {
                            final m = _distanceMeters(s);
                            return m != null
                                ? _formatDistance(strings, m)
                                : null;
                          },
                        ),
                      ],
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 204,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: nearbySites.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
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

                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.get('home_all_sites'),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: Text(
                              '${filteredSites.length}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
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
                                  _isVoiceSearching
                                      ? Icons.mic
                                      : Icons.mic_none,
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
                            if (hasLiveSites) ...[
                              const SizedBox(width: 8),
                              _buildFilterChip(
                                HomeSiteFilter.nearbyLive,
                                strings.get('home_filter_live'),
                              ),
                            ],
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
                              HomeSiteFilter.monuments,
                              strings.get('home_filter_monuments'),
                            ),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              HomeSiteFilter.museums,
                              strings.get('home_filter_museums'),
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
                      else if (wide)
                        for (var i = 0; i < filteredSites.length; i += 2) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _SiteListCard(
                                  site: filteredSites[i],
                                  lang: lang,
                                  strings: strings,
                                  distanceLabel:
                                      _distanceMeters(filteredSites[i]) != null
                                      ? _formatDistance(
                                          strings,
                                          _distanceMeters(filteredSites[i])!,
                                        )
                                      : null,
                                  onTap: () => context.push(
                                    '/site/${filteredSites[i].id}',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: i + 1 < filteredSites.length
                                    ? _SiteListCard(
                                        site: filteredSites[i + 1],
                                        lang: lang,
                                        strings: strings,
                                        distanceLabel:
                                            _distanceMeters(
                                                  filteredSites[i + 1],
                                                ) !=
                                                null
                                            ? _formatDistance(
                                                strings,
                                                _distanceMeters(
                                                  filteredSites[i + 1],
                                                )!,
                                              )
                                            : null,
                                        onTap: () => context.push(
                                          '/site/${filteredSites[i + 1].id}',
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ]
                      else
                        for (final site in filteredSites) ...[
                          _SiteListCard(
                            site: site,
                            lang: lang,
                            strings: strings,
                            distanceLabel: _distanceMeters(site) != null
                                ? _formatDistance(
                                    strings,
                                    _distanceMeters(site)!,
                                  )
                                : null,
                            onTap: () => context.push('/site/${site.id}'),
                          ),
                          const SizedBox(height: 12),
                        ],
                    ],
                  );
                },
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

class _HomeIntroductionCard extends StatelessWidget {
  const _HomeIntroductionCard({required this.strings, required this.onDismiss});

  final AppStrings strings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.get('home_intro_eyebrow'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.get('home_hide_intro'),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: onDismiss,
              ),
            ],
          ),
          Text(
            strings.get('home_intro_title'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            strings.get('home_intro_body'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _IntroPillarChip(
                icon: Icons.spatial_audio_off_outlined,
                label: strings.get('home_intro_pillar_gps'),
              ),
              _IntroPillarChip(
                icon: Icons.map_outlined,
                label: strings.get('home_intro_pillar_offline'),
              ),
              _IntroPillarChip(
                icon: Icons.mic_none,
                label: strings.get('home_intro_pillar_voice'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IntroPillarChip extends StatelessWidget {
  const _IntroPillarChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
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
    final isLive = site.id.startsWith('live-');

    return SizedBox(
      width: 236,
      child: NakshaScaleTap(
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    SiteImage(
                      path: site.thumbnail,
                      fallbackQuery: englishName,
                      height: 104,
                      width: double.infinity,
                    ),
                    if (site.installed || isLive)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface.withValues(
                              alpha: 0.92,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isLive ? Icons.public : Icons.offline_pin,
                                size: 12,
                                color: isLive
                                    ? theme.colorScheme.secondary
                                    : theme.colorScheme.tertiary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isLive
                                    ? strings.get('home_live_badge')
                                    : strings.get('home_downloaded_badge'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (lang != 'en' && englishName != localizedName)
                            ? englishName
                            : '${site.city}, ${site.state}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        distanceLabel ??
                            strings.get('home_duration_min', {
                              'mins': site.durationMin,
                            }),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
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

    return NakshaScaleTap(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SiteImage(
                  path: site.thumbnail,
                  fallbackQuery: englishName,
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
                          if (site.id.startsWith('live-'))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                strings.get('home_live_badge'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          else if (site.installed)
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
      ),
    );
  }
}

class _HomeExplorerMapCard extends StatelessWidget {
  const _HomeExplorerMapCard({
    required this.sites,
    required this.lang,
    required this.strings,
    required this.userPosition,
    required this.selectedSite,
    required this.mapController,
    required this.tileProvider,
    required this.onSelectSite,
    required this.onOpenSite,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
    required this.formatDistance,
  });

  final List<Site> sites;
  final String lang;
  final AppStrings strings;
  final Position? userPosition;
  final Site? selectedSite;
  final MapController mapController;
  final NakshaTileProvider tileProvider;
  final ValueChanged<Site> onSelectSite;
  final ValueChanged<Site> onOpenSite;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onRecenter;
  final String? Function(Site site) formatDistance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final initialCenter = userPosition != null
        ? LatLng(userPosition!.latitude, userPosition!.longitude)
        : (sites.isNotEmpty
              ? LatLng(sites.first.lat, sites.first.lng)
              : const LatLng(22.9734, 78.6569));
    final initialZoom = userPosition != null ? 13.0 : 4.8;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 184,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: isDark
                        ? const Color(0xFF141A17)
                        : const Color(0xFFEAE5D8),
                  ),
                ),
                Positioned.fill(
                  child: FlutterMap(
                    mapController: mapController,
                    options: MapOptions(
                      initialCenter: initialCenter,
                      initialZoom: initialZoom,
                      minZoom: 4.0,
                      maxZoom: 18.0,
                      backgroundColor: Colors.transparent,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: AppConstants.osmTileUrlTemplate,
                        userAgentPackageName: AppConstants.packageId,
                        tileProvider: tileProvider,
                        evictErrorTileStrategy:
                            EvictErrorTileStrategy.notVisibleRespectMargin,
                        errorImage: MemoryImage(kTransparentTileBytes),
                      ),
                      if (userPosition != null)
                        CircleLayer(
                          circles: [
                            CircleMarker(
                              point: LatLng(
                                userPosition!.latitude,
                                userPosition!.longitude,
                              ),
                              radius: 8,
                              color: const Color(0xFF2E5A88),
                              borderStrokeWidth: 2.5,
                              borderColor: Colors.white,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: sites
                            .take(40)
                            .map((site) {
                              final isLive = site.id.startsWith('live-');
                              final isSelected = selectedSite?.id == site.id;
                              return Marker(
                                point: LatLng(site.lat, site.lng),
                                width: isSelected ? 40 : 32,
                                height: isSelected ? 40 : 32,
                                child: GestureDetector(
                                  onTap: () => onSelectSite(site),
                                  child: Tooltip(
                                    message: site.nameFor(lang),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isLive
                                            ? theme.colorScheme.secondary
                                            : theme.colorScheme.primary,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: isSelected ? 3 : 2,
                                        ),
                                      ),
                                      child: Icon(
                                        isLive
                                            ? Icons.place
                                            : Icons.account_balance,
                                        size: isSelected ? 20 : 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            })
                            .toList(growable: false),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 8,
                  top: 8,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MiniMapButton(
                        icon: Icons.my_location,
                        tooltip: strings.get('map_recenter'),
                        onTap: onRecenter,
                      ),
                      const SizedBox(height: 6),
                      _MiniMapButton(
                        icon: Icons.add,
                        tooltip: strings.get('map_zoom_in'),
                        onTap: onZoomIn,
                      ),
                      const SizedBox(height: 4),
                      _MiniMapButton(
                        icon: Icons.remove,
                        tooltip: strings.get('map_zoom_out'),
                        onTap: onZoomOut,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: selectedSite != null
                ? () => onOpenSite(selectedSite!)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: selectedSite == null
                  ? Text(
                      strings.get('home_map_tap_pin'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selectedSite!.nameFor(lang),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                [
                                  if (formatDistance(selectedSite!) != null)
                                    formatDistance(selectedSite!)!,
                                  if (selectedSite!.city.isNotEmpty)
                                    selectedSite!.city,
                                ].join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => onOpenSite(selectedSite!),
                          child: Text(strings.get('onboarding_start')),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniMapButton extends StatelessWidget {
  const _MiniMapButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 2,
      color: theme.colorScheme.surface,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 18)),
        ),
      ),
    );
  }
}

class _LiveLocationPromptCard extends StatelessWidget {
  const _LiveLocationPromptCard({
    required this.strings,
    required this.serviceDisabled,
    required this.permanentlyDenied,
    required this.onAction,
  });

  final AppStrings strings;
  final bool serviceDisabled;
  final bool permanentlyDenied;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isBlocked = serviceDisabled || permanentlyDenied;
    final bodyText = serviceDisabled
        ? strings.get('home_gps_service_off')
        : strings.get('home_gps_prompt_body');
    final ctaLabel = isBlocked
        ? strings.get('home_gps_open_settings')
        : strings.get('home_gps_enable_btn');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              serviceDisabled
                  ? Icons.location_off_outlined
                  : Icons.my_location_outlined,
              size: 20,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.get('home_gps_prompt_title'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  bodyText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.tonal(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(ctaLabel),
          ),
        ],
      ),
    );
  }
}
