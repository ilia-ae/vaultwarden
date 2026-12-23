// Decorative motion (DESIGN.md §13 A10, lib/ui/kit/motion.dart). The rest of
// the suite runs with it off (test/flutter_test_config.dart); here it is on.
//
// What must hold:
// * an entrance runs once and ends before the 500 ms arming sweep, and
//   leaves every block exactly where it was (opacity 1, no offset);
// * the decision dock never moves while Verify's blocks come in; on the
//   compact frames the page slides in (§13 A11) and is still before Approve
//   arms;
// * the listening pulse beats every 8 s after its first cycles, with no
//   frames in between; the Check now arrow and the countdown digits move
//   only while they change;
// * Reduce Motion and Motion.enabled = false show the end state at once;
// * the listening rings only exist while they move, never offline;
// * the tab lozenge slides to the new tab and stops on it;
// * an outcome (Approved / Denied) draws its glyph on, then stays whole.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/motion.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/widgets/decision_guard.dart';

import '../ui_harness.dart';
import 'nav_test.dart' show host, lozenges, tabs;

Widget _items({bool reduce = false}) => host(
      EntranceScope(
        child: Column(children: [
          for (var i = 0; i < 10; i++)
            EntranceItem(index: i, child: Text('block $i')),
        ]),
      ),
      reduce: reduce,
    );

Iterable<Opacity> _opacities(WidgetTester t) =>
    t.widgetList<Opacity>(find.ancestor(
        of: find.textContaining('block '), matching: find.byType(Opacity)));

Iterable<Offset> _offsets(WidgetTester t) => [
      for (final tr in t.widgetList<Transform>(find.ancestor(
          of: find.textContaining('block '), matching: find.byType(Transform))))
        Offset(
            tr.transform.getTranslation().x, tr.transform.getTranslation().y),
    ];

void main() {
  setUp(() => Motion.enabled = true);
  tearDown(() => Motion.enabled = false);

  group('entrance', () {
    test('ends before the decision guard arms Approve', () {
      expect(EntranceScope.total, lessThan(kDecisionGuard));
      expect(DsMotion.sharedAxis, lessThan(kDecisionGuard));
      expect(EntranceItem.localT(0, 0), 0);
      expect(EntranceItem.localT(DsMotion.staggerCap + 5, 1), 1);
      // Every slot is done at the end of the timeline.
      for (var i = 0; i < 20; i++) {
        expect(EntranceItem.localT(i, 1), 1, reason: 'slot $i');
      }
    });

    testWidgets('fades up once, then every block is exactly in place',
        (t) async {
      await t.pumpWidget(_items());
      await t.pump();
      expect(_opacities(t).first.opacity, lessThan(1));
      expect(_offsets(t).first.dy, greaterThan(0));
      await t.pump(EntranceScope.total);
      expect(_opacities(t).map((o) => o.opacity).toSet(), {1.0});
      expect(_offsets(t).toSet(), {Offset.zero});
      // Rebuilding does not play it again.
      await t.pumpWidget(_items());
      await t.pump(const Duration(milliseconds: 16));
      expect(_opacities(t).map((o) => o.opacity).toSet(), {1.0});
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduce Motion: in place from the first frame', (t) async {
      await t.pumpWidget(_items(reduce: true));
      expect(_opacities(t).map((o) => o.opacity).toSet(), {1.0});
      expect(_offsets(t).toSet(), {Offset.zero});
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('motion off (tests, store captures): in place at once',
        (t) async {
      Motion.enabled = false;
      await t.pumpWidget(_items());
      expect(_opacities(t).map((o) => o.opacity).toSet(), {1.0});
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('screen readers find a block from its first frame', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(_items());
      await t.pump();
      expect(find.bySemanticsLabel('block 9'), findsOneWidget);
      await t.pump(EntranceScope.total);
      h.dispose();
    });
  });

  group('Verify', () {
    for (final w in [phone, cover, spread]) {
      testWidgets(
          '$w: the dock never moves while the blocks come in; the '
          'entrance is over before Approve arms', (t) async {
        final ui = await pumpShell(t, window: w, history: [
          answered('h1', ip: '192.0.2.50', approved: true),
        ], requests: [
          pendingRequest('r1', ip: '192.0.2.50'),
        ]);
        await t.tap(byId('request_row_0').first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 16));
        final question = find.byWidgetPredicate((w) =>
            w is Semantics &&
            w.properties.identifier == 'text_verify_question');
        final opacity = t
            .widget<Opacity>(find
                .ancestor(of: question, matching: find.byType(Opacity))
                .first)
            .opacity;
        expect(opacity, lessThan(1), reason: 'the entrance runs');
        // Compact frames slide the page in (§13 A11): over before Approve
        // arms. The spread's right page only fades: still from the start.
        var ms = 16;
        if (w != spread) {
          for (; ms < DsMotion.sharedAxis.inMilliseconds + 20; ms += 20) {
            await t.pump(const Duration(milliseconds: 20));
          }
          expect(
              find.byWidgetPredicate(
                  (w) => w.runtimeType.toString() == '_ArmingApprove'),
              findsOneWidget,
              reason: 'Approve still arming when the slide ends');
        }
        final deny = t.getRect(byId('btn_deny'));
        final approve = t.getRect(byId('btn_approve'));
        for (; ms < 520; ms += 40) {
          await t.pump(const Duration(milliseconds: 40));
          expect(t.getRect(byId('btn_deny')), deny, reason: '$ms ms');
          expect(t.getRect(byId('btn_approve')), approve, reason: '$ms ms');
        }
        // Past the swap and the entrance, before the guard has ended for
        // long: every block is whole.
        for (final o in t.widgetList<Opacity>(find.descendant(
            of: byId('verify_pane'), matching: find.byType(Opacity)))) {
          expect(o.opacity, 1);
        }
        await finish(t, ui);
      });
    }
  });

  group('listening pulse', () {
    Widget face({bool active = true, bool reduce = false}) => host(
          PulseRings(
            size: 48,
            active: active,
            child: const SizedBox.square(dimension: 48),
          ),
          reduce: reduce,
        );

    bool rings(WidgetTester t) => find
        .descendant(
            of: find.byType(PulseRings), matching: find.byType(CustomPaint))
        .evaluate()
        .isNotEmpty;

    testWidgets(
        'moves while listening, a few times, then one beat every 8 s '
        'with no frames between', (t) async {
      await t.pumpWidget(face());
      await t.pump(const Duration(milliseconds: 100));
      expect(rings(t), isTrue);
      expect(t.hasRunningAnimations, isTrue);
      await t.pump(DsMotion.pulse * DsMotion.pulseCycles);
      await t.pump();
      expect(rings(t), isFalse, reason: 'no endless loop (battery, Desk)');
      expect(t.hasRunningAnimations, isFalse);
      // Rebuilds (the list ticks every second) do not start it again.
      await t.pumpWidget(face());
      await t.pump(const Duration(milliseconds: 100));
      expect(rings(t), isFalse);
      // The heartbeat: one ring after 8 s, then at rest again.
      await t.pump(DsMotion.heartbeat);
      await t.pump(const Duration(milliseconds: 100));
      expect(rings(t), isTrue);
      await t.pump(DsMotion.pulse);
      await t.pump();
      expect(rings(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
      // Offline: no more beats.
      await t.pumpWidget(face(active: false));
      await t.pump(DsMotion.heartbeat * 2);
      expect(rings(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('the Listening glyph breathes a few times, then rests whole',
        (t) async {
      await t.pumpWidget(
          host(const LiveGlyph(child: SizedBox.square(dimension: 14))));
      await t.pump(const Duration(milliseconds: 700));
      expect(t.hasRunningAnimations, isTrue);
      await t.pump(DsMotion.live * (DsMotion.liveBreaths * 2));
      await t.pump();
      expect(t.hasRunningAnimations, isFalse);
      for (final f in t.widgetList<FadeTransition>(find.descendant(
          of: find.byType(LiveGlyph), matching: find.byType(FadeTransition)))) {
        expect(f.opacity.value, closeTo(1, 0.001));
      }
    });

    testWidgets('offline: no rings, no ticker', (t) async {
      await t.pumpWidget(face(active: false));
      expect(rings(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduce Motion: no rings (a still ring reads as a frame)',
        (t) async {
      await t.pumpWidget(face(reduce: true));
      expect(rings(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  group('tab lozenge', () {
    testWidgets('slides to the new tab and stops on it', (t) async {
      final ds = Ds.resolve(Brightness.dark);
      Widget bar(int i) =>
          host(PhoneTabBar(tabs: tabs, selected: i, onSelect: (_) {}));
      await t.pumpWidget(bar(0));
      final r = t.getRect(find.byType(PhoneTabBar));
      double left() =>
          lozenges(t, find.byType(PhoneTabBar), ds.glass.lozenge).single.left -
          r.left;
      expect(left(), 4);
      await t.pumpWidget(bar(2));
      await t.pump(const Duration(milliseconds: 80));
      expect(left(), allOf(greaterThan(4), lessThan(240)));
      await t.pump(DsMotion.tabSlide);
      expect(left(), 240);
      // The new symbol's pop ends too.
      await t.pump(DsMotion.pop);
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  group('small effects', () {
    testWidgets('the Check now arrow turns while a check runs, then rests',
        (t) async {
      Widget arrow(bool spinning) => host(SpinGlyph(
          spinning: spinning, child: const SizedBox.square(dimension: 15)));
      double turns() => t
          .widget<RotationTransition>(find.descendant(
              of: find.byType(SpinGlyph),
              matching: find.byType(RotationTransition)))
          .turns
          .value;
      await t.pumpWidget(arrow(true));
      await t.pump(DsMotion.spin ~/ 4);
      expect(turns(), greaterThan(0));
      await t.pumpWidget(arrow(false));
      await t.pump(DsMotion.spin);
      await t.pump();
      expect(turns(), 0);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('countdown digits roll, only the ones that change',
        (t) async {
      final style = Ds.resolve(Brightness.dark).text.monoTimer;
      await t.pumpWidget(host(RollingText('4:32', style: style)));
      expect(find.text('4'), findsOneWidget);
      await t.pumpWidget(host(RollingText('4:31', style: style)));
      await t.pump(DsMotion.roll ~/ 2);
      // The 2 leaves while the 1 comes in; 4 and : stay.
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      await t.pump(DsMotion.roll);
      expect(find.text('2'), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets(
        'a wrong word shakes the field once; the field keeps its state and '
        'its keyboard', (t) async {
      final text = TextEditingController();
      final focus = FocusNode();
      addTearDown(text.dispose);
      addTearDown(focus.dispose);
      await t.pumpWidget(host(TypeWordField(
        expected: 'charlie',
        controller: text,
        focusNode: focus,
        placeholder: 'Type word 3',
        mismatchText: 'No match',
        onMatchChanged: (_) {},
      )));
      await t.showKeyboard(find.byType(TextField));
      final before = t.state(find.byType(EditableText));
      double dx() => t
          .widget<Transform>(find
              .ancestor(
                  of: find.byType(TextField), matching: find.byType(Transform))
              .first)
          .transform
          .getTranslation()
          .x;
      expect(dx(), 0);
      await t.enterText(find.byType(TextField), 'wrongword');
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(dx(), isNot(0), reason: 'it shakes');
      expect(identical(t.state(find.byType(EditableText)), before), isTrue);
      expect(t.testTextInput.hasAnyClients, isTrue);
      await t.pump(DsMotion.shake);
      expect(dx(), 0);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('motion off: the countdown is one plain text', (t) async {
      Motion.enabled = false;
      final style = Ds.resolve(Brightness.dark).text.monoTimer;
      await t.pumpWidget(host(RollingText('4:32', style: style)));
      expect(find.text('4:32'), findsOneWidget);
    });
  });

  group('outcome band', () {
    testWidgets('Approved draws its check on, then it stays whole', (t) async {
      Widget band(BandLevel level) => host(SignalBand(
            key: const ValueKey('band'),
            level: level,
            word: 'w',
            reason: 'r',
            semanticLabel: 's',
          ));
      await t.pumpWidget(band(BandLevel.seenBefore));
      await t.pump(const Duration(milliseconds: 500));
      double drawn() =>
          t.widget<SignalTile>(find.byType(SignalTile)).glyphProgress;
      expect(drawn(), 1);
      await t.pumpWidget(band(BandLevel.approved));
      await t.pump(const Duration(milliseconds: 200));
      expect(drawn(), lessThan(1));
      await t.pump(DsMotion.outcome);
      expect(drawn(), 1);
      expect(t.hasRunningAnimations, isFalse);
    });
  });
}
