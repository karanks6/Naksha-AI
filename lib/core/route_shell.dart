import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../l10n/strings.dart';

/// Shared scaffold shell used by Phase 0 route placeholders prior to feature phases.
class RouteShellScaffold extends ConsumerWidget {
  const RouteShellScaffold({
    super.key,
    required this.titleKey,
    required this.icon,
    required this.routePath,
    this.actions = const <Widget>[],
    this.navLinks = const <RouteNavLink>[],
  });

  final String titleKey;
  final IconData icon;
  final String routePath;
  final List<Widget> actions;
  final List<RouteNavLink> navLinks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get(titleKey)),
        actions: actions,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 36, color: theme.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      strings.get(titleKey),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      routePath,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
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
            if (navLinks.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final link in navLinks) ...[
                FilledButton.tonalIcon(
                  onPressed: () => context.push(link.destination),
                  icon: Icon(link.icon),
                  label: Text(strings.get(link.labelKey)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      NakshaTheme.primaryButtonHeight,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Declarative navigation target shown inside [RouteShellScaffold].
class RouteNavLink {
  const RouteNavLink({
    required this.labelKey,
    required this.destination,
    required this.icon,
  });

  final String labelKey;
  final String destination;
  final IconData icon;
}
