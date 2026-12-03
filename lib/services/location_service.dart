import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../core/constants.dart';
import '../core/permissions.dart';
import '../data/models.dart';

/// Deterministic outcome from evaluating a GPS reading against a site's POIs.
class GeofenceEvaluation {
  const GeofenceEvaluation({
    required this.distancesByPoiId,
    required this.nearestUnvisitedPoi,
    required this.nearestUnvisitedDistanceM,
    required this.triggeredPoi,
    required this.manualMode,
    required this.enteredManualMode,
    required this.recoveredFromManualMode,
  });

  final Map<String, double> distancesByPoiId;
  final Poi? nearestUnvisitedPoi;
  final double? nearestUnvisitedDistanceM;
  final Poi? triggeredPoi;
  final bool manualMode;
  final bool enteredManualMode;
  final bool recoveredFromManualMode;
}

/// Pure, testable geofence engine enforcing Section 17 rules:
/// - 25 m default / per-POI trigger radius
/// - <= 40 m GPS accuracy gate
/// - 20 s global cooldown between auto-triggers
/// - Once-per-visit auto-play rule (out-of-order visits allowed)
/// - > 30 s sustained poor accuracy falls back to manual mode, auto-recovers
class GeofenceEngine {
  GeofenceEngine({
    Set<String>? initialVisited,
    this.cooldown = AppConstants.geofenceCooldown,
    this.maxAccuracyM = AppConstants.maxAcceptableGpsAccuracyM,
    this.manualFallbackDelay = AppConstants.weakGpsManualFallbackDelay,
  }) : _visitedPoiIds = {...?initialVisited};

  final Duration cooldown;
  final double maxAccuracyM;
  final Duration manualFallbackDelay;

  final Set<String> _visitedPoiIds;
  DateTime? _lastAutoTriggerAt;
  DateTime? _poorAccuracySince;
  bool _manualMode = false;

  Set<String> get visitedPoiIds => Set.unmodifiable(_visitedPoiIds);
  bool get isManualMode => _manualMode;

  void reset({Set<String>? initialVisited}) {
    _visitedPoiIds
      ..clear()
      ..addAll(initialVisited ?? const <String>{});
    _lastAutoTriggerAt = null;
    _poorAccuracySince = null;
    _manualMode = false;
  }

  /// Marks [poiId] visited from a manual user action (tap / listen).
  void markVisited(String poiId) {
    _visitedPoiIds.add(poiId);
  }

  /// Forces manual mode when GPS permission or service is unavailable.
  void setForcedManualMode(bool enabled) {
    _manualMode = enabled;
  }

  /// Evaluates a position sample at [now] against [pois].
  GeofenceEvaluation evaluate({
    required List<Poi> pois,
    required double lat,
    required double lng,
    required double accuracyM,
    required DateTime now,
  }) {
    final distances = <String, double>{};
    for (final poi in pois) {
      distances[poi.id] = Geolocator.distanceBetween(
        lat,
        lng,
        poi.lat,
        poi.lng,
      );
    }

    var enteredManual = false;
    var recoveredFromManual = false;

    if (accuracyM > maxAccuracyM) {
      _poorAccuracySince ??= now;
      if (!_manualMode && now.difference(_poorAccuracySince!) >= manualFallbackDelay) {
        _manualMode = true;
        enteredManual = true;
      }
    } else {
      _poorAccuracySince = null;
      if (_manualMode) {
        _manualMode = false;
        recoveredFromManual = true;
      }
    }

    Poi? triggered;
    final cooldownElapsed = _lastAutoTriggerAt == null ||
        now.difference(_lastAutoTriggerAt!) >= cooldown;

    if (!_manualMode && accuracyM <= maxAccuracyM && cooldownElapsed) {
      Poi? closestCandidate;
      double? closestCandidateDistance;
      for (final poi in pois) {
        if (_visitedPoiIds.contains(poi.id)) continue;
        final d = distances[poi.id]!;
        if (d <= poi.triggerRadiusM) {
          if (closestCandidateDistance == null || d < closestCandidateDistance) {
            closestCandidateDistance = d;
            closestCandidate = poi;
          }
        }
      }
      if (closestCandidate != null) {
        triggered = closestCandidate;
        _visitedPoiIds.add(closestCandidate.id);
        _lastAutoTriggerAt = now;
      }
    }

    Poi? nearestUnvisited;
    double? nearestDistance;
    for (final poi in pois) {
      if (_visitedPoiIds.contains(poi.id)) continue;
      final d = distances[poi.id]!;
      if (nearestDistance == null || d < nearestDistance) {
        nearestDistance = d;
        nearestUnvisited = poi;
      }
    }

    return GeofenceEvaluation(
      distancesByPoiId: distances,
      nearestUnvisitedPoi: nearestUnvisited,
      nearestUnvisitedDistanceM: nearestDistance,
      triggeredPoi: triggered,
      manualMode: _manualMode,
      enteredManualMode: enteredManual,
      recoveredFromManualMode: recoveredFromManual,
    );
  }
}

/// Result of attempting a one-shot live GPS lookup.
class LocationFixOutcome {
  const LocationFixOutcome({
    this.position,
    required this.permission,
    required this.serviceEnabled,
    this.timedOut = false,
  });

  final Position? position;
  final PermissionOutcome permission;
  final bool serviceEnabled;
  final bool timedOut;
}

/// Manages foreground-only location streams and gentle arrival haptics (Section 17).
class LocationService {
  LocationService();

  StreamSubscription<Position>? _subscription;

  Future<PermissionOutcome> checkPermission() {
    return AppPermissions.check(AppPermissionType.location);
  }

  Future<PermissionOutcome> requestPermission() {
    return AppPermissions.request(AppPermissionType.location);
  }

  Future<bool> isServiceEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  /// Opens the device's system location settings screen.
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }

  /// Resolves user position cleanly on Android/MIUI:
  /// 1) checks/requests permission
  /// 2) reads cached last known fix immediately if fresh fix takes time
  /// 3) awaits high-accuracy GPS fix (12s), falling back indoors to network/stream fusion.
  Future<LocationFixOutcome> resolveLivePosition({
    bool requestPermission = false,
    void Function()? onAcquiringLiveFix,
    void Function(Position cached)? onCachedFix,
  }) async {
    var outcome = PermissionOutcome.denied;
    try {
      outcome = await checkPermission();
      if (outcome != PermissionOutcome.granted && requestPermission) {
        outcome = await this.requestPermission();
      }
    } catch (_) {
      return const LocationFixOutcome(
        permission: PermissionOutcome.denied,
        serviceEnabled: true,
      );
    }

    if (outcome != PermissionOutcome.granted) {
      return LocationFixOutcome(
        permission: outcome,
        serviceEnabled: true,
      );
    }

    final enabled = await isServiceEnabled();
    if (!enabled) {
      return LocationFixOutcome(
        permission: outcome,
        serviceEnabled: false,
      );
    }

    Position? lastKnown;
    try {
      lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        onCachedFix?.call(lastKnown);
      }
    } catch (_) {}

    onAcquiringLiveFix?.call();

    final highSettings = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        ? AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 2),
            timeLimit: const Duration(seconds: 12),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.best,
            timeLimit: Duration(seconds: 12),
          );

    try {
      final fresh = await Geolocator.getCurrentPosition(
        locationSettings: highSettings,
      );
      return LocationFixOutcome(
        position: fresh,
        permission: outcome,
        serviceEnabled: true,
      );
    } catch (_) {
      // Indoors on MIUI/Android, Wi-Fi/Cell balanced fusion often locks in 1-3s
      // even when cold satellite fix times out.
      try {
        final balancedSettings = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            ? AndroidSettings(
                accuracy: LocationAccuracy.medium,
                intervalDuration: const Duration(seconds: 1),
              )
            : const LocationSettings(accuracy: LocationAccuracy.medium);
        final streamed = await Geolocator.getPositionStream(
          locationSettings: balancedSettings,
        ).first.timeout(const Duration(seconds: 8));
        return LocationFixOutcome(
          position: streamed,
          permission: outcome,
          serviceEnabled: true,
        );
      } catch (_) {
        return LocationFixOutcome(
          position: lastKnown,
          permission: outcome,
          serviceEnabled: true,
          timedOut: lastKnown == null,
        );
      }
    }
  }

  /// Starts a throttled foreground position stream (`distanceFilter: 5 m`).
  void startTourStream({
    required void Function(Position position) onPosition,
    required void Function(Object error) onError,
    bool highAccuracy = true,
  }) {
    stopTourStream();

    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy:
            highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium,
        distanceFilter: AppConstants.locationDistanceFilterM,
        intervalDuration: const Duration(seconds: 2),
      );
    } else {
      settings = LocationSettings(
        accuracy:
            highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium,
        distanceFilter: AppConstants.locationDistanceFilterM,
      );
    }

    _subscription = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen(onPosition, onError: onError);
  }

  Future<void> stopTourStream() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  /// Gentle 2× short vibration on POI arrival (Section 17).
  Future<void> triggerArrivalVibration() async {
    try {
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 140));
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // Ignore if haptics unavailable.
    }
  }
}

final locationServiceProvider = Provider<LocationService>((ref) {
  final service = LocationService();
  ref.onDispose(service.stopTourStream);
  return service;
});
