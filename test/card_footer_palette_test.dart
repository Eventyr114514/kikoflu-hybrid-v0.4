import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/providers/theme_provider.dart';
import 'package:kikoeru_flutter/src/utils/card_footer_palette.dart';

void main() {
  const presetExtremes = [
    Color(0xFF000000),
    Color(0xFFFFFFFF),
    Color(0xFF808080),
    Color(0xFFFF0000),
    Color(0xFF00FF00),
    Color(0xFF0000FF),
    Color(0xFFFFFF00),
    Color(0xFF00FFFF),
    Color(0xFFFF00FF),
  ];

  test('theme presets stay dark in dark mode and light in light mode', () {
    for (final brightness in Brightness.values) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF146683),
        brightness: brightness,
      );
      for (final localSource in [false, true]) {
        for (final option in CardFooterPalette.presetOptions(
          colorScheme,
          localSource: localSource,
        )) {
          final luminance = option.color.computeLuminance();
          if (brightness == Brightness.dark) {
            expect(
              luminance,
              lessThan(0.20),
              reason: 'dark footer too bright: $localSource ${option.preset}',
            );
          } else {
            expect(
              luminance,
              greaterThan(0.55),
              reason: 'light footer too dark: $localSource ${option.preset}',
            );
          }
        }
      }
    }
  });

  test('online and local presets remain distinguishable within each mode', () {
    for (final brightness in Brightness.values) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF146683),
        brightness: brightness,
      );
      final online = CardFooterPalette.presetOptions(
        colorScheme,
        localSource: false,
      );
      final local = CardFooterPalette.presetOptions(
        colorScheme,
        localSource: true,
      );
      for (var i = 0; i < online.length; i++) {
        expect(
          online[i].color,
          isNot(equals(local[i].color)),
          reason: '$brightness / ${online[i].preset}',
        );
      }
    }
  });

  test('local presets use a gray offset from the unchanged online base', () {
    for (final brightness in Brightness.values) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF146683),
        brightness: brightness,
      );
      final online = CardFooterPalette.presetOptions(
        colorScheme,
        localSource: false,
      );
      final local = CardFooterPalette.presetOptions(
        colorScheme,
        localSource: true,
      );

      final onlineNeutral = online
          .firstWhere((option) => option.preset == CardFooterPreset.neutral)
          .color;
      final localNeutral = local
          .firstWhere((option) => option.preset == CardFooterPreset.neutral)
          .color;

      if (brightness == Brightness.dark) {
        expect(onlineNeutral, const Color(0xFF101619));
        expect(localNeutral, const Color(0xFF3A4145));
        for (var i = 0; i < online.length; i++) {
          expect(
            local[i].color.computeLuminance(),
            greaterThan(online[i].color.computeLuminance()),
            reason: 'dark local should read as gray: ${online[i].preset}',
          );
        }
      } else {
        expect(onlineNeutral, const Color(0xFFF2F7F8));
        expect(localNeutral, const Color(0xFFE2D7CC));
        for (var i = 0; i < online.length; i++) {
          expect(
            local[i].color.computeLuminance(),
            lessThan(online[i].color.computeLuminance()),
            reason: 'light local should read as light gray: ${online[i].preset}',
          );
        }
      }
    }
  });

  test('subtitle badges use green online and red local', () {
    expect(
      WorkSourceBadgeColors.subtitle(isLocal: false),
      WorkSourceBadgeColors.onlineSubtitle,
    );
    expect(
      WorkSourceBadgeColors.subtitle(isLocal: true),
      WorkSourceBadgeColors.localSubtitle,
    );
    expect(
      CardFooterPalette.contrastRatio(
        Colors.white,
        WorkSourceBadgeColors.onlineSubtitle,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      CardFooterPalette.contrastRatio(
        Colors.white,
        WorkSourceBadgeColors.localSubtitle,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('theme presets keep title and body contrast for both source types', () {
    for (final brightness in Brightness.values) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF146683),
        brightness: brightness,
      );
      for (final localSource in [false, true]) {
        for (final option in CardFooterPalette.presetOptions(
          colorScheme,
          localSource: localSource,
        )) {
          final foreground = CardFooterPalette.foregroundFor(option.color);
          expect(
            CardFooterPalette.contrastRatio(foreground, option.color),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness / $localSource / ${option.preset}',
          );
        }
      }
    }
  });

  test('custom footer colors still keep primary text readable', () {
    for (final color in presetExtremes) {
      final foreground = CardFooterPalette.foregroundFor(color);
      expect(
        CardFooterPalette.contrastRatio(foreground, color),
        greaterThanOrEqualTo(4.5),
        reason: '$color',
      );
    }
  });

  testWidgets('resolve produces readable title, price, and star colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF146683)),
        ),
        home: const Scaffold(body: SizedBox()),
      ),
    );

    final context = tester.element(find.byType(Scaffold));
    final settings = ThemeSettings(
      onlineCardFooterCustomColor: const Color(0xFF808080),
      localCardFooterCustomColor: const Color(0xFFFFF9C4),
    );

    for (final localSource in [false, true]) {
      final palette = CardFooterPalette.resolve(
        context: context,
        settings: settings,
        localSource: localSource,
      );

      expect(
        CardFooterPalette.contrastRatio(palette.foreground, palette.background),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        CardFooterPalette.contrastRatio(
          palette.secondaryForeground,
          palette.background,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        CardFooterPalette.contrastRatio(palette.priceColor, palette.background),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        CardFooterPalette.contrastRatio(palette.starColor, palette.background),
        greaterThanOrEqualTo(3.0),
      );
      expect(palette.chipBorder.a, greaterThan(0.2));
    }
  });
}
