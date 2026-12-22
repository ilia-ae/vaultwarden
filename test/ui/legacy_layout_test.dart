// What the tests of the old layout, chrome and three-style theme asserted
// and the tests of the new UI did not yet check (audit before those old
// files are deleted). Each group names the old test it carries over:
//
//   test/screens/duo_layout_test.dart, test/screens/side_rail_test.dart,
//   test/screens/requests_screen_insets_test.dart,
//   test/theme/style_switch_test.dart, test/theme/finish_polish_test.dart,
//   test/theme/finish_visual_test.dart, test/theme/brand_test.dart,
//   test/theme/contrast_test.dart, test/theme/tokens_test.dart,
//   test/demo/demo_style_test.dart, test/widgets/glass_top_bar_test.dart,
//   test/widgets/inverse_result_test.dart.
//
// Presentation of the removed widgets (the three styles' colours, the glass
// top bar, pills, droplet tabs, cards, pixel hashes) is not carried over;
// behaviour, reachability and the security rules are, against DESIGN.md.
// (duo_menus_test.dart, demo_theme_test.dart, option_pills_test.dart and
// segmented_tabs_test.dart are carried by settings_test.dart,
// requests_history_test.dart and the kit tests.)
//
// Widget tests draw every glyph 1 em wide (the test font), so copy is about
// twice as wide as on a device: overflow checks use the real layout rules,
// the copy is only wider.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/screens/pin/pin24_view.dart' show pin24ChooserMaxHeight;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/faces.dart' as faces;
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/surface.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../screens/pin/pin_harness.dart' show fieldById, fieldText;
import 'ui_harness.dart';

// ─────────────────────────────── windows ───────────────────────────────

/// The cover turned to landscape: the system's bar on the trailing edge.
const _coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// An iPhone in landscape: the Island's inset on both sides (no bridge).
const _phoneLandscape = UiWindow('iPhone landscape 956×440', Size(956, 440),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

/// The Pro in landscape (requests_screen_insets_test's 874×402).
const _proLandscape = UiWindow('iPhone landscape 874×402', Size(874, 402),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

/// Half of the Duo's inner display in Split View (no bridge).
const _halfSplit = UiWindow('Duo half Split View 475×669', Size(475, 669),
    EdgeInsets.only(top: 24, bottom: 21));

/// A bar the window leaves no inset for (side_rail_test's 375×678): the
/// app makes room for the strip itself.
const _barNoInset = UiWindow(
  'bar without an inset 375×678',
  Size(375, 678),
  EdgeInsets.only(bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

const _sweep = [
  phone,
  cover,
  _barNoInset,
  _coverLandscape,
  spread,
  stand,
  desk,
  ipadLandscape,
  _phoneLandscape,
  _halfSplit,
];

const _en = Locale('en');
const _ar = Locale('ar');

// ─────────────────────────────── helpers ───────────────────────────────

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));

/// Lets a tab switch, a push or a pop finish (pane swap 120 ms, §3.8).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Runs [body] and returns the layout overflows it caused, instead of
/// failing at the first one (so a test can say where they happened).
Future<List<String>> _overflowsDuring(Future<void> Function() body) async {
  final overflows = <String>[];
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      overflows.add(text.split('\n').first);
    } else {
      reportError!(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = reportError;
  }
  return overflows;
}

/// Text set in the bundled variable mono whose `wght` axis is not its
/// weight (FIN-S9): it would render at the axis value, not the weight.
List<String> _monoWeightMismatches(WidgetTester tester) {
  final found = <String>[];
  void visit(InlineSpan span, TextStyle inherited) {
    final style = span.style == null ? inherited : inherited.merge(span.style);
    if (span is TextSpan) {
      final text = span.text;
      if (text != null &&
          text.trim().isNotEmpty &&
          style.fontFamily == kDsMono) {
        final weight = (style.fontWeight ?? FontWeight.w400).value.toDouble();
        final axis = style.fontVariations
            ?.where((v) => v.axis == 'wght')
            .map((v) => v.value)
            .firstOrNull;
        if (axis != weight) {
          found.add('mono "$text": weight $weight, wght axis $axis');
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    visit(p.text, const TextStyle());
  }
  return found;
}

/// Every render object a pointer can reach inside [area] (probed on a grid
/// of [step] pt, the edges included).
Set<RenderObject> _hitsIn(WidgetTester tester, Rect area, {double step = 4}) {
  final hits = <RenderObject>{};
  final r = area.deflate(0.25);
  if (r.width <= 0 || r.height <= 0) return hits;
  List<double> axis(double a, double b) =>
      [for (var v = a; v < b; v += step) v, b];
  for (final x in axis(r.left, r.right)) {
    for (final y in axis(r.top, r.bottom)) {
      for (final e in tester.hitTestOnBinding(Offset(x, y)).path) {
        final target = e.target;
        if (target is RenderObject) hits.add(target);
      }
    }
  }
  return hits;
}

/// R8: the text and the tap targets a user can reach inside [band].
List<String> _textAndTapsIn(WidgetTester tester, Rect band) {
  final hits = _hitsIn(tester, band);
  final found = <String>{};
  for (final p in hits.whereType<RenderParagraph>()) {
    final text = p.text.toPlainText();
    if (text.trim().isEmpty) continue;
    final toGlobal = p.getTransformTo(null);
    final glyphs = p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length));
    if (glyphs.any((b) =>
        MatrixUtils.transformRect(toGlobal, b.toRect()).overlaps(band))) {
      found.add('text "$text"');
    }
  }
  for (final e in find
      .byWidgetPredicate((w) => w is GestureDetector && w.onTap != null)
      .evaluate()) {
    if (hits.contains(e.renderObject)) {
      found.add('tap target ${e.widget.runtimeType} '
          '${tester.getRect(find.byWidget(e.widget).first)}');
    }
  }
  return found.toList()..sort();
}

/// Three waiting requests: new IP, seen before, denied before.
List<HistoryEntry> _history() => [
      answered('h1', ip: '192.0.2.50', ago: const Duration(minutes: 20)),
      answered('h2',
          ip: '198.51.100.18',
          approved: false,
          ago: const Duration(minutes: 40)),
    ];

List<AuthRequest> _three() => [
      pendingRequest('a', ip: '203.0.113.42'),
      pendingRequest('b', ip: '192.0.2.50', device: 'Safari'),
      pendingRequest('c', ip: '198.51.100.18', device: 'Firefox'),
    ];

/// The rects of every request row on screen.
List<Rect> _rowRects(WidgetTester tester) => [
      for (final e in find.byType(RequestRow).evaluate())
        tester.getRect(find.byWidget(e.widget).first),
    ];

/// A request row lies inside the frame's content (clear of a cutout or a
/// side inset), never under the strip, never across the fold.
void _expectRowsInContent(WidgetTester tester, String where) {
  final g = _geometry(tester);
  final rows = _rowRects(tester);
  expect(rows, isNotEmpty, reason: where);
  for (final r in rows) {
    expect(r.left, greaterThanOrEqualTo(g.content.left - 0.5),
        reason: '$where: $r in ${g.content}');
    expect(r.right, lessThanOrEqualTo(g.content.right + 0.5),
        reason: '$where: $r in ${g.content}');
    if (g.strip case final strip?) {
      expect(r.overlaps(strip.deflate(0.5)), isFalse,
          reason: '$where: $r under the strip $strip');
    }
    if (g.fold case final fold?) {
      expect(r.overlaps(fold.deflate(0.5)), isFalse,
          reason: '$where: $r on the fold $fold');
    }
  }
}

/// Every widget [f] finds lies inside the frame's content, off the strip
/// and off the fold band.
void _expectInContent(WidgetTester tester, Finder f, String what) {
  final g = _geometry(tester);
  expect(f, findsWidgets, reason: what);
  for (var i = 0; i < f.evaluate().length; i++) {
    final r = tester.getRect(f.at(i));
    expect(
        r.left >= g.content.left - 0.5 && r.right <= g.content.right + 0.5,
        isTrue,
        reason: '$what $r in ${g.content}');
    if (g.strip case final strip?) {
      expect(r.overlaps(strip.deflate(0.5)), isFalse,
          reason: '$what $r under the strip $strip');
    }
    if (g.fold case final fold?) {
      expect(r.overlaps(fold.deflate(0.5)), isFalse,
          reason: '$what $r on the fold $fold');
    }
  }
}

void _expectInContentOf(FrameGeometry g, Rect r, String what) {
  expect(r.left >= g.content.left - 0.5 && r.right <= g.content.right + 0.5,
      isTrue,
      reason: '$what $r in ${g.content}');
}

void main() {
  // ═══════════ No overflow anywhere ═══════════
  //
  // Old: duo_layout_test.dart › "no overflow anywhere" (every window, text
  // ×1 / ×1.5 + Reduce Motion / ×2, English and Arabic: pending, history,
  // PIN), side_rail_test.dart › "no overflow with the rail", and
  // style_switch_test.dart › "variants render" / "every screen, every
  // style, both brightnesses" (their Requests, Verify, History and PIN
  // scenes, and the variable mono's weight axis, FIN-S9). Also
  // requests_screen_insets_test.dart › "landscape: cards, history and PIN
  // tools clear the cutout" (the rows stay inside the frame's content).
  // The lock, loading and storage-error screens: frames_layout_test.dart;
  // Settings: settings_test.dart › "every page lays out".
  group('no overflow anywhere', () {
    final runs = <(UiWindow, double, Locale, Brightness)>[
      for (final w in _sweep)
        for (final scale in const [1.0, 1.5, 2.0])
          for (final locale in const [_en, _ar])
            (w, scale, locale, Brightness.dark),
      for (final w in _sweep) (w, 1.0, _en, Brightness.light),
    ];
    for (final (w, scale, locale, brightness) in runs) {
      testWidgets(
          '$w ×$scale ${locale.languageCode} ${brightness.name}'
          '${scale == 1.5 ? ', Reduce Motion' : ''}', (tester) async {
        final where = <String, List<String>>{};
        late Ui ui;
        Future<void> scene(String name, Future<void> Function() body) async {
          final problems = await _overflowsDuring(body);
          final exception = tester.takeException();
          if (exception != null) problems.add('$exception');
          problems.addAll(_monoWeightMismatches(tester));
          if (problems.isNotEmpty) where[name] = problems;
        }

        await scene('requests', () async {
          ui = await pumpShell(tester,
              window: w,
              locale: locale,
              brightness: brightness,
              textScale: scale,
              reduceMotion: scale == 1.5,
              requests: _three(),
              history: _history());
        });
        _expectRowsInContent(tester, 'requests');
        await scene('verify', () async {
          await tester.ensureVisible(byId('request_row_0').first);
          await tester.pump();
          await tapId(tester, 'request_row_0');
          await tester.pump(const Duration(milliseconds: 700));
          expect(find.byType(VerifyView), findsOneWidget);
        });
        _expectInContent(tester, byId('btn_approve'), 'Approve');
        _expectInContent(tester, byId('btn_deny'), 'Deny');
        await scene('history', () async {
          ui.navigator.popToRoot(HomeTab.requests);
          await _settle(tester);
          ui.navigator.push(const HistoryPage());
          await _settle(tester);
          expect(find.byType(HistoryRow), findsWidgets);
        });
        _expectInContent(tester, find.byType(HistoryRow), 'History row');
        await scene('pin', () async {
          ui.navigator.popToRoot(HomeTab.requests);
          ui.navigator.selectTab(HomeTab.pin);
          await _settle(tester);
          expect(byId('pin_tool_shift'), findsWidgets);
        });
        _expectInContent(tester, byId('pin_tool_shift'), 'PIN Shift row');
        await scene('settings', () async {
          ui.navigator.selectTab(HomeTab.settings);
          await _settle(tester);
        });
        expect(where, isEmpty);
        await finish(tester, ui);
      });
    }
  });

  // ═══════════ Approve is reachable on short windows ═══════════
  //
  // Old: duo_layout_test.dart › "Approve is reachable on the Duo outer
  // display in landscape" (678×466 at text ×1 / ×1.5 / ×2: on screen,
  // clear of the bar and the side strip, takes the tap, approves), with
  // the iPhone in landscape (the same short height, the Island's insets).
  group('Approve is reachable on short windows', () {
    for (final w in [_coverLandscape, _phoneLandscape, _proLandscape]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        testWidgets('$w, text ×$scale: on screen, off the strip, approves',
            (tester) async {
          late Ui ui;
          final overflows = await _overflowsDuring(() async {
            // Seen before: no word to type, Approve is ready after the guard.
            ui = await pumpShell(tester,
                window: w,
                textScale: scale,
                requests: [pendingRequest('r1')],
                history: [answered('h1')]);
            if (find.byType(VerifyView).evaluate().isEmpty) {
              await tapId(tester, 'request_row_0');
            }
            await tester.pump(const Duration(milliseconds: 700));
          });
          expect(overflows, isEmpty);
          expect(find.byType(VerifyView), findsOneWidget);
          final g = _geometry(tester);
          final approve = byId('btn_approve');
          final r = tester.getRect(approve.first);
          final safe = w.padding.deflateRect(Offset.zero & w.size);
          expect(r.top, greaterThanOrEqualTo(safe.top - 0.5), reason: '$r');
          expect(r.bottom, lessThanOrEqualTo(safe.bottom + 0.5),
              reason: '$r above the home indicator');
          _expectInContent(tester, approve, 'Approve');
          expect(approve.hitTestable(), findsWidgets);
          await tester.tap(approve.hitTestable().first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(ui.bio.reasons, [en.approveBiometricReason]);
          expect(ui.spy.approved, ['r1']);
          expect(g.strip == null || !r.overlaps(g.strip!), isTrue);
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }
  });

  // ═══════════ The tab bar takes its own taps ═══════════
  //
  // Old: glass_top_bar_test.dart › "empty parts of the bar take the tap:
  // nothing scrolled under it is hit" (and a drag on the bar does not
  // scroll the list under it). The iPhone's glass tab bar floats over the
  // list's foot (§5.21): a tap meant for a tab that lands between two of
  // them must not open the request under the bar.
  testWidgets(
      'phone: taps and drags on the tab bar\'s empty parts never reach the '
      'list under it', (tester) async {
    final ui = await pumpShell(tester, requests: [
      for (var i = 0; i < 10; i++)
        pendingRequest('r$i', ip: '203.0.113.${10 + i}'),
    ]);
    final bar = tester.getRect(find.byType(PhoneTabBar));
    // The list runs on under the bar.
    expect(_rowRects(tester).any((r) => r.overlaps(bar)), isTrue);
    final scrollable = find
        .ancestor(of: byId('request_row_0'), matching: find.byType(Scrollable))
        .first;
    double offset() =>
        tester.state<ScrollableState>(scrollable).position.pixels;
    final before = offset();

    for (final p in [
      Offset(bar.left + 2, bar.center.dy), // the capsule's padding
      Offset(bar.left + 121, bar.center.dy), // between Requests and PIN
      Offset(bar.left + 239, bar.center.dy), // between PIN and Settings
      Offset(bar.center.dx, bar.top + 2), // above the items
      Offset(bar.right - 2, bar.center.dy),
    ]) {
      await tester.tapAt(p);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(ui.nav.tab, HomeTab.requests, reason: '$p');
      expect(ui.nav.top, const RequestsRoot(), reason: 'tap at $p went through');
      expect(find.byType(VerifyView), findsNothing, reason: '$p');
    }
    // A drag that starts on the bar does not scroll the list under it.
    await tester.dragFrom(
        Offset(bar.left + 121, bar.center.dy), const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 500));
    expect(offset(), before);
    expect(ui.spy.approved, isEmpty);
    expect(ui.spy.denied, isEmpty);

    // Control: above the bar the same list takes its taps.
    await tapId(tester, 'request_row_0');
    await tester.pump(const Duration(milliseconds: 700));
    expect(ui.nav.top, const VerifyPage('r0'));
    await finish(tester, ui);
  });

  // ═══════════ The list's end clears the tab bar ═══════════
  //
  // Old: requests_screen_insets_test.dart › "<portrait | landscape>: at
  // the list end the demo FAB clears the last card". The "+" is an inline
  // button now (RD-29a); what floats over the list's foot is the glass tab
  // bar: scrolled to its end, nothing of the list stays under it.
  for (final w in [phone, _proLandscape]) {
    testWidgets('$w: at the list end nothing of the list is under the tab bar',
        (tester) async {
      demoRuntime.value = true;
      addTearDown(() => demoRuntime.value = false);
      final ui = await pumpShell(tester,
          window: w,
          requests: [
            for (var i = 0; i < 10; i++)
              pendingRequest('r$i', ip: '203.0.113.${10 + i}'),
          ],
          history: _history());
      // Resolved once: row 0 leaves the tree when the list scrolls.
      final scrollElement = find
          .ancestor(
              of: byId('request_row_0'), matching: find.byType(Scrollable))
          .evaluate()
          .first;
      final scrollable =
          find.byElementPredicate((e) => identical(e, scrollElement));
      final position = tester.state<ScrollableState>(scrollable).position;
      for (var i = 0; i < 5; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        if (position.pixels >= position.maxScrollExtent) break;
      }
      final bar = tester.getRect(find.byType(PhoneTabBar));
      final viewport = tester.getRect(scrollable);
      // Every text the list paints.
      final painted = <Rect>[];
      void collect(RenderObject o) {
        if (o is RenderParagraph && o.text.toPlainText().trim().isNotEmpty) {
          painted.add(MatrixUtils.transformRect(
              o.getTransformTo(null), Offset.zero & o.size));
        }
        o.visitChildren(collect);
      }

      collect(tester.renderObject(scrollable));
      final onScreen = [
        for (final r in [..._rowRects(tester), ...painted])
          if (r.overlaps(viewport) && r.top < bar.bottom) r,
      ];
      expect(onScreen, isNotEmpty);
      for (final r in onScreen) {
        expect(r.overlaps(bar.deflate(0.5)), isFalse,
            reason: '$r under the tab bar $bar at the list end');
      }
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }

  // ═══════════ The keyboard's Done pill clears the strip ═══════════
  //
  // Old: duo_layout_test.dart › "DUO-16: the keyboard Done pill clears the
  // side strip" (678×466, LTR strip right / RTL strip left; a phone: 12 pt
  // from the edge) and side_rail_test.dart › "Reduce Transparency: the
  // keyboard Done pill is opaque". Driven through the shell's PIN Shift.
  group('the keyboard Done pill', () {
    const solidCover = UiWindow(
      'cover, Reduce Transparency',
      Size(466, 678),
      EdgeInsets.only(right: 91, bottom: 21),
      DuoGeometry(
          verticalBarEdge: VerticalBarEdge.trailing,
          hinge: HingeStatus.closed,
          reduceTransparency: true),
    );

    Future<Ui> openShift(WidgetTester tester, UiWindow w, Locale locale,
        double keyboard) async {
      final ui = await pumpShell(tester, window: w, locale: locale);
      await tapId(tester, 'tab_pin');
      await _settle(tester);
      await tapId(tester, 'pin_tool_shift');
      await _settle(tester);
      expect(byId('pin_shift_view'), findsOneWidget);
      await tester.showKeyboard(fieldById('pin_shift_pin'));
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return ui;
    }

    for (final (w, keyboard) in [
      (cover, 260.0),
      (_coverLandscape, 200.0),
      (phone, 336.0),
    ]) {
      for (final locale in const [_en, _ar]) {
        testWidgets(
            '$w ${locale.languageCode}: 12 pt from the content edge, off '
            'the strip; it closes the keyboard', (tester) async {
          final ui = await openShift(tester, w, locale, keyboard);
          final pill = byId('btn_keyboard_done');
          expect(pill, findsOneWidget);
          final r = tester.getRect(pill);
          final g = _geometry(tester);
          if (locale == _ar) {
            expect(r.left, moreOrLessEquals(g.content.left + 12));
          } else {
            expect(r.right, moreOrLessEquals(g.content.right - 12));
          }
          expect(r.bottom, lessThanOrEqualTo(w.size.height - keyboard + 0.5),
              reason: 'above the keyboard');
          if (g.strip case final strip?) {
            expect(r.overlaps(strip), isFalse, reason: '$r on the strip');
          }
          expect(pill.hitTestable(), findsOneWidget);
          await tester.tap(pill);
          await tester.pump();
          expect(tester.testTextInput.isVisible, isFalse);
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.pump();
          await finish(tester, ui);
        }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
      }
    }

    testWidgets('Reduce Transparency: the pill is opaque, no blur',
        (tester) async {
      for (final (w, solid) in [(cover, false), (solidCover, true)]) {
        final ui = await openShift(tester, w, _en, 260);
        final pill = byId('btn_keyboard_done');
        expect(pill, findsOneWidget);
        // Glass: a backdrop filter or the glass package's container.
        final seeThrough = find.descendant(
            of: pill,
            matching: find.byWidgetPredicate((x) =>
                x is BackdropFilter ||
                x.runtimeType.toString().startsWith('GlassContainer') ||
                x.runtimeType.toString().startsWith('LiquidGlass')));
        expect(seeThrough, solid ? findsNothing : findsWidgets,
            reason: 'Reduce Transparency $solid');
        if (solid) {
          // An opaque fill instead.
          final fills = [
            for (final d in tester.widgetList<DecoratedBox>(find.descendant(
                of: pill, matching: find.byType(DecoratedBox))))
              switch (d.decoration) {
                BoxDecoration(:final color?) => color,
                ShapeDecoration(:final color?) => color,
                _ => null,
              },
          ].whereType<Color>();
          expect(fills.any((c) => c.a == 1), isTrue, reason: '$fills');
        }
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
        await finish(tester, ui);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  // ═══════════ History beside a request: nothing to decide ═══════════
  //
  // Old: finish_polish_test.dart › "FIN-P7 History on two panes: nothing
  // to approve beside it" (Approve and Deny gone while History shows, the
  // request back with Pending). R1: Approve exists only in the Verify dock;
  // security rule 1: coming back re-arms it.
  for (final w in [spread, stand]) {
    testWidgets(
        '$w: History hides the dock; back on the request, Approve waits '
        'again before it takes a tap', (tester) async {
      final ui = await pumpShell(tester,
          window: w,
          requests: [pendingRequest('a'), pendingRequest('b')],
          history: _history(),
          words: {'a': 1, 'b': 2});
      await tapId(tester, 'request_row_1');
      await tester.pump(const Duration(milliseconds: 700));
      expect(ui.nav.top, const VerifyPage('b'));
      expect(byId('btn_approve'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'bravo');
      await tester.pump(const Duration(milliseconds: 700));

      ui.navigator.push(const HistoryPage());
      await _settle(tester);
      expect(find.byType(HistoryRow), findsWidgets);
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      expect(find.byType(VerifyView), findsNothing);

      await tapId(tester, 'btn_back');
      if (find.byType(VerifyView).evaluate().isEmpty) {
        await tapId(tester, 'request_row_1');
      }
      expect(find.byType(VerifyView), findsOneWidget);
      // Inside the guard (≈ 200 ms after the change): lost.
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      if (tester.widget<TextField>(find.byType(TextField)).controller!.text !=
          'bravo') {
        await tester.enterText(find.byType(TextField), 'bravo');
        await tester.pump(const Duration(milliseconds: 700));
      }
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, ['b']);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }

  // ═══════════ Security rule 9: demo flags only in DEMO_MODE builds ═══════════
  //
  // Old: demo_style_test.dart › "ignored outside a demo build" and "a
  // non-demo build has no DEMO_STYLE" (the Style itself is gone, §13 A1
  // #1; DEMO_STYLE went with it). Checked for every compile-time DEMO_*
  // define that the app reads.
  test('every DEMO_* define is read only behind DEMO_MODE', () {
    final src = File('lib/demo_runtime.dart').readAsStringSync();
    final defines = RegExp(
            r"const String (_\w+) =\s*String\.fromEnvironment\('DEMO_(\w+)'")
        .allMatches(src)
        .map((m) => (m.group(1)!, m.group(2)!))
        .where((d) => d.$2 != 'MODE')
        .toList();
    expect(defines.map((d) => d.$2), containsAll(['TAB', 'THEME', 'PIN']));
    for (final (name, define) in defines) {
      final uses = RegExp('\\b${RegExp.escape(name)}\\b')
          .allMatches(src)
          .map((m) => src.substring(m.start, math.min(src.length, m.end + 40)))
          .toList();
      // The declaration, then only `…For(<name>, demo: isDemoMode)`.
      expect(uses.length, greaterThan(1), reason: define);
      for (final use in uses.skip(1)) {
        expect(use, startsWith('$name, demo: isDemoMode)'),
            reason: 'DEMO_$define: $use');
      }
    }
    // Each parser refuses everything outside a demo build.
    final parsers = RegExp(r'(\w+For)\(String define, \{required bool demo\}\)'
            r'\s*(\{\s*if \(!demo\) return|=>\s*demo &&)')
        .allMatches(src)
        .map((m) => m.group(1))
        .toSet();
    final declared = RegExp(r'(\w+For)\(String define, \{required bool demo\}\)')
        .allMatches(src)
        .map((m) => m.group(1))
        .toSet();
    expect(parsers, declared);
    expect(declared.length, defines.length);
    // And this run is no demo build: none of them is set.
    expect(isDemoMode, isFalse);
    expect(demoStartTab, isNull);
    expect(demoTheme, isNull);
    expect(demoPinFill, isFalse);
  }, skip: isDemoMode ? 'run as a production build' : false);

  // ═══════════ The app icon, the launch screen, the bundled font ═══════════
  //
  // Old: brand_test.dart › "DUO-36: brand icon sources" and "DUO-37: launch
  // colour"; tokens_test.dart › "the bundled mono font and its licence are
  // in the app". The icon and the launch screen are not part of the
  // redesign (§3.10: "The final icon is a separate task").
  group('brand sources', () {
    test('master SVG: full bleed, no baked corner radius, no text', () {
      final svg =
          File('assets/icon/vault_approver_1024.svg').readAsStringSync();
      expect(svg, contains('viewBox="0 0 1024 1024"'));
      expect(svg, isNot(contains('rx=')));
      expect(svg, isNot(contains('<text')), reason: 'letters are paths');
    });

    test('Icon Composer document: a fill with a dark variant, its layers',
        () {
      final doc = jsonDecode(
              File('assets/icon/AppIcon.icon/icon.json').readAsStringSync())
          as Map<String, dynamic>;
      final fills = doc['fill-specializations'] as List;
      expect(fills.map((f) => (f as Map)['appearance']), [null, 'dark']);
      final images = [
        for (final g in doc['groups'] as List)
          for (final l in (g as Map)['layers'] as List)
            (l as Map)['image-name'],
      ];
      expect(images, isNotEmpty);
      for (final name in images) {
        expect(File('assets/icon/AppIcon.icon/Assets/$name').existsSync(),
            isTrue,
            reason: '$name');
      }
    });

    test('the Icon Composer document is the app icon of the iOS target', () {
      final pbx = File('ios/VaultApprover.xcodeproj/project.pbxproj')
          .readAsStringSync();
      expect(
          pbx,
          contains('lastKnownFileType = folder.iconcomposer.icon; '
              'name = AppIcon.icon; path = ../assets/icon/AppIcon.icon; '
              'sourceTree = SOURCE_ROOT;'));
      expect(pbx, contains('/* AppIcon.icon in Resources */,'));
      expect(
          RegExp('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;')
              .allMatches(pbx)
              .length,
          3);
    });

    test('generated icon files are up to date (scripts/brand_icon.py --check)',
        () async {
      final r = await Process.run('python3', ['scripts/brand_icon.py', '--check']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    }, skip: Platform.isMacOS || Platform.isLinux ? false : 'needs python3');

    test(
        'launch: one dark colour on iOS, Android (light and dark) and the '
        'splash config, no light variant', () {
      String hex(Map c) {
        final k = c['components'] as Map;
        String two(String v) =>
            v.replaceFirst('0x', '').padLeft(2, '0').toUpperCase();
        expect(k['alpha'], '1.000');
        return '#${two(k['red'] as String)}${two(k['green'] as String)}'
            '${two(k['blue'] as String)}';
      }

      final doc = jsonDecode(
          File('ios/VaultApprover/Assets.xcassets/LaunchBackground.colorset/'
                  'Contents.json')
              .readAsStringSync()) as Map<String, dynamic>;
      final colors = doc['colors'] as List;
      expect(colors, hasLength(1), reason: 'no light variant');
      final ios = hex((colors.single as Map)['color'] as Map);
      final seen = {ios};
      for (final f in [
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final m = RegExp(r'windowSplashScreenBackground">(#[0-9A-Fa-f]{6})<')
            .firstMatch(File(f).readAsStringSync());
        expect(m, isNotNull, reason: f);
        seen.add(m!.group(1)!.toUpperCase());
      }
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final splash = pubspec.substring(pubspec.indexOf('flutter_native_splash:\n'));
      for (final key in ['color', 'color_dark']) {
        final m = RegExp('\\n  $key: "(#[0-9A-Fa-f]{6})"').firstMatch(splash);
        expect(m, isNotNull, reason: key);
        seen.add(m!.group(1)!.toUpperCase());
      }
      expect(seen, hasLength(1), reason: 'one launch colour: $seen');
      expect(ios, '#000000', reason: 'the Ds dark ground (§3.1), no flash');
      final c = Color(int.parse('FF${ios.substring(1)}', radix: 16));
      expect(c.computeLuminance(), lessThan(0.01), reason: 'the dark scene');
      expect(
          File('ios/VaultApprover/Base.lproj/LaunchScreen.storyboard')
              .readAsStringSync(),
          isNot(contains('0.96078431372549022')),
          reason: 'no light launch background');
    });

    test('the bundled mono font, its family name and its licence ship', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('family: $kDsMono'));
      expect(pubspec, contains('assets/fonts/JetBrainsMono/OFL.txt'));
      expect(
          File('assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf')
              .existsSync(),
          isTrue);
      expect(File('assets/fonts/JetBrainsMono/OFL.txt').readAsStringSync(),
          contains('SIL Open Font License'));
    });
  });

  // ═══════════ Type and contrast ═══════════
  group('type and contrast', () {
    // Old: finish_visual_test.dart › "FIN-V10 Bold Text never makes a
    // title lighter". With Bold Text the system asks for w700; no style
    // of §3.4 is heavier, so nothing gets lighter.
    test('no text style is heavier than Bold Text\'s w700', () {
      for (final b in Brightness.values) {
        final t = Ds.resolve(b).text;
        for (final (name, style) in [
          ('title1', t.title1),
          ('title2', t.title2),
          ('title3', t.title3),
          ('headline', t.headline),
          ('body', t.body),
          ('subhead', t.subhead),
          ('footnote', t.footnote),
          ('caps', t.caps),
          ('caption2', t.caption2),
          ('monoPhrase', t.monoPhrase(22)),
          ('monoPin', t.monoPin),
          ('monoTimer', t.monoTimer),
          ('monoData', t.monoData),
        ]) {
          expect((style.fontWeight ?? FontWeight.w400).value,
              lessThanOrEqualTo(FontWeight.w700.value),
              reason: '$b $name');
        }
      }
    });

    testWidgets('Bold Text: the Verify question is never lighter',
        (tester) async {
      FontWeight weight() => tester
          .renderObject<RenderParagraph>(find.text(en.verifyQuestion))
          .text
          .style!
          .fontWeight!;
      final ui = await pumpShell(tester);
      if (find.byType(VerifyView).evaluate().isEmpty) {
        await tapId(tester, 'request_row_0');
        await tester.pump(const Duration(milliseconds: 700));
      }
      expect(find.byType(VerifyView), findsOneWidget);
      final plain = weight();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(boldText: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pump();
      expect(weight().value, greaterThanOrEqualTo(plain.value));
      await finish(tester, ui);
    });

    // Old: contrast_test.dart (non-text that carries state ≥ 3:1: the
    // Approve fill on its surface).
    test('the Approve fill stands out from page and ground (≥ 3:1)', () {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
      }

      // §3.1 sets Increase Contrast's dark Approve to #0050D0 for its
      // white label (6.87:1); on `page` (#1C1C1E) the fill itself is
      // 2.48:1. The one documented exception, a design decision.
      const exceptions = {'Brightness.dark hc=true approve/page'};
      for (final b in Brightness.values) {
        for (final hc in [false, true]) {
          final c = Ds.resolve(b, highContrast: hc).colors;
          for (final (name, bg) in [('page', c.page), ('ground', c.ground)]) {
            final key = '$b hc=$hc approve/$name';
            final ratio = contrast(c.approve, bg);
            if (exceptions.contains(key)) {
              expect(ratio, lessThan(3), reason: '$key: drop the exception');
              continue;
            }
            expect(ratio, greaterThanOrEqualTo(3), reason: key);
          }
        }
      }
    });

    // Old: tokens_test.dart › "without the app theme: Night Glass in the
    // ambient brightness" and "dialogs and sheets see the app theme's
    // tokens".
    testWidgets('without the app theme: Ds in the ambient brightness',
        (tester) async {
      late Ds seen;
      await tester.pumpWidget(Theme(
        data: ThemeData(brightness: Brightness.light),
        child: Builder(builder: (context) {
          seen = Ds.of(context);
          return const SizedBox();
        }),
      ));
      expect(seen.brightness, Brightness.light);
      expect(seen.colors.ground, Ds.resolve(Brightness.light).colors.ground);
    });

    testWidgets('a dialog route sees the app theme\'s Ds (Increase Contrast)',
        (tester) async {
      Ds? inDialog;
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light, highContrast: true),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) {
                inDialog = Ds.of(context);
                return const SizedBox();
              },
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(inDialog?.colors.tint,
          Ds.resolve(Brightness.light, highContrast: true).colors.tint);
    });
  });

  // ═══════════ A theme change keeps the PIN tool ═══════════
  //
  // Old: inverse_result_test.dart › "a style switch keeps the result
  // mounted". A theme change (Settings, or the system's appearance) is no
  // PIN wipe trigger (§8.3: leave, background, idle, fold): the open tool
  // and what was typed stay.
  testWidgets('a theme change keeps PIN Shift open and its values',
      (tester) async {
    final ui = await pumpShell(tester);
    await tapId(tester, 'tab_pin');
    await _settle(tester);
    await tapId(tester, 'pin_tool_shift');
    await _settle(tester);
    await tester.enterText(fieldById('pin_shift_pin'), '1234');
    await tester.pump();
    State state() => tester.state(find
        .ancestor(
            of: byId('pin_shift_view'),
            matching: find.byWidgetPredicate((x) => x is StatefulWidget))
        .first);
    final before = state();
    // The same tree with the other theme (as the app's MaterialApp does
    // when Settings › Theme or the system's appearance changes).
    await tester.pumpWidget(UncontrolledProviderScope(
      container: ui.c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: _en,
        themeMode: ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        highContrastTheme: appTheme(Brightness.light, highContrast: true),
        highContrastDarkTheme: appTheme(Brightness.dark, highContrast: true),
        builder: (context, child) =>
            AppFrame(duoGeometry: ui.geometry, child: child!),
        home: const HomeShell(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
        Ds.of(tester.element(find.byType(HomeShell))).brightness,
        Brightness.light);
    expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
    expect(state(), same(before));
    expect(fieldText(tester, 'pin_shift_pin'), '1234');
    expect(tester.takeException(), isNull);
    await finish(tester, ui);
  });

  // ═══════════ A measured fold wider than the estimate ═══════════
  //
  // Old: side_rail_test.dart › "DUO-32: the exact fold" (inner landscape,
  // half-open and flat, a 60 pt division frame: tabs and buttons off it).
  // R8 against the measured band, with the list and a request open.
  for (final hinge in [HingeStatus.halfOpen, HingeStatus.flat]) {
    testWidgets('spread, a 60 pt measured fold (${hinge.name}): no text and '
        'no tap target on it', (tester) async {
      const fold = Rect.fromLTRB(445.5, 0, 505.5, 669);
      final w = UiWindow(
        'spread, 60 pt fold',
        const Size(951, 669),
        const EdgeInsets.only(right: 84, bottom: 21),
        DuoGeometry(
            fold: fold,
            verticalBarEdge: VerticalBarEdge.trailing,
            hinge: hinge),
      );
      final ui = await pumpShell(tester,
          window: w, requests: _three(), history: _history());
      final g = _geometry(tester);
      expect(g.fold!.left, lessThanOrEqualTo(445.5));
      expect(g.fold!.right, greaterThanOrEqualTo(505.5));
      expect(_textAndTapsIn(tester, g.fold!), isEmpty);
      await tapId(tester, 'request_row_1');
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(VerifyView), findsOneWidget);
      expect(_textAndTapsIn(tester, g.fold!), isEmpty);
      for (final id in ['btn_approve', 'btn_deny', 'tab_vault', 'tab_pin']) {
        expect(tester.getRect(byId(id).first).overlaps(fold), isFalse,
            reason: id);
      }
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }

  // ═══════════ The demo "+" stays with the list ═══════════
  //
  // Old: finish_visual_test.dart › "FIN-V9 the demo "+" floats over the
  // list, never over Verify" (two panes, LTR and RTL).
  for (final (w, locale) in [(spread, _en), (spread, _ar), (stand, _en)]) {
    testWidgets('$w ${locale.languageCode}: "Add demo request" is in the list '
        'region, never over the decision', (tester) async {
      demoRuntime.value = true;
      addTearDown(() => demoRuntime.value = false);
      final ui = await pumpShell(tester,
          window: w,
          locale: locale,
          requests: [pendingRequest('a'), pendingRequest('b')]);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(VerifyView), findsOneWidget);
      final add = byId('btn_add_demo');
      final g = _geometry(tester);
      if (add.evaluate().isEmpty) {
        // The Stand's decide zone lists the other requests only (B50):
        // nothing to put over the decision.
        expect(g.frame, UiFrame.stand);
        await finish(tester, ui);
        return;
      }
      if (add.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(add.first);
        await tester.pump(const Duration(milliseconds: 700));
      }
      final r = tester.getRect(add.first);
      // The list's page: the left one side by side, the lower half on the
      // Stand (§4.3, §4.4).
      final list = g.frame == UiFrame.spread ? g.left! : g.right!;
      expect(list.inflate(0.5).contains(r.topLeft), isTrue,
          reason: '$r in $list');
      expect(list.inflate(0.5).contains(r.bottomRight), isTrue,
          reason: '$r in $list');
      expect(r.overlaps(g.fold!), isFalse);
      for (final id in ['btn_approve', 'btn_deny']) {
        expect(r.overlaps(tester.getRect(byId(id).first)), isFalse,
            reason: id);
      }
      await finish(tester, ui);
    });
  }

  // ═══════════ Lock, loading and storage error in Arabic ═══════════
  //
  // Old: duo_layout_test.dart › "no overflow anywhere" (its lock, loading,
  // storage-error and logout-dialog scenes ran in Arabic too). English:
  // frames_layout_test.dart.
  for (final w in [
    phone,
    cover,
    _coverLandscape,
    spread,
    stand,
    desk,
    ipadLandscape,
    _phoneLandscape,
  ]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('$w ×$scale ar: lock, loading and storage error lay out',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w, textScale: scale, locale: _ar);
        final ar = lookupAppLocalizations(_ar);
        final problems = <String>[];
        Future<void> home(Widget home) async {
          problems.addAll(await _overflowsDuring(() async {
            await _home(tester, ui, home, _ar);
          }));
          final e = tester.takeException();
          if (e != null) problems.add('$e');
        }

        await home(const UnlockShell(locked: true, child: LockSkeleton()));
        expect(find.text(ar.lockTitle), findsOneWidget);
        await tester.ensureVisible(byId('btn_unlock').first);
        await tester.pump();
        expect(byId('btn_unlock').hitTestable(), findsOneWidget);

        await home(const AppLoadingScreen());

        var logouts = 0;
        await home(StorageErrorScreen(
            onRetry: () {}, onLogout: () async => logouts++));
        for (final id in ['btn_storage_retry', 'btn_storage_logout']) {
          await tester.ensureVisible(byId(id).first);
          await tester.pump();
          expect(byId(id).hitTestable(), findsOneWidget, reason: id);
        }
        problems.addAll(await _overflowsDuring(() async {
          await tapId(tester, 'btn_storage_logout');
          await tester.pump(const Duration(milliseconds: 500));
        }));
        expect(find.text(ar.logoutTitle), findsOneWidget);
        expect(logouts, 0, reason: 'nothing before the answer');
        await tester.ensureVisible(find.text(ar.cancel).last);
        await tester.pump();
        await tester.tap(find.text(ar.cancel).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(logouts, 0);
        expect(problems, isEmpty);
        await finish(tester, ui);
      });
    }
  }

  // ═══════════ The lock's skeleton has the list's column ═══════════
  //
  // Old: duo_layout_test.dart › "lock skeleton matches the list column"
  // (678×466 and 956×440: the reveal after unlock lands where the skeleton
  // was). §5.25: the skeleton is "in Requests geometry".
  for (final w in [phone, cover, _coverLandscape, _phoneLandscape]) {
    testWidgets('$w: the skeleton\'s request box is the list\'s box',
        (tester) async {
      final ui = await pumpShell(tester, window: w, requests: _three());
      final box = tester.getRect(find
          .ancestor(of: byId('request_row_0'), matching: find.byType(InsetBox))
          .first);
      await _home(tester, ui,
          const UnlockShell(locked: true, child: LockSkeleton()), _en);
      final page = Ds.of(tester.element(find.byType(faces.LockSkeleton))).colors.page;
      final boxes = [
        for (final d in tester.widgetList<DecoratedBox>(find.descendant(
            of: find.byType(faces.LockSkeleton),
            matching: find.byType(DecoratedBox))))
          if (d.decoration is BoxDecoration &&
              (d.decoration as BoxDecoration).color == page)
            tester.getRect(find.byWidget(d)),
      ];
      expect(boxes, isNotEmpty);
      final skeleton = boxes.reduce((a, b) => a.height >= b.height ? a : b);
      expect(skeleton.left, moreOrLessEquals(box.left),
          reason: 'skeleton $skeleton, list $box');
      expect(skeleton.right, moreOrLessEquals(box.right),
          reason: 'skeleton $skeleton, list $box');
      // The lock's own title and Unlock keep to the content as well.
      final g = FrameGeometry.fromContext(
          tester.element(find.byType(UnlockShell)));
      _expectInContentOf(g, tester.getRect(byId('btn_unlock').first), 'Unlock');
      _expectInContentOf(
          g, tester.getRect(find.text(en.lockTitle)), 'the lock title');
      await finish(tester, ui);
    });
  }

  // ═══════════ The PIN 24 nickname chooser's height ═══════════
  //
  // Old: duo_layout_test.dart › "PIN 24 nickname chooser height › half the
  // window, clamped to 240…480" (the widget part: pin24_nickname_import_test).
  test('the nickname chooser: half the window, clamped to 240…480', () {
    expect(pin24ChooserMaxHeight(const Size(678, 466)), 240);
    expect(pin24ChooserMaxHeight(const Size(956, 440)), 240);
    expect(pin24ChooserMaxHeight(const Size(1032, 1376)), 480);
    for (final h in const <double>[667, 678, 812, 874, 932, 956]) {
      expect(pin24ChooserMaxHeight(Size(400, h)), h / 2);
    }
  });

  // ═══════════ Reduce Transparency and Increase Contrast, live ═══════════
  //
  // Old: side_rail_test.dart › "Reduce Transparency (bridge): opaque bar
  // and rail" (switched off again: glass returns, live) and "Increase
  // Contrast: opaque chrome" (§3.3: glass turns solid under either).
  testWidgets('cover: Reduce Transparency turns the strip solid and back, live',
      (tester) async {
    const solid = UiWindow(
      'cover, Reduce Transparency',
      Size(466, 678),
      EdgeInsets.only(right: 91, bottom: 21),
      DuoGeometry(
          verticalBarEdge: VerticalBarEdge.trailing,
          hinge: HingeStatus.closed,
          reduceTransparency: true),
    );
    Finder blur() => find.descendant(
        of: find.byType(StripTabs), matching: find.byType(BackdropFilter));
    final ui = await pumpShell(tester, window: cover);
    expect(blur(), findsWidgets);
    await setWindow(tester, ui, solid);
    await tester.pump();
    expect(blur(), findsNothing);
    await setWindow(tester, ui, cover);
    await tester.pump();
    expect(blur(), findsWidgets, reason: 'glass returns');
    await finish(tester, ui);
  });

  testWidgets('phone: Increase Contrast turns the tab bar solid',
      (tester) async {
    Finder blur() => find.descendant(
        of: find.byType(PhoneTabBar), matching: find.byType(BackdropFilter));
    var ui = await pumpShell(tester);
    expect(blur(), findsWidgets);
    await finish(tester, ui);
    ui = await pumpShell(tester, highContrast: true);
    expect(blur(), findsNothing);
    final glass = find.descendant(
        of: find.byType(PhoneTabBar), matching: find.byType(Glass));
    expect(Glass.solidAt(tester.element(glass)), isTrue);
    // Old: brand_test.dart › "MaterialApp picks the Increase Contrast
    // theme": the shell paints with the Increase Contrast colours.
    expect(Ds.of(tester.element(find.byType(HomeShell))).colors.tint,
        Ds.resolve(Brightness.dark, highContrast: true).colors.tint);
    await finish(tester, ui);
  });

  // Old: side_rail_test.dart › "Reduce Transparency without a bar: the top
  // bar is opaque" — an iPhone whose bridge reports Reduce Transparency
  // (no bar, no fold) keeps the phone frame with a solid tab bar.
  testWidgets('phone: Reduce Transparency from the bridge, no bar: solid tab '
      'bar', (tester) async {
    const solidPhone = UiWindow(
      'phone, Reduce Transparency',
      Size(402, 874),
      EdgeInsets.only(top: 54, bottom: 34),
      DuoGeometry(reduceTransparency: true),
    );
    final ui = await pumpShell(tester, window: solidPhone);
    expect(_geometry(tester).frame, UiFrame.phone);
    expect(
        find.descendant(
            of: find.byType(PhoneTabBar),
            matching: find.byType(BackdropFilter)),
        findsNothing);
    await finish(tester, ui);
  });

  // Old: tokens_test.dart › "appTheme carries the tokens as a theme
  // extension" and "a theme animation switches tokens at its midpoint".
  test('appTheme carries Ds; a theme animation switches it at its midpoint',
      () {
    for (final b in Brightness.values) {
      for (final hc in [false, true]) {
        final ds = appTheme(b, highContrast: hc).extension<Ds>();
        expect(ds, isNotNull);
        expect(ds!.brightness, b);
        expect(ds.colors.tint, Ds.resolve(b, highContrast: hc).colors.tint,
            reason: '$b hc=$hc');
      }
    }
    final light = Ds.resolve(Brightness.light);
    final dark = Ds.resolve(Brightness.dark);
    expect(light.lerp(dark, 0.49), same(light));
    expect(light.lerp(dark, 0.5), same(dark));
    expect(light.lerp(null, 0.7), same(light));
  });
}

/// Swaps the app's home for [home], in the same container and frame as the
/// shell [ui] was pumped in.
Future<void> _home(WidgetTester tester, Ui ui, Widget home, Locale locale) async {
  await tester.pumpWidget(UncontrolledProviderScope(
    container: ui.c,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode: ThemeMode.dark,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: ui.geometry, child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}
