import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../health/health_screen.dart';
import '../l10n/l10n.dart';
import '../library/trash_screen.dart';
import '../main.dart';
import '../security/app_lock_store.dart';
import '../ui/components.dart';
import '../ui/gallery.dart';
import '../ui/locale_store.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../updates/update_controller.dart';
import '../updates/update_sheet.dart';
import '../vault/vault_service.dart';
import 'backup_rules.dart';
import 'recovery_phrase_screen.dart';

const String orbitSourceUrl = 'https://github.com/SachinD6/orbit';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  var _exporting = false;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
    final localePreference =
        ref.watch(localeProvider).valueOrNull ?? localeSystem;
    final ocrEnabled = ref.watch(ocrEnabledProvider).valueOrNull ?? false;
    final resilientEnabled =
        ref.watch(resilientModeEnabledProvider).valueOrNull ?? false;
    final update = ref.watch(updateControllerProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = constraints.maxWidth > 720
                ? (constraints.maxWidth - 720) / 2
                : 0.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 112),
              children: [
                PageTitle(l10n.tabSettings),
                _appearanceSection(mode),
                _languageSection(localePreference),
                const _SecuritySection(),
                const _BackupSection(),
                _section(
                  l10n.settingsDataSection,
                  children: [
                    _BackupSwitchTile(
                      switchKey: const ValueKey('settings-ocr-toggle'),
                      icon: Icons.document_scanner_outlined,
                      tint: OrbitColors.accent,
                      title: l10n.settingsOcrTitle,
                      subtitle: l10n.settingsOcrSubtitle,
                      semanticsLabel: l10n.settingsOcrSemantics,
                      value: ocrEnabled,
                      onChanged: _setOcrEnabled,
                    ),
                    _SettingsTile(
                      key: const ValueKey('settings-trash'),
                      icon: Icons.delete_outline,
                      tint: OrbitColors.danger,
                      title: l10n.settingsTrashTitle,
                      subtitle: l10n.settingsTrashSubtitle,
                      onTap: _openTrash,
                    ),
                    _SettingsTile(
                      key: const ValueKey('settings-transfers'),
                      icon: Icons.swap_vert,
                      tint: OrbitColors.accent,
                      title: l10n.transfersTitle,
                      subtitle: l10n.settingsTransfersSubtitle,
                      onTap: () =>
                          ref.read(transfersOpenProvider.notifier).state = true,
                    ),
                    _SettingsTile(
                      key: const ValueKey('settings-export'),
                      icon: Icons.download_outlined,
                      tint: OrbitColors.success,
                      title: l10n.settingsExportTitle,
                      subtitle: _exporting
                          ? l10n.settingsExportSubtitleProgress
                          : l10n.settingsExportSubtitle,
                      onTap: _exporting ? null : _exportAll,
                    ),
                  ],
                ),
                _section(
                  l10n.settingsVaultSection,
                  children: [
                    _SettingsTile(
                      key: const ValueKey('settings-health'),
                      icon: Icons.health_and_safety_outlined,
                      tint: OrbitColors.success,
                      title: l10n.settingsHealthTitle,
                      subtitle: l10n.settingsHealthSubtitle,
                      onTap: () => Navigator.of(context).push(
                        OrbitPageRoute<void>(
                          builder: (context) => const HealthScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
                _section(
                  l10n.settingsAboutSection,
                  children: [
                    _SettingsTile(
                      key: const ValueKey('settings-updates'),
                      icon: Icons.system_update_alt_rounded,
                      tint: OrbitColors.accent,
                      title: l10n.settingsUpdatesTitle,
                      subtitle: localizedUpdateTileSubtitle(l10n, update),
                      trailing: update.currentVersion == null
                          ? null
                          : Text(
                              'v${displayOrbitVersion(update.currentVersion!)}',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                      trailingIcon: update.currentVersion == null
                          ? Icons.chevron_right_rounded
                          : null,
                      onTap: _openUpdates,
                    ),
                    _SettingsTile(
                      icon: Icons.info_outline,
                      tint: OrbitColors.accent,
                      title: l10n.settingsWhereFilesTitle,
                      subtitle: l10n.settingsWhereFilesSubtitle,
                    ),
                    _SettingsTile(
                      key: const ValueKey('settings-design-gallery'),
                      icon: Icons.palette_outlined,
                      tint: OrbitColors.accent,
                      title: l10n.settingsDesignGalleryTitle,
                      subtitle: l10n.settingsDesignGallerySubtitle,
                      onTap: () => Navigator.of(context).push(
                        OrbitPageRoute<void>(
                          builder: (context) => const DesignGalleryScreen(),
                        ),
                      ),
                    ),
                    _SettingsTile(
                      icon: Icons.code,
                      tint: OrbitColors.accent,
                      title: l10n.settingsSourceCodeTitle,
                      subtitle: orbitSourceUrl,
                      trailingIcon: Icons.content_copy,
                      onTap: _copySource,
                    ),
                    _SettingsTile(
                      icon: Icons.balance_outlined,
                      tint: OrbitColors.textSecondary,
                      title: l10n.settingsMitTitle,
                      subtitle: l10n.settingsMitSubtitle,
                    ),
                    _SettingsTile(
                      icon: Icons.cloud_outlined,
                      tint: OrbitColors.accent,
                      title: l10n.settingsTelegramApiTitle,
                      subtitle: l10n.settingsTelegramApiSubtitle,
                    ),
                  ],
                ),
                _section(
                  l10n.settingsResilienceSection,
                  children: [
                    _BackupSwitchTile(
                      switchKey: const ValueKey('settings-resilient-toggle'),
                      icon: Icons.shield_outlined,
                      tint: OrbitColors.success,
                      title: l10n.settingsResilientTitle,
                      subtitle: l10n.settingsResilientSubtitle,
                      semanticsLabel: l10n.settingsResilientSemantics,
                      value: resilientEnabled,
                      onChanged: _setResilientEnabled,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _appearanceSection(ThemeMode mode) {
    final l10n = context.l10n;
    return _section(
      l10n.settingsAppearanceSection,
      children: [
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.four),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: OrbitSpacing.two,
                runSpacing: OrbitSpacing.two,
                children: [
                  for (final option in [
                    (
                      ThemeMode.system,
                      l10n.themeSystem,
                      Icons.brightness_auto_rounded,
                    ),
                    (
                      ThemeMode.light,
                      l10n.themeLight,
                      Icons.light_mode_outlined,
                    ),
                    (
                      ThemeMode.dark,
                      l10n.themeDark,
                      Icons.dark_mode_outlined,
                    ),
                  ])
                    ChoiceChip(
                      key: ValueKey('theme-${option.$1.name}'),
                      avatar: Icon(
                        option.$3,
                        size: 18,
                        color: mode == option.$1
                            ? OrbitColors.onAccent
                            : OrbitColors.textSecondary,
                      ),
                      label: Text(option.$2),
                      selected: mode == option.$1,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        _setThemeMode(option.$1);
                      },
                    ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.three),
              AnimatedSwitcher(
                duration: MediaQuery.of(context).disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                child: Text(
                  mode == ThemeMode.system
                      ? l10n.themeFollowingPhone
                      : mode == ThemeMode.dark
                          ? l10n.themeDarkOn
                          : l10n.themeLightOn,
                  key: ValueKey(mode),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _languageSection(String preference) {
    final l10n = context.l10n;
    return _section(
      l10n.settingsLanguageSection,
      children: [
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.four),
          child: Wrap(
            spacing: OrbitSpacing.two,
            runSpacing: OrbitSpacing.two,
            children: [
              for (final option in [
                (localeSystem, l10n.languageSystem),
                ('en', l10n.languageEnglish),
                ('es', l10n.languageSpanish),
                ('hi', l10n.languageHindi),
              ])
                ChoiceChip(
                  key: ValueKey('language-${option.$1}'),
                  avatar: Icon(
                    Icons.language_rounded,
                    size: 18,
                    color: preference == option.$1
                        ? OrbitColors.onAccent
                        : OrbitColors.textSecondary,
                  ),
                  label: Text(option.$2),
                  selected: preference == option.$1,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    _setLocale(option.$1);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    try {
      await ref.read(themeModeStoreProvider).save(mode);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.themeSaveFailed)),
      );
    }
  }

  Future<void> _setLocale(String preference) async {
    try {
      await ref.read(localeStoreProvider).save(preference);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.languageSaveFailed)),
      );
    }
  }

  Future<void> _setOcrEnabled(bool enabled) async {
    try {
      await ref.read(ocrSettingsStoreProvider).save(enabled);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.settingsOcrSaveFailed)),
      );
    }
  }

  Future<void> _setResilientEnabled(bool enabled) async {
    try {
      await ref.read(resilientModeStoreProvider).save(enabled);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.settingsResilientSaveFailed)),
      );
    }
  }

  Widget _section(String title, {required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(title),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) const OrbitRowDivider(indent: 68),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openUpdates() async {
    final controller = ref.read(updateControllerProvider.notifier);
    final current = ref.read(updateControllerProvider);
    if (current.release != null && current.phase != UpdatePhase.checking) {
      await showUpdateSheet(context);
      return;
    }
    await controller.checkForUpdate();
    if (!mounted) return;
    final next = ref.read(updateControllerProvider);
    if (next.release != null && next.phase == UpdatePhase.available) {
      await showUpdateSheet(context);
    }
  }

  void _openTrash() {
    Navigator.of(context).push(
      OrbitPageRoute<void>(builder: (context) => const TrashScreen()),
    );
  }

  Future<void> _copySource() async {
    await Clipboard.setData(const ClipboardData(text: orbitSourceUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.settingsSourceCopied)),
    );
  }

  Future<void> _exportAll() async {
    if (_exporting) return;
    final l10n = context.l10n;
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.folderPickerFailed)),
        );
      }
      return;
    }
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final manifest =
          await ref.read(vaultServiceProvider).exportAll(Directory(target));
      final failed = manifest.failed.length;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            failed == 0
                ? l10n.exportFailedCount(manifest.exported.length, target)
                : l10n.exportFailedPartial(
                    manifest.exported.length,
                    failed,
                  ),
          ),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.exportVaultFailed)),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

class _SecuritySection extends ConsumerStatefulWidget {
  const _SecuritySection();

  @override
  ConsumerState<_SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends ConsumerState<_SecuritySection> {
  var _busy = false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _setAppLock(bool enabled) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    final service = ref.read(appLockServiceProvider);
    if (!enabled) {
      try {
        final current = await store.load();
        await store.save(current.copyWith(enabled: false));
        await service.setSecureFlag(false);
      } on Object {
        _showMessage(l10n.settingsAppLockSaveFailed);
      }
      return;
    }
    setState(() => _busy = true);
    try {
      final secure = await service.isDeviceSecure();
      if (!mounted) return;
      if (!secure) {
        _showMessage(l10n.settingsAppLockNoScreenLock);
        return;
      }
      final ok = await service.authenticate(
        title: l10n.settingsAppLockEnableTitle,
        subtitle: l10n.settingsAppLockConfirmSubtitle,
        description: l10n.settingsAppLockConfirmDescription,
      );
      if (!mounted) return;
      if (!ok) {
        _showMessage(l10n.settingsAppLockVerifyFailed);
        return;
      }
      final current = await store.load();
      await store.save(current.copyWith(enabled: true));
    } on Object {
      if (mounted) _showMessage(l10n.settingsAppLockSaveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setScreenshot(bool enabled) async {
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    final service = ref.read(appLockServiceProvider);
    try {
      final current = await store.load();
      if (!current.enabled) return;
      await store.save(current.copyWith(screenshotProtection: enabled));
      await service.setSecureFlag(enabled);
    } on Object {
      _showMessage(l10n.settingsAppLockSaveFailed);
    }
  }

  Future<void> _setTimeout(int seconds) async {
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    try {
      final current = await store.load();
      await store.save(current.copyWith(timeoutSeconds: seconds));
    } on Object {
      _showMessage(l10n.settingsAppLockSaveFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(appLockSettingsProvider).valueOrNull ??
        const AppLockSettings();
    final appLockEnabled = settings.enabled;
    final screenshotEnabled = appLockEnabled && settings.screenshotProtection;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(l10n.settingsSecuritySection),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  _SettingsTile(
                    key: const ValueKey('settings-recovery-phrase'),
                    icon: Icons.key_outlined,
                    tint: OrbitColors.accent,
                    title: l10n.recoveryPhraseTitle,
                    subtitle: l10n.settingsRecoveryPhraseSubtitle,
                    onTap: () => Navigator.of(context).push(
                      OrbitPageRoute<void>(
                        builder: (context) => const RecoveryPhraseScreen(),
                      ),
                    ),
                  ),
                  const OrbitRowDivider(indent: 68),
                  _SettingsTile(
                    icon: Icons.lock_outline,
                    tint: OrbitColors.success,
                    title: l10n.settingsLocalIndexTitle,
                    subtitle: l10n.settingsLocalIndexSubtitle,
                  ),
                  const OrbitRowDivider(indent: 68),
                  _BackupSwitchTile(
                    switchKey: const ValueKey('settings-app-lock-toggle'),
                    icon: Icons.fingerprint_rounded,
                    tint: OrbitColors.accent,
                    title: l10n.settingsAppLockTitle,
                    subtitle: l10n.settingsAppLockSubtitle,
                    semanticsLabel: l10n.settingsAppLockTitle,
                    value: appLockEnabled,
                    enabled: !_busy,
                    onChanged: _setAppLock,
                  ),
                  const OrbitRowDivider(indent: 68),
                  _BackupSwitchTile(
                    switchKey: const ValueKey('settings-screenshot-toggle'),
                    icon: Icons.screenshot_monitor_outlined,
                    tint: OrbitColors.accent,
                    title: l10n.settingsBlockScreenshotsTitle,
                    subtitle: l10n.settingsBlockScreenshotsSubtitle,
                    semanticsLabel: l10n.settingsBlockScreenshotsTitle,
                    value: screenshotEnabled,
                    enabled: appLockEnabled,
                    onChanged: _setScreenshot,
                  ),
                  if (appLockEnabled) ...[
                    const OrbitRowDivider(indent: 68),
                    Padding(
                      padding: const EdgeInsets.all(OrbitSpacing.four),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.settingsLockAfter,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: OrbitSpacing.two),
                          Wrap(
                            spacing: OrbitSpacing.two,
                            runSpacing: OrbitSpacing.two,
                            children: [
                              for (final (seconds, label) in [
                                (0, l10n.settingsLockImmediately),
                                (60, l10n.settingsLockOneMinute),
                                (300, l10n.settingsLockFiveMinutes),
                              ])
                                ChoiceChip(
                                  key: ValueKey(
                                    'app-lock-timeout-$seconds',
                                  ),
                                  label: Text(label),
                                  selected: settings.timeoutSeconds == seconds,
                                  onSelected: (_) {
                                    HapticFeedback.selectionClick();
                                    _setTimeout(seconds);
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupSection extends ConsumerWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final rules =
        ref.watch(backupRulesProvider).valueOrNull ?? const BackupRules();
    final cameraPath = rules.cameraFolderPath;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(l10n.settingsBackupSection),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  _BackupSwitchTile(
                    switchKey: const ValueKey('backup-wifi-only'),
                    icon: Icons.wifi_outlined,
                    tint: OrbitColors.accent,
                    title: l10n.settingsBackupWifiTitle,
                    subtitle: l10n.settingsBackupWifiSubtitle,
                    semanticsLabel: l10n.settingsBackupWifiSemantics,
                    value: rules.wifiOnly,
                    onChanged: (value) => _saveWifi(ref, value),
                  ),
                  const OrbitRowDivider(indent: 68),
                  _BackupSwitchTile(
                    switchKey: const ValueKey('backup-charging-only'),
                    icon: Icons.battery_charging_full_outlined,
                    tint: OrbitColors.success,
                    title: l10n.settingsBackupChargingTitle,
                    subtitle: l10n.settingsBackupChargingSubtitle,
                    semanticsLabel: l10n.settingsBackupChargingSemantics,
                    value: rules.chargingOnly,
                    onChanged: (value) => _saveCharging(ref, value),
                  ),
                  const OrbitRowDivider(indent: 68),
                  _SettingsTile(
                    key: const ValueKey('backup-camera-folder'),
                    icon: Icons.photo_library_outlined,
                    tint: OrbitColors.accent,
                    title: l10n.settingsBackupCameraTitle,
                    subtitle: cameraPath ?? l10n.settingsBackupCameraNotSet,
                    trailingIcon:
                        cameraPath == null ? Icons.chevron_right : null,
                    trailing: cameraPath == null
                        ? null
                        : SizedBox(
                            height: 48,
                            child: TextButton(
                              key: const ValueKey('backup-camera-remove'),
                              onPressed: () => _removeCameraFolder(ref),
                              child: Text(l10n.settingsBackupCameraRemove),
                            ),
                          ),
                    onTap: () => _pickCameraFolder(context, ref),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveWifi(WidgetRef ref, bool value) async {
    final store = ref.read(backupRulesStoreProvider);
    try {
      final current = await store.load();
      await store.save(current.copyWith(wifiOnly: value));
    } on Object {
      return;
    }
  }

  Future<void> _saveCharging(WidgetRef ref, bool value) async {
    final store = ref.read(backupRulesStoreProvider);
    try {
      final current = await store.load();
      await store.save(current.copyWith(chargingOnly: value));
    } on Object {
      return;
    }
  }

  Future<void> _removeCameraFolder(WidgetRef ref) async {
    final store = ref.read(backupRulesStoreProvider);
    try {
      final current = await store.load();
      await store.save(current.copyWith(cameraFolderPath: null));
    } on Object {
      return;
    }
  }

  Future<void> _pickCameraFolder(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final store = ref.read(backupRulesStoreProvider);
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath();
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.folderPickerFailed)),
      );
      return;
    }
    if (target == null || !context.mounted) return;
    try {
      final current = await store.load();
      await store.save(current.copyWith(cameraFolderPath: target));
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.cameraFolderSaveFailed)),
      );
    }
  }
}

class _BackupSwitchTile extends StatelessWidget {
  const _BackupSwitchTile({
    required this.switchKey,
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.semanticsLabel,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final Key switchKey;
  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final String semanticsLabel;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: enabled ? () => onChanged(!value) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.three,
          ),
          child: Row(
            children: [
              IconBadge(icon: icon, color: tint, size: 40),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: OrbitSpacing.two),
              Semantics(
                container: true,
                label: semanticsLabel,
                toggled: value,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Switch(
                      key: switchKey,
                      value: value,
                      onChanged: enabled ? onChanged : null,
                    ),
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

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    super.key,
    required this.icon,
    this.tint,
    required this.title,
    required this.subtitle,
    this.trailingIcon = Icons.chevron_right_rounded,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color? tint;
  final String title;
  final String subtitle;
  final IconData? trailingIcon;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.four,
          vertical: OrbitSpacing.three,
        ),
        child: Row(
          children: [
            IconBadge(icon: icon, color: tint ?? OrbitColors.accent, size: 40),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: OrbitSpacing.two),
              trailing!,
            ],
            if (onTap != null && trailingIcon != null) ...[
              const SizedBox(width: OrbitSpacing.one),
              Icon(
                trailingIcon,
                size: 20,
                color: OrbitColors.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap!();
      },
      child: content,
    );
  }
}
