import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/nav.dart';

Widget host(Widget child,
        {Brightness b = Brightness.dark,
        TextDirection dir = TextDirection.ltr,
        double scale = 1,
        bool reduce = false}) =>
    MaterialApp(
      theme: ThemeData(brightness: b, extensions: [Ds.resolve(b)]),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(402, 874),
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduce,
        ),
        child: Directionality(
          textDirection: dir,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );

const tabs = [
  DsTab(
    glyph: AppGlyph.tray,
    label: 'Requests',
    semanticLabel: 'Requests, 3 waiting',
    badge: 3,
    identifier: 'tab_requests',
  ),
  DsTab(
    glyph: AppGlyph.keyHorizontal,
    label: 'PIN',
    semanticLabel: 'PIN',
    identifier: 'tab_pin',
  ),
  DsTab(
    glyph: AppGlyph.gearshape,
    label: 'Settings',
    semanticLabel: 'Settings',
    identifier: 'tab_settings',
  ),
];

/// Records HapticFeedback calls.
List<String> recordHaptics(WidgetTester t) {
  final calls = <String>[];
  t.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      calls.add(call.arguments as String);
    }
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

Glyph glyphOf(WidgetTester t, AppGlyph g) =>
    t.widget<Glyph>(find.byWidgetPredicate((w) => w is Glyph && w.glyph == g));

Rect glyphRect(WidgetTester t, AppGlyph g) =>
    t.getRect(find.byWidgetPredicate((w) => w is Glyph && w.glyph == g));

/// Lozenge boxes (the selected item's glass lozenge) under [of].
List<Rect> lozenges(WidgetTester t, Finder of, Color lozenge) => [
      for (final e in find
          .descendant(of: of, matching: find.byType(DecoratedBox))
          .evaluate())
        if ((e.widget as DecoratedBox).decoration
            case BoxDecoration(:final color) when color == lozenge)
          t.getRect(find.byWidget(e.widget)),
    ];

void main() {
  final ds = Ds.resolve(Brightness.dark);
  final c = ds.colors;

  group('DsBadge (§5.20, §13 A4)', () {
    testWidgets('count → min 18×18 badge; 0 → nothing; 99+', (t) async {
      await t.pumpWidget(
          host(const Column(mainAxisSize: MainAxisSize.min, children: [
        DsBadge(0),
        DsBadge(3),
        DsBadge(120),
      ])));
      expect(find.text('0'), findsNothing);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      final one = t.getSize(find.byType(DsBadge).at(1));
      // Min 18×18; 5 padding each side (the test font's "3" is 1 em wide).
      final numeral = t.getSize(find.text('3')).width;
      expect(one, Size(numeral + 10 < 18 ? 18 : numeral + 10, 18));
      expect(t.getSize(find.byType(DsBadge).at(2)).width, greaterThan(18));
      final text = t.widget<Text>(find.text('3'));
      expect(text.style!.color, c.onBadge);
      expect(text.style!.fontWeight, FontWeight.w700);
      final box = t.widget<Container>(
          find.ancestor(of: find.text('3'), matching: find.byType(Container)));
      expect((box.decoration! as BoxDecoration).color, c.badge);
    });
  });

  group('iPhone tab bar (§5.21)', () {
    Widget bar({int selected = 0, ValueChanged<int>? onSelect}) => PhoneTabBar(
        tabs: tabs, selected: selected, onSelect: onSelect ?? (_) {});

    testWidgets('360×62 capsule, three 116×54 items at +4 / +122 / +240',
        (t) async {
      await t.pumpWidget(host(bar()));
      final r = t.getRect(find.byType(PhoneTabBar));
      expect(r.size, const Size(360, 62));
      final items = lozenges(t, find.byType(PhoneTabBar), Colors.transparent)
        ..sort((a, b) => a.left.compareTo(b.left));
      expect(items.map((i) => i.size).toSet(), {const Size(116, 54)});
      expect(items.map((i) => i.left - r.left).toList(), [4, 122, 240]);
      expect(items.first.top - r.top, 4);
      // One lozenge for the bar (§13 A10: it slides), on the selected item.
      expect(lozenges(t, find.byType(PhoneTabBar), ds.glass.lozenge),
          [items.first]);
    });

    testWidgets('selected: lozenge, filled symbol 24, tint label', (t) async {
      await t.pumpWidget(host(bar(selected: 2)));
      final loz = lozenges(t, find.byType(PhoneTabBar), ds.glass.lozenge);
      expect(loz, hasLength(1));
      final gear = glyphOf(t, AppGlyph.gearshape);
      expect(gear.filled, isTrue);
      expect(gear.size, 24);
      expect(gear.color, c.tint);
      expect(t.widget<Text>(find.text('Settings')).style!.color, c.tint);
      expect(glyphOf(t, AppGlyph.tray).filled, isFalse);
      expect(glyphOf(t, AppGlyph.tray).color, c.label);
      expect(t.widget<Text>(find.text('PIN')).style!.color, c.label);
      // Symbol 24 at +6, label at +34 inside the item.
      final item = loz.single;
      expect(glyphRect(t, AppGlyph.gearshape).top - item.top, 6);
      expect(t.getRect(find.text('Settings')).top - item.top, 34);
    });

    testWidgets('badge at the symbol\'s top-trailing corner (10 in, 4 up)',
        (t) async {
      await t.pumpWidget(host(bar()));
      final tray = glyphRect(t, AppGlyph.tray);
      final badge = t.getRect(find.byType(DsBadge));
      expect(badge.left, tray.right - 10);
      expect(badge.top, tray.top - 4);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('semantics: label with the count, selected, identifier',
        (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(bar()));
      expect(
        t.getSemantics(find.bySemanticsIdentifier('tab_requests')),
        isSemantics(
          label: 'Requests, 3 waiting',
          isButton: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      expect(t.getSemantics(find.bySemanticsIdentifier('tab_pin')),
          isSemantics(label: 'PIN', isSelected: false));
      // The badge numeral is not read on its own.
      expect(find.bySemanticsLabel('3'), findsNothing);
      h.dispose();
    });

    testWidgets('tap selects with a selection haptic (not on the current tab)',
        (t) async {
      final haptics = recordHaptics(t);
      final picked = <int>[];
      await t.pumpWidget(host(bar(onSelect: picked.add)));
      await t.tap(find.text('PIN'));
      await t.tap(find.text('Requests'));
      expect(picked, [1, 0]);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
    });

    testWidgets('RTL: Requests at the right, badge mirrored', (t) async {
      await t.pumpWidget(host(bar(), dir: TextDirection.rtl));
      final r = t.getRect(find.byType(PhoneTabBar));
      final tray = glyphRect(t, AppGlyph.tray);
      expect(tray.center.dx, greaterThan(r.center.dx + 100));
      final badge = t.getRect(find.byType(DsBadge));
      expect(badge.right, tray.left + 10);
    });

    testWidgets('Light theme and text scale 2.0 keep 360×62', (t) async {
      await t.pumpWidget(host(bar(), b: Brightness.light, scale: 2));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(PhoneTabBar)), const Size(360, 62));
      final light = Ds.resolve(Brightness.light);
      expect(glyphOf(t, AppGlyph.tray).color, light.colors.tint);
      expect(lozenges(t, find.byType(PhoneTabBar), light.glass.lozenge),
          hasLength(1));
    });
  });

  group('Stand top-bar tabs (§5.22)', () {
    Widget bar({int selected = 0, ValueChanged<int>? onSelect}) => StandTopTabs(
        tabs: tabs, selected: selected, onSelect: onSelect ?? (_) {});

    testWidgets('340×44 capsule, 108×36 lozenge, symbol 17 + 6 + footnote 600',
        (t) async {
      await t.pumpWidget(host(bar()));
      final r = t.getRect(find.byType(StandTopTabs));
      expect(r.size, const Size(340, 44));
      final loz = lozenges(t, find.byType(StandTopTabs), ds.glass.lozenge);
      expect(loz.single.size, const Size(108, 36));
      expect(loz.single.left - r.left, 4);
      expect(loz.single.top - r.top, 4);
      final pin = glyphRect(t, AppGlyph.keyHorizontal);
      expect(pin.size, const Size(17, 17));
      expect(t.getRect(find.text('PIN')).left - pin.right, 6);
      final label = t.widget<Text>(find.text('Requests'));
      expect(label.style!.color, c.tint);
      expect(label.style!.fontWeight, FontWeight.w600);
      expect(glyphOf(t, AppGlyph.tray).filled, isTrue);
      // The badge on the symbol does not cover the label.
      final badge = t.getRect(find.byType(DsBadge));
      expect(badge.left, glyphRect(t, AppGlyph.tray).right - 10);
      expect(badge.right,
          lessThanOrEqualTo(t.getRect(find.text('Requests')).left));
    });

    testWidgets('each item has a 44 pt tall hit (§13 A3)', (t) async {
      final picked = <int>[];
      await t.pumpWidget(host(bar(onSelect: picked.add)));
      final r = t.getRect(find.byType(StandTopTabs));
      final pin = t.getCenter(find.text('PIN'));
      await t.tapAt(Offset(pin.dx, r.top + 1));
      await t.tapAt(Offset(pin.dx, r.bottom - 1));
      expect(picked, [1, 1]);
    });

    testWidgets('semantics and RTL', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(bar(selected: 1), dir: TextDirection.rtl));
      expect(t.getSemantics(find.bySemanticsIdentifier('tab_pin')),
          isSemantics(label: 'PIN', isSelected: true, isButton: true));
      final r = t.getRect(find.byType(StandTopTabs));
      expect(glyphRect(t, AppGlyph.tray).center.dx, greaterThan(r.center.dx));
      h.dispose();
    });
  });

  group('strip (§5.20)', () {
    // §13 A8 (owner, 2026-12-22): symbols only in the strip, like the
    // system's apps on the Duo; the label is what VoiceOver says.
    testWidgets('strip item: a 52 glass circle, symbol 22 centred, no text',
        (t) async {
      final h = t.ensureSemantics();
      var taps = 0;
      await t.pumpWidget(host(StripItem(
        glyph: AppGlyph.chevronBackward,
        label: 'Back',
        identifier: 'btn_back',
        onTap: () => taps++,
      )));
      final r = t.getRect(find.byType(StripItem));
      expect(r.size, const Size(52, 52));
      final g = glyphRect(t, AppGlyph.chevronBackward);
      expect(g.size, const Size(22, 22));
      expect(g.center.dx, closeTo(r.center.dx, 0.01));
      expect(g.center.dy, closeTo(r.center.dy, 0.01));
      expect(glyphOf(t, AppGlyph.chevronBackward).color, c.label);
      expect(find.text('Back'), findsNothing, reason: 'no visible label');
      expect(t.getSemantics(find.bySemanticsIdentifier('btn_back')),
          isSemantics(label: 'Back', isButton: true, hasTapAction: true));
      await t.tap(find.byType(StripItem));
      expect(taps, 1);
      h.dispose();
    });

    for (final dir in TextDirection.values) {
      testWidgets(
          'strip item ($dir): the symbol centred on the circle '
          '(§4.2 Back at x 394.5–446.5)', (t) async {
        await t.pumpWidget(host(
            const StripItem(glyph: AppGlyph.chevronBackward, label: 'Back'),
            dir: dir));
        final r = t.getRect(find.byType(StripItem));
        expect(glyphRect(t, AppGlyph.chevronBackward).center.dx,
            closeTo(r.center.dx, 0.01));
        expect(find.text('Back'), findsNothing);
      });
    }

    testWidgets('strip tabs: 52×148, items 44×44 at +4 / +52 / +100, '
        'symbols only', (t) async {
      final h = t.ensureSemantics();
      final haptics = recordHaptics(t);
      final picked = <int>[];
      await t.pumpWidget(
          host(StripTabs(tabs: tabs, selected: 0, onSelect: picked.add)));
      final r = t.getRect(find.byType(StripTabs));
      expect(r.size, const Size(52, 148));
      final items = lozenges(t, find.byType(StripTabs), Colors.transparent)
        ..sort((a, b) => a.top.compareTo(b.top));
      expect(items.map((i) => i.size).toSet(), {const Size(44, 44)});
      expect(items.map((i) => i.top - r.top).toList(), [4, 52, 100]);
      expect(items.first.left - r.left, 4);
      final sel = lozenges(t, find.byType(StripTabs), ds.glass.lozenge).single;
      expect(sel, items.first, reason: 'the sliding lozenge on item 0');
      final box = t.widget<DecoratedBox>(find.byWidgetPredicate((w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == ds.glass.lozenge));
      expect((box.decoration as BoxDecoration).borderRadius,
          const BorderRadius.all(Radius.circular(16)));
      expect(glyphRect(t, AppGlyph.tray).center.dy,
          closeTo(sel.center.dy, 0.01));
      expect(glyphOf(t, AppGlyph.tray).filled, isTrue);
      expect(glyphOf(t, AppGlyph.tray).color, c.tint);
      for (final name in const ['Requests', 'PIN', 'Settings']) {
        expect(find.text(name), findsNothing, reason: 'no visible label');
      }
      expect(find.text('3'), findsOneWidget);
      expect(t.getSemantics(find.bySemanticsIdentifier('tab_requests')),
          isSemantics(label: 'Requests, 3 waiting', isSelected: true));
      await t.tap(find.bySemanticsIdentifier(tabs[2].identifier!));
      expect(picked, [2]);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      h.dispose();
    });

    testWidgets('text scale 2.0 and Light: fixed sizes, no overflow',
        (t) async {
      await t.pumpWidget(host(
        Row(mainAxisSize: MainAxisSize.min, children: [
          const StripItem(glyph: AppGlyph.globe, label: 'Language'),
          StripTabs(tabs: tabs, selected: 1, onSelect: (_) {}),
          StandTopTabs(tabs: tabs, selected: 2, onSelect: (_) {}),
        ]),
        scale: 2,
        b: Brightness.light,
      ));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(StripItem)), const Size(52, 52));
      expect(t.getSize(find.byType(StripTabs)), const Size(52, 148));
      expect(t.getSize(find.byType(StandTopTabs)), const Size(340, 44));
    });
  });

  group('Touch ID cue (§5.24)', () {
    double opacity(WidgetTester t) => t
        .widget<Opacity>(find.descendant(
            of: find.byType(TouchIdCue), matching: find.byType(Opacity)))
        .opacity;

    testWidgets('6×64 tint capsule pulsing 1 ↔ 0.4 over 1.2 s', (t) async {
      await t.pumpWidget(host(const TouchIdCue()));
      expect(t.getSize(find.byType(TouchIdCue)), const Size(6, 64));
      final box = t.widget<DecoratedBox>(find.descendant(
          of: find.byType(TouchIdCue), matching: find.byType(DecoratedBox)));
      expect((box.decoration as BoxDecoration).color, c.tint);
      expect((box.decoration as BoxDecoration).borderRadius,
          const BorderRadius.all(Radius.circular(3)));
      expect(opacity(t), 1);
      await t.pump(const Duration(milliseconds: 600));
      expect(opacity(t), closeTo(0.4, 0.01));
      await t.pump(const Duration(milliseconds: 600));
      expect(opacity(t), closeTo(1, 0.01));
    });

    testWidgets('static under Reduce Motion', (t) async {
      await t.pumpWidget(host(const TouchIdCue(), reduce: true));
      await t.pump(const Duration(milliseconds: 600));
      expect(opacity(t), 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('Stand: 64×6 on the top edge', (t) async {
      await t.pumpWidget(host(const TouchIdCue(axis: Axis.horizontal)));
      expect(t.getSize(find.byType(TouchIdCue)), const Size(64, 6));
    });

    testWidgets('label: touchid 22 tint over caption2 tint, a live status',
        (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(const TouchIdCueLabel(
        label: 'Touch ID',
        semanticLabel: 'Touch ID is waiting on the side button',
      )));
      final g = glyphOf(t, AppGlyph.touchid);
      expect(g.size, 22);
      expect(g.color, c.tint);
      expect(t.widget<Text>(find.text('Touch ID')).style!.color, c.tint);
      expect(
          t.getRect(find.text('Touch ID')).top -
              glyphRect(t, AppGlyph.touchid).bottom,
          6);
      expect(
          t.getSemantics(find.byType(TouchIdCueLabel)),
          isSemantics(
              label: 'Touch ID is waiting on the side button',
              isLiveRegion: true));
      await t.pumpWidget(
          host(const TouchIdCueLabel(label: 'Touch ID', showGlyph: false)));
      expect(find.byType(Glyph), findsNothing);
      h.dispose();
    });
  });
}
