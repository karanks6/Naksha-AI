import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../core/result.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/pack_manager.dart';
import '../../services/tts_service.dart';

/// S8 (Packs tab): Offline site pack catalogue, Wi-Fi-only toggle, progress, and storage.
class PacksTab extends ConsumerWidget {
  const PacksTab({super.key});

  Future<void> _startDownload(
    BuildContext context,
    WidgetRef ref,
    PackItemView item,
    AppStrings strings,
    String lang, {
    bool allowMeteredOverride = false,
  }) async {
    final notifier = ref.read(packManagerProvider.notifier);
    final siteName = item.site?.nameFor(lang) ?? item.pack.siteId;

    final outcome = await notifier.downloadOrUpdatePack(
      item.pack.siteId,
      allowMeteredOverride: allowMeteredOverride,
    );
    if (!context.mounted) return;

    switch (outcome) {
      case Success():
        final doneMessage = strings.get('download_done', {'site': siteName});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(doneMessage)));
        unawaited(
          ref
              .read(ttsServiceProvider)
              .speak(
                doneMessage,
                languageCode: lang,
                speed: ref.read(voiceSpeedProvider),
              ),
        );
      case Failure(:final error):
        if (error.messageKey == 'packs_wifi_blocked') {
          final proceed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(strings.get('packs_download')),
              content: Text(
                strings.get('packs_wifi_blocked', {'site': siteName}),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(strings.get('packs_cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(strings.get('packs_download_anyway')),
                ),
              ],
            ),
          );
          if (proceed == true && context.mounted) {
            await _startDownload(
              context,
              ref,
              item,
              strings,
              lang,
              allowMeteredOverride: true,
            );
          }
        } else if (error.messageKey != 'packs_cancel') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.get(error.messageKey))),
          );
        }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PackItemView item,
    AppStrings strings,
    String lang,
  ) async {
    final siteName = item.site?.nameFor(lang) ?? item.pack.siteId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.get('packs_delete')),
        content: Text(strings.get('packs_confirm_delete', {'site': siteName})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(strings.get('packs_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: Text(strings.get('packs_delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(packManagerProvider.notifier).deletePack(item.pack.siteId);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packState = ref.watch(packManagerProvider);
    final notifier = ref.read(packManagerProvider.notifier);
    final strings = ref.watch(stringsProvider);
    final lang = strings.languageCode;
    final theme = Theme.of(context);

    if (packState.isLoading && packState.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: notifier.refreshCatalogue,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPad = math.max(
            16.0,
            (constraints.maxWidth - 720) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 24),
            children: [
              Card(
                color: theme.colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.storage_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        title: Text(
                          strings.get('packs_storage_total', {
                            'mb': packState.totalStorageMB.toStringAsFixed(1),
                          }),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        trailing: packState.isRefreshingCatalogue
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : IconButton(
                                icon: const Icon(Icons.refresh),
                                tooltip: strings.get('packs_refresh'),
                                onPressed: notifier.refreshCatalogue,
                              ),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.wifi),
                        title: Text(strings.get('packs_wifi_only')),
                        value: packState.wifiOnly,
                        onChanged: notifier.setWifiOnly,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (packState.items.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      strings.get('home_empty_sites'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (final item in packState.items) ...[
                  _PackCard(
                    item: item,
                    strings: strings,
                    lang: lang,
                    progress: packState.downloadProgress[item.pack.siteId],
                    onDownload: () =>
                        _startDownload(context, ref, item, strings, lang),
                    onCancel: () => notifier.cancelDownload(item.pack.siteId),
                    onDelete: () =>
                        _confirmDelete(context, ref, item, strings, lang),
                    onOpenSite: (item.site?.installed == true)
                        ? () => context.push('/site/${item.pack.siteId}')
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.item,
    required this.strings,
    required this.lang,
    required this.progress,
    required this.onDownload,
    required this.onCancel,
    required this.onDelete,
    this.onOpenSite,
  });

  final PackItemView item;
  final AppStrings strings;
  final String lang;
  final double? progress;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onDelete;
  final VoidCallback? onOpenSite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pack = item.pack;
    final site = item.site;
    final title = site?.nameFor(lang) ?? pack.siteId;
    final location = site != null && site.city.isNotEmpty
        ? '${site.city}, ${site.state}'
        : '';
    final isDownloading = progress != null;
    final canDelete =
        item.diskBytes > 0 ||
        pack.status == PackStatus.downloaded ||
        pack.status == PackStatus.updateAvailable;

    final (statusLabel, badgeBg, badgeFg) = switch (pack.status) {
      PackStatus.bundled => (
        strings.get('packs_status_bundled'),
        theme.colorScheme.primaryContainer,
        theme.colorScheme.onPrimaryContainer,
      ),
      PackStatus.downloaded => (
        strings.get('packs_status_downloaded'),
        theme.brightness == Brightness.dark
            ? const Color(0xFF1A3323)
            : const Color(0xFFE3EDE6),
        theme.brightness == Brightness.dark
            ? const Color(0xFFA7CBB3)
            : const Color(0xFF1D4F31),
      ),
      PackStatus.updateAvailable => (
        strings.get('packs_status_update'),
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
      PackStatus.notDownloaded => (
        strings.get('packs_status_not_downloaded'),
        theme.colorScheme.surfaceContainerHighest,
        theme.colorScheme.onSurfaceVariant,
      ),
    };

    return Card(
      child: InkWell(
        onTap: onOpenSite,
        borderRadius: BorderRadius.circular(NakshaTheme.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(
                        NakshaTheme.cardRadius,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(
                        Icons.map_outlined,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleLarge),
                        if (location.isNotEmpty)
                          Text(
                            location,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      statusLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${item.displaySizeMB.toStringAsFixed(1)} MB',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    pack.languages
                        .map((code) => code.toUpperCase())
                        .join(' · '),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (isDownloading) ...[
                LinearProgressIndicator(
                  value: (progress! > 0 && progress! < 1) ? progress : null,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: onCancel,
                    child: Text(strings.get('packs_cancel')),
                  ),
                ),
              ] else
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (pack.status == PackStatus.notDownloaded)
                      FilledButton.icon(
                        onPressed: onDownload,
                        icon: const Icon(Icons.download_outlined),
                        label: Text(strings.get('packs_download')),
                      ),
                    if (pack.status == PackStatus.updateAvailable)
                      FilledButton.icon(
                        onPressed: onDownload,
                        icon: const Icon(Icons.system_update_alt),
                        label: Text(strings.get('packs_update')),
                      ),
                    if (canDelete)
                      OutlinedButton.icon(
                        onPressed: onDelete,
                        icon: const Icon(Icons.delete_outline),
                        label: Text(strings.get('packs_delete')),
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
