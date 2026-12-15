import 'package:flutter/material.dart';

import 'components.dart';
import 'tokens.dart';

/// Living reference for the palette, type scale, and shared components.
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
                child: Padding(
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
                      _Swatch('Danger', OrbitColors.danger),
                      _Swatch('Success', OrbitColors.success),
                      _Swatch('Warning', OrbitColors.warning),
                    ],
                  ),
                ),
              ),
            ),
            const SectionHeading('Typography'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                child: Padding(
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
                        'Body text stays readable at 14 and 15 pixels with '
                        'comfortable line height.',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: OrbitSpacing.two),
                      Text('Secondary detail',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            ),
            const SectionHeading('Buttons and chips'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                child: Padding(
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
                            icon: const Icon(Icons.add),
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
            ),
            const SectionHeading('File tiles'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                child: Padding(
                  padding: EdgeInsets.all(OrbitSpacing.four),
                  child: Wrap(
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
                ),
              ),
            ),
            const SectionHeading('Progress'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: OrbitSpacing.four),
              child: OrbitCard(
                child: Padding(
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
            ),
            const SectionHeading('Empty state'),
            OrbitEmptyState(
              icon: Icons.folder_open_outlined,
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

class _Swatch extends StatelessWidget {
  const _Swatch(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final darkText =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark;
    return SizedBox(
      width: 88,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(OrbitRadii.small),
              border: Border.all(color: OrbitColors.hairline),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: darkText ? Colors.white : OrbitColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _hex(color),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  String _hex(Color color) =>
      '#${color.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}
