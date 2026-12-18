import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../health/health_screen.dart';
import '../library/trash_screen.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/gallery.dart';
import 'backup_rules.dart';
import 'recovery_phrase_screen.dart';
import '../ui/tokens.dart';
import '../updates/update_controller.dart';
import '../updates/update_sheet.dart';
import '../vault/vault_service.dart';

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
    final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
    final update = ref.watch(updateControllerProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 112),
          children: [
            const PageTitle('Settings'),
            _appearanceSection(mode),
            const _SecuritySection(),
            const _BackupSection(),
            _section(
              'Data',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-trash'),
                  icon: Icons.delete_outline,
                  tint: OrbitColors.danger,
                  title: 'Trash',
                  subtitle: 'Restore items or delete them permanently.',
                  onTap: _openTrash,
                ),
                _SettingsTile(
                  key: const ValueKey('settings-transfers'),
                  icon: Icons.swap_vert,
                  tint: OrbitColors.accent,
                  title: 'Transfers',
                  subtitle:
                      'See uploads, pause or cancel them, and check completed files.',
                  onTap: () =>
                      ref.read(transfersOpenProvider.notifier).state = true,
                ),
                _SettingsTile(
                  key: const ValueKey('settings-export'),
                  icon: Icons.download_outlined,
                  tint: OrbitColors.success,
                  title: 'Export decrypted',
                  subtitle: _exporting
                      ? 'Writing files to the folder you chose...'
                      : 'Write every file as plaintext into a folder you pick.',
                  onTap: _exporting ? null : _exportAll,
                ),
              ],
            ),
            _section(
              'Vault',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-health'),
                  icon: Icons.health_and_safety_outlined,
                  tint: OrbitColors.success,
                  title: 'Health',
                  subtitle: 'Verify that stored parts still decrypt.',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const HealthScreen(),
                    ),
                  ),
                ),
              ],
            ),
            _section(
              'About',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-updates'),
                  icon: Icons.system_update_alt_rounded,
                  tint: OrbitColors.accent,
                  title: 'App updates',
                  subtitle: updateTileSubtitle(update),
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
                  title: 'Where files live',
                  subtitle: 'Local vaults stay on this phone. Signing in with '
                      'Telegram during setup stores encrypted files in your '
                      'own channel.',
                ),
                _SettingsTile(
                  key: const ValueKey('settings-design-gallery'),
                  icon: Icons.palette_outlined,
                  tint: OrbitColors.accent,
                  title: 'Design gallery',
                  subtitle: 'Colour, type, buttons, chips, tiles, and states.',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const DesignGalleryScreen(),
                    ),
                  ),
                ),
                _SettingsTile(
                  icon: Icons.code,
                  tint: OrbitColors.accent,
                  title: 'Source code',
                  subtitle: orbitSourceUrl,
                  trailingIcon: Icons.content_copy,
                  onTap: _copySource,
                ),
                _SettingsTile(
                  icon: Icons.balance_outlined,
                  tint: OrbitColors.textSecondary,
                  title: 'MIT license',
                  subtitle: 'Orbit is released under the MIT license. The full '
                      'text ships in the source repository.',
                ),
                _SettingsTile(
                  icon: Icons.cloud_outlined,
                  tint: OrbitColors.accent,
                  title: 'Telegram API',
                  subtitle: 'Telegram sign-in uses the Telegram API. Orbit is '
                      'not affiliated with or endorsed by Telegram.',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _appearanceSection(ThemeMode mode) {
    return _section(
      'Appearance',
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
                  for (final option in const [
                    (ThemeMode.system, 'System', Icons.brightness_auto_rounded),
                    (
                      ThemeMode.light,
                      'Light',
                      Icons.light_mode_outlined,
                    ),
                    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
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
                      onSelected: (_) => _setThemeMode(option.$1),
                    ),
                ],
              ),
              const SizedBox(height: OrbitSpacing.three),
              Text(
                mode == ThemeMode.system
                    ? 'Following this phone. Choose Light or Dark to override.'
                    : mode == ThemeMode.dark
                        ? 'Dark colors are on for Orbit.'
                        : 'Light colors are on for Orbit.',
                style: Theme.of(context).textTheme.bodySmall,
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
        const SnackBar(content: Text('Could not save the appearance.')),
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
                    if (i > 0) const Divider(),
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
      MaterialPageRoute(builder: (context) => const TrashScreen()),
    );
  }

  Future<void> _copySource() async {
    await Clipboard.setData(const ClipboardData(text: orbitSourceUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Source link copied.')),
    );
  }

  Future<void> _exportAll() async {
    if (_exporting) return;
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the folder picker.')),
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
                ? 'Exported ${manifest.exported.length} files to $target.'
                : 'Exported ${manifest.exported.length} files. '
                    '$failed could not be written.',
          ),
        ),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export the vault.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

class _SecuritySection extends StatelessWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading('Security'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  _SettingsTile(
                    key: const ValueKey('settings-recovery-phrase'),
                    icon: Icons.key_outlined,
                    tint: OrbitColors.accent,
                    title: 'Recovery phrase',
                    subtitle: 'Show or copy the 24 words that restore this '
                        'vault.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const RecoveryPhraseScreen(),
                      ),
                    ),
                  ),
                  const Divider(),
                  _SettingsTile(
                    icon: Icons.lock_outline,
                    tint: OrbitColors.success,
                    title: 'Local index',
                    subtitle: 'Names, sizes, and folders sit in an encrypted '
                        'SQLCipher database on this phone. File contents '
                        'stay sealed.',
                  ),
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
    final rules =
        ref.watch(backupRulesProvider).valueOrNull ?? const BackupRules();
    final cameraPath = rules.cameraFolderPath;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading('Backup'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
            child: OrbitCard(
              child: Column(
                children: [
                  _BackupSwitchTile(
                    switchKey: const ValueKey('backup-wifi-only'),
                    icon: Icons.wifi_outlined,
                    tint: OrbitColors.accent,
                    title: 'Wi-Fi only',
                    subtitle: 'Upload only while connected to Wi-Fi.',
                    semanticsLabel: 'Wi-Fi only uploads',
                    value: rules.wifiOnly,
                    onChanged: (value) => _saveWifi(ref, value),
                  ),
                  const Divider(),
                  _BackupSwitchTile(
                    switchKey: const ValueKey('backup-charging-only'),
                    icon: Icons.battery_charging_full_outlined,
                    tint: OrbitColors.success,
                    title: 'Charging only',
                    subtitle: 'Upload only while charging.',
                    semanticsLabel: 'Charging only uploads',
                    value: rules.chargingOnly,
                    onChanged: (value) => _saveCharging(ref, value),
                  ),
                  const Divider(),
                  _SettingsTile(
                    key: const ValueKey('backup-camera-folder'),
                    icon: Icons.photo_library_outlined,
                    tint: OrbitColors.accent,
                    title: 'Camera folder',
                    subtitle: cameraPath ?? 'Not set',
                    trailingIcon:
                        cameraPath == null ? Icons.chevron_right : null,
                    trailing: cameraPath == null
                        ? null
                        : SizedBox(
                            height: 48,
                            child: TextButton(
                              key: const ValueKey('backup-camera-remove'),
                              onPressed: () => _removeCameraFolder(ref),
                              child: const Text('Remove'),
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
    final store = ref.read(backupRulesStoreProvider);
    String? target;
    try {
      target = await FilePicker.platform.getDirectoryPath();
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the folder picker.')),
      );
      return;
    }
    if (target == null || !context.mounted) return;
    try {
      final current = await store.load();
      await store.save(current.copyWith(cameraFolderPath: target));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the camera folder.')),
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
  });

  final Key switchKey;
  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final String semanticsLabel;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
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
                      onChanged: onChanged,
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
    return InkWell(onTap: onTap, child: content);
  }
}
