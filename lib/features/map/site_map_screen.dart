import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/permissions.dart';
import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/location_service.dart';
import '../../services/narration_service.dart';
import '../../services/tile_cache.dart';
import '../../services/tts_service.dart';
import '../home/home_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../place/place_detail_screen.dart';

/// S4: Interactive OSM site map, geofence-driven tour controller, and peek sheet.
class SiteMapScreen extends ConsumerStatefulWidget {
  const SiteMapScreen({
    super.key,
    required this.siteId,
    this.initialFocusPoiId,
  });

  final String siteId;
  final String? initialFocusPoiId;

  @override
  ConsumerState<SiteMapScreen> createState() => _SiteMapScreenState();
}

class _SiteMapScreenState extends ConsumerState<SiteMapScreen>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  final StreamController<void> _tileResetController =
      StreamController<void>.broadcast();
  late final AnimationController _pulseController;
  late NakshaTileProvider _tileProvider;
  late GeofenceEngine _engine;

  LocationService? _locationService;
  Site? _loadedSite;
  Poi? _selectedPoi;
  Position? _userPosition;
  GeofenceEvaluation? _lastEval;
  Map<String, double> _displayedDistances = const <String, double>{};
  DateTime? _lastDistanceUiUpdate;

  bool _tourActive = false;
  bool _narrationPaused = false;
  DateTime? _tourStartedAt;
  String? _activeVisitId;
  bool _startingTour = false;
  String? _lastTriggeredPoiNavigated;
  int _tileSuccessCount = 0;
  int _tileErrorCount = 0;
  bool _tilesUnavailable = false;
  bool _autoRetriedAfterMirrorRecovery = false;

  @override
  void initState() {
    super.initState();
    _tileProvider = _createTileProvider(widget.siteId);
    _engine = GeofenceEngine();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _restoreLastVisit();
    _initPassiveUserPosition();
  }

  /// Passively fetches live user location (when permission is already granted)
  /// so the blue dot & stop distances appear on the site map even before tour start.
  Future<void> _initPassiveUserPosition() async {
    try {
      final locationService = ref.read(locationServiceProvider);
      final outcome = await locationService.resolveLivePosition(
        requestPermission: false,
        onCachedFix: (cached) {
          if (!mounted || _userPosition != null) return;
          setState(() => _userPosition = cached);
          if (_loadedSite != null) {
            _handlePosition(_loadedSite!, cached);
          }
        },
      );
      if (!mounted) return;
      final pos = outcome.position;
      if (pos != null) {
        setState(() => _userPosition = pos);
        if (_loadedSite != null) {
          _handlePosition(_loadedSite!, pos);
        }
      }
    } catch (_) {
      // Safe no-op in headless widget tests or when location is disabled.
    }
  }

  NakshaTileProvider _createTileProvider(String siteId) {
    return NakshaTileProvider(
      siteId: siteId,
      onNetworkResult: _handleTileNetworkResult,
    );
  }

  void _handleTileNetworkResult(bool succeeded) {
    if (!mounted) return;
    if (succeeded) {
      final hadEarlyErrors = _tileErrorCount > 0;
      _tileSuccessCount++;
      _tileErrorCount = 0;
      if (_tilesUnavailable) {
        setState(() => _tilesUnavailable = false);
      }
      // Once a fallback mirror succeeds, reload any early visible tiles that failed
      // against an initially unreachable mirror.
      if (hadEarlyErrors && !_autoRetriedAfterMirrorRecovery) {
        _autoRetriedAfterMirrorRecovery = true;
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (mounted && !_tileResetController.isClosed) {
            _tileResetController.add(null);
          }
        });
      }
      return;
    }
    _tileErrorCount++;
    if (!_tilesUnavailable && _tileSuccessCount == 0 && _tileErrorCount >= 4) {
      setState(() => _tilesUnavailable = true);
    }
  }

  void _retryTiles() {
    if (!mounted) return;
    setState(() {
      _tileErrorCount = 0;
      _tilesUnavailable = false;
      _autoRetriedAfterMirrorRecovery = false;
    });
    if (!_tileResetController.isClosed) {
      _tileResetController.add(null);
    }
  }

  void _zoomBy(double delta) {
    try {
      final camera = _mapController.camera;
      final nextZoom = (camera.zoom + delta).clamp(
        AppConstants.siteMapMinZoom,
        AppConstants.siteMapMaxZoom,
      );
      _mapController.move(camera.center, nextZoom);
    } catch (_) {
      // Ignore if controller is not attached in isolated widget tests.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
    } else if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant SiteMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.siteId != widget.siteId) {
      _stopActiveTourResources();
      _tileProvider = _createTileProvider(widget.siteId);
      _engine = GeofenceEngine();
      _loadedSite = null;
      _selectedPoi = null;
      _userPosition = null;
      _lastEval = null;
      _displayedDistances = const <String, double>{};
      _tourActive = false;
      _narrationPaused = false;
      _activeVisitId = null;
      _lastTriggeredPoiNavigated = null;
      _tileSuccessCount = 0;
      _tileErrorCount = 0;
      _tilesUnavailable = false;
      _autoRetriedAfterMirrorRecovery = false;
      _restoreLastVisit();
      _initPassiveUserPosition();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _stopActiveTourResources();
    _tileResetController.close();
    _mapController.dispose();
    super.dispose();
  }

  void _stopActiveTourResources() {
    unawaited(_locationService?.stopTourStream() ?? Future<void>.value());
    unawaited(_disableWakelockSafely());
  }

  Future<void> _enableWakelockSafely() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {
      // Ignored in desktop or widget-test runners.
    }
  }

  Future<void> _disableWakelockSafely() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Ignored in desktop or widget-test runners.
    }
  }

  Future<void> _restoreLastVisit() async {
    try {
      final repo = ref.read(catalogueRepoProvider);
      final visits = await repo.getVisitsForSite(widget.siteId);
      if (!mounted || visits.isEmpty) return;
      final latest = visits.first;
      if (!latest.completed) {
        setState(() {
          _activeVisitId = latest.id;
          _engine.reset(initialVisited: latest.poisVisited.toSet());
        });
      }
    } catch (_) {
      // Isolated tests may omit AppDatabase initialization.
    }
  }

  Future<void> _persistVisit({required bool completed}) async {
    if (_activeVisitId == null || _tourStartedAt == null) return;
    try {
      final repo = ref.read(catalogueRepoProvider);
      await repo.saveVisit(
        Visit(
          id: _activeVisitId!,
          siteId: widget.siteId,
          startedAt: _tourStartedAt!,
          poisVisited: _engine.visitedPoiIds.toList(growable: false),
          completed: completed,
        ),
      );
    } catch (_) {
      // Safe fallback when DB is not wired in isolated widget tests.
    }
  }

  Future<void> _speakIfNotPaused(String text) async {
    if (_narrationPaused || text.trim().isEmpty) return;
    final s = ref.read(stringsProvider);
    final speed = ref.read(voiceSpeedProvider);
    await ref
        .read(ttsServiceProvider)
        .speak(text, languageCode: s.languageCode, speed: speed);
  }

  Future<void> _startTour(Site site) async {
    if (_startingTour || _tourActive) return;
    _startingTour = true;
    final s = ref.read(stringsProvider);
    final lang = s.languageCode;
    final locationService = ref.read(locationServiceProvider);
    _locationService = locationService;

    try {
      var canTrackGps = false;
      var permissionOutcome = PermissionOutcome.denied;
      try {
        permissionOutcome = await locationService.checkPermission();
        if (permissionOutcome != PermissionOutcome.granted && mounted) {
          final userChoice = await _showLocationReasonDialog(s);
          if (!mounted) return;
          if (userChoice == _LocationPromptChoice.allowGps) {
            permissionOutcome = await locationService.requestPermission();
            if (permissionOutcome == PermissionOutcome.permanentlyDenied &&
                mounted) {
              await _showPermanentlyDeniedDialog(s);
            }
          }
        }
        if (permissionOutcome == PermissionOutcome.granted) {
          canTrackGps = await locationService.isServiceEnabled();
        }
      } catch (_) {
        canTrackGps = false;
      }

      if (!mounted) return;

      _tourStartedAt ??= DateTime.now();
      _activeVisitId ??= '${site.id}-${_tourStartedAt!.millisecondsSinceEpoch}';
      _engine.setForcedManualMode(!canTrackGps);

      setState(() {
        _loadedSite = site;
        _tourActive = true;
        _narrationPaused = false;
      });

      await _enableWakelockSafely();
      await _persistVisit(completed: false);

      if (canTrackGps) {
        try {
          locationService.startTourStream(
            onPosition: (position) => _handlePosition(site, position),
            onError: (_) {
              if (!mounted) return;
              setState(() => _engine.setForcedManualMode(true));
              unawaited(_speakIfNotPaused(s.get('gps_weak')));
            },
          );
        } catch (_) {
          if (mounted) {
            setState(() => _engine.setForcedManualMode(true));
          }
        }
      }

      final welcomePrompt = canTrackGps
          ? s.get('site_arrival', {
              'site': site.nameFor(lang),
              'n': '${site.pois.length}',
              'mins': '${site.durationMin}',
            })
          : s.get('gps_weak');
      await _speakIfNotPaused(welcomePrompt);
    } finally {
      _startingTour = false;
    }
  }

  void _handlePosition(Site site, Position position) {
    if (!mounted) return;
    final now = DateTime.now();
    final eval = _engine.evaluate(
      pois: site.pois,
      lat: position.latitude,
      lng: position.longitude,
      accuracyM: position.accuracy,
      now: now,
    );

    final shouldThrottleDistance =
        _lastDistanceUiUpdate != null &&
        now.difference(_lastDistanceUiUpdate!) <
            AppConstants.homeDistanceThrottle &&
        eval.triggeredPoi == null &&
        !eval.enteredManualMode &&
        !eval.recoveredFromManualMode;

    if (!shouldThrottleDistance) {
      _lastDistanceUiUpdate = now;
      _displayedDistances = eval.distancesByPoiId;
    }

    setState(() {
      _userPosition = position;
      _lastEval = eval;
    });

    final s = ref.read(stringsProvider);
    final lang = s.languageCode;

    if (eval.enteredManualMode) {
      unawaited(_speakIfNotPaused(s.get('gps_weak')));
    }

    final triggered = eval.triggeredPoi;
    if (triggered != null &&
        _tourActive &&
        _lastTriggeredPoiNavigated != triggered.id) {
      _lastTriggeredPoiNavigated = triggered.id;
      unawaited(_onPoiTriggered(site, triggered, s, lang));
    }
  }

  Future<void> _onPoiTriggered(
    Site site,
    Poi poi,
    AppStrings s,
    String lang,
  ) async {
    await _persistVisit(completed: false);
    final tourPrefs = ref.read(tourPreferencesProvider);
    if (tourPrefs.vibration) {
      final LocationService locService =
          _locationService ??
          ref.read<LocationService>(locationServiceProvider);
      await locService.triggerArrivalVibration();
    }
    if (!mounted) return;

    setState(() {
      _selectedPoi = poi;
    });

    await _speakIfNotPaused(
      s.get('poi_arrival', {'k': '${poi.order}', 'poiName': poi.nameFor(lang)}),
    );

    if (!mounted || !tourPrefs.autoNarration) return;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (isCurrentRoute) {
      context.push('/site/${site.id}/narrator/${poi.id}');
    }
  }

  Future<void> _endTour(Site site) async {
    final s = ref.read(stringsProvider);
    final lang = s.languageCode;

    unawaited(ref.read(narrationProvider.notifier).stopAll());
    _stopActiveTourResources();
    await _persistVisit(completed: true);
    if (!mounted) return;

    final visitedCount = _engine.visitedPoiIds.length;
    final totalCount = site.pois.length;
    final elapsedMin = math.max(
      1,
      DateTime.now().difference(_tourStartedAt ?? DateTime.now()).inMinutes,
    );

    final allSites =
        ref.read(safeHomeSitesProvider).asData?.value ?? const <Site>[];
    final nearestOther = _findNearestOtherSite(site, allSites);

    final nextSiteLine = nearestOther == null
        ? ''
        : s.get('next_site_line', {
            'nextSite': nearestOther.site.nameFor(lang),
            'km': nearestOther.distanceKm.toStringAsFixed(0),
          });

    final endSpeech = s.get('tour_end', {
      'site': site.nameFor(lang),
      'visited': '$visitedCount',
      'total': '$totalCount',
      'mins': '$elapsedMin',
      'nextSiteLine': nextSiteLine,
    });

    setState(() {
      _tourActive = false;
    });

    unawaited(_speakIfNotPaused(endSpeech));

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(s.get('summary_title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.get('summary_stops_explored', {
                  'visited': '$visitedCount',
                  'total': '$totalCount',
                  'mins': '$elapsedMin',
                }),
              ),
              if (nearestOther != null) ...[
                const SizedBox(height: 16),
                Text(
                  s.get('summary_next_site'),
                  style: Theme.of(dialogContext).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  '${nearestOther.site.nameFor(lang)} • '
                  '${s.get('home_distance_km', {'km': nearestOther.distanceKm.toStringAsFixed(0)})}',
                ),
              ],
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final shareBody =
                    '${site.nameFor(lang)} — ${s.get('summary_stops_explored', {'visited': '$visitedCount', 'total': '$totalCount', 'mins': '$elapsedMin'})}';
                try {
                  await SharePlus.instance.share(
                    ShareParams(text: shareBody, subject: site.nameFor(lang)),
                  );
                } catch (_) {}
              },
              icon: const Icon(Icons.share_outlined, size: 18),
              label: Text(s.get('summary_share')),
            ),
            if (nearestOther != null)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  context.go('/site/${nearestOther.site.id}');
                },
                child: Text(nearestOther.site.nameFor(lang)),
              ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                context.go('/');
              },
              child: Text(s.get('nav_home')),
            ),
          ],
        );
      },
    );
  }

  _NearbySite? _findNearestOtherSite(Site current, List<Site> candidates) {
    _NearbySite? best;
    for (final candidate in candidates) {
      if (candidate.id == current.id) continue;
      final meters = Geolocator.distanceBetween(
        current.lat,
        current.lng,
        candidate.lat,
        candidate.lng,
      );
      final km = meters / 1000.0;
      if (best == null || km < best.distanceKm) {
        best = _NearbySite(site: candidate, distanceKm: km);
      }
    }
    return best;
  }

  Future<_LocationPromptChoice> _showLocationReasonDialog(AppStrings s) async {
    final result = await showDialog<_LocationPromptChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.location_on_outlined),
        title: Text(s.get('map_start_tour')),
        content: Text(s.get('permission_location_reason')),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(ctx).pop(_LocationPromptChoice.manual),
            child: Text(s.get('map_manual_mode')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(_LocationPromptChoice.allowGps),
            child: Text(s.get('onboarding_start')),
          ),
        ],
      ),
    );
    return result ?? _LocationPromptChoice.manual;
  }

  Future<void> _showPermanentlyDeniedDialog(AppStrings s) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.get('map_manual_mode')),
        content: Text(s.get('permission_location_reason')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.get('map_close')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(openAppSettings());
            },
            child: Text(s.get('tab_settings')),
          ),
        ],
      ),
    );
  }

  Future<void> _togglePauseResume(Site site) async {
    final s = ref.read(stringsProvider);
    final lang = s.languageCode;
    final nextPaused = !_narrationPaused;
    setState(() {
      _narrationPaused = nextPaused;
    });

    if (nextPaused) {
      await ref.read(narrationProvider.notifier).pause();
      await ref.read(ttsServiceProvider).stop();
    } else {
      final narration = ref.read(narrationProvider);
      if (narration.poi != null && narration.segments.isNotEmpty) {
        await ref.read(narrationProvider.notifier).resume();
      } else {
        final poi =
            _selectedPoi ??
            _lastEval?.nearestUnvisitedPoi ??
            (site.pois.isNotEmpty ? site.pois.first : null);
        if (poi != null) {
          await _speakIfNotPaused(
            '${s.get('poi_arrival', {'k': '${poi.order}', 'poiName': poi.nameFor(lang)})} ${poi.shortFactFor(lang)}',
          );
        }
      }
    }
  }

  void _openListenForPoi(Site site, Poi poi) {
    setState(() {
      _engine.markVisited(poi.id);
      _selectedPoi = poi;
    });
    unawaited(_persistVisit(completed: false));
    unawaited(ref.read(ttsServiceProvider).stop());
    context.push('/site/${site.id}/narrator/${poi.id}');
  }

  void _recenterMap(Site site) {
    // Recenter to the user's live dot only if they are actually at/near this site
    // (< 5 km); otherwise focus back onto the monument itself so remote browsing never jumps away.
    var target = LatLng(site.lat, site.lng);
    final pos = _userPosition;
    if (pos != null) {
      final distM = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        site.lat,
        site.lng,
      );
      if (distM <= 5000) {
        target = LatLng(pos.latitude, pos.longitude);
      }
    }
    try {
      _mapController.move(target, AppConstants.siteMapDefaultZoom);
    } catch (_) {
      // Ignore if map controller is not yet attached in headless tests.
    }
  }

  void _initInitialFocusIfNeeded(Site site) {
    if (_loadedSite?.id == site.id) return;
    _loadedSite = site;
    final focusId = widget.initialFocusPoiId;
    if (focusId != null && focusId.isNotEmpty) {
      for (final poi in site.pois) {
        if (poi.id == focusId) {
          _selectedPoi = poi;
          break;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final lang = s.languageCode;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final siteAsync = ref.watch(siteDetailProvider(widget.siteId));

    return siteAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(s.get('route_map_title'))),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: Text(s.get('route_map_title'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.get('error_generic'), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/'),
                  child: Text(s.get('nav_home')),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (site) {
        if (site == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.get('route_map_title'))),
            body: Center(
              child: FilledButton(
                onPressed: () => context.go('/'),
                child: Text(s.get('nav_home')),
              ),
            ),
          );
        }

        _initInitialFocusIfNeeded(site);
        final orderedPois = [...site.pois]
          ..sort((a, b) => a.order.compareTo(b.order));
        final visitedIds = _engine.visitedPoiIds;
        final suggestedPoi =
            _lastEval?.nearestUnvisitedPoi ??
            orderedPois.where((p) => !visitedIds.contains(p.id)).firstOrNull;
        final isWeakGps =
            _engine.isManualMode ||
            (_userPosition != null &&
                _userPosition!.accuracy > AppConstants.weakGpsBannerAccuracyM);

        final nearestDistance = suggestedPoi != null
            ? _displayedDistances[suggestedPoi.id]
            : null;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/');
                }
              },
            ),
            title: Text(
              site.nameFor(lang),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: isDark
                      ? const Color(0xFF141A17)
                      : const Color(0xFFEAE5D8),
                  child: CustomPaint(
                    painter: _CartographicGridPainter(isDark: isDark),
                  ),
                ),
              ),
              Positioned.fill(
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _selectedPoi != null
                        ? LatLng(_selectedPoi!.lat, _selectedPoi!.lng)
                        : LatLng(site.lat, site.lng),
                    initialZoom: AppConstants.siteMapDefaultZoom,
                    minZoom: AppConstants.siteMapMinZoom,
                    maxZoom: AppConstants.siteMapMaxZoom,
                    backgroundColor: Colors.transparent,
                    onTap: (_, _) {
                      if (_selectedPoi != null) {
                        setState(() => _selectedPoi = null);
                      }
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: AppConstants.osmTileUrlTemplate,
                      userAgentPackageName: AppConstants.packageId,
                      minZoom: AppConstants.siteMapMinZoom,
                      maxZoom: AppConstants.siteMapMaxZoom,
                      tileProvider: _tileProvider,
                      evictErrorTileStrategy:
                          EvictErrorTileStrategy.notVisibleRespectMargin,
                      errorImage: MemoryImage(kTransparentTileBytes),
                      reset: _tileResetController.stream,
                    ),
                    if (orderedPois.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: orderedPois
                                .map((p) => LatLng(p.lat, p.lng))
                                .toList(growable: false),
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.6,
                            ),
                            strokeWidth: 4.0,
                          ),
                        ],
                      ),
                    if (_userPosition != null)
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: LatLng(
                              _userPosition!.latitude,
                              _userPosition!.longitude,
                            ),
                            radius: _userPosition!.accuracy.clamp(4.0, 90.0),
                            useRadiusInMeter: true,
                            color: const Color(
                              0xFF2E5A88,
                            ).withValues(alpha: 0.14),
                            borderStrokeWidth: 1.5,
                            borderColor: const Color(
                              0xFF2E5A88,
                            ).withValues(alpha: 0.45),
                          ),
                          CircleMarker(
                            point: LatLng(
                              _userPosition!.latitude,
                              _userPosition!.longitude,
                            ),
                            radius: 8,
                            color: const Color(0xFF2E5A88),
                            borderStrokeWidth: 2.5,
                            borderColor: Colors.white,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      rotate: true,
                      markers: orderedPois
                          .map((poi) {
                            final isVisited = visitedIds.contains(poi.id);
                            final isSuggested =
                                !isVisited && suggestedPoi?.id == poi.id;
                            final isSelected = _selectedPoi?.id == poi.id;
                            final distM = _displayedDistances[poi.id];

                            final scheme = Theme.of(context).colorScheme;
                            final (pinColor, pinInk) = isVisited
                                ? (scheme.tertiary, scheme.onTertiary)
                                : isSuggested
                                ? (scheme.secondary, scheme.onSecondary)
                                : (scheme.primary, scheme.onPrimary);

                            final semanticLabel = distM != null
                                ? s.get(
                                    isVisited
                                        ? 'map_pin_semantics_visited'
                                        : 'map_pin_semantics_unvisited',
                                    {
                                      'k': '${poi.order}',
                                      'poi': poi.nameFor(lang),
                                      'm': '${distM.round()}',
                                    },
                                  )
                                : s.get(
                                    isVisited
                                        ? 'map_pin_semantics_no_gps_visited'
                                        : 'map_pin_semantics_no_gps_unvisited',
                                    {
                                      'k': '${poi.order}',
                                      'poi': poi.nameFor(lang),
                                    },
                                  );

                            return Marker(
                              point: LatLng(poi.lat, poi.lng),
                              width: 56,
                              height: 56,
                              child: _PoiPinWidget(
                                order: poi.order,
                                color: pinColor,
                                ink: pinInk,
                                isVisited: isVisited,
                                isSuggested: isSuggested,
                                isSelected: isSelected,
                                reduceMotion: reduceMotion,
                                pulseAnimation: _pulseController,
                                semanticLabel: semanticLabel,
                                onTap: () {
                                  setState(() => _selectedPoi = poi);
                                  try {
                                    _mapController.move(
                                      LatLng(poi.lat, poi.lng),
                                      AppConstants.siteMapDefaultZoom,
                                    );
                                  } catch (_) {}
                                },
                              ),
                            );
                          })
                          .toList(growable: false),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 8,
                left: 12,
                right: 12,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _MapControlPillButton(
                            icon: Icons.my_location,
                            tooltip: s.get('map_recenter'),
                            onPressed: () => _recenterMap(site),
                          ),
                          const Spacer(),
                          _MapControlPillButton(
                            icon: Icons.translate,
                            label: lang.toUpperCase(),
                            tooltip: s.get('settings_language'),
                            onPressed: () => showQuickLanguagePicker(context),
                          ),
                          const SizedBox(width: 8),
                          _MapControlPillButton(
                            icon: _narrationPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            tooltip: _narrationPaused
                                ? s.get('map_resume')
                                : s.get('map_pause'),
                            onPressed: () => _togglePauseResume(site),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 56,
                            height: 56,
                            child: Semantics(
                              button: true,
                              label: s.get('map_ask'),
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  shape: const CircleBorder(),
                                  backgroundColor: theme.colorScheme.secondary,
                                  foregroundColor:
                                      theme.colorScheme.onSecondary,
                                ),
                                onPressed: () async {
                                  await ref
                                      .read(narrationProvider.notifier)
                                      .pause();
                                  if (!context.mounted) return;
                                  final poiQuery = _selectedPoi != null
                                      ? '&poiId=${_selectedPoi!.id}'
                                      : '';
                                  context.push(
                                    '/ask?siteId=${site.id}$poiQuery',
                                  );
                                },
                                child: Tooltip(
                                  message: s.get('map_ask'),
                                  child: const Icon(Icons.mic, size: 26),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (isWeakGps) ...[
                        const SizedBox(height: 8),
                        Material(
                          elevation: 2,
                          borderRadius: BorderRadius.circular(12),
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
                                  Icons.gps_off,
                                  size: 20,
                                  color: isDark
                                      ? const Color(0xFFDCC39C)
                                      : const Color(0xFF6B471C),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    s.get('map_gps_weak_banner'),
                                    style: theme.textTheme.bodyMedium?.copyWith(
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
                      if (_tilesUnavailable) ...[
                        const SizedBox(height: 8),
                        Material(
                          elevation: 2,
                          borderRadius: BorderRadius.circular(12),
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.layers_clear_outlined,
                                  size: 18,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    s.get('map_tiles_offline'),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _retryTiles,
                                  icon: const Icon(Icons.refresh, size: 16),
                                  label: Text(s.get('map_retry')),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 12,
                top: 72,
                child: Material(
                  elevation: 3,
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: s.get('map_zoom_in'),
                        onPressed: () => _zoomBy(1.0),
                        icon: const Icon(Icons.add, size: 20),
                      ),
                      const Divider(height: 1, thickness: 1),
                      IconButton(
                        tooltip: s.get('map_zoom_out'),
                        onPressed: () => _zoomBy(-1.0),
                        icon: const Icon(Icons.remove, size: 20),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12, bottom: 6),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface.withValues(
                                alpha: 0.90,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                s.get('map_osm_attribution'),
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                          ),
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : NakshaMotion.fast,
                        switchInCurve: NakshaMotion.emphasized,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.06),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: _selectedPoi != null
                            ? _PeekPoiSheet(
                                key: ValueKey(_selectedPoi!.id),
                                poi: _selectedPoi!,
                                fallbackPhotoUrl: site.thumbnail,
                                fallbackSiteName: site.nameFor('en'),
                                lang: lang,
                                distanceM:
                                    _displayedDistances[_selectedPoi!.id],
                                visited: visitedIds.contains(_selectedPoi!.id),
                                strings: s,
                                onClose: () =>
                                    setState(() => _selectedPoi = null),
                                onListen: () =>
                                    _openListenForPoi(site, _selectedPoi!),
                                onDetails: () => context.push(
                                  '/site/${site.id}/poi/${_selectedPoi!.id}',
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      Material(
                        elevation: 6,
                        color: theme.colorScheme.surface,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (suggestedPoi != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.near_me_outlined,
                                        size: 18,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          nearestDistance != null
                                              ? s.get('map_next_stop_distance', {
                                                  'm':
                                                      '${nearestDistance.round()}',
                                                })
                                              : s.get('map_arrived_next', {
                                                  'poi':
                                                      '${suggestedPoi.order}. ${suggestedPoi.nameFor(lang)}',
                                                }),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              SizedBox(
                                height: NakshaTheme.primaryButtonHeight,
                                child: FilledButton.icon(
                                  onPressed: _tourActive
                                      ? () => _endTour(site)
                                      : () => _startTour(site),
                                  style: _tourActive
                                      ? FilledButton.styleFrom(
                                          backgroundColor:
                                              theme.colorScheme.secondary,
                                          foregroundColor:
                                              theme.colorScheme.onSecondary,
                                        )
                                      : null,
                                  icon: Icon(
                                    _tourActive
                                        ? Icons.stop_circle_outlined
                                        : Icons.directions_walk,
                                  ),
                                  label: Text(
                                    _tourActive
                                        ? s.get('map_end_tour')
                                        : s.get('map_start_tour'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _LocationPromptChoice { allowGps, manual }

class _NearbySite {
  const _NearbySite({required this.site, required this.distanceKm});

  final Site site;
  final double distanceKm;
}

class _MapControlPillButton extends StatelessWidget {
  const _MapControlPillButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.label,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 2,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: NakshaTheme.minTouchTarget,
            minHeight: NakshaTheme.minTouchTarget,
          ),
          child: Semantics(
            button: true,
            label: tooltip,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22),
                  if (label != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      label!,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PoiPinWidget extends StatelessWidget {
  const _PoiPinWidget({
    required this.order,
    required this.color,
    required this.ink,
    required this.isVisited,
    required this.isSuggested,
    required this.isSelected,
    required this.reduceMotion,
    required this.pulseAnimation,
    required this.semanticLabel,
    required this.onTap,
  });

  final int order;
  final Color color;
  final Color ink;
  final bool isVisited;
  final bool isSuggested;
  final bool isSelected;
  final bool reduceMotion;
  final Animation<double> pulseAnimation;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Center(
        child: SizedBox(
          width: 52,
          height: 52,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (isSuggested && !reduceMotion)
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: pulseAnimation,
                    builder: (context, _) {
                      final scale = 0.85 + (pulseAnimation.value * 0.25);
                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: color.withValues(alpha: 0.25),
                          ),
                        ),
                      );
                    },
                  ),
                )
              else if (isSuggested && reduceMotion)
                IgnorePointer(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: color, width: 2),
                    ),
                  ),
                ),
              ClipOval(
                child: GestureDetector(
                  onTap: onTap,
                  behavior: HitTestBehavior.deferToChild,
                  child: Container(
                    width: isSelected ? 46 : 42,
                    height: isSelected ? 46 : 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      border: Border.all(
                        color: Colors.white,
                        width: isSelected ? 3.0 : 2.0,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          blurRadius: 4,
                          color: Colors.black26,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$order',
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
              if (isVisited)
                Positioned(
                  top: 2,
                  right: 2,
                  child: IgnorePointer(
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Icon(Icons.check, size: 11, color: ink),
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

class _PeekPoiSheet extends StatelessWidget {
  const _PeekPoiSheet({
    super.key,
    required this.poi,
    required this.fallbackPhotoUrl,
    required this.fallbackSiteName,
    required this.lang,
    required this.distanceM,
    required this.visited,
    required this.strings,
    required this.onClose,
    required this.onListen,
    required this.onDetails,
  });

  final Poi poi;
  final String fallbackPhotoUrl;
  final String fallbackSiteName;
  final String lang;
  final double? distanceM;
  final bool visited;
  final AppStrings strings;
  final VoidCallback onClose;
  final VoidCallback onListen;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final thumbPath = poi.images.isNotEmpty
        ? poi.images.first.file
        : fallbackPhotoUrl;
    final queryHint = poi.nameFor('en').isNotEmpty
        ? poi.nameFor('en')
        : fallbackSiteName;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
        color: theme.colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SiteImage(
                        path: thumbPath,
                        fallbackQuery: queryHint,
                        width: 68,
                        height: 68,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      Positioned(
                        left: -4,
                        top: -4,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: visited
                                ? theme.colorScheme.tertiary
                                : theme.colorScheme.primary,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: Center(
                            child: Text(
                              '${poi.order}',
                              style: TextStyle(
                                color: visited
                                    ? theme.colorScheme.onTertiary
                                    : theme.colorScheme.onPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          poi.nameFor(lang),
                          style: theme.textTheme.titleLarge,
                        ),
                        if (distanceM != null)
                          Text(
                            strings.get('home_distance_m', {
                              'm': '${distanceM!.round()}',
                            }),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: strings.get('map_close'),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                poi.shortFactFor(lang),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: NakshaTheme.minTouchTarget,
                      child: OutlinedButton.icon(
                        onPressed: onDetails,
                        icon: const Icon(Icons.info_outline),
                        label: Text(
                          strings.get('route_place_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: NakshaTheme.minTouchTarget,
                      child: FilledButton.icon(
                        onPressed: onListen,
                        icon: const Icon(Icons.volume_up_outlined),
                        label: Text(
                          strings.get('map_listen'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartographicGridPainter extends CustomPainter {
  const _CartographicGridPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : NakshaTheme.primaryTeal).withValues(
        alpha: isDark ? 0.05 : 0.07,
      )
      ..strokeWidth = 1.0;
    const step = 36.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CartographicGridPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
