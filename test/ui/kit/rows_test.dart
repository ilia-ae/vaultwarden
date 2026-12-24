import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/controls.dart' show DsSpinner;
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/kit/surface.dart';

Widget host(Widget child,
        {Brightness b = Brightness.dark,
        TextDirection dir = TextDirection.ltr,
        double scale = 1,
        bool reduce = false,
        double width = 370}) =>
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
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    );

RequestRow request({
  bool selected = false,
  bool highlight = false,
  bool also = false,
  VoidCallback? onTap,
  Duration left = const Duration(minutes: 4, seconds: 32),
}) =>
    RequestRow(
      kind: SignalKind.caution,
      title: 'Chrome · macOS',
      ip: '203.0.113.42',
      left: left,
      chip: const DsChip(ChipKind.newIp, 'New IP'),
      semanticLabel:
          'Chrome · macOS, 203.0.113.42, New IP, 4 minutes 32 seconds left',
      identifier: 'request_row_0',
      selected: selected,
      highlight: highlight,
      alsoWaiting: also,
      onTap: onTap ?? () {},
    );

const history = HistoryRow(
  outcome: HistoryOutcome.denied,
  title: 'Edge · Windows',
  time: '09:40',
  outcomeWord: 'Denied',
  ip: '198.51.100.18',
  answerTime: '4 s',
  semanticLabel: 'Edge · Windows, denied at 09:40, 198.51.100.18, in 4 seconds',
  identifier: 'history_row_0',
);

Color textColor(WidgetTester t, String s) =>
    t.widget<Text>(find.text(s)).style!.color!;

/// The selectWash boxes painted under [of].
Iterable<DecoratedBox> washes(WidgetTester t, Finder of, Color wash) => t
    .widgetList<DecoratedBox>(
        find.descendant(of: of, matching: find.byType(DecoratedBox)))
    .where((d) =>
        d.decoration is BoxDecoration &&
        (d.decoration as BoxDecoration).color == wash);

void main() {
  final dark = Ds.resolve(Brightness.dark).colors;
  final light = Ds.resolve(Brightness.light).colors;

  group('request row (§5.10)', () {
    testWidgets('72 tall: tile 36 at +12, text from +60, chevron at −12',
        (t) async {
      await t.pumpWidget(host(request()));
      final row = t.getRect(find.byType(RequestRow));
      expect(row.height, 72);
      final tile = t.getRect(find.byType(SignalTile));
      expect(tile.size, const Size(36, 36));
      expect(tile.left - row.left, 12);
      expect(tile.center.dy, row.center.dy);
      expect(t.getRect(find.text('Chrome · macOS')).left - row.left, 60);
      expect(t.getRect(find.byType(RowChevron)).right, row.right - 12);
      expect(t.getSize(find.byType(RowChevron)), const Size(13, 13));
      // Line 1 at +13.5…+35.5, the IP line +38.5…+56.5 (§5.10: 13/38).
      expect(t.getRect(find.text('Chrome · macOS')).top - row.top,
          closeTo(13.5, 0.6));
      expect(t.getRect(find.text('203.0.113.42')).top - row.top,
          closeTo(38.5, 0.6));
      expect(find.text('4:32'), findsOneWidget);
      expect(find.text('New IP'), findsOneWidget);
    });

    testWidgets('Stand "Also waiting": 60 tall, tile 28', (t) async {
      await t.pumpWidget(host(request(also: true)));
      expect(t.getSize(find.byType(RequestRow)).height, 60);
      expect(t.getSize(find.byType(SignalTile)), const Size(28, 28));
      final row = t.getRect(find.byType(RequestRow));
      expect(t.getRect(find.text('Chrome · macOS')).left - row.left, 52);
    });

    testWidgets('selected: selectWash inset 4 r 12, title in tint', (t) async {
      await t.pumpWidget(host(request(selected: true)));
      expect(textColor(t, 'Chrome · macOS'), dark.tint);
      final wash = washes(t, find.byType(RequestRow), dark.selectWash);
      expect(wash, hasLength(1));
      final box = t.getRect(find.byWidget(wash.single));
      final row = t.getRect(find.byType(RequestRow));
      expect(box, row.deflate(4));
      expect((wash.single.decoration as BoxDecoration).borderRadius,
          const BorderRadius.all(Radius.circular(12)));
    });

    testWidgets('unselected title is label; no wash', (t) async {
      await t.pumpWidget(host(request()));
      expect(textColor(t, 'Chrome · macOS'), dark.label);
      expect(washes(t, find.byType(RequestRow), dark.selectWash), isEmpty);
    });

    testWidgets('new arrival: a 1 s selectWash that fades out', (t) async {
      await t.pumpWidget(host(request(highlight: true)));
      FadeTransition fade() => t.widget<FadeTransition>(find.descendant(
          of: find.byType(RequestRow), matching: find.byType(FadeTransition)));
      expect(fade().opacity.value, 1);
      await t.pump(const Duration(milliseconds: 500));
      expect(fade().opacity.value, inExclusiveRange(0, 1));
      await t.pump(const Duration(milliseconds: 600));
      expect(fade().opacity.value, 0);
    });

    testWidgets('no highlight under Reduce Motion', (t) async {
      await t.pumpWidget(host(request(highlight: true), reduce: true));
      final fades = t.widgetList<FadeTransition>(find.descendant(
          of: find.byType(RequestRow), matching: find.byType(FadeTransition)));
      expect(fades.every((f) => f.opacity.value == 0), isTrue);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('highlight replays when it turns on', (t) async {
      await t.pumpWidget(host(request()));
      await t.pumpWidget(host(request(highlight: true)));
      await t.pump();
      expect(
          t
              .widget<FadeTransition>(find.descendant(
                  of: find.byType(RequestRow),
                  matching: find.byType(FadeTransition)))
              .opacity
              .value,
          greaterThan(0.9));
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('one button: combined label, identifier, selected', (t) async {
      final h = t.ensureSemantics();
      var taps = 0;
      await t.pumpWidget(host(request(selected: true, onTap: () => taps++)));
      expect(
        t.getSemantics(find.byType(RequestRow)),
        isSemantics(
          label:
              'Chrome · macOS, 203.0.113.42, New IP, 4 minutes 32 seconds left',
          identifier: 'request_row_0',
          isButton: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      await t.tap(find.byType(RequestRow));
      expect(taps, 1);
      h.dispose();
    });

    testWidgets('the countdown turns caution under 1:00', (t) async {
      await t.pumpWidget(host(request(left: const Duration(seconds: 48))));
      expect(textColor(t, '0:48'), dark.caution);
    });

    testWidgets('RTL: the tile sits at the right, the IP stays LTR', (t) async {
      await t.pumpWidget(host(request(), dir: TextDirection.rtl));
      final row = t.getRect(find.byType(RequestRow));
      final tile = t.getRect(find.byType(SignalTile));
      expect(row.right - tile.right, 12);
      expect(t.widget<Text>(find.text('203.0.113.42')).textDirection,
          TextDirection.ltr);
    });
  });

  group('history row (§5.11)', () {
    // The FlutterTest font draws every glyph 1 em wide: give line 2 room.
    testWidgets('60 tall: glyph 22 at +12, text at +46', (t) async {
      await t.pumpWidget(host(history, width: 560));
      final row = t.getRect(find.byType(HistoryRow));
      expect(row.height, 60);
      final glyph = t.getRect(find
          .descendant(of: find.byType(HistoryRow), matching: find.byType(Glyph))
          .first);
      expect(glyph.size, const Size(22, 22));
      expect(glyph.left - row.left, 12);
      expect(t.getRect(find.text('Edge · Windows')).left - row.left, 46);
      expect(t.getRect(find.text('Edge · Windows')).top - row.top, 10);
      expect(textColor(t, '09:40'), dark.label2);
    });

    testWidgets('line 2: outcome word 600 in its colour · IP (LTR) · time',
        (t) async {
      await t.pumpWidget(host(history));
      final word = t.widget<Text>(find.descendant(
          of: find.byType(HistoryRow), matching: find.text('Denied')));
      expect(word.style!.color, dark.danger);
      expect(word.style!.fontWeight, FontWeight.w600);
      final ip = t.widget<Text>(find.descendant(
          of: find.byType(HistoryRow), matching: find.text('198.51.100.18')));
      expect(ip.textDirection, TextDirection.ltr);
      expect(ip.style!.color, dark.label2);
      expect(find.text(' · 4 s'), findsOneWidget);
    });

    testWidgets('outcome glyphs and colours', (t) async {
      for (final (o, g, color) in [
        (HistoryOutcome.approved, AppGlyph.circleCheck, dark.success),
        (HistoryOutcome.denied, AppGlyph.circleX, dark.danger),
        (HistoryOutcome.expired, AppGlyph.clock, dark.label2),
      ]) {
        await t.pumpWidget(host(HistoryRow(
          outcome: o,
          title: 'Chrome · Linux',
          time: 'Dec 14',
          outcomeWord: 'Word',
          ip: '203.0.113.9',
          semanticLabel: 'x',
        )));
        final glyph = t.widget<Glyph>(find
            .descendant(
                of: find.byType(HistoryRow), matching: find.byType(Glyph))
            .first);
        expect(glyph.glyph, g);
        expect(glyph.color, color);
      }
    });

    testWidgets('selected: wash + tint; semantics', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(const HistoryRow(
        outcome: HistoryOutcome.approved,
        title: 'Safari · macOS',
        time: '09:02',
        outcomeWord: 'Approved',
        ip: '192.0.2.50',
        semanticLabel: 'Safari · macOS, approved at 09:02',
        identifier: 'history_row_1',
        selected: true,
      )));
      expect(textColor(t, 'Safari · macOS'), dark.tint);
      expect(washes(t, find.byType(HistoryRow), dark.selectWash), hasLength(1));
      expect(
        t.getSemantics(find.byType(HistoryRow)),
        isSemantics(
          label: 'Safari · macOS, approved at 09:02',
          identifier: 'history_row_1',
          isSelected: true,
        ),
      );
      h.dispose();
    });
  });

  group('middle truncation', () {
    testWidgets('keeps the head and the tail', (t) async {
      final style = Ds.resolve(Brightness.dark).text.headline;
      const email = 'alexander.longname.of.someone@vault.example.com';
      final full = middleEllipsize(email, style: style, maxWidth: 10000);
      expect(full, email);
      final short = middleEllipsize(email, style: style, maxWidth: 180);
      expect(short, contains('…'));
      expect(short.length, lessThan(email.length));
      final [head, tail] = short.split('…');
      expect(email.startsWith(head), isTrue);
      expect(email.endsWith(tail), isTrue);
      expect((head.length - tail.length).abs(), lessThanOrEqualTo(1));
      final p = TextPainter(
          text: TextSpan(text: short, style: style),
          textDirection: TextDirection.ltr)
        ..layout();
      expect(p.width, lessThanOrEqualTo(180));
      p.dispose();
    });

    testWidgets('the header email shows "…" but reads in full', (t) async {
      final h = t.ensureSemantics();
      const email = 'alexander.longname.of.someone@vault.example.com';
      await t.pumpWidget(host(
        const StatusHeader(
          email: email,
          watchLine: 'Listening · vault.example.com · 12 s ago',
          actionLabel: 'Check now',
        ),
        width: 240,
      ));
      final shown = t
          .widget<Text>(find.descendant(
              of: find.byType(MiddleEllipsisText), matching: find.byType(Text)))
          .data!;
      expect(shown, contains('…'));
      // An LTR paragraph of its own, no isolate marks (§13 A11).
      expect(shown.startsWith('al'), isTrue);
      expect(shown.endsWith('m'), isTrue);
      expect(find.bySemanticsLabel(email), findsOneWidget);
      h.dispose();
    });
  });

  group('status header (§5.13)', () {
    testWidgets('listening: email, DEMO pill, Check now with a 44 hit',
        (t) async {
      var taps = 0;
      await t.pumpWidget(host(StatusHeader(
        email: 'alex@example.com',
        demoLabel: 'Demo',
        watchLine: 'Listening · vault.example.com · 12 s ago',
        actionLabel: 'Check now',
        onAction: () => taps++,
        actionIdentifier: 'btn_check_now',
      )));
      expect(find.text('DEMO'), findsOneWidget);
      expect(
          t
              .getSize(find
                  .ancestor(
                      of: find.text('DEMO'), matching: find.byType(Container))
                  .first)
              .height,
          20);
      final pill = t.getRect(find.text('DEMO'));
      final email = t.getRect(find.byType(MiddleEllipsisText));
      expect(pill.left - email.right, greaterThanOrEqualTo(8));
      // §13 A11: "Check now" is a 32 tall `selectWash` capsule at the end
      // of line 1, centred on it, with a 44 pt hit.
      final label = find.descendant(
          of: find.byType(Pressable), matching: find.text('Check now'));
      expect(t.widget<Text>(label).style!.color, dark.tint);
      final header = t.getRect(find.byType(StatusHeader));
      final capsule = t.getRect(find.byType(CheckNowButton));
      // The capsule's own box is its 44 hit, the 32 fill centred in it.
      expect(capsule.height, DsSize.hit);
      expect(t.getSize(find.descendant(
              of: find.byType(CheckNowButton),
              matching: find.byType(DecoratedBox)).first).height,
          DsSize.checkNow);
      expect(capsule.right, header.right);
      expect(capsule.center.dy - header.top, DsSize.hit / 2);
      expect(capsule.center.dy, closeTo(email.center.dy, 1));
      // 44 hit: a tap 20 pt below the capsule's centre (4 below its fill)
      // still lands.
      await t.tapAt(capsule.center + const Offset(0, 20));
      expect(taps, 1);
      final glyph = t.widget<Glyph>(find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.radiowaves));
      expect(glyph.size, 14);
      expect(glyph.color, dark.label2);
      expect(
          t.getRect(find.text('Listening · vault.example.com · 12 s ago')).top -
              header.top,
          DsSize.hit + 4);
      // The arrow in the capsule.
      expect(
          find.byWidgetPredicate(
              (w) => w is Glyph && w.glyph == AppGlyph.arrowClockwise),
          findsOneWidget);
    });

    testWidgets('offline: wifi.slash and the line in caution', (t) async {
      await t.pumpWidget(host(const StatusHeader(
        email: 'alex@example.com',
        state: WatchState.offline,
        watchLine: 'Offline · last checked 2 min ago',
        actionLabel: 'Try again',
      )));
      final glyph = t.widget<Glyph>(find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.wifiSlash));
      expect(glyph.color, dark.caution);
      expect(textColor(t, 'Offline · last checked 2 min ago'), dark.caution);
      expect(
          find.descendant(
              of: find.byType(Pressable), matching: find.text('Try again')),
          findsOneWidget);
    });

    testWidgets('large text: the capsule takes its own line, nothing overflows',
        (t) async {
      await t.pumpWidget(host(
        const StatusHeader(
          email: 'alex@example.com',
          watchLine: 'Listening · vault.example.com · 12 s ago',
          actionLabel: 'Check now',
        ),
        width: 288,
        scale: 2,
      ));
      expect(t.takeException(), isNull);
      final watch =
          t.getRect(find.text('Listening · vault.example.com · 12 s ago'));
      expect(t.getRect(find.byType(CheckNowButton)).top,
          greaterThanOrEqualTo(watch.bottom));
    });

    testWidgets('checking: a 14 spinner replaces the glyph', (t) async {
      await t.pumpWidget(host(const StatusHeader(
        email: 'alex@example.com',
        state: WatchState.checking,
        watchLine: 'Checking…',
        actionLabel: 'Check now',
      )));
      expect(
          find.byWidgetPredicate((w) =>
              w is Glyph &&
              (w.glyph == AppGlyph.radiowaves ||
                  w.glyph == AppGlyph.wifiSlash)),
          findsNothing);
      expect(t.getSize(find.byType(DsSpinner)), const Size(14, 14));
      await t.pump(const Duration(milliseconds: 300));
    });
  });

  group('settings rows (§5.16)', () {
    testWidgets('heights: account 72 / 64, rows 44', (t) async {
      await t.pumpWidget(host(Column(children: [
        AccountRow(
            initial: 'A',
            email: 'alex@example.com',
            subtitle: 'vault.example.com · Certificate valid',
            onTap: () {}),
        AccountRow(
            initial: 'A',
            email: 'alex@example.com',
            subtitle: 'vault.example.com · Certificate valid',
            compact: true,
            onTap: () {}),
        ValueRow(label: 'Auto-lock', value: '1 min', onTap: () {}),
        SwitchRow(label: 'Live Activity', value: true, onChanged: (_) {}),
        OptionRow(label: '5 min', chosen: true, onTap: () {}),
        NavRow(label: 'About', onTap: () {}),
        const InfoRow(label: 'Version', value: '1.2.0 (42)'),
        DestructiveRow(label: 'Log out', onTap: () {}),
        CategoryRow(glyph: AppGlyph.lock, label: 'Security', onTap: () {}),
      ])));
      final rows = [
        AccountRow, ValueRow, SwitchRow, OptionRow, NavRow, InfoRow, //
        DestructiveRow, CategoryRow,
      ];
      expect(t.getSize(find.byType(AccountRow).first).height, 72);
      expect(t.getSize(find.byType(AccountRow).last).height, 64);
      for (final r in rows.skip(1)) {
        expect(t.getSize(find.byType(r)).height, 44, reason: '$r');
      }
      // Avatars 44 / 36, initial in title3.
      final avatars = t
          .widgetList<Container>(find.ancestor(
              of: find.text('A'), matching: find.byType(Container)))
          .toList();
      expect(avatars, hasLength(2));
      expect(t.getSize(find.byWidget(avatars.first)).width, 44);
      expect(t.getSize(find.byWidget(avatars.last)).width, 36);
      // Text starts at 16.
      final value = t.getRect(find.byType(ValueRow));
      expect(t.getRect(find.text('Auto-lock')).left - value.left, 16);
      expect(textColor(t, '1 min'), dark.label2);
      expect(textColor(t, 'Log out'), dark.danger);
      expect(t.getCenter(find.text('Log out')).dx,
          closeTo(t.getCenter(find.byType(DestructiveRow)).dx, 0.5));
      expect(
          t.widget<Text>(find.text('\u20661.2.0 (42)\u2069')).style!.fontFamily,
          kDsMono);
    });

    testWidgets('switch: 51×31, whole row toggles, semantics toggled',
        (t) async {
      final h = t.ensureSemantics();
      var on = false;
      await t.pumpWidget(StatefulBuilder(
        builder: (context, set) => host(SwitchRow(
          label: 'Lock when phone is closed',
          value: on,
          identifier: 'switch_lock_on_fold',
          onChanged: (v) => set(() => on = v),
        )),
      ));
      expect(t.getSize(find.byType(DsSwitchVisual)), const Size(51, 31));
      expect(
        t.getSemantics(find.byType(SwitchRow)),
        isSemantics(
          label: 'Lock when phone is closed',
          identifier: 'switch_lock_on_fold',
          hasToggledState: true,
          isToggled: false,
        ),
      );
      await t.tap(find.text('Lock when phone is closed'));
      await t.pumpAndSettle();
      expect(on, isTrue);
      expect(t.getSemantics(find.byType(SwitchRow)),
          isSemantics(hasToggledState: true, isToggled: true));
      final track = t.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect((track.decoration as BoxDecoration).color, dark.switchOn);
      h.dispose();
    });

    testWidgets('switch row grows to 64 when the label wraps', (t) async {
      await t.pumpWidget(host(
        // 230 − 32 − 8 − 51 = 139: "Wipe PIN" (8 em) fits, "tools" wraps.
        SwitchRow(label: 'Wipe PIN tools', value: false, onChanged: (_) {}),
        width: 230,
      ));
      expect(t.getSize(find.byType(SwitchRow)).height, 64);
    });

    testWidgets('option: checkmark 17 tint, semantics selected, haptic',
        (t) async {
      final h = t.ensureSemantics();
      final haptics = <String>[];
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments as String);
        }
        return null;
      });
      await t.pumpWidget(host(Column(children: [
        OptionRow(label: '15 s', chosen: false, onTap: () {}),
        OptionRow(label: '1 min', chosen: true, onTap: () {}),
      ])));
      final check = t.widget<Glyph>(find.byType(Glyph));
      expect(check.glyph, AppGlyph.checkmark);
      expect(check.size, 17);
      expect(check.color, dark.tint);
      expect(t.getSemantics(find.byType(OptionRow).last),
          isSemantics(label: '1 min', isSelected: true));
      expect(t.getSemantics(find.byType(OptionRow).first),
          isSemantics(label: '15 s', isSelected: false));
      await t.tap(find.text('15 s'));
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      h.dispose();
    });

    // §8.3 Auto-lock "Never ▲": the mark warns about the choice, chosen or
    // not, and keeps its place when the row is chosen.
    testWidgets('option: weakened mark before the checkmark slot', (t) async {
      final h = t.ensureSemantics();
      Future<void> pump(bool chosen) => t.pumpWidget(host(Column(children: [
            OptionRow(
                label: 'Never',
                chosen: chosen,
                weakened: true,
                weakenedLabel: 'Weakens security',
                onTap: () {}),
          ])));
      Finder mark() => find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.triangleExclamation);
      await pump(false);
      expect(mark(), findsOneWidget);
      expect(t.widget<Glyph>(mark()).size, 14);
      expect(t.widget<Glyph>(mark()).color, dark.caution);
      final at = t.getRect(mark());
      expect(t.getSemantics(find.byType(OptionRow)),
          isSemantics(label: 'Never, Weakens security', isSelected: false));
      await pump(true);
      expect(t.getRect(mark()), at);
      final check = find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.checkmark);
      expect(t.getRect(check).left, greaterThan(at.right));
      // A plain option has no mark.
      await t.pumpWidget(host(const OptionRow(label: '1 min', chosen: true)));
      expect(mark(), findsNothing);
      h.dispose();
    });

    testWidgets('nav row: chevron, or arrow.up.right for external links',
        (t) async {
      await t.pumpWidget(host(Column(children: [
        NavRow(label: 'About', onTap: () {}),
        NavRow(label: 'Help', external: true, onTap: () {}),
        NavRow(label: 'All history', link: true, onTap: () {}),
      ])));
      final glyphs = t.widgetList<Glyph>(find.byType(Glyph)).toList();
      expect(glyphs[0].glyph, AppGlyph.chevronForward);
      expect(glyphs[1].glyph, AppGlyph.arrowUpRight);
      expect(textColor(t, 'All history'), dark.tint);
    });

    testWidgets('weakened: triangle 14 caution before the value / switch',
        (t) async {
      await t.pumpWidget(host(Column(children: [
        ValueRow(
            label: 'Auto-lock',
            value: 'Never',
            weakened: true,
            weakenedLabel: 'Weakened',
            onTap: () {}),
        SwitchRow(
            label: 'Touch ID for every approval',
            value: false,
            weakened: true,
            onChanged: (_) {}),
      ])));
      final marks = t
          .widgetList<Glyph>(find.byType(Glyph))
          .where((g) => g.glyph == AppGlyph.triangleExclamation)
          .toList();
      expect(marks, hasLength(2));
      expect(
          marks.every((g) => g.size == 14 && g.color == dark.caution), isTrue);
      final mark = t.getRect(find.byWidget(marks.first));
      expect(mark.right, lessThan(t.getRect(find.text('Never')).left));
      final mark2 = t.getRect(find.byWidget(marks.last));
      expect(
          mark2.right, lessThan(t.getRect(find.byType(DsSwitchVisual)).left));
    });

    testWidgets('info row is not a button and reads label + value', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(const InfoRow(
          label: 'Version', value: '1.2.0 (42)', identifier: 'info_version')));
      final node = t.getSemantics(find.byType(InfoRow));
      expect(
          node,
          isSemantics(
              label: 'Version, 1.2.0 (42)', identifier: 'info_version'));
      expect(node, isNot(isSemantics(isButton: true)));
      h.dispose();
    });

    testWidgets('category row: tile 28 r 7, glyph 17; selected wash + tint',
        (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(CategoryRow(
          glyph: AppGlyph.lock,
          label: 'Security',
          selected: true,
          onTap: () {})));
      final glyph = t.widget<Glyph>(find
          .byWidgetPredicate((w) => w is Glyph && w.glyph == AppGlyph.lock));
      expect(glyph.size, 17);
      final tile = t.getRect(find
          .ancestor(of: find.byWidget(glyph), matching: find.byType(Container))
          .first);
      expect(tile.size, const Size(28, 28));
      expect(textColor(t, 'Security'), dark.tint);
      expect(
          washes(t, find.byType(CategoryRow), dark.selectWash), hasLength(1));
      expect(t.getSemantics(find.byType(CategoryRow)),
          isSemantics(label: 'Security', isSelected: true));
      final row = t.getRect(find.byType(CategoryRow));
      expect(t.getRect(find.text('Security')).left - row.left, 56);
      h.dispose();
    });

    // Spread (§0 rule 5: as a selected Category row): the account card is
    // marked while Account fills the right page.
    testWidgets('account row: selected wash + tint email; none by default',
        (t) async {
      final h = t.ensureSemantics();
      Color emailColor() => t
          .widget<MiddleEllipsisText>(find.byType(MiddleEllipsisText))
          .style
          .color!;
      await t.pumpWidget(host(AccountRow(
          initial: 'A',
          email: 'alex@example.com',
          subtitle: 'vault.example.com',
          compact: true,
          selected: true,
          onTap: () {})));
      expect(washes(t, find.byType(AccountRow), dark.selectWash), hasLength(1));
      expect(emailColor(), dark.tint);
      Tristate selected() =>
          t.getSemantics(find.byType(AccountRow)).flagsCollection.isSelected;
      expect(selected(), Tristate.isTrue);
      expect(t.getSize(find.byType(AccountRow)).height, 64);

      await t.pumpWidget(host(AccountRow(
          initial: 'A',
          email: 'alex@example.com',
          subtitle: 'vault.example.com',
          compact: true,
          selected: false,
          onTap: () {})));
      expect(washes(t, find.byType(AccountRow), dark.selectWash), isEmpty);
      expect(emailColor(), dark.label);
      expect(selected(), Tristate.isFalse);

      // Compact frames: the card opens a page; it has no selected state.
      await t.pumpWidget(host(AccountRow(
          initial: 'A',
          email: 'alex@example.com',
          subtitle: 'vault.example.com',
          onTap: () {})));
      expect(washes(t, find.byType(AccountRow), dark.selectWash), isEmpty);
      expect(emailColor(), dark.label);
      expect(selected(), Tristate.none);
      h.dispose();
    });

    testWidgets('pressed = controlPressed', (t) async {
      await t.pumpWidget(
          host(ValueRow(label: 'Theme', value: 'Dark', onTap: () {})));
      final g = await t.startGesture(t.getCenter(find.byType(ValueRow)));
      await t.pump();
      expect(
          washes(t, find.byType(ValueRow), dark.controlPressed), hasLength(1));
      await g.up();
      await t.pump();
      expect(washes(t, find.byType(ValueRow), dark.controlPressed), isEmpty);
    });
  });

  group('themes, RTL, text size', () {
    testWidgets('Light uses the Light roles', (t) async {
      await t.pumpWidget(host(
          Column(children: [
            request(selected: true),
            history,
            ValueRow(label: 'Theme', value: 'Light', onTap: () {}),
          ]),
          b: Brightness.light));
      expect(textColor(t, 'Chrome · macOS'), light.tint);
      expect(textColor(t, 'Edge · Windows'), light.label);
      expect(textColor(t, 'Light'), light.label2);
      expect(
          washes(t, find.byType(RequestRow), light.selectWash), hasLength(1));
    });

    testWidgets('RTL settings rows: label at the right, chevron mirrored',
        (t) async {
      await t.pumpWidget(host(
          ValueRow(label: 'Theme', value: 'Dark', onTap: () {}),
          dir: TextDirection.rtl));
      final row = t.getRect(find.byType(ValueRow));
      expect(row.right - t.getRect(find.text('Theme')).right, 16);
      expect(t.getRect(find.byType(RowChevron)).left - row.left, 16);
      expect(find.byWidgetPredicate((w) => w is Transform), findsWidgets);
    });

    for (final dir in TextDirection.values) {
      testWidgets('text scale 2.0 lays out without overflow ($dir)', (t) async {
        await t.pumpWidget(host(
          SingleChildScrollView(
            child: Column(children: [
              const StatusHeader(
                email: 'alexander.longname@vault.example.com',
                demoLabel: 'Demo',
                watchLine: 'Listening · vault.example.com · 12 s ago',
                actionLabel: 'Check now',
              ),
              request(selected: true),
              request(also: true),
              RequestRow(
                kind: SignalKind.danger,
                title: 'Firefox · Windows',
                ip: '198.51.100.18',
                left: const Duration(seconds: 48),
                chip: const DsChip(ChipKind.deniedBefore, 'Denied before'),
                semanticLabel: 'x',
                onTap: () {},
              ),
              history,
              AccountRow(
                  initial: 'A',
                  email: 'alex@example.com',
                  subtitle: 'vault.example.com · Certificate valid',
                  onTap: () {}),
              ValueRow(
                  label: 'Check for requests',
                  value: 'Every 15 s',
                  weakened: true,
                  onTap: () {}),
              SwitchRow(
                  label: 'Touch ID for every approval',
                  value: true,
                  weakened: true,
                  onChanged: (_) {}),
              OptionRow(label: 'Immediately', chosen: true, onTap: () {}),
              NavRow(label: 'Account & server', onTap: () {}),
              const InfoRow(label: 'Version', value: '1.2.0 (42)'),
              DestructiveRow(label: 'Log out', onTap: () {}),
              CategoryRow(
                  glyph: AppGlyph.tray, label: 'Requests', onTap: () {}),
            ]),
          ),
          scale: 2,
          dir: dir,
          width: 343,
        ));
        expect(t.takeException(), isNull);
        expect(
            t.getSize(find.byType(RequestRow).first).height, greaterThan(72));
        expect(
            t.getSize(find.byType(ValueRow)).height, greaterThanOrEqualTo(44));
        await t.pump(const Duration(seconds: 1));
      });
    }
  });
}
