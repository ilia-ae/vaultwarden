// Plan STY-01/02: the token model. Night Glass is the app's original look,
// value for value (the pixel proof is compact_invariance_test.dart); the
// tokens reach every widget, also one pumped without the app's theme.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/theme/app_colors.dart';
import 'package:vault_approver/theme/app_tokens.dart';

void main() {
  group('Night Glass = the original values', () {
    for (final b in Brightness.values) {
      for (final hc in [false, true]) {
        test('colour scheme, ${b.name}${hc ? ', high contrast' : ''}', () {
          // The scheme the app had before tokens (appColorScheme).
          final before =
              ColorScheme.fromSeed(seedColor: Colors.blue, brightness: b)
                  .copyWith(
            primary: accentFor(b, highContrast: hc),
            onPrimary: onAccentFor(b, highContrast: hc),
          );
          final t = tokensFor(AppStyle.nightGlass, b, highContrast: hc);
          expect(t.colorScheme, before);
          expect(appTheme(b, highContrast: hc).colorScheme, before);
        });
      }
    }

    test('dark palette and shapes', () {
      final t = tokensFor(AppStyle.nightGlass, Brightness.dark);
      expect(t.palette.sceneBase, const Color(0xFF0A0A0F));
      expect(t.palette.card, const Color(0xFA1C1D26));
      expect(t.palette.cardOpaque, const Color(0xFF1C1D26));
      expect(t.palette.segmentTrack, const Color(0xFF252528));
      expect(t.palette.segmentThumb, const Color(0xFF3B3B40));
      expect(t.palette.success, const Color(0xFF34C759));
      expect(t.chrome.barGlass.glassColor, const Color(0xC612131A));
      expect(t.chrome.overlayGlass.glassColor, const Color(0xB816161C));
      expect(t.shapes.corner, CornerShape.superellipse);
      expect(t.shapes.card, 26);
      expect(t.shapes.control, 14);
      expect(t.text.title1, 28);
      expect(t.text.mono, 'monospace');
      expect(t.components.phrase, PhraseLayout.tiles);
      expect(t.components.requestList, RequestListLayout.cards);
      expect(t.components.buttons, ButtonShape.pill);
      expect(t.components.segmented, SegmentedStyle.track);
      expect(t.text.labelStyle, LabelStyle.sentence);
      expect(t.chrome.glass, isTrue);
    });

    test('light palette', () {
      final t = tokensFor(AppStyle.nightGlass, Brightness.light);
      expect(t.palette.sceneBase, const Color(0xFFF5F5F7));
      expect(t.palette.card, const Color(0xFAFFFFFF));
      expect(t.palette.cardOpaque, const Color(0xFFFFFFFF));
      expect(t.palette.segmentTrack, const Color(0xFFE4E4E9));
      expect(t.palette.segmentThumb, const Color(0xFFFFFFFF));
      expect(t.palette.pinOkText, const Color(0xFF137333));
      expect(t.chrome.barGlass.glassColor, const Color(0xD6F2F4FA));
    });
  });

  test('every style resolves both palettes', () {
    for (final style in AppStyle.values) {
      for (final b in Brightness.values) {
        final t = tokensFor(style, b);
        expect(t.style, style);
        expect(t.brightness, b);
        expect(t.colorScheme.brightness, b);
      }
    }
  });

  test('appTheme carries the tokens as a theme extension', () {
    for (final b in Brightness.values) {
      final theme = appTheme(b);
      expect(theme.extension<AppTokens>(),
          same(tokensFor(AppStyle.nightGlass, b)));
    }
    expect(
        appTheme(Brightness.dark, style: AppStyle.console)
            .extension<AppTokens>()!
            .style,
        AppStyle.console);
  });

  test('a theme animation switches tokens at its midpoint', () {
    final light = tokensFor(AppStyle.nightGlass, Brightness.light);
    final dark = tokensFor(AppStyle.nightGlass, Brightness.dark);
    expect(light.lerp(dark, 0.49), same(light));
    expect(light.lerp(dark, 0.5), same(dark));
    expect(light.lerp(null, 0.7), same(light));
  });

  testWidgets('without the app theme: Night Glass in the ambient brightness',
      (tester) async {
    late AppTokens seen;
    await tester.pumpWidget(Theme(
      data: ThemeData(brightness: Brightness.dark),
      child: Builder(builder: (context) {
        seen = AppTokens.of(context);
        return const SizedBox();
      }),
    ));
    expect(seen, same(tokensFor(AppStyle.nightGlass, Brightness.dark)));
  });

  testWidgets('dialogs and sheets see the app theme\'s tokens', (tester) async {
    AppTokens? inDialog;
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(Brightness.light, style: AppStyle.daylight),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) {
              inDialog = AppTokens.of(context);
              return const AlertDialog(content: Text('x'));
            },
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(inDialog?.style, AppStyle.daylight);
  });

  group('Console (STY-05)', () {
    for (final b in Brightness.values) {
      test(b.name, () {
        final t = tokensFor(AppStyle.console, b);
        final dark = b == Brightness.dark;
        expect(t.palette.sceneBase,
            dark ? const Color(0xFF0C0C0D) : const Color(0xFFF4F3EF));
        expect(t.palette.textPrimary,
            dark ? const Color(0xFFEDEDED) : const Color(0xFF1F1F21));
        // Flat: no glass, no glows, no grain, no shadows, hairline edges.
        expect(t.chrome.glass, isFalse);
        expect(t.chrome.flatEdge, t.palette.hairline);
        expect(t.palette.sceneGlows, isEmpty);
        expect(t.palette.sceneGrain, isNull);
        expect(t.elevation.card, isEmpty);
        // Rect corners: 6 pt cards and controls, 4 pt chips.
        expect(t.shapes.corner, CornerShape.rect);
        expect(t.shapes.card, 6);
        expect(t.shapes.control, 6);
        expect(t.shapes.chip, 4);
        // Monochrome device icons; the bundled mono; capital labels.
        expect(t.palette.brandTints, isEmpty);
        expect(t.text.mono, 'JetBrains Mono');
        expect(t.text.labelStyle, LabelStyle.monoCaps);
        expect(t.text.barTitleMono, isTrue);
        expect(t.components.phrase, PhraseLayout.list);
        expect(t.components.requestList, RequestListLayout.table);
        expect(t.components.segmented, SegmentedStyle.underline);
        expect(t.components.buttons, ButtonShape.rect);
      });
    }
  });

  group('Daylight (STY-06)', () {
    for (final b in Brightness.values) {
      test(b.name, () {
        final t = tokensFor(AppStyle.daylight, b);
        final dark = b == Brightness.dark;
        expect(t.palette.sceneBase,
            dark ? const Color(0xFF1B1A19) : const Color(0xFFF2F3F6));
        if (!dark) {
          expect(t.palette.card, const Color(0xFFFFFFFF));
          expect(t.palette.textPrimary, const Color(0xFF121318));
          expect(t.palette.textSecondary, const Color(0xFF5B6070));
          expect(t.palette.accent, const Color(0xFF0A6CFF));
        } else {
          // Soft charcoal, never pure black.
          expect(t.palette.sceneBase, isNot(const Color(0xFF000000)));
        }
        // Opaque chrome, a lifted rail; continuous corners 22–32.
        expect(t.chrome.glass, isFalse);
        expect(t.chrome.flatShadows, isNotEmpty);
        expect(t.shapes.corner, CornerShape.superellipse);
        expect(t.shapes.card, inInclusiveRange(22, 32));
        expect(t.shapes.tile, inInclusiveRange(22, 32));
        // The larger type scale: titles +4, body 15.
        expect(t.text.title1, 32);
        expect(t.text.body, 15);
        expect(t.text.materialDelta, 1);
        expect(t.components.phrase, PhraseLayout.sentence);
        expect(t.components.segmented, SegmentedStyle.capsule);
        expect(t.components.buttons, ButtonShape.pill);
        expect(t.components.stackDecision, isTrue);
        expect(t.components.inverseResult, isTrue);
      });
    }

    test("Material's text grows with the scale; Night Glass's does not", () {
      final night = appTheme(Brightness.light);
      final day = appTheme(Brightness.light, style: AppStyle.daylight);
      expect(night.typography, appTheme(Brightness.light).typography);
      expect(day.typography.englishLike.bodyMedium!.fontSize,
          night.typography.englishLike.bodyMedium!.fontSize! + 1);
    });
  });

  test('the bundled mono font and its licence are in the app', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: JetBrains Mono'));
    expect(
        File('assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf')
            .existsSync(),
        isTrue);
    expect(File('assets/fonts/JetBrainsMono/OFL.txt').readAsStringSync(),
        contains('SIL Open Font License'));
    // Night Glass keeps the platform's monospace.
    expect(
        tokensFor(AppStyle.nightGlass, Brightness.dark).text.mono, 'monospace');
  });
}
