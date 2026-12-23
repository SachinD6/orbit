import 'package:flutter/material.dart';

import 'components.dart';
import 'liquid_glass.dart';
import 'orbit_icons.dart';
import 'theme.dart';
import 'tokens.dart';

/// Living reference for the palette, type scale, dual-state icons, and shared
/// One UI x Material 3 focus-block components.
class DesignGalleryScreen extends StatelessWidget {
  const DesignGalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: const Text('Design gallery')),
      body: SafeArea(
        top: false,
        child: ListView(
          key: const ValueKey('design-gallery'),
          padding: const EdgeInsets.only(bottom: OrbitSpacing.twelve),
          children: [
            const SectionHeading('Colour'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                padding: const EdgeInsets.all(OrbitSpacing.three),
                child: Wrap(
                  spacing: OrbitSpacing.three,
                  runSpacing: OrbitSpacing.three,
                  children: [
                    _Swatch('Background', OrbitColors.background),
                    _Swatch('Surface', OrbitColors.surface),
                    _Swatch('Raised', OrbitColors.surfaceRaised),
                    _Swatch('Accent', OrbitColors.accent),
                    _Swatch('Soft accent', OrbitColors.accentSoft),
                    _Swatch('Accent hover', OrbitColors.accentAlt),
                    _Swatch('Danger', OrbitColors.danger),
                    _Swatch('Success', OrbitColors.success),
                    _Swatch('Warning', OrbitColors.warning),
                  ],
                ),
              ),
            ),
            const SectionHeading('Hero surface'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: _HeroPreview(),
            ),
            const SectionHeading('Dual-state icons'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                padding: EdgeInsets.all(OrbitSpacing.four),
                child: Wrap(
                  spacing: OrbitSpacing.four,
                  runSpacing: OrbitSpacing.three,
                  children: [
                    _IconPair(OrbitGlyph.library, 'Library'),
                    _IconPair(OrbitGlyph.recent, 'Recent'),
                    _IconPair(OrbitGlyph.settings, 'Settings'),
                    _IconPair(OrbitGlyph.folder, 'Folder'),
                    _IconPair(OrbitGlyph.shieldCheck, 'Shield'),
                    _IconPair(OrbitGlyph.lock, 'Lock'),
                    _IconPair(OrbitGlyph.cloudCheck, 'Cloud'),
                    _IconPair(OrbitGlyph.heart, 'Heart'),
                  ],
                ),
              ),
            ),
            const SectionHeading('Grouped rows'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                child: Column(
                  children: [
                    OrbitPressable(
                      onTap: () {},
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 64),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: OrbitSpacing.four,
                            vertical: OrbitSpacing.three,
                          ),
                          child: Row(
                            children: [
                              IconBadge(
                                glyph: OrbitGlyph.lock,
                                color: OrbitColors.accent,
                                size: 40,
                              ),
                              const SizedBox(width: OrbitSpacing.three),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Encrypted index',
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Names and folders stay sealed.',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              OrbitIcon(
                                OrbitGlyph.chevronRight,
                                size: 20,
                                color: OrbitColors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const OrbitRowDivider(),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: OrbitSpacing.four,
                          vertical: OrbitSpacing.three,
                        ),
                        child: Row(
                          children: [
                            IconBadge(
                              glyph: OrbitGlyph.shieldCheck,
                              color: OrbitColors.success,
                              size: 40,
                            ),
                            const SizedBox(width: OrbitSpacing.three),
                            Expanded(
                              child: Text(
                                'Tinted icon tiles and inset dividers',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Liquid glass'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: Container(
                constraints: const BoxConstraints(minHeight: 84),
                padding: const EdgeInsets.all(OrbitSpacing.four),
                decoration: BoxDecoration(
                  gradient: OrbitColors.accentGradient,
                  borderRadius: BorderRadius.circular(OrbitRadii.xl),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: OrbitSpacing.three,
                  runSpacing: OrbitSpacing.three,
                  children: [
                    GlassPill(
                      selected: true,
                      onTap: () {},
                      child: const Text('Selected'),
                    ),
                    GlassPill(
                      onTap: () {},
                      child: const Text('Quiet'),
                    ),
                    GlassIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'Add',
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Typography'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                padding: const EdgeInsets.all(OrbitSpacing.four),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Display', style: theme.textTheme.displaySmall),
                    const SizedBox(height: OrbitSpacing.two),
                    Text('Headline', style: theme.textTheme.headlineSmall),
                    const SizedBox(height: OrbitSpacing.two),
                    Text('Title', style: theme.textTheme.titleMedium),
                    const SizedBox(height: OrbitSpacing.two),
                    Text(
                      'Body text stays readable at 14.5 pixels with '
                      'comfortable line height.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: OrbitSpacing.two),
                    Text(
                      'Secondary detail · 128.4 MB',
                      style: orbitTabularStyle(theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Buttons and chips'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                padding: const EdgeInsets.all(OrbitSpacing.four),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: OrbitSpacing.three,
                      runSpacing: OrbitSpacing.three,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: () {},
                          child: const Text('Primary'),
                        ),
                        OutlinedButton(
                          onPressed: () {},
                          child: const Text('Secondary'),
                        ),
                        TextButton(
                          onPressed: () {},
                          child: const Text('Text action'),
                        ),
                        IconButton(
                          tooltip: 'Add',
                          onPressed: () {},
                          icon: const OrbitIcon(OrbitGlyph.add),
                        ),
                      ],
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    Wrap(
                      spacing: OrbitSpacing.two,
                      runSpacing: OrbitSpacing.two,
                      children: [
                        FilterChip(
                          label: const Text('All'),
                          selected: true,
                          onSelected: (_) {},
                        ),
                        FilterChip(
                          label: const Text('Images'),
                          selected: false,
                          onSelected: (_) {},
                        ),
                        ChoiceChip(
                          avatar: const OrbitIcon(
                            OrbitGlyph.moon,
                            size: 18,
                          ),
                          label: const Text('Dark'),
                          selected: true,
                          onSelected: (_) {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Controls'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: _ControlsPreview(),
            ),
            const SectionHeading('File tiles'),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.four,
              ),
              child: OrbitCard(
                padding: const EdgeInsets.all(OrbitSpacing.four),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Wrap(
                      spacing: OrbitSpacing.four,
                      runSpacing: OrbitSpacing.three,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TypeTile(name: 'Folder', folder: true),
                        TypeTile(name: 'photo.png'),
                        TypeTile(name: 'clip.mp4'),
                        TypeTile(name: 'song.mp3'),
                        TypeTile(name: 'notes.txt'),
                        TypeTile(name: 'data.bin'),
                      ],
                    ),
                    const SizedBox(height: OrbitSpacing.four),
                    Wrap(
                      spacing: OrbitSpacing.three,
                      runSpacing: OrbitSpacing.three,
                      children: [
                        IconBadge(
                          glyph: OrbitGlyph.lock,
                          color: OrbitColors.accent,
                          filled: true,
                          size: 44,
                        ),
                        IconBadge(
                          glyph: OrbitGlyph.image,
                          color: OrbitColors.success,
                          size: 44,
                        ),
                        IconBadge(
                          glyph: OrbitGlyph.movie,
                          color: OrbitColors.warning,
                          size: 44,
                        ),
                        IconBadge(
                          glyph: OrbitGlyph.musicNote,
                          color: OrbitColors.accent,
                          size: 44,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Progress'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                padding: const EdgeInsets.all(OrbitSpacing.four),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(OrbitRadii.full),
                      child: LinearProgressIndicator(
                        value: 0.62,
                        minHeight: 7,
                        backgroundColor: OrbitColors.surface,
                      ),
                    ),
                    const SizedBox(height: OrbitSpacing.three),
                    const Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: OrbitSpacing.three),
                        Expanded(child: Text('Working on it')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Large title'),
            PageTitle(
              'Large title',
              subtitle: 'Back affordance and a trailing action.',
              onBack: () {},
              trailing: GlassIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Add',
                onPressed: () {},
              ),
            ),
            const SectionHeading('Empty state'),
            OrbitEmptyState(
              glyph: OrbitGlyph.folder,
              title: 'Nothing here yet',
              body: 'Plain words, one clear action, and plenty of breathing '
                  'room. This is the empty state pattern used across screens.',
              primaryLabel: 'Primary action',
              onPrimary: () {},
            ),
          ],
        ),
      ),
    );
  }
}

class _ControlsPreview extends StatefulWidget {
  const _ControlsPreview();

  @override
  State<_ControlsPreview> createState() => _ControlsPreviewState();
}

class _ControlsPreviewState extends State<_ControlsPreview> {
  var _enabled = true;
  var _value = 0.6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OrbitCard(
      padding: const EdgeInsets.all(OrbitSpacing.four),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Dynamic wallpaper color',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Switch(
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
              ),
            ],
          ),
          const SizedBox(height: OrbitSpacing.two),
          Slider(
            value: _value,
            onChanged: (value) => setState(() => _value = value),
          ),
        ],
      ),
    );
  }
}

class _IconPair extends StatelessWidget {
  const _IconPair(this.glyph, this.label);

  final OrbitGlyph glyph;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 66,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OrbitIcon(glyph, size: 22, color: OrbitColors.textSecondary),
              const SizedBox(width: 6),
              OrbitIcon(
                glyph,
                size: 22,
                filled: true,
                color: OrbitColors.accent,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _HeroPreview extends StatelessWidget {
  const _HeroPreview();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OrbitCard(
      padding: const EdgeInsets.all(OrbitSpacing.four),
      child: Row(
        children: [
          IconBadge(
            glyph: OrbitGlyph.lock,
            color: OrbitColors.accent,
            filled: true,
            size: 48,
          ),
          const SizedBox(width: OrbitSpacing.three),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Encrypted on this phone',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '12 files · 3 folders',
                  style: orbitTabularStyle(theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
          OrbitIcon(
            OrbitGlyph.chevronRight,
            color: OrbitColors.accent,
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final onColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : const Color(0xFF131528);
    return SizedBox(
      width: 88,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 46,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(OrbitRadii.tile),
              border: Border.all(color: OrbitColors.hairline),
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: onColor,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _hex(color),
            style: orbitTabularStyle(Theme.of(context).textTheme.labelSmall),
          ),
        ],
      ),
    );
  }

  String _hex(Color color) =>
      '#${color.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}
