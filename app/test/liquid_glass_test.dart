import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/liquid_glass.dart';

Widget _app({
  required Widget child,
  Brightness brightness = Brightness.light,
  bool highContrast = false,
  bool disableAnimations = false,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: ThemeData(brightness: brightness, useMaterial3: true),
    home: MediaQuery(
      data: MediaQueryData(
        highContrast: highContrast,
        disableAnimations: disableAnimations,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

Finder _backdropFinder() => find.descendant(
      of: find.byType(GlassSurface),
      matching: find.byType(BackdropFilter),
    );

void main() {
  testWidgets('surface blurs by default and not at blur zero', (tester) async {
    await tester
        .pumpWidget(_app(child: const GlassSurface(child: Text('Home'))));
    expect(find.text('Home'), findsOneWidget);
    expect(_backdropFinder(), findsWidgets);

    await tester.pumpWidget(
      _app(child: const GlassSurface(blur: 0, child: Text('Home'))),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(_backdropFinder(), findsNothing);
  });

  testWidgets('surface has no backdrop filter in high contrast',
      (tester) async {
    await tester.pumpWidget(
      _app(highContrast: true, child: const GlassSurface(child: Text('Home'))),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(_backdropFinder(), findsNothing);

    await tester.pumpWidget(
      _app(
        brightness: Brightness.dark,
        highContrast: true,
        child: const GlassSurface(child: Text('Home')),
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(_backdropFinder(), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('pill renders and taps in $brightness', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          brightness: brightness,
          child: GlassPill(
            selected: true,
            semanticsLabel: 'Home',
            onTap: () => taps++,
            child: const Text('Home'),
          ),
        ),
      );
      expect(find.text('Home'), findsOneWidget);
      expect(_backdropFinder(), findsWidgets);
      expect(find.bySemanticsLabel('Home'), findsOneWidget);

      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byType(GlassPill)),
        containsSemantics(
          label: 'Home',
          isButton: true,
          isSelected: true,
          hasTapAction: true,
          isEnabled: true,
        ),
      );
      handle.dispose();

      await tester.tap(find.text('Home'));
      await tester.pump();
      expect(taps, 1);

      final size = tester.getSize(find.byType(GlassPill));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });

    testWidgets('icon button renders and taps in $brightness', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          brightness: brightness,
          child: GlassIconButton(
            icon: Icons.add,
            tooltip: 'Add item',
            onPressed: () => taps++,
          ),
        ),
      );
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byTooltip('Add item'), findsOneWidget);
      expect(find.bySemanticsLabel('Add item'), findsOneWidget);
      expect(_backdropFinder(), findsWidgets);

      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byType(GlassIconButton)),
        containsSemantics(
          label: 'Add item',
          tooltip: 'Add item',
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
        ),
      );
      handle.dispose();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(taps, 1);

      final size = tester.getSize(find.byType(GlassIconButton));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('small icon still has a 48dp hit target', (tester) async {
    await tester.pumpWidget(
      _app(
        child: GlassIconButton(icon: Icons.add, size: 16, onPressed: () {}),
      ),
    );
    final size = tester.getSize(find.byType(GlassIconButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('disabled icon button does not tap', (tester) async {
    await tester.pumpWidget(
      _app(
        child: const GlassIconButton(
          icon: Icons.add,
          semanticLabel: 'Add item',
          onPressed: null,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Add item'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('pill survives 200 percent text without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: const GlassPill(
                  onTap: _noop,
                  semanticsLabel: 'Settings and more options',
                  child: Text('Settings and more options'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Settings and more options'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final pillSize = tester.getSize(find.byType(GlassPill));
    expect(pillSize.width, lessThanOrEqualTo(320));
    expect(pillSize.height, greaterThanOrEqualTo(48));
  });

  testWidgets('press scale is skipped when animations are disabled',
      (tester) async {
    await tester.pumpWidget(
      _app(
        disableAnimations: true,
        child: GlassIconButton(icon: Icons.add, onPressed: () {}),
      ),
    );
    expect(find.byType(AnimatedScale), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.add)),
    );
    await tester.pump();
    expect(find.byType(AnimatedScale), findsNothing);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('press scale engages when animations are enabled',
      (tester) async {
    await tester.pumpWidget(
      _app(child: GlassIconButton(icon: Icons.add, onPressed: () {})),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.add)),
    );
    await tester.pump();
    final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scale.scale, lessThan(1));
    await gesture.up();
    await tester.pumpAndSettle();
  });
}

void _noop() {}
