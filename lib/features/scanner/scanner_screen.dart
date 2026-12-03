import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/permissions.dart';
import '../../core/site_image.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/site_registry_service.dart';
import '../../services/tts_service.dart';
import '../home/home_screen.dart';
import '../place/place_detail_screen.dart';
import 'qr_parser.dart';

/// S3: QR scanner with contextual camera permission, deep-link parse, and demo codes.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  MobileScannerController? _scannerController;
  PermissionOutcome? _cameraStatus;
  bool _handlingCode = false;
  String? _invalidQrMessage;
  String? _lastBadRaw;

  @override
  void initState() {
    super.initState();
    _checkCameraPermission();
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _checkCameraPermission() async {
    try {
      final status = await AppPermissions.check(AppPermissionType.camera);
      if (!mounted) return;
      setState(() => _cameraStatus = status);
      if (status == PermissionOutcome.granted) {
        _initController();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _cameraStatus = PermissionOutcome.denied);
      }
    }
  }

  Future<void> _requestCameraPermission(AppStrings strings) async {
    final lang = ref.read(languageProvider);
    await ref
        .read(ttsServiceProvider)
        .speak(
          strings.get('permission_camera_reason'),
          languageCode: lang,
          speed: ref.read(voiceSpeedProvider),
        );
    final outcome = await AppPermissions.request(AppPermissionType.camera);
    if (!mounted) return;
    setState(() => _cameraStatus = outcome);
    if (outcome == PermissionOutcome.granted) {
      _initController();
    }
  }

  void _initController() {
    _scannerController ??= MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
    );
  }

  Future<void> _handleRawPayload(String raw) async {
    if (_handlingCode) return;
    final parsedId = parseNakshaSiteId(raw);
    final strings = ref.read(stringsProvider);
    final lang = ref.read(languageProvider);

    if (parsedId == null) {
      await _reportInvalidQr(raw, strings, lang);
      return;
    }

    _handlingCode = true;
    final sites = await ref.read(safeHomeSitesProvider.future);
    Site? matched;
    for (final site in sites) {
      if (site.id == parsedId) {
        matched = site;
        break;
      }
    }
    matched ??= ref.read(discoveredSitesCacheProvider)[parsedId];

    // Live check against Naksha AI Register for newly Admin-approved places or updates.
    try {
      final remote = await ref
          .read(siteRegistryServiceProvider)
          .fetchApprovedSite(parsedId);
      if (remote != null &&
          (matched == null ||
              remote.packVersion > matched.packVersion ||
              matched.pois.isEmpty)) {
        matched = remote;
        ref.read(discoveredSitesCacheProvider.notifier).put(remote);
        try {
          await ref.read(catalogueRepoProvider).saveDiscoveredSite(remote);
          ref.invalidate(safeHomeSitesProvider);
        } catch (_) {}
      }
    } catch (_) {
      // Offline: continue gracefully with cached site if present.
    }

    if (matched == null) {
      _handlingCode = false;
      await _reportInvalidQr(raw, strings, lang);
      return;
    }

    await HapticFeedback.mediumImpact();
    await _scannerController?.stop();

    if (!mounted) return;
    if (matched.installed) {
      context.go('/site/${matched.id}');
      return;
    }

    // Site exists in catalogue but pack is not yet installed.
    Pack? pack;
    try {
      pack = await ref.read(catalogueRepoProvider).getPackForSite(matched.id);
    } catch (_) {}

    if (!mounted) return;
    await _showUninstalledSiteSheet(
      site: matched,
      packSizeMb: pack?.sizeMB ?? 12.0,
      strings: strings,
      lang: lang,
    );
    _handlingCode = false;
    if (mounted && _cameraStatus == PermissionOutcome.granted) {
      await _scannerController?.start();
    }
  }

  Future<void> _reportInvalidQr(
    String raw,
    AppStrings strings,
    String lang,
  ) async {
    if (_lastBadRaw == raw && _invalidQrMessage != null) return;
    _lastBadRaw = raw;
    final message = strings.get('scanner_invalid_qr');
    if (mounted) {
      setState(() => _invalidQrMessage = message);
    }
    await ref
        .read(ttsServiceProvider)
        .speak(
          message,
          languageCode: lang,
          speed: ref.read(voiceSpeedProvider),
        );
  }

  Future<void> _showUninstalledSiteSheet({
    required Site site,
    required double packSizeMb,
    required AppStrings strings,
    required String lang,
  }) async {
    final sizeText = packSizeMb.toStringAsFixed(1);
    final prompt = strings.get('pack_needed', {
      'site': site.nameFor(lang),
      'mb': sizeText,
    });
    await ref
        .read(ttsServiceProvider)
        .speak(prompt, languageCode: lang, speed: ref.read(voiceSpeedProvider));
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(site.nameFor(lang), style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(site.summaryFor(lang), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              Text(prompt, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/settings?tab=packs');
                },
                icon: const Icon(Icons.download_for_offline_outlined),
                label: Text(
                  strings.get('scanner_download_prompt', {
                    'site': site.nameFor(lang),
                    'mb': sizeText,
                  }),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  ref
                      .read(ttsServiceProvider)
                      .speak(
                        site.summaryFor(lang),
                        languageCode: lang,
                        speed: ref.read(voiceSpeedProvider),
                      );
                },
                icon: const Icon(Icons.volume_up_outlined),
                label: Text(strings.get('scanner_open_summary')),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openDemoCodesSheet(AppStrings strings, String lang) async {
    final sites = await ref.read(safeHomeSitesProvider.future);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (context, scrollController) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.get('scanner_demo_codes'),
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.get('scanner_demo_subtitle'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: theme.colorScheme.outlineVariant),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: sites.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final site = sites[index];
                      return NakshaScaleTap(
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            contentPadding: const EdgeInsets.all(10),
                            leading: SiteImage(
                              path: site.thumbnail,
                              fallbackQuery: site.nameFor('en'),
                              width: 56,
                              height: 56,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            title: Text(
                              site.nameFor(lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              'naksha://site/${site.id}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.qr_code_2),
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              _handleRawPayload('naksha://site/${site.id}');
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final lang = ref.watch(languageProvider);
    final theme = Theme.of(context);
    final cameraGranted = _cameraStatus == PermissionOutcome.granted;
    // Warm bundled + DB site list so Demo codes opens instantaneously when tapped.
    ref.watch(safeHomeSitesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('route_scanner_title'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: cameraGranted && _scannerController != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _scannerController,
                          onDetect: (capture) {
                            for (final barcode in capture.barcodes) {
                              final raw = barcode.rawValue;
                              if (raw != null && raw.trim().isNotEmpty) {
                                _handleRawPayload(raw);
                                break;
                              }
                            }
                          },
                          errorBuilder: (_, __) => _CameraUnavailableFallback(
                            strings: strings,
                            onDemoCodes: () =>
                                _openDemoCodesSheet(strings, lang),
                            onBackHome: () => context.go('/home'),
                          ),
                        ),
                        // Architectural corner-bracket viewfinder reticle
                        Center(
                          child: SizedBox(
                            width: 244,
                            height: 244,
                            child: CustomPaint(
                              painter: NakshaCornerReticle(
                                color: Colors.white.withValues(alpha: 0.94),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 20,
                          right: 20,
                          top: 20,
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Text(
                                strings.get('scanner_instruction'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : _PermissionOrFallbackView(
                      strings: strings,
                      permissionOutcome: _cameraStatus,
                      onRequestPermission: () =>
                          _requestCameraPermission(strings),
                      onOpenDemoCodes: () => _openDemoCodesSheet(strings, lang),
                      onBackHome: () => context.go('/home'),
                    ),
            ),

            if (_invalidQrMessage != null)
              Container(
                width: double.infinity,
                color: theme.colorScheme.errorContainer,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _invalidQrMessage!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.go('/home'),
                      child: Text(strings.get('scanner_back_home')),
                    ),
                  ],
                ),
              ),

            // Persistent Demo codes + Back to Home bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outline),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _openDemoCodesSheet(strings, lang),
                      icon: const Icon(Icons.qr_code_2),
                      label: Text(strings.get('scanner_demo_codes')),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          NakshaTheme.primaryButtonHeight,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () => context.go('/home'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        NakshaTheme.minTouchTarget,
                        NakshaTheme.primaryButtonHeight,
                      ),
                    ),
                    child: Text(strings.get('scanner_back_home')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionOrFallbackView extends StatelessWidget {
  const _PermissionOrFallbackView({
    required this.strings,
    required this.permissionOutcome,
    required this.onRequestPermission,
    required this.onOpenDemoCodes,
    required this.onBackHome,
  });

  final AppStrings strings;
  final PermissionOutcome? permissionOutcome;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenDemoCodes;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDenied = permissionOutcome == PermissionOutcome.permanentlyDenied;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: NakshaEntrance(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          Icons.qr_code_scanner,
                          size: 34,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      strings.get('scanner_instruction'),
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      strings.get('permission_camera_reason'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    if (!isDenied) ...[
                      FilledButton.icon(
                        onPressed: onRequestPermission,
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: Text(strings.get('route_scanner_title')),
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton.tonalIcon(
                      onPressed: onOpenDemoCodes,
                      icon: const Icon(Icons.qr_code_2),
                      label: Text(strings.get('scanner_demo_codes')),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onBackHome,
                      child: Text(strings.get('scanner_back_home')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraUnavailableFallback extends StatelessWidget {
  const _CameraUnavailableFallback({
    required this.strings,
    required this.onDemoCodes,
    required this.onBackHome,
  });

  final AppStrings strings;
  final VoidCallback onDemoCodes;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    return _PermissionOrFallbackView(
      strings: strings,
      permissionOutcome: PermissionOutcome.permanentlyDenied,
      onRequestPermission: onBackHome,
      onOpenDemoCodes: onDemoCodes,
      onBackHome: onBackHome,
    );
  }
}
