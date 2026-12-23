import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/signal.dart';

Widget host(Widget child,
        {Brightness b = Brightness.dark,
        TextDirection dir = TextDirection.ltr,
        double scale = 1,
        double width = 343}) =>
    MaterialApp(
      theme: ThemeData(brightness: b, extensions: [Ds.resolve(b)]),
      home: MediaQuery(
        data: MediaQueryData(
            size: const Size(402, 874), textScaler: TextScaler.linear(scale)),
        child: Directionality(
          textDirection: dir,
          child: Scaffold(
            body: Center(child: SizedBox(width: width, child: child)),
          ),
        ),
      ),
    );

const words = ['lantern', 'tundra', 'unwrapped', 'quartz', 'meadow'];

String wl(int n, String w) => 'Word $n, $w';

void main() {
  group('phrase wells (§5.5)', () {
    test('auto-fit picks the frame sizes of the table', () {
      expect(fitPhraseSize(167.5, maxSize: 22), 22); // cover
      expect(fitPhraseSize(166, maxSize: 22), 22); // spread page
      expect(fitPhraseSize(181, maxSize: 24), 24); // iPhone
      expect(fitPhraseSize(201, maxSize: 28), 28); // Stand
      expect(fitPhraseSize(201, maxSize: 30, desk: true), 30); // Desk
      expect(fitPhraseSize(150, maxSize: 24), 22); // narrow → floor
      expect(wellHeightFor(22), 48);
      expect(wellHeightFor(24), 52);
      expect(wellHeightFor(28), 56);
      expect(wellHeightFor(30), 60);
      expect(wellHeightFor(24, typing: true), 40);
    });

    // §13 A11: one plate, the words in balanced centred lines.
    testWidgets('compact plate: 2 + 2 + 1, every line centred', (t) async {
      await t.pumpWidget(host(
          const PhraseWells(words: words, maskedHint: 'other screen', wordLabel: wl),
          width: 343));
      Rect r(int k) => t.getRect(find.byKey(ValueKey('fingerprint_tile_$k')));
      expect(r(0).top, r(1).top);
      expect(r(2).top, r(3).top);
      expect(r(2).top, greaterThan(r(0).bottom));
      expect(r(4).top, greaterThan(r(2).bottom));
      // Centred on the plate.
      final mid = t.getRect(find.byType(PhraseWells)).center.dx;
      expect((r(0).left + r(1).right) / 2, closeTo(mid, 1));
      expect(r(4).center.dx, closeTo(mid, 1));
      // Every word as tall as the others (R3: none stands out).
      for (var k = 1; k < 5; k++) {
        expect(r(k).height, closeTo(r(0).height, 0.01), reason: 'word $k');
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('the masked word\'s capsule says nothing of its length',
        (t) async {
      double maskedWidth() =>
          t.getSize(find.byKey(const ValueKey('masked_hidden'))).width;
      await t.pumpWidget(host(const PhraseWells(
          words: words, maskedIndex: 2, maskedHint: 'other screen', wordLabel: wl)));
      final long = maskedWidth();
      await t.pumpWidget(host(const PhraseWells(
          words: ['lantern', 'tundra', 'ox', 'quartz', 'meadow'],
          maskedIndex: 2,
          maskedHint: 'other screen',
          wordLabel: wl)));
      expect(maskedWidth(), long);
    });

    testWidgets('the phrase stays LTR in Arabic (R3)', (t) async {
      await t.pumpWidget(host(
          const PhraseWells(words: words, maskedHint: 'x', wordLabel: wl),
          dir: TextDirection.rtl));
      final w0 = t.getRect(find.byKey(const ValueKey('fingerprint_tile_0')));
      final w1 = t.getRect(find.byKey(const ValueKey('fingerprint_tile_1')));
      expect(w0.left, lessThan(w1.left));
    });

    testWidgets('masked well hides the word and says why', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(PhraseWells(
        words: words,
        maskedIndex: 2,
        maskedHint: 'other screen',
        wordLabel: wl,
        maskedSemantics: (n) => 'Word $n, hidden',
      )));
      expect(find.text('unwrapped'), findsNothing);
      expect(find.text('?'), findsOneWidget);
      expect(find.bySemanticsLabel('Word 3, hidden'), findsOneWidget);
      expect(find.bySemanticsLabel('Word 1, lantern'), findsOneWidget);
      h.dispose();
    });

    testWidgets('3 + 2 on Stand, one column at AX sizes', (t) async {
      await t.pumpWidget(host(
          const PhraseWells(
              words: words, grid: WellGrid.stand, maxSize: 28, maskedHint: 'x', wordLabel: wl),
          width: 621));
      Rect r(int k) => t.getRect(find.byKey(ValueKey('fingerprint_tile_$k')));
      expect(r(0).top, r(2).top);
      expect(r(3).top, greaterThan(r(2).bottom));
      expect(r(3).top, r(4).top);

      await t.pumpWidget(host(
          const PhraseWells(words: words, maskedHint: 'x', wordLabel: wl),
          scale: 2.4));
      final c0 = t.getRect(find.byKey(const ValueKey('fingerprint_tile_0')));
      final c1 = t.getRect(find.byKey(const ValueKey('fingerprint_tile_1')));
      expect(c1.top, greaterThan(c0.top));
      expect(t.takeException(), isNull);
    });
  });

  group('type-word field (§5.6)', () {
    testWidgets('matches trimmed and case-insensitive; mismatch after 9 chars or Done',
        (t) async {
      final ctl = TextEditingController();
      final focus = FocusNode();
      final matches = <bool>[];
      await t.pumpWidget(host(TypeWordField(
        expected: 'unwrapped',
        controller: ctl,
        focusNode: focus,
        placeholder: 'Type word 3 from the other screen',
        mismatchText: "Doesn't match word 3.",
        onMatchChanged: matches.add,
      )));
      await t.enterText(find.byType(TextField), 'unwrapp');
      await t.pump();
      expect(find.text("Doesn't match word 3."), findsNothing);
      await t.enterText(find.byType(TextField), 'unwrapper');
      await t.pump();
      expect(find.text("Doesn't match word 3."), findsOneWidget);
      await t.enterText(find.byType(TextField), '  UnWrapped ');
      await t.pump();
      expect(matches.last, isTrue);
      expect(find.text("Doesn't match word 3."), findsNothing);
      await t.enterText(find.byType(TextField), 'wrong');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(matches.last, isFalse);
      expect(find.text("Doesn't match word 3."), findsOneWidget);
    });
  });

  group('decision dock (§5.8)', () {
    const copy = DockCopy(
      hint: 'Approve only if you started this sign-in',
      deny: 'Deny',
      approve: 'Approve',
      approveA11y: 'Approve with Touch ID',
      touchIdPending: 'Touch ID…',
      approving: 'Approving…',
      tryAgain: 'Try again',
      offWhileShared: 'Off while shared',
      backToRequests: 'Back to requests',
    );

    Future<(int, int)> tapBoth(WidgetTester t, DockState s,
        {TextDirection dir = TextDirection.ltr}) async {
      var a = 0, d = 0;
      await t.pumpWidget(host(
          DecisionDock(
            state: s,
            copy: copy,
            onDeny: () => d++,
            onApprove: () => a++,
            onBack: () {},
          ),
          dir: dir));
      await t.tap(find.bySemanticsIdentifier('btn_deny'), warnIfMissed: false);
      final approve = find.bySemanticsIdentifier('btn_approve');
      if (approve.evaluate().isNotEmpty) {
        await t.tap(approve, warnIfMissed: false);
      }
      await t.pump();
      return (a, d);
    }

    testWidgets('Approve fires only when ready / failed / biometric failed', (t) async {
      final h = t.ensureSemantics();
      for (final s in DockState.values) {
        if (s == DockState.outcome) continue;
        final (a, d) = await tapBoth(t, s);
        final approveLive = s == DockState.ready ||
            s == DockState.failed ||
            s == DockState.biometricFailed;
        expect(a, approveLive ? 1 : 0, reason: '$s approve');
        expect(d, s == DockState.approving ? 0 : 1, reason: '$s deny');
      }
      h.dispose();
    });

    testWidgets('captured: a note, not a button, with the pipeline id', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(DecisionDock(
          state: DockState.captured, copy: copy, onDeny: () {}, onApprove: () {})));
      expect(find.bySemanticsIdentifier('text_approve_blocked_capture'), findsOneWidget);
      expect(find.bySemanticsIdentifier('btn_approve'), findsNothing);
      expect(find.text('Off while shared'), findsOneWidget);
      h.dispose();
    });

    testWidgets('Deny leads, Approve trails; mirrored in RTL (R2)', (t) async {
      for (final dir in TextDirection.values) {
        await t.pumpWidget(host(
            DecisionDock(state: DockState.ready, copy: copy, onDeny: () {}, onApprove: () {}),
            dir: dir));
        final deny = t.getRect(find.text('Deny'));
        final approve = t.getRect(find.text('Approve'));
        if (dir == TextDirection.ltr) {
          expect(deny.left, lessThan(approve.left));
        } else {
          expect(deny.left, greaterThan(approve.left));
        }
      }
    });

    testWidgets('buttons are 50 tall with a 12 gap; AX stacks them', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(DecisionDock(
          state: DockState.ready, copy: copy, onDeny: () {}, onApprove: () {})));
      final deny = t.getRect(find.bySemanticsIdentifier('btn_deny'));
      final approve = t.getRect(find.bySemanticsIdentifier('btn_approve'));
      expect(deny.height, 50);
      expect(approve.left - deny.right, closeTo(12, 0.01));
      await t.pumpWidget(host(
          DecisionDock(state: DockState.ready, copy: copy, onDeny: () {}, onApprove: () {}),
          scale: 2.4));
      final d2 = t.getRect(find.bySemanticsIdentifier('btn_deny'));
      final a2 = t.getRect(find.bySemanticsIdentifier('btn_approve'));
      expect(a2.top, greaterThan(d2.bottom));
      h.dispose();
    });

    testWidgets('outcome shows only Back to requests', (t) async {
      var back = 0;
      await t.pumpWidget(host(DecisionDock(
          state: DockState.outcome,
          copy: copy,
          onDeny: () {},
          onApprove: () {},
          onBack: () => back++)));
      expect(find.text('Deny'), findsNothing);
      await t.tap(find.text('Back to requests'));
      expect(back, 1);
    });
  });

  group('signal band (§5.1)', () {
    testWidgets('one VoiceOver element; outcome bands carry no timer', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(const SignalBand(
        level: BandLevel.newIp,
        word: 'New IP',
        reason: 'First sign-in from this IP',
        left: Duration(minutes: 4, seconds: 32),
        semanticLabel: 'Caution. New IP. First sign-in from this IP. 4 minutes 32 seconds left.',
      )));
      expect(find.bySemanticsLabel(RegExp('^Caution. New IP')), findsOneWidget);
      expect(find.text('4:32'), findsOneWidget);
      await t.pumpWidget(host(const SignalBand(
          level: BandLevel.approved,
          word: 'Approved',
          reason: 'The other device is signing in.',
          semanticLabel: 'Approved.')));
      expect(find.byType(TimerCapsule), findsNothing);
      h.dispose();
    });

    testWidgets('band heights: 64, compact 44, Stand 56', (t) async {
      for (final (compact, stand, h) in [(false, false, 64.0), (true, false, 44.0), (false, true, 56.0)]) {
        await t.pumpWidget(host(SignalBand(
          level: BandLevel.seenBefore,
          word: 'Seen',
          reason: 'Six', // the test font is 1 em per glyph
          left: const Duration(minutes: 3, seconds: 5),
          semanticLabel: 'x',
          compact: compact,
          stand: stand,
        )));
        expect(t.getSize(find.byType(SignalBand)).height, h);
      }
    });

    test('clock format', () {
      expect(formatClock(const Duration(minutes: 4, seconds: 32)), '4:32');
      expect(formatClock(const Duration(seconds: 48)), '0:48');
      expect(formatClock(const Duration(seconds: -3)), '0:00');
    });
  });
}
