import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/catalogue_repo.dart';
import '../../data/models.dart';
import '../../l10n/strings.dart';
import '../../services/gemini_config.dart';
import '../../services/gemini_service.dart';
import '../../services/tts_service.dart';
import '../home/home_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../packs/packs_tab.dart';

/// S8: Two-tab area hosting Offline Packs and App Settings (Sections 12, 21, 22).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: Text(strings.get('route_settings_title')),
          bottom: TabBar(
            indicatorSize: TabBarIndicatorSize.tab,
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
        body: const TabBarView(children: [PacksTab(), _AppSettingsTab()]),
      ),
    );
  }
}

class _AppSettingsTab extends ConsumerWidget {
  const _AppSettingsTab();

  static const List<double> _speedOptions = [0.75, 1.0, 1.25];

  Future<void> _persistSetting(WidgetRef ref, String key, String value) async {
    try {
      await ref.read(catalogueRepoProvider).setSetting(key, value);
    } catch (_) {
      // Safe fallback in isolated widget tests without SQLite.
    }
  }

  Future<void> _showQaMissesDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings strings,
  ) async {
    var misses = const <QaMiss>[];
    try {
      misses = await ref.read(catalogueRepoProvider).getQaMisses(limit: 50);
    } catch (_) {}

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.get('settings_qa_misses')),
        content: SizedBox(
          width: double.maxFinite,
          child: misses.isEmpty
              ? Text(strings.get('settings_qa_misses_empty'))
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: misses.length,
                    separatorBuilder: (_, _) => const Divider(height: 12),
                    itemBuilder: (_, index) {
                      final miss = misses[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            miss.question,
                            style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${miss.siteId} • ${miss.language.toUpperCase()}',
                            style: Theme.of(ctx).textTheme.labelSmall,
                          ),
                        ],
                      );
                    },
                  ),
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(strings.get('map_close')),
          ),
        ],
      ),
    );
  }

  Future<void> _showDemoQrDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings strings,
    String lang,
  ) async {
    var sites = const <Site>[];
    try {
      sites = await ref.read(safeHomeSitesProvider.future);
    } catch (_) {}
    if (!context.mounted || sites.isEmpty) return;

    var selected = sites.first;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setLocalState) {
          final qrPayload =
              '${AppConstants.customScheme}://${AppConstants.customSiteHost}/${selected.id}';
          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.get('settings_site_qr_demo'),
                      style: Theme.of(dialogCtx).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: sites
                          .map((site) {
                            return ChoiceChip(
                              label: Text(site.nameFor(lang)),
                              selected: site.id == selected.id,
                              onSelected: (_) =>
                                  setLocalState(() => selected = site),
                            );
                          })
                          .toList(growable: false),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(
                          NakshaTheme.cardRadius,
                        ),
                      ),
                      child: SizedBox(
                        width: 200,
                        height: 200,
                        child: QrImageView(
                          data: qrPayload,
                          size: 200,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      qrPayload,
                      style: Theme.of(dialogCtx).textTheme.labelMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(strings.get('map_close')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final langCode = strings.languageCode;
    final currentLang = languageByCode(langCode);
    final display = ref.watch(displaySettingsProvider);
    final voiceSpeed = ref.watch(voiceSpeedProvider);
    final tourPrefs = ref.watch(tourPreferencesProvider);
    final theme = Theme.of(context);

    final textScaleOptions = <(double, String)>[
      (1.0, strings.get('settings_text_normal')),
      (1.25, strings.get('settings_text_large')),
      (1.55, strings.get('settings_text_xlarge')),
    ];
    final themeModeOptions = <(ThemeMode, String)>[
      (ThemeMode.system, strings.get('settings_theme_system')),
      (ThemeMode.light, strings.get('settings_theme_light')),
      (ThemeMode.dark, strings.get('settings_theme_dark')),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPad = math.max(16.0, (constraints.maxWidth - 720) / 2);
        return ListView(
          padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 28),
          children: [
            _SettingsSectionLabel(strings.get('settings_section_display')),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.translate),
                    title: Text(strings.get('settings_language')),
                    subtitle: Text(
                      '${currentLang.nativeName} (${currentLang.englishName})',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showQuickLanguagePicker(context),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.get('settings_theme_mode'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: themeModeOptions
                              .map((option) {
                                return ChoiceChip(
                                  label: Text(option.$2),
                                  selected: display.themeMode == option.$1,
                                  onSelected: (_) {
                                    ref
                                        .read(displaySettingsProvider.notifier)
                                        .setThemeMode(option.$1);
                                    unawaited(
                                      _persistSetting(
                                        ref,
                                        'theme_mode',
                                        option.$1.name,
                                      ),
                                    );
                                  },
                                );
                              })
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.get('settings_text_size'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: textScaleOptions
                              .map((option) {
                                final selected =
                                    (display.textScale - option.$1).abs() <
                                    0.08;
                                return ChoiceChip(
                                  label: Text(option.$2),
                                  selected: selected,
                                  onSelected: (_) {
                                    ref
                                        .read(displaySettingsProvider.notifier)
                                        .setTextScale(option.$1);
                                    unawaited(
                                      _persistSetting(
                                        ref,
                                        'text_scale',
                                        option.$1.toString(),
                                      ),
                                    );
                                  },
                                );
                              })
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.contrast),
                    title: Text(strings.get('settings_high_contrast')),
                    value: display.highContrast,
                    onChanged: (val) {
                      ref
                          .read(displaySettingsProvider.notifier)
                          .setHighContrast(val);
                      unawaited(
                        _persistSetting(ref, 'high_contrast', val.toString()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.animation_outlined),
                    title: Text(strings.get('settings_reduced_motion')),
                    value: display.reducedMotion,
                    onChanged: (val) {
                      ref
                          .read(displaySettingsProvider.notifier)
                          .setReducedMotion(val);
                      unawaited(
                        _persistSetting(ref, 'reduced_motion', val.toString()),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _SettingsSectionLabel(strings.get('settings_section_guide')),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.get('settings_voice_speed'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: _speedOptions
                              .map((option) {
                                final selected =
                                    (voiceSpeed - option).abs() < 0.05;
                                final label = option == 1.0
                                    ? '1.0x'
                                    : option == 0.75
                                    ? '0.75x'
                                    : '1.25x';
                                return ChoiceChip(
                                  label: Text(label),
                                  selected: selected,
                                  onSelected: (_) {
                                    ref
                                        .read(voiceSpeedProvider.notifier)
                                        .setSpeed(option);
                                    unawaited(
                                      _persistSetting(
                                        ref,
                                        'voice_speed',
                                        option.toString(),
                                      ),
                                    );
                                  },
                                );
                              })
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.spatial_audio_off_outlined),
                    title: Text(strings.get('settings_auto_narration')),
                    value: tourPrefs.autoNarration,
                    onChanged: (val) {
                      ref
                          .read(tourPreferencesProvider.notifier)
                          .setAutoNarration(val);
                      unawaited(
                        _persistSetting(ref, 'auto_narration', val.toString()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.vibration),
                    title: Text(strings.get('settings_vibration')),
                    value: tourPrefs.vibration,
                    onChanged: (val) {
                      ref
                          .read(tourPreferencesProvider.notifier)
                          .setVibration(val);
                      unawaited(
                        _persistSetting(
                          ref,
                          'vibration_enabled',
                          val.toString(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _SettingsSectionLabel(strings.get('settings_ai_section')),
            const SizedBox(height: 8),
            const _GeminiSettingsCard(),
            const SizedBox(height: 18),
            _SettingsSectionLabel(strings.get('settings_section_about')),
            const SizedBox(height: 8),
            Card(
              color: theme.colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        strings.get('settings_privacy_note'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.question_answer_outlined),
                    title: Text(strings.get('settings_qa_misses')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _showQaMissesDialog(context, ref, strings),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.qr_code_2),
                    title: Text(strings.get('settings_site_qr_demo')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _showDemoQrDialog(context, ref, strings, langCode),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.get('settings_credits'),
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          strings.get('settings_version', {
                            'version': AppConstants.appVersion,
                          }),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GeminiSettingsCard extends ConsumerStatefulWidget {
  const _GeminiSettingsCard();

  @override
  ConsumerState<_GeminiSettingsCard> createState() =>
      _GeminiSettingsCardState();
}

class _GeminiSettingsCardState extends ConsumerState<_GeminiSettingsCard> {
  bool? _verifyOk;
  String? _statusMessage;

  Future<void> _showApiKeyDialog(AppStrings strings) async {
    final currentConfig = ref.read(aiVoiceConfigProvider);
    final result = await showDialog<GeminiKeyCheckResult>(
      context: context,
      builder: (dialogCtx) => _GeminiApiKeyDialog(
        initialKey: currentConfig.hasApiKey && !currentConfig.fromDartDefine
            ? currentConfig.apiKey
            : '',
        initialStatus: _statusMessage,
        initialOk: _verifyOk,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _verifyOk = result.ok;
      _statusMessage = result.message;
    });
  }

  Future<void> _clearKey(AppStrings strings) async {
    await ref.read(aiVoiceConfigProvider.notifier).clearApiKey();
    if (!mounted) return;
    setState(() {
      _verifyOk = null;
      _statusMessage = strings.get('settings_ai_key_unset');
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final langCode = strings.languageCode;
    final aiConfig = ref.watch(aiVoiceConfigProvider);
    final voiceSpeed = ref.watch(voiceSpeedProvider);
    final theme = Theme.of(context);

    final keyBadgeText = aiConfig.hasApiKey
        ? (aiConfig.fromDartDefine
              ? strings.get('settings_ai_key_define')
              : strings.get('settings_ai_key_active'))
        : strings.get('settings_ai_key_unset');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.get('settings_ai_section'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              keyBadgeText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: aiConfig.hasApiKey
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _showApiKeyDialog(strings),
                    icon: const Icon(Icons.key_outlined, size: 18),
                    label: Text(strings.get('settings_ai_key_manage')),
                  ),
                ),
                if (aiConfig.hasApiKey && !aiConfig.fromDartDefine) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _clearKey(strings),
                    child: Text(strings.get('settings_ai_key_clear')),
                  ),
                ],
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _verifyOk == false
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.get('settings_ai_voice_toggle')),
              subtitle: Text(strings.get('settings_ai_voice_sub')),
              value: aiConfig.useGeminiVoice,
              onChanged: (val) {
                unawaited(
                  ref
                      .read(aiVoiceConfigProvider.notifier)
                      .setUseGeminiVoice(val),
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              strings.get('settings_ai_voice_persona'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: kGeminiVoiceOptions
                  .map((voice) {
                    return ChoiceChip(
                      label: Text('${voice.label} · ${voice.tone}'),
                      selected: aiConfig.voiceName == voice.id,
                      onSelected: (_) {
                        unawaited(
                          ref
                              .read(aiVoiceConfigProvider.notifier)
                              .setVoiceName(voice.id),
                        );
                      },
                    );
                  })
                  .toList(growable: false),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  final sample = languageByCode(langCode).samplePhrase;
                  unawaited(
                    ref
                        .read(ttsServiceProvider)
                        .speak(
                          sample,
                          languageCode: langCode,
                          speed: voiceSpeed,
                        ),
                  );
                },
                icon: const Icon(Icons.volume_up_outlined, size: 18),
                label: Text(strings.get('settings_ai_voice_preview')),
              ),
            ),
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.get('settings_ai_search_grounding')),
              subtitle: Text(strings.get('settings_ai_search_grounding_sub')),
              value: aiConfig.useSearchGrounding,
              onChanged: (val) {
                unawaited(
                  ref
                      .read(aiVoiceConfigProvider.notifier)
                      .setUseSearchGrounding(val),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _GeminiApiKeyDialog extends ConsumerStatefulWidget {
  const _GeminiApiKeyDialog({
    required this.initialKey,
    this.initialStatus,
    this.initialOk,
  });

  final String initialKey;
  final String? initialStatus;
  final bool? initialOk;

  @override
  ConsumerState<_GeminiApiKeyDialog> createState() =>
      _GeminiApiKeyDialogState();
}

class _GeminiApiKeyDialogState extends ConsumerState<_GeminiApiKeyDialog> {
  late final TextEditingController _controller;
  bool _obscure = true;
  bool _verifying = false;
  bool? _verifyOk;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialKey);
    _verifyOk = widget.initialOk;
    _statusMessage = widget.initialStatus;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onSaveAndVerify(AppStrings strings) async {
    final candidate = _controller.text.trim();
    if (candidate.isEmpty) {
      await ref.read(aiVoiceConfigProvider.notifier).clearApiKey();
      if (!mounted) return;
      Navigator.of(context).pop(
        GeminiKeyCheckResult(
          ok: true,
          message: strings.get('settings_ai_key_unset'),
        ),
      );
      return;
    }

    setState(() {
      _verifying = true;
      _statusMessage = null;
    });
    final check = await ref.read(geminiServiceProvider).verifyApiKey(candidate);
    if (check.ok) {
      await ref.read(aiVoiceConfigProvider.notifier).saveApiKey(candidate);
    }
    if (!mounted) return;
    if (check.ok) {
      Navigator.of(context).pop(check);
    } else {
      setState(() {
        _verifying = false;
        _verifyOk = false;
        _statusMessage = check.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(strings.get('settings_ai_key_manage')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: strings.get('settings_ai_key_label'),
                hintText: strings.get('settings_ai_key_hint'),
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show key' : 'Hide key',
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _verifyOk == false
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _verifying ? null : () => Navigator.of(context).pop(),
          child: Text(strings.get('packs_cancel')),
        ),
        FilledButton.icon(
          onPressed: _verifying ? null : () => _onSaveAndVerify(strings),
          icon: _verifying
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.verified_outlined, size: 18),
          label: Text(strings.get('settings_ai_key_save')),
        ),
      ],
    );
  }
}

class _SettingsSectionLabel extends StatelessWidget {
  const _SettingsSectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Flexible(child: Text(title, style: theme.textTheme.headlineSmall)),
          const SizedBox(width: 12),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }
}
