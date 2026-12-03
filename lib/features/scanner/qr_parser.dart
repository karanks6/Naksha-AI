import '../../core/constants.dart';

/// Extracts a valid heritage `siteId` from a QR payload or deep-link URI.
///
/// Supports:
/// - `naksha://site/<siteId>`
/// - `https://naksha.app/s/<siteId>` (and `http://naksha.app/s/<siteId>`)
/// - Bare kebab-case `<siteId>` plain text (for printed test boards)
String? parseNakshaSiteId(
  String raw, {
  bool allowBareId = true,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme) {
    if (uri.scheme == AppConstants.customScheme &&
        uri.host == AppConstants.customSiteHost &&
        uri.pathSegments.isNotEmpty) {
      return _cleanSiteId(uri.pathSegments.first);
    }
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        AppConstants.webLinkHosts.contains(uri.host.toLowerCase()) &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments.first == 's') {
      return _cleanSiteId(uri.pathSegments[1]);
    }
    return null;
  }

  // Relative paths forwarded by GoRouter for HTTPS links.
  if (trimmed.startsWith('/s/')) {
    final segments = Uri.parse(trimmed).pathSegments;
    if (segments.length >= 2) return _cleanSiteId(segments[1]);
    return null;
  }

  if (allowBareId && !trimmed.contains('/') && !trimmed.contains(' ')) {
    return _cleanSiteId(trimmed);
  }
  return null;
}

final RegExp _siteSlugPattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

String? _cleanSiteId(String candidate) {
  final normalized = candidate.trim().toLowerCase();
  if (normalized.isEmpty || !_siteSlugPattern.hasMatch(normalized)) {
    return null;
  }
  return normalized;
}
