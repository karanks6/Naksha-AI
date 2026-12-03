import 'package:permission_handler/permission_handler.dart';

/// Foreground-only permissions requested in context (Section 23).
enum AppPermissionType {
  location,
  microphone,
  camera,
}

/// Outcome of a contextual permission check or request.
enum PermissionOutcome {
  granted,
  denied,
  permanentlyDenied,
}

/// Requests runtime permissions in context without ever requesting background location.
class AppPermissions {
  const AppPermissions._();

  static Permission _toPlatformPermission(AppPermissionType type) {
    return switch (type) {
      AppPermissionType.location => Permission.locationWhenInUse,
      AppPermissionType.microphone => Permission.microphone,
      AppPermissionType.camera => Permission.camera,
    };
  }

  /// Checks the current status without prompting the user.
  static Future<PermissionOutcome> check(AppPermissionType type) async {
    final status = await _toPlatformPermission(type).status;
    return _mapStatus(status);
  }

  /// Prompts the OS dialog after UI has explained the reason in the user's language.
  static Future<PermissionOutcome> request(AppPermissionType type) async {
    final status = await _toPlatformPermission(type).request();
    return _mapStatus(status);
  }

  /// Opens the Android/iOS app settings screen when permission is permanently denied.
  static Future<bool> openSettings() async {
    try {
      return await openAppSettings();
    } catch (_) {
      return false;
    }
  }

  static PermissionOutcome _mapStatus(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return PermissionOutcome.granted;
    }
    if (status.isPermanentlyDenied) {
      return PermissionOutcome.permanentlyDenied;
    }
    return PermissionOutcome.denied;
  }
}
