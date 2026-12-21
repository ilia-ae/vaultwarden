import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/theme/ds_nav.dart';
import 'package:vault_approver/ui/kit/faces.dart';
import 'package:vault_approver/ui/kit/signal.dart';

Widget host(Widget child,
        {Brightness b = Brightness.dark,
        TextDirection dir = TextDirection.ltr,
        double scale = 1,
        Size size = const Size(402, 874),
        double? width = 370}) =>
    MaterialApp(
      theme: ThemeData(brightness: b, extensions: [Ds.resolve(b)]),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Directionality(
          textDirection: dir,
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child:
                  width == null ? child : SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    );

/// Sizes the test view (the default is 800×600).
void view(WidgetTester t, Size size) {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// A stand-in inline button (36 tall, 44 hit), as the PIN screens pass in.
Widget inline(String label) => SizedBox(
      height: 36,
      child: Center(widthFactor: 1, child: Text(label)),
    );

void main() {
  final dark = Ds.resolve(Brightness.dark);
  final light = Ds.resolve(Brightness.light);

  group('status face (§5.23)', () {
    testWidgets('tile 48 · 12 · title2 · 4 · subhead · 8 · footnote, leading',
        (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(StatusFace(
        tile: const SignalTile(SignalKind.neutral, size: 48),
        title: 'No sign-in requests',
        subtitle: 'Start “Log in with device” on the other device.',
        footnote: 'Last 7 days · 2 approved',
        action: SizedBox(height: 50, child: Text('Retry', key: UniqueKey())),
      )));
      final face = t.getRect(find.byType(StatusFace));
      final tile = t.getRect(find.byType(SignalTile));
      expect(tile.size, const Size(48, 48));
      expect(tile.topLeft, face.topLeft);
      final title = t.getRect(find.text('No sign-in requests'));
      expect(title.top - tile.bottom, 12);
      expect(title.left, face.left);
      final sub = t.getRect(
          find.text('Start “Log in with device” on the other device.'));
      expect(sub.top - title.bottom, 4);
      expect(sub.width, lessThanOrEqualTo(DsNavSize.faceMeasure));
      final foot = t.getRect(find.text('Last 7 days · 2 approved'));
      expect(foot.top - sub.bottom, 8);
      expect(t.getRect(find.text('Retry')).top - foot.bottom, 24);
      final titleText = t.widget<Text>(find.text('No sign-in requests'));
      expect(titleText.style!.fontSize, 22);
      expect(titleText.style!.fontWeight, FontWeight.w700);
      expect(t.widget<Text>(find.text('Last 7 days · 2 approved')).style!.color,
          dark.colors.label2);
      expect(t.getSemantics(find.text('No sign-in requests')),
          isSemantics(isHeader: true));
      h.dispose();
    });

    testWidgets('RTL: leading = right', (t) async {
      await t.pumpWidget(host(
        const StatusFace(
          tile: GlyphTile(AppGlyph.lock, size: 48),
          title: 'Locked',
        ),
        dir: TextDirection.rtl,
      ));
      final face = t.getRect(find.byType(StatusFace));
      expect(t.getRect(find.byType(GlyphTile)).right, face.right);
    });
  });

  group('app mark (§3.10)', () {
    for (final b in Brightness.values) {
      testWidgets(
          '28 · 40 · 48 · 56: #000 squircle, #2C2C2E edge, blue shield ($b)',
          (t) async {
        await t.pumpWidget(host(
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (final s in DsNavSize.markSizes) AppMark(size: s),
          ]),
          b: b,
          width: null,
        ));
        final marks = find.byType(AppMark);
        for (var i = 0; i < 4; i++) {
          final s = DsNavSize.markSizes[i];
          expect(t.getSize(marks.at(i)), Size(s, s));
          final deco = t
              .widget<DecoratedBox>(find.descendant(
                  of: marks.at(i), matching: find.byType(DecoratedBox)))
              .decoration as ShapeDecoration;
          expect(deco.color, const Color(0xFF000000));
          final shape = deco.shape as RoundedSuperellipseBorder;
          expect(shape.side.color, const Color(0xFF2C2C2E));
          expect(shape.side.width, 1);
          expect(
              shape.borderRadius, BorderRadius.all(Radius.circular(s * 0.225)));
          final g = t.widget<Glyph>(
              find.descendant(of: marks.at(i), matching: find.byType(Glyph)));
          expect(g.glyph, AppGlyph.shieldCheck);
          expect(g.size, closeTo(s * 0.56, 1e-9));
          expect(g.color, const Color(0xFF0A68F0));
          expect(g.strokeWidth, 2);
        }
      });
    }

    testWidgets('decorative unless labelled', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(const AppMark(semanticLabel: 'Vault Approver')));
      expect(find.bySemanticsLabel('Vault Approver'), findsOneWidget);
      h.dispose();
    });
  });

  group('lock veil (§5.25)', () {
    Widget veil(LockSkeleton skeleton) => LockVeil(
          skeleton: skeleton,
          child: const Align(
            alignment: AlignmentDirectional.topStart,
            child: Text('Vault Approver is locked'),
          ),
        );

    testWidgets('blurred data-free skeleton, ground at 88 %, content on top',
        (t) async {
      final h = t.ensureSemantics();
      view(t, const Size(402, 874));
      await t
          .pumpWidget(host(veil(const LockSkeleton.requests()), width: null));
      final blur = t.widget<ImageFiltered>(find.byType(ImageFiltered));
      expect(
          blur.imageFilter.toString(), contains('${DsMotion.veilBlurSigma}'));
      final overlay = t
          .widgetList<ColoredBox>(find.descendant(
              of: find.byType(LockVeil), matching: find.byType(ColoredBox)))
          .where((b) => b.color == dark.veil);
      expect(overlay, hasLength(1));
      expect(dark.veil.a, closeTo(0.88, 0.005));
      expect(t.getSize(find.byType(LockVeil)), const Size(402, 874));
      // No text in the skeleton; only the caller's content is read.
      expect(
          find.descendant(
              of: find.byType(LockSkeleton), matching: find.byType(Text)),
          findsNothing);
      expect(find.bySemanticsLabel('Vault Approver is locked'), findsOneWidget);
      // Control bars r 6, 36 squares r 10 in Requests geometry.
      final blocks = t
          .widgetList<DecoratedBox>(find.descendant(
              of: find.byType(LockSkeleton),
              matching: find.byType(DecoratedBox)))
          .map((d) => d.decoration as BoxDecoration)
          .toList();
      expect(
          blocks.where((d) =>
              d.borderRadius == const BorderRadius.all(Radius.circular(6))),
          isNotEmpty);
      final squares = find
          .descendant(
              of: find.byType(LockSkeleton),
              matching: find.byType(DecoratedBox))
          .evaluate()
          .where(
              (e) => t.getSize(find.byWidget(e.widget)) == const Size(36, 36));
      expect(squares, hasLength(3));
      expect(
          blocks.every((d) =>
              d.color == dark.colors.control || d.color == dark.colors.page),
          isTrue);
      h.dispose();
    });

    testWidgets('the header bars follow the top inset (PH: 62)', (t) async {
      view(t, const Size(402, 874));
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [dark]),
        home: MediaQuery(
          data: const MediaQueryData(
              size: Size(402, 874), padding: EdgeInsets.only(top: 54)),
          child: veil(const LockSkeleton.requests()),
        ),
      ));
      final first = find
          .descendant(
              of: find.byType(LockSkeleton),
              matching: find.byType(DecoratedBox))
          .first;
      expect(t.getRect(first), const Rect.fromLTWH(16, 65, 172, 16));
    });

    testWidgets('spread: left page ground, right page page, halves physical',
        (t) async {
      view(t, const Size(951, 669));
      for (final dir in TextDirection.values) {
        await t.pumpWidget(host(
          SizedBox(
              width: 951, height: 669, child: veil(const LockSkeleton.split())),
          size: const Size(951, 669),
          width: null,
          dir: dir,
        ));
        expect(t.takeException(), isNull);
        final halves = t
            .widgetList<ColoredBox>(find.descendant(
                of: find.byType(LockSkeleton),
                matching: find.byType(ColoredBox)))
            .toList();
        final ground = find
            .byWidget(halves.firstWhere((b) => b.color == dark.colors.ground));
        final page = find
            .byWidget(halves.firstWhere((b) => b.color == dark.colors.page));
        expect(t.getRect(ground).left, 0, reason: '$dir');
        expect(t.getRect(page).left, closeTo(475.5, 0.01), reason: '$dir');
      }
    });

    testWidgets('Light veil and a small window lay out cleanly', (t) async {
      await t.pumpWidget(host(
        SizedBox(
            width: 300,
            height: 300,
            child: veil(const LockSkeleton.requests(top: 12))),
        b: Brightness.light,
        width: null,
      ));
      expect(t.takeException(), isNull);
      final overlay = t
          .widgetList<ColoredBox>(find.descendant(
              of: find.byType(LockVeil), matching: find.byType(ColoredBox)))
          .where((b) => b.color == light.veil);
      expect(overlay, hasLength(1));
    });
  });

  group('PIN result plate (§5.26)', () {
    // The FlutterTest font draws digits 1 em wide (34 pt each): give the
    // plate room so the digits and meta stay on one line as with SF Mono.
    testWidgets('box r 16, padding 16, 127 tall; groups of 4 split by 12',
        (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(host(
          width: 760,
          PinResultPlate(
            caption: 'Result',
            status: const DsChip(ChipKind.success, 'Round-trip OK'),
            digits: '48190273',
            hidden: false,
            actions: [inline('Hide')],
            meta: 'Encode · 8 digits · no copy on purpose',
            digitsSemanticLabel: 'Result 4819 0273',
          )));
      final plate = t.getRect(find.byType(PinResultPlate));
      // Row 1 stays 18 tall; the 22 pt chip overhangs it by 2.
      expect(t.getRect(find.byType(DsChip)).top - plate.top, 14);
      expect(plate.height, 127);
      final box = t.widget<DecoratedBox>(find
          .descendant(
              of: find.byType(PinResultPlate),
              matching: find.byType(DecoratedBox))
          .first);
      expect((box.decoration as BoxDecoration).color, dark.colors.page);
      expect((box.decoration as BoxDecoration).borderRadius,
          const BorderRadius.all(Radius.circular(16)));
      expect(find.text('RESULT'), findsOneWidget);
      expect(t.getRect(find.text('RESULT')).topLeft - plate.topLeft,
          const Offset(16, 16));
      final g1 = t.getRect(find.text('4819'));
      final g2 = t.getRect(find.text('0273'));
      expect(g2.left - g1.right, 12);
      expect(g1.top - plate.top, 42);
      expect(g1.height, 41);
      expect(t.widget<Text>(find.text('4819')).style!.fontSize, 34);
      expect(t.widget<Text>(find.text('4819')).style!.color, dark.colors.label);
      expect(t.getRect(find.text('Hide')).right, plate.right - 16);
      expect(
          t.getRect(find.text('Encode · 8 digits · no copy on purpose')).top -
              plate.top,
          91);
      expect(find.bySemanticsLabel('Result 4819 0273'), findsOneWidget);
      h.dispose();
    });

    testWidgets('hidden: "•••• ••••" in label2 (R11)', (t) async {
      await t.pumpWidget(host(PinResultPlate(
        caption: 'PIN · 8 digits',
        status: const DsChip(ChipKind.seenBefore, 'Hidden'),
        digits: '4819 0273',
        actions: [inline('Show'), inline('Copy')],
        digitsSemanticLabel: 'PIN hidden',
      )));
      expect(find.text('4819'), findsNothing);
      expect(find.text('••••'), findsNWidgets(2));
      expect(t.widget<Text>(find.text('••••').first).style!.color,
          dark.colors.label2);
      expect(find.text('PIN · 8 DIGITS'), findsOneWidget);
      expect(pinGroups('123456', hidden: true), ['••••', '••']);
      expect(pinGroups('12 34 56 78'), ['1234', '5678']);
    });

    testWidgets('empty state', (t) async {
      await t.pumpWidget(host(const PinResultPlate(
        caption: 'Result',
        emptyText: 'Enter a base PIN and a vector',
      )));
      final text = t.widget<Text>(find.text('Enter a base PIN and a vector'));
      expect(text.style!.color, dark.colors.label2);
      expect(text.style!.fontSize, 17);
    });

    testWidgets('ruled (spread page): no box, 40/48 digits', (t) async {
      await t.pumpWidget(host(
        PinResultPlate(
          caption: 'Result',
          digits: '48190273',
          hidden: false,
          ruled: true,
          actions: [inline('Hide')],
          meta: 'Encode · 8 digits',
        ),
        width: 560,
      ));
      expect(
          find.descendant(
              of: find.byType(PinResultPlate),
              matching: find.byType(DecoratedBox)),
          findsNothing);
      expect(t.widget<Text>(find.text('4819')).style!.fontSize, 40);
      expect(t.getSize(find.text('4819')).height, 48);
      final plate = t.getRect(find.byType(PinResultPlate));
      expect(t.getRect(find.text('RESULT')).topLeft, plate.topLeft);
    });

    testWidgets('digits stay LTR in RTL; the block sits at the start',
        (t) async {
      await t.pumpWidget(host(
        PinResultPlate(
          caption: 'Result',
          digits: '48190273',
          hidden: false,
          actions: [inline('Hide')],
        ),
        dir: TextDirection.rtl,
        width: 560,
      ));
      final g1 = t.getRect(find.text('4819'));
      final g2 = t.getRect(find.text('0273'));
      expect(g1.left, lessThan(g2.left));
      final plate = t.getRect(find.byType(PinResultPlate));
      expect(g2.right, closeTo(plate.right - 16, 0.01));
      expect(t.getRect(find.text('Hide')).left, plate.left + 16);
    });

    testWidgets('text scale 2.0 and Light: no overflow', (t) async {
      await t.pumpWidget(host(
        SingleChildScrollView(
          child: Column(children: [
            PinResultPlate(
              caption: 'Result',
              status: const DsChip(ChipKind.success, 'Round-trip OK'),
              digits: '48190273',
              hidden: false,
              actions: [inline('Hide'), inline('Copy')],
              meta: 'Encode · 8 digits · no copy on purpose',
            ),
            const StatusFace(
              tile: SignalTile(SignalKind.pace, size: 48),
              title: 'Choose a request on the left',
              subtitle: '3 waiting · only one can be yours.',
            ),
          ]),
        ),
        scale: 2,
        b: Brightness.light,
        width: 343,
      ));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(PinResultPlate)).height, greaterThan(127));
      expect(
          t.widget<Text>(find.text('4819')).style!.color, light.colors.label);
    });
  });
}
