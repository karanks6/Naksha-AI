import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/strings.dart';
import '../packs/packs_tab.dart';

/// S8: Two-tab area hosting Offline Packs and App Settings (Phase 5).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final theme = Theme.of(context);

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: Text(strings.get('route_settings_title')),
          bottom: TabBar(
            tabs: [
              Tab(
                icon: const Icon(Icons.download_for_offline_outlined),
                text: strings.get('tab_packs'),
              ),
              Tab(
                icon: const Icon(Icons.tune),
                text: strings.get('tab_settings'),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            const PacksTab(),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.tune,
                          size: 32,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          strings.get('tab_settings'),
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          strings.get('phase0_scaffold_note'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
