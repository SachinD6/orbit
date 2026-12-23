import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../health/health_screen.dart';
import '../l10n/l10n.dart';
import '../library/storage_screen.dart';
import '../library/trash_screen.dart';
import '../main.dart';
import '../onboarding/telegram_signin_screen.dart';
import '../security/app_lock_store.dart';
import '../ui/components.dart';
import '../ui/gallery.dart';
import '../ui/locale_store.dart';
import '../ui/motion.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../updates/update_controller.dart';
import '../updates/update_sheet.dart';
import '../vault/secret_store.dart';
import '../vault/telegram_migration.dart';
import '../vault/vault_service.dart';
import 'backup_rules.dart';
import 'recovery_phrase_screen.dart';

const String orbitSourceUrl = 'https://github.com/SachinD6/orbit';

final telegramBackendProvider = FutureProvider<String>((ref) async {
  final store = ref.watch(telegramCredentialStoreProvider);
  return await store.readBackend() ?? vaultBackendLocal;
});

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _scrollController = ScrollController();
  var _exporting = false;
  var _savingTheme = false;
  var _savingDynamicColor = false;
  var _savingLocale = false;
  var _savingOcr = false;
  var _savingResilient = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
    final dynamicColorEnabled =
        ref.watch(dynamicColorEnabledProvider).valueOrNull ?? true;
    final localePreference =
        ref.watch(localeProvider).valueOrNull ?? localeSystem;
    final ocrEnabled = ref.watch(ocrEnabledProvider).valueOrNull ?? false;
    final resilientEnabled =
        ref.watch(resilientModeEnabledProvider).valueOrNull ?? false;
    final update = ref.watch(updateControllerProvider);
    final headerMetrics = OrbitExpandableHeader.metricsFor(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = constraints.maxWidth > 720
                ? (constraints.maxWidth - 720) / 2
                : 0.0;
            return OrbitExpandableHeaderSnap(
              controller: _scrollController,
              collapseExtent: headerMetrics.collapseExtent,
              child: CustomScrollView(
                controller: _scrollController,
                slivers: [
                  OrbitExpandableHeader(
                    title: l10n.tabSettings,
                    automaticallyImplyLeading: false,
                    horizontalTitlePadding: OrbitSpacing.page + inset,
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 0, inset, 36),
                    sliver: SliverList.list(
                      children: [
                        _vaultStatusHero(context),
                        _appearanceSection(mode, dynamicColorEnabled),
                        _languageSection(localePreference),
                        const _SecuritySection(),
                        const _BackupSection(),
                        _section(
                          l10n.settingsDataSection,
                          children: [
                            _BackupSwitchTile(
                              switchKey: const ValueKey('settings-ocr-toggle'),
                              glyph: OrbitGlyph.scan,
                              tint: OrbitColors.accent,
                              title: l10n.settingsOcrTitle,
                              subtitle: l10n.settingsOcrSubtitle,
                              semanticsLabel: l10n.settingsOcrSemantics,
                              value: ocrEnabled,
                              busy: _savingOcr,
                              onChanged: _setOcrEnabled,
                            ),
                            _SettingsTile(
                              key: const ValueKey('settings-trash'),
                              glyph: OrbitGlyph.trash,
                              tint: OrbitColors.danger,
                              title: l10n.settingsTrashTitle,
                              subtitle: l10n.settingsTrashSubtitle,
                              onTap: _openTrash,
                            ),
                            _SettingsTile(
                              key: const ValueKey('settings-transfers'),
                              glyph: OrbitGlyph.swapVert,
                              tint: OrbitColors.accent,
                              title: l10n.transfersTitle,
                              subtitle: l10n.settingsTransfersSubtitle,
                              onTap: () => ref
                                  .read(transfersOpenProvider.notifier)
                                  .state = true,
                            ),
                            _SettingsTile(
                              key: const ValueKey('settings-export'),
                              glyph: OrbitGlyph.download,
                              tint: OrbitColors.success,
                              title: l10n.settingsExportTitle,
                              subtitle: _exporting
                                  ? l10n.settingsExportSubtitleProgress
                                  : l10n.settingsExportSubtitle,
                              busy: _exporting,
                              onTap: _exporting ? null : _exportAll,
                            ),
                          ],
                        ),
                        _section(
                          l10n.settingsVaultSection,
                          children: [
                            _SettingsTile(
                              key: const ValueKey('settings-health'),
                              glyph: OrbitGlyph.shieldCheck,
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
                              glyph: OrbitGlyph.download,
                              tint: OrbitColors.accent,
                              title: l10n.settingsUpdatesTitle,
                              subtitle:
                                  localizedUpdateTileSubtitle(l10n, update),
                              trailing: update.currentVersion == null
                                  ? null
                                  : Text(
                                      'v${displayOrbitVersion(update.currentVersion!)}',
                                      style: orbitTabularStyle(
                                        Theme.of(context).textTheme.labelMedium,
                                      ),
                                    ),
                              trailingIcon: update.currentVersion == null
                                  ? OrbitGlyph.chevronRight
                                  : null,
                              onTap: _openUpdates,
                            ),
                            _SettingsTile(
                              glyph: OrbitGlyph.info,
                              tint: OrbitColors.accent,
                              title: l10n.settingsWhereFilesTitle,
                              subtitle: l10n.settingsWhereFilesSubtitle,
                            ),
                            _SettingsTile(
                              key: const ValueKey('settings-design-gallery'),
                              glyph: OrbitGlyph.palette,
                              tint: OrbitColors.accent,
                              title: l10n.settingsDesignGalleryTitle,
                              subtitle: l10n.settingsDesignGallerySubtitle,
                              onTap: () => Navigator.of(context).push(
                                OrbitPageRoute<void>(
                                  builder: (context) =>
                                      const DesignGalleryScreen(),
                                ),
                              ),
                            ),
                            _SettingsTile(
                              glyph: OrbitGlyph.code,
                              tint: OrbitColors.accent,
                              title: l10n.settingsSourceCodeTitle,
                              subtitle: orbitSourceUrl,
                              trailingIcon: OrbitGlyph.copy,
                              onTap: _copySource,
                            ),
                            _SettingsTile(
                              glyph: OrbitGlyph.balance,
                              tint: OrbitColors.textSecondary,
                              title: l10n.settingsMitTitle,
                              subtitle: l10n.settingsMitSubtitle,
                            ),
                            _SettingsTile(
                              glyph: OrbitGlyph.cloud,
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
                              switchKey:
                                  const ValueKey('settings-resilient-toggle'),
                              glyph: OrbitGlyph.shield,
                              tint: OrbitColors.success,
                              title: l10n.settingsResilientTitle,
                              subtitle: l10n.settingsResilientSubtitle,
                              semanticsLabel: l10n.settingsResilientSemantics,
                              value: resilientEnabled,
                              busy: _savingResilient,
                              onChanged: _setResilientEnabled,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _vaultStatusHero(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final telegramConnected =
        ref.watch(telegramBackendProvider).valueOrNull == vaultBackendTelegram;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    final tintWash = Color.alphaBlend(
      OrbitColors.accent.withOpacity(OrbitColors.isDark ? 0.12 : 0.055),
      OrbitColors.surfaceRaised,
    );
    final rimOpacity = OrbitColors.isDark ? 0.55 : 0.65;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        0,
        OrbitSpacing.page,
        2,
      ),
      child: Material(
        color: tintWash,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrbitRadii.large),
          side: BorderSide(color: OrbitColors.hairline.withOpacity(rimOpacity)),
        ),
        child: InkWell(
          key: const ValueKey('settings-vault-hero'),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(
              OrbitPageRoute<void>(builder: (_) => const StorageScreen()),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: OrbitColors.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: OrbitIcon(
                        OrbitGlyph.shieldCheck,
                        size: 20,
                        filled: true,
                        color: OrbitColors.onAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        telegramConnected
                            ? l10n.restoreTelegramConnected
                            : l10n.libraryEncryptedOnPhone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: OrbitColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        l10n.storageStoredInVault,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: OrbitColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: OrbitSpacing.two),
                Container(
                  padding: largeText
                      ? const EdgeInsets.all(8)
                      : const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                  decoration: ShapeDecoration(
                    color: OrbitColors.accentSoft,
                    shape: const StadiumBorder(),
                  ),
                  child: largeText
                      ? OrbitIcon(
                          OrbitGlyph.chevronRight,
                          size: 14,
                          color: OrbitColors.accent,
                          semanticLabel: l10n.storageTitle,
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.storageTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: OrbitColors.accent,
                              ),
                            ),
                            const SizedBox(width: 2),
                            OrbitIcon(
                              OrbitGlyph.chevronRight,
                              size: 14,
                              color: OrbitColors.accent,
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _appearanceSection(ThemeMode mode, bool dynamicColorEnabled) {
    final l10n = context.l10n;
    return _section(
      l10n.settingsAppearanceSection,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.three,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SegmentedPills<ThemeMode>(
                value: mode,
                busy: _savingTheme,
                onSelected: _setThemeMode,
                options: [
                  _PillOption(
                    value: ThemeMode.system,
                    label: l10n.themeSystem,
                    glyph: OrbitGlyph.contrast,
                    key: const ValueKey('theme-system'),
                  ),
                  _PillOption(
                    value: ThemeMode.light,
                    label: l10n.themeLight,
                    glyph: OrbitGlyph.brightness,
                    key: const ValueKey('theme-light'),
                  ),
                  _PillOption(
                    value: ThemeMode.dark,
                    label: l10n.themeDark,
                    glyph: OrbitGlyph.moon,
                    key: const ValueKey('theme-dark'),
                  ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.two),
              AnimatedSwitcher(
                duration: orbitFade(context),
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
        _BackupSwitchTile(
          switchKey: const ValueKey('settings-dynamic-color-toggle'),
          glyph: OrbitGlyph.palette,
          tint: OrbitColors.accent,
          title: l10n.settingsDynamicColorTitle,
          titleTrailing: ExcludeSemantics(
            child: Container(
              width: 14,
              height: 14,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: OrbitColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: OrbitColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          subtitle: l10n.settingsDynamicColorSubtitle,
          semanticsLabel: l10n.settingsDynamicColorSemantics,
          value: dynamicColorEnabled,
          busy: _savingDynamicColor,
          onChanged: _setDynamicColorEnabled,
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
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.three,
          ),
          child: _SegmentedPills<String>(
            value: preference,
            busy: _savingLocale,
            onSelected: _setLocale,
            options: [
              _PillOption(
                value: localeSystem,
                label: l10n.languageSystem,
                key: const ValueKey('language-system'),
              ),
              _PillOption(
                value: 'en',
                label: l10n.languageEnglish,
                key: const ValueKey('language-en'),
              ),
              _PillOption(
                value: 'es',
                label: l10n.languageSpanish,
                key: const ValueKey('language-es'),
              ),
              _PillOption(
                value: 'hi',
                label: l10n.languageHindi,
                key: const ValueKey('language-hi'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    if (_savingTheme) return;
    if ((ref.read(themeModeProvider).valueOrNull ?? ThemeMode.system) == mode) {
      return;
    }
    final l10n = context.l10n;
    setState(() => _savingTheme = true);
    try {
      await ref.read(themeModeStoreProvider).save(mode);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.themeSaveFailed);
    } finally {
      if (mounted) setState(() => _savingTheme = false);
    }
  }

  Future<void> _setDynamicColorEnabled(bool enabled) async {
    if (_savingDynamicColor) return;
    final l10n = context.l10n;
    setState(() => _savingDynamicColor = true);
    try {
      await ref.read(dynamicColorStoreProvider).save(enabled);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.themeSaveFailed);
    } finally {
      if (mounted) setState(() => _savingDynamicColor = false);
    }
  }

  Future<void> _setLocale(String preference) async {
    if (_savingLocale) return;
    if ((ref.read(localeProvider).valueOrNull ?? localeSystem) == preference) {
      return;
    }
    final l10n = context.l10n;
    setState(() => _savingLocale = true);
    try {
      await ref.read(localeStoreProvider).save(preference);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.languageSaveFailed);
    } finally {
      if (mounted) setState(() => _savingLocale = false);
    }
  }

  Future<void> _setOcrEnabled(bool enabled) async {
    if (_savingOcr) return;
    final l10n = context.l10n;
    setState(() => _savingOcr = true);
    try {
      await ref.read(ocrSettingsStoreProvider).save(enabled);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.settingsOcrSaveFailed);
    } finally {
      if (mounted) setState(() => _savingOcr = false);
    }
  }

  Future<void> _setResilientEnabled(bool enabled) async {
    if (_savingResilient) return;
    final l10n = context.l10n;
    setState(() => _savingResilient = true);
    try {
      await ref.read(resilientModeStoreProvider).save(enabled);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.settingsResilientSaveFailed);
    } finally {
      if (mounted) setState(() => _savingResilient = false);
    }
  }

  Widget _section(String title, {required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
          child: OrbitCard(
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const OrbitRowDivider(indent: 64),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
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
    OrbitToast.show(context, context.l10n.settingsSourceCopied);
  }

  Future<void> _exportAll() async {
    if (_exporting) return;
    final l10n = context.l10n;
    final confirmed = await OrbitConfirmDialog.show(
      context,
      key: const ValueKey('export-confirm-dialog'),
      confirmKey: const ValueKey('export-confirm'),
      title: l10n.exportConfirmTitle,
      body: l10n.exportConfirmBody,
      confirmLabel: l10n.exportConfirmAction,
    );
    if (!confirmed || !mounted) return;
    setState(() => _exporting = true);
    try {
      String? target;
      try {
        target = await FilePicker.platform.getDirectoryPath();
      } on Object {
        if (!mounted) return;
        OrbitToast.show(context, l10n.folderPickerFailed);
        return;
      }
      if (target == null || !mounted) return;
      final manifest =
          await ref.read(vaultServiceProvider).exportAll(Directory(target));
      if (!mounted) return;
      final failed = manifest.failed.length;
      OrbitToast.show(
        context,
        failed == 0
            ? l10n.exportFailedCount(manifest.exported.length, target)
            : l10n.exportFailedPartial(manifest.exported.length, failed),
      );
    } on VaultServiceException catch (error) {
      if (!mounted) return;
      OrbitToast.show(context, error.message);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.exportVaultFailed);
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
  var _appLockBusy = false;
  var _screenshotBusy = false;
  var _timeoutBusy = false;

  bool get _busy => _appLockBusy || _screenshotBusy || _timeoutBusy;

  Future<void> _setAppLock(bool enabled) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    final service = ref.read(appLockServiceProvider);
    setState(() => _appLockBusy = true);
    try {
      if (!enabled) {
        final current = await store.load();
        await store.save(current.copyWith(enabled: false));
        await service.setSecureFlag(false);
        return;
      }
      final secure = await service.isDeviceSecure();
      if (!mounted) return;
      if (!secure) {
        OrbitToast.show(context, l10n.settingsAppLockNoScreenLock);
        return;
      }
      final ok = await service.authenticate(
        title: l10n.settingsAppLockEnableTitle,
        subtitle: l10n.settingsAppLockConfirmSubtitle,
        description: l10n.settingsAppLockConfirmDescription,
      );
      if (!mounted) return;
      if (!ok) {
        OrbitToast.show(context, l10n.settingsAppLockVerifyFailed);
        return;
      }
      final current = await store.load();
      await store.save(current.copyWith(enabled: true));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.settingsAppLockSaveFailed);
    } finally {
      if (mounted) setState(() => _appLockBusy = false);
    }
  }

  Future<void> _setScreenshot(bool enabled) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    final service = ref.read(appLockServiceProvider);
    setState(() => _screenshotBusy = true);
    try {
      final current = await store.load();
      if (!current.enabled) return;
      await store.save(current.copyWith(screenshotProtection: enabled));
      await service.setSecureFlag(enabled);
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.settingsAppLockSaveFailed);
    } finally {
      if (mounted) setState(() => _screenshotBusy = false);
    }
  }

  Future<void> _setTimeout(int seconds) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(appLockStoreProvider);
    setState(() => _timeoutBusy = true);
    try {
      final current = await store.load();
      await store.save(current.copyWith(timeoutSeconds: seconds));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.settingsAppLockSaveFailed);
    } finally {
      if (mounted) setState(() => _timeoutBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final settings = ref.watch(appLockSettingsProvider).valueOrNull ??
        const AppLockSettings();
    final appLockEnabled = settings.enabled;
    final screenshotEnabled = appLockEnabled && settings.screenshotProtection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(l10n.settingsSecuritySection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
          child: OrbitCard(
            child: Column(
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-recovery-phrase'),
                  glyph: OrbitGlyph.key,
                  tint: OrbitColors.accent,
                  title: l10n.recoveryPhraseTitle,
                  subtitle: l10n.settingsRecoveryPhraseSubtitle,
                  onTap: () => Navigator.of(context).push(
                    OrbitPageRoute<void>(
                      builder: (context) => const RecoveryPhraseScreen(),
                    ),
                  ),
                ),
                const OrbitRowDivider(indent: 64),
                _SettingsTile(
                  glyph: OrbitGlyph.lock,
                  tint: OrbitColors.success,
                  title: l10n.settingsLocalIndexTitle,
                  subtitle: l10n.settingsLocalIndexSubtitle,
                ),
                const OrbitRowDivider(indent: 64),
                _BackupSwitchTile(
                  switchKey: const ValueKey('settings-app-lock-toggle'),
                  glyph: OrbitGlyph.fingerprint,
                  tint: OrbitColors.accent,
                  title: l10n.settingsAppLockTitle,
                  subtitle: l10n.settingsAppLockSubtitle,
                  semanticsLabel: l10n.settingsAppLockTitle,
                  value: appLockEnabled,
                  enabled: !_busy,
                  busy: _appLockBusy,
                  onChanged: _setAppLock,
                ),
                const OrbitRowDivider(indent: 64),
                _BackupSwitchTile(
                  switchKey: const ValueKey('settings-screenshot-toggle'),
                  glyph: OrbitGlyph.scan,
                  tint: OrbitColors.accent,
                  title: l10n.settingsBlockScreenshotsTitle,
                  subtitle: l10n.settingsBlockScreenshotsSubtitle,
                  semanticsLabel: l10n.settingsBlockScreenshotsTitle,
                  value: screenshotEnabled,
                  enabled: appLockEnabled && !_busy,
                  busy: _screenshotBusy,
                  onChanged: _setScreenshot,
                ),
                if (appLockEnabled) ...[
                  const OrbitRowDivider(indent: 64),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OrbitSpacing.four,
                      vertical: OrbitSpacing.three,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.settingsLockAfter,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: OrbitSpacing.two),
                        _SegmentedPills<int>(
                          value: settings.timeoutSeconds,
                          busy: _busy,
                          onSelected: _setTimeout,
                          options: [
                            for (final (seconds, label) in [
                              (0, l10n.settingsLockImmediately),
                              (60, l10n.settingsLockOneMinute),
                              (300, l10n.settingsLockFiveMinutes),
                            ])
                              _PillOption(
                                value: seconds,
                                label: label,
                                key: ValueKey('app-lock-timeout-$seconds'),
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
    );
  }
}

class _BackupSection extends ConsumerStatefulWidget {
  const _BackupSection();

  @override
  ConsumerState<_BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<_BackupSection> {
  var _wifiBusy = false;
  var _chargingBusy = false;
  var _cameraBusy = false;
  var _migrating = false;

  bool get _busy => _wifiBusy || _chargingBusy || _cameraBusy || _migrating;

  Future<void> _connectTelegramBackup() async {
    if (_busy) return;
    final l10n = context.l10n;
    final navigator = Navigator.of(context, rootNavigator: true);
    final confirmed = await OrbitConfirmDialog.show(
      context,
      key: const ValueKey('settings-telegram-confirm-dialog'),
      confirmKey: const ValueKey('settings-telegram-confirm'),
      title: l10n.settingsTelegramConfirmTitle,
      body: l10n.settingsTelegramConfirmBody,
      confirmLabel: l10n.settingsTelegramConfirmAction,
    );
    if (!confirmed || !mounted) return;
    final store = ref.read(telegramCredentialStoreProvider);
    final support = ref.read(appDirectoryProvider);
    final authFactory = ref.read(telegramAuthFactoryProvider);
    final transportFactory = ref.read(telegramTransportFactoryProvider);
    final result = await navigator.push<TelegramSignInResult>(
      OrbitPageRoute<TelegramSignInResult>(
        builder: (_) => TelegramSignInScreen(
          credentialStore: store,
          authFactory: authFactory,
          transportFactory: transportFactory,
          supportDirectory: support,
          persistOnReady: false,
        ),
      ),
    );
    if (!mounted || result == null) return;
    final session = ref.read(vaultSessionProvider);
    final db = ref.read(databaseProvider);
    final vaultRoot = ref.read(vaultServiceProvider).vaultRoot ?? support;
    final localGateway = ref.read(telegramGatewayProvider);
    final environmentOpener = ref.read(telegramEnvironmentOpenerProvider);
    final reopen = ref.read(vaultReopenProvider);
    final queue = ref.read(transferQueueProvider);
    setState(() => _migrating = true);
    final progress =
        ValueNotifier<({int done, int total})>((done: 0, total: 0));
    var dialogOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope(
          canPop: false,
          child: AlertDialog(
            key: const ValueKey('settings-telegram-progress-dialog'),
            title: Text(dialogContext.l10n.settingsTelegramProgressTitle),
            content: ValueListenableBuilder<({int done, int total})>(
              valueListenable: progress,
              builder: (context, value, _) {
                final l10n = context.l10n;
                final total = value.total;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.settingsTelegramProgressBody),
                    const SizedBox(height: OrbitSpacing.three),
                    LinearProgressIndicator(
                      value: total > 0 ? value.done / total : 0,
                    ),
                    const SizedBox(height: OrbitSpacing.two),
                    Text(
                      total > 0
                          ? l10n.settingsTelegramProgressCount(
                              value.done,
                              value.total,
                            )
                          : l10n.settingsTelegramProgressPreparing,
                      key: const ValueKey('settings-telegram-progress-text'),
                      style: orbitTabularStyle(
                        Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ).whenComplete(() => dialogOpen = false),
    );
    var migrated = false;
    try {
      if (session == null) throw StateError('no vault session');
      await queue.freezeForMigration();
      await migrateLocalVaultToTelegram(
        session: session,
        db: db,
        vaultRoot: vaultRoot,
        localGateway: localGateway,
        credentialStore: store,
        credentials: TelegramAppCredentials(
          apiId: result.apiId,
          apiHash: result.apiHash,
        ),
        environmentOpener: environmentOpener,
        support: support,
        onProgress: (done, total) {
          progress.value = (done: done, total: total);
        },
      );
      migrated = true;
    } on Object {
      if (mounted) OrbitToast.show(context, l10n.settingsTelegramMigrateFailed);
    } finally {
      if (!migrated) queue.thaw();
      if (dialogOpen && navigator.mounted) navigator.pop();
      if (mounted) setState(() => _migrating = false);
    }
    if (!migrated) return;
    try {
      await reopen();
    } finally {
      queue.thaw();
    }
  }

  Future<void> _saveWifi(bool value) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(backupRulesStoreProvider);
    setState(() => _wifiBusy = true);
    try {
      final current = await store.load();
      await store.save(current.copyWith(wifiOnly: value));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.cameraFolderSaveFailed);
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _saveCharging(bool value) async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(backupRulesStoreProvider);
    setState(() => _chargingBusy = true);
    try {
      final current = await store.load();
      await store.save(current.copyWith(chargingOnly: value));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.cameraFolderSaveFailed);
    } finally {
      if (mounted) setState(() => _chargingBusy = false);
    }
  }

  Future<void> _removeCameraFolder(String path) async {
    if (_busy) return;
    final l10n = context.l10n;
    final confirmed = await OrbitConfirmDialog.show(
      context,
      key: const ValueKey('backup-camera-remove-dialog'),
      confirmKey: const ValueKey('backup-camera-remove-confirm'),
      title: l10n.cameraFolderRemoveConfirmTitle,
      body: l10n.cameraFolderRemoveConfirmBody(path),
      confirmLabel: l10n.settingsBackupCameraRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _cameraBusy = true);
    final store = ref.read(backupRulesStoreProvider);
    try {
      final current = await store.load();
      await store.save(current.copyWith(cameraFolderPath: null));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.cameraFolderSaveFailed);
    } finally {
      if (mounted) setState(() => _cameraBusy = false);
    }
  }

  Future<void> _pickCameraFolder() async {
    if (_busy) return;
    final l10n = context.l10n;
    final store = ref.read(backupRulesStoreProvider);
    setState(() => _cameraBusy = true);
    try {
      String? target;
      try {
        target = await FilePicker.platform.getDirectoryPath();
      } on Object {
        if (!mounted) return;
        OrbitToast.show(context, l10n.folderPickerFailed);
        return;
      }
      if (target == null || !mounted) return;
      final current = await store.load();
      await store.save(current.copyWith(cameraFolderPath: target));
    } on Object {
      if (!mounted) return;
      OrbitToast.show(context, l10n.cameraFolderSaveFailed);
    } finally {
      if (mounted) setState(() => _cameraBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final l10n = context.l10n;
    final rules =
        ref.watch(backupRulesProvider).valueOrNull ?? const BackupRules();
    final cameraPath = rules.cameraFolderPath;
    final telegramBackend = ref.watch(telegramBackendProvider);
    final telegramConnected =
        telegramBackend.valueOrNull == vaultBackendTelegram;
    final telegramAvailable = !telegramBackend.isLoading &&
        !telegramBackend.hasError &&
        !telegramConnected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(l10n.settingsBackupSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.page),
          child: OrbitCard(
            child: Column(
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-telegram-backup'),
                  glyph: telegramConnected
                      ? OrbitGlyph.cloudCheck
                      : OrbitGlyph.cloud,
                  tint: telegramConnected
                      ? OrbitColors.success
                      : OrbitColors.accent,
                  title: telegramConnected
                      ? l10n.settingsTelegramConnectedTitle
                      : l10n.settingsTelegramBackupTitle,
                  subtitle: telegramConnected
                      ? l10n.settingsTelegramConnectedSubtitle
                      : l10n.settingsTelegramBackupSubtitle,
                  trailingIcon:
                      telegramConnected ? null : OrbitGlyph.chevronRight,
                  trailing: telegramConnected
                      ? OrbitIcon(
                          OrbitGlyph.checkCircle,
                          size: 20,
                          color: OrbitColors.success,
                        )
                      : null,
                  busy: _migrating,
                  onTap: !telegramAvailable || _migrating
                      ? null
                      : _connectTelegramBackup,
                ),
                const OrbitRowDivider(indent: 64),
                _BackupSwitchTile(
                  switchKey: const ValueKey('backup-wifi-only'),
                  glyph: OrbitGlyph.wifi,
                  tint: OrbitColors.accent,
                  title: l10n.settingsBackupWifiTitle,
                  subtitle: l10n.settingsBackupWifiSubtitle,
                  semanticsLabel: l10n.settingsBackupWifiSemantics,
                  value: rules.wifiOnly,
                  enabled: !_busy,
                  busy: _wifiBusy,
                  onChanged: _saveWifi,
                ),
                const OrbitRowDivider(indent: 64),
                _BackupSwitchTile(
                  switchKey: const ValueKey('backup-charging-only'),
                  glyph: OrbitGlyph.battery,
                  tint: OrbitColors.success,
                  title: l10n.settingsBackupChargingTitle,
                  subtitle: l10n.settingsBackupChargingSubtitle,
                  semanticsLabel: l10n.settingsBackupChargingSemantics,
                  value: rules.chargingOnly,
                  enabled: !_busy,
                  busy: _chargingBusy,
                  onChanged: _saveCharging,
                ),
                const OrbitRowDivider(indent: 64),
                _SettingsTile(
                  key: const ValueKey('backup-camera-folder'),
                  glyph: OrbitGlyph.image,
                  tint: OrbitColors.accent,
                  title: l10n.settingsBackupCameraTitle,
                  subtitle: cameraPath ?? l10n.settingsBackupCameraNotSet,
                  trailingIcon:
                      cameraPath == null ? OrbitGlyph.chevronRight : null,
                  trailing: cameraPath == null
                      ? null
                      : SizedBox(
                          height: 36,
                          child: TextButton(
                            key: const ValueKey('backup-camera-remove'),
                            onPressed: _busy
                                ? null
                                : () => _removeCameraFolder(cameraPath),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            child: Text(l10n.settingsBackupCameraRemove),
                          ),
                        ),
                  busy: _cameraBusy,
                  onTap: _busy ? null : _pickCameraFolder,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.page,
        OrbitSpacing.two,
        OrbitSpacing.page,
        OrbitSpacing.one,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 0.7,
              fontWeight: FontWeight.w700,
              color: OrbitColors.textSecondary,
            ),
      ),
    );
  }
}

class _PillOption<T> {
  const _PillOption({
    required this.value,
    required this.label,
    required this.key,
    this.glyph,
  });

  final T value;
  final String label;
  final Key key;
  final OrbitGlyph? glyph;
}

class _SegmentedPills<T> extends StatelessWidget {
  const _SegmentedPills({
    required this.options,
    required this.value,
    required this.onSelected,
    this.busy = false,
  });

  final List<_PillOption<T>> options;
  final T value;
  final ValueChanged<T> onSelected;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Row(
      children: [
        Expanded(
          child: Material(
            color: OrbitColors.surface,
            borderRadius: BorderRadius.circular(OrbitRadii.full),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: largeText
                  ? Wrap(
                      spacing: OrbitSpacing.one,
                      runSpacing: OrbitSpacing.one,
                      children: [
                        for (final option in options) _pill(context, option),
                      ],
                    )
                  : Row(
                      children: [
                        for (final option in options)
                          Expanded(
                            child: _pill(context, option, compactRow: true),
                          ),
                      ],
                    ),
            ),
          ),
        ),
        if (busy) ...[
          const SizedBox(width: OrbitSpacing.two),
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    );
  }

  Widget _pill(
    BuildContext context,
    _PillOption<T> option, {
    bool compactRow = false,
  }) {
    final selected = option.value == value;
    final enabled = !busy;
    final glyph = option.glyph;
    final labelRow = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (glyph != null) ...[
          OrbitIcon(
            glyph,
            size: 16,
            color: selected ? OrbitColors.onAccent : OrbitColors.textSecondary,
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            option.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color:
                      selected ? OrbitColors.onAccent : OrbitColors.textPrimary,
                ),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        key: option.key,
        borderRadius: BorderRadius.circular(OrbitRadii.full),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onSelected(option.value);
              }
            : null,
        child: AnimatedContainer(
          duration: OrbitMotion.duration(context, OrbitMotion.medium),
          curve: OrbitMotion.emphasized,
          padding: EdgeInsets.symmetric(
            horizontal: compactRow ? 6 : 14,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: selected ? OrbitColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(OrbitRadii.full),
          ),
          child: compactRow
              ? FittedBox(fit: BoxFit.scaleDown, child: labelRow)
              : labelRow,
        ),
      ),
    );
  }
}

class _BackupSwitchTile extends StatelessWidget {
  const _BackupSwitchTile({
    required this.switchKey,
    required this.glyph,
    required this.tint,
    required this.title,
    this.titleTrailing,
    required this.subtitle,
    required this.semanticsLabel,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.busy = false,
  });

  final Key switchKey;
  final OrbitGlyph glyph;
  final Color tint;
  final String title;
  final Widget? titleTrailing;
  final String subtitle;
  final String semanticsLabel;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final interactive = enabled && !busy;
    return InkWell(
      onTap: interactive ? () => onChanged(!value) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.two + 2,
          ),
          child: Row(
            children: [
              IconBadge(glyph: glyph, color: tint, size: 36),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (titleTrailing == null)
                      Text(title, style: theme.textTheme.titleSmall)
                    else
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          const SizedBox(width: OrbitSpacing.two),
                          titleTrailing!,
                        ],
                      ),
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
                  width: 44,
                  height: 40,
                  child: Center(
                    child: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Transform.scale(
                            scale: 0.86,
                            child: Switch(
                              key: switchKey,
                              value: value,
                              onChanged: interactive ? onChanged : null,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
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
    required this.glyph,
    this.tint,
    required this.title,
    required this.subtitle,
    this.trailingIcon = OrbitGlyph.chevronRight,
    this.trailing,
    this.busy = false,
    this.onTap,
  });

  final OrbitGlyph glyph;
  final Color? tint;
  final String title;
  final String subtitle;
  final OrbitGlyph? trailingIcon;
  final Widget? trailing;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.four,
          vertical: OrbitSpacing.two + 2,
        ),
        child: Row(
          children: [
            IconBadge(
                glyph: glyph, color: tint ?? OrbitColors.accent, size: 36),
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
            if (busy)
              const Padding(
                padding: EdgeInsets.only(left: OrbitSpacing.two),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else ...[
              if (trailing != null) ...[
                const SizedBox(width: OrbitSpacing.two),
                trailing!,
              ],
              if (onTap != null && trailingIcon != null) ...[
                const SizedBox(width: 2),
                OrbitIcon(
                  trailingIcon!,
                  size: 18,
                  color: OrbitColors.textSecondary,
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if (onTap == null || busy) return content;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap!();
      },
      child: content,
    );
  }
}
