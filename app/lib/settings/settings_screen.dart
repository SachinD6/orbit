import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../health/health_screen.dart';
import '../library/trash_screen.dart';
import '../main.dart';
import '../ui/components.dart';
import 'backup_rules.dart';
import 'recovery_phrase_screen.dart';
import '../ui/tokens.dart';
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
    return Scaffold(
      backgroundColor: OrbitColors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.six),
          children: [
            const PageTitle('Settings'),
            const _SecuritySection(),
            const _BackupSection(),
            _section(
              'Data',
              children: [
                _SettingsTile(
                  key: const ValueKey('settings-trash'),
                  icon: Icons.delete_outline,
                  title: 'Trash',
                  subtitle: 'Restore items or delete them permanently.',
                  onTap: _openTrash,
                ),
                _SettingsTile(
                  key: const ValueKey('settings-export'),
                  icon: Icons.download_outlined,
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
                const _SettingsTile(
                  icon: Icons.info_outline,
                  title: 'Where files live',
                  subtitle: 'Local vaults stay on this phone. Signing in with '
                      'Telegram during setup stores encrypted files in your '
                      'own channel.',
                ),
                _SettingsTile(
                  icon: Icons.code,
                  title: 'Source code',
                  subtitle: orbitSourceUrl,
                  trailingIcon: Icons.content_copy,
                  onTap: _copySource,
                ),
                const _SettingsTile(
                  icon: Icons.balance_outlined,
                  title: 'MIT license',
                  subtitle: 'Orbit is released under the MIT license. The full '
                      'text ships in the source repository.',
                ),
              ],
            ),
          ],
        ),
      ),
    );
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
                  const _SettingsTile(
                    icon: Icons.lock_outline,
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
    required this.title,
    required this.subtitle,
    required this.semanticsLabel,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final IconData icon;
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
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.four,
            vertical: OrbitSpacing.three,
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: OrbitColors.textSecondary),
              const SizedBox(width: OrbitSpacing.three),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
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
    required this.title,
    required this.subtitle,
    this.trailingIcon = Icons.chevron_right,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final IconData? trailingIcon;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.four,
          vertical: OrbitSpacing.three,
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: OrbitColors.textSecondary),
            const SizedBox(width: OrbitSpacing.three),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: OrbitSpacing.two),
              trailing!,
            ],
            if (onTap != null && trailingIcon != null) ...[
              const SizedBox(width: OrbitSpacing.two),
              Icon(
                trailingIcon,
                size: 18,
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
