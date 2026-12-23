// The overlays kit (DESIGN.md §5.19, R7, R8): sheets, action sheets,
// alerts and menus — geometry, token colours, the safe-choice dismissals,
// no default button, one half of the unfolded Duo, RTL, AX text.
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/services/duo_geometry.dart'
    show DuoState, duoDisplayFeatures;
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/theme/ds_overlays.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/overlays.dart';
import 'package:vault_approver/ui/kit/surface.dart';

const phone = Size(402, 874);
const spread = Size(951, 669);

/// The Duo's fold on the spread (x 455–495), as the app reports it.
const fold = DisplayFeature(
  bounds: Rect.fromLTRB(455, 0, 495, 669),
  type: DisplayFeatureType.fold,
  state: DisplayFeatureState.postureFlat,
);

Future<void> pumpApp(
  WidgetTester tester,
  void Function(BuildContext) open, {
  Brightness b = Brightness.dark,
  TextDirection dir = TextDirection.ltr,
  double scale = 1,
  Size size = phone,
  EdgeInsets safe = EdgeInsets.zero,
  List<DisplayFeature> features = const [],
  AdaptiveLayout? layout,
}) async {
  // The view itself (not only the surface), so MediaQuery agrees with the
  // layout: the sub-screen maths reads MediaQuery's size.
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  final pad = FakeViewPadding(
      left: safe.left * 3,
      top: safe.top * 3,
      right: safe.right * 3,
      bottom: safe.bottom * 3);
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(brightness: b, extensions: [Ds.resolve(b)]),
    builder: (context, child) {
      final app = MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          displayFeatures: features,
        ),
        child: Directionality(textDirection: dir, child: child!),
      );
      // The app's frame (Stand / Desk) when the test gives one.
      return layout == null ? app : AdaptiveScope(layout: layout, child: app);
    },
    home: Scaffold(
      body: Builder(
        builder: (context) => Align(
          alignment: Alignment.topLeft,
          child: GestureDetector(
            onTap: () => open(context),
            child: const SizedBox(width: 60, height: 60, child: Text('open')),
          ),
        ),
      ),
    ),
  ));
}

Future<void> openIt(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

DsColors colorsOf(Brightness b) => Ds.resolve(b).colors;

Color? textColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

Color? barrierColor(WidgetTester tester) =>
    tester.widget<ModalBarrier>(find.byType(ModalBarrier).last).color;

void main() {
  group('showDsSheet (§5.19)', () {
    const title = 'Did someone else try to sign in?';

    Widget body(BuildContext context) => DsSheetBody(
          title: title,
          message: 'You denied Chrome · macOS from 203.0.113.42.',
          buttons: [
            // Short labels: the test font draws every glyph 1 em wide.
            DsButton.neutral(
                label: 'Yes',
                glyph: AppGlyph.shieldCheck,
                onPressed: () => Navigator.pop(context, 'yes')),
            DsButton.neutral(
                label: 'No', onPressed: () => Navigator.pop(context, 'no')),
          ],
          footer: 'Swiping down counts as “it was me”.',
        );

    for (final b in Brightness.values) {
      testWidgets('page, r 28 top, grabber, padding 20, scrim ($b)',
          (tester) async {
        final ds = Ds.resolve(b);
        final c = ds.colors;
        await pumpApp(tester, (ctx) => showDsSheet<String>(ctx, builder: body),
            b: b);
        await openIt(tester);
        final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
        expect(sheet.backgroundColor, c.page);
        expect(sheet.elevation, 0);
        expect((sheet.shape! as RoundedRectangleBorder).borderRadius,
            DsRadius.sheetTop);
        expect(barrierColor(tester), c.scrim);

        final rect = tester.getRect(find.byType(BottomSheet));
        expect(rect.width, phone.width); // full width of its area
        final grabber = find.byWidgetPredicate((w) =>
            w is Container &&
            w.constraints == const BoxConstraints.tightFor(width: 36, height: 5));
        expect(grabber, findsOneWidget);
        expect(tester.getRect(grabber).top - rect.top, 6);
        expect(
            (tester.widget<Container>(grabber).decoration! as BoxDecoration)
                .color,
            ds.grabber);
        expect(tester.getRect(find.text(title)).left - rect.left, 20);
        expect(tester.getRect(find.text(title)).top - rect.top, 6 + 5 + 20);
        expect(textColor(tester, title), c.label);
        expect(tester.widget<Text>(find.text(title)).style?.fontSize,
            ds.text.title3.fontSize);
        expect(textColor(tester, 'You denied Chrome · macOS from 203.0.113.42.'),
            c.label2);
        // Buttons: 50 tall, 12 apart, the message 8 under the title.
        final yes = find.ancestor(
            of: find.text('Yes'), matching: find.byType(DsButton));
        final no = find.ancestor(
            of: find.text('No'), matching: find.byType(DsButton));
        expect(tester.getSize(yes).height, 50);
        expect(tester.getRect(no).top - tester.getRect(yes).bottom, 12);
      });
    }

    testWidgets('swipe down is the safe choice: null', (tester) async {
      Future<String?>? result;
      await pumpApp(tester,
          (ctx) => result = showDsSheet<String>(ctx, builder: body));
      await openIt(tester);
      await tester.drag(find.text(title), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('a scrim tap closes it with null; a button returns its value',
        (tester) async {
      Future<String?>? result;
      await pumpApp(tester,
          (ctx) => result = showDsSheet<String>(ctx, builder: body));
      await openIt(tester);
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      expect(await result, isNull);
      await openIt(tester);
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(await result, 'no');
    });

    testWidgets('large detent fills the area to 8 under the top inset',
        (tester) async {
      await pumpApp(
        tester,
        safe: const EdgeInsets.only(top: 62, bottom: 34),
        (ctx) => showDsSheet<void>(ctx,
            large: true,
            builder: (_) => const Column(children: [
                  Text('Secure your account'),
                  Spacer(),
                  Text('Done'),
                ])),
      );
      await openIt(tester);
      final rect = tester.getRect(find.byType(BottomSheet));
      expect(rect.top, 62 + 8);
      expect(rect.bottom, phone.height);
      // Content sits clear of the home indicator (20 + 34).
      expect(phone.height - tester.getRect(find.text('Done')).bottom, 20 + 34);
    });

    testWidgets('unfolded Duo: anchorPoint keeps it in one half (R8)',
        (tester) async {
      await pumpApp(
        tester,
        (ctx) => showDsSheet<void>(ctx,
            anchorPoint: const Offset(951, 0), builder: body),
        size: spread,
        features: const [fold],
      );
      await openIt(tester);
      final rect = tester.getRect(find.byType(BottomSheet));
      expect(rect.left, 495);
      expect(rect.right, 951);
      // Buttons at most 340 wide on a pane ≥ 400.
      final yes = find.ancestor(
          of: find.text('Yes'), matching: find.byType(DsButton));
      expect(tester.getSize(yes).width, 340);
      expect(tester.getRect(yes).left, 495 + 20);
    });

    testWidgets('AX text 2.0: the medium sheet scrolls, no overflow',
        (tester) async {
      await pumpApp(tester, (ctx) => showDsSheet<String>(ctx, builder: body),
          scale: 2);
      await openIt(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(title), findsOneWidget);
    });
  });

  group('showDsActionSheet (§5.19)', () {
    Future<String?> open(BuildContext ctx) => showDsActionSheet<String>(
          ctx,
          // Short copy: the test font draws every glyph 1 em wide.
          title: 'Log out?',
          message: 'Sign in again later.',
          actions: const [
            DsSheetAction('Log out', 'logout',
                destructive: true, semanticsIdentifier: 'logout.confirm'),
          ],
          cancelLabel: 'Cancel',
          cancelIdentifier: 'logout.cancel',
        );

    for (final b in Brightness.values) {
      testWidgets('groups, 56 rows, margins 8, tokens ($b)', (tester) async {
        final ds = Ds.resolve(b);
        final c = ds.colors;
        await pumpApp(tester, open,
            b: b, safe: const EdgeInsets.only(bottom: 34));
        await openIt(tester);
        expect(barrierColor(tester), c.scrim);
        expect(ds.actionSheetFill,
            b == Brightness.dark ? c.control : c.page); // #2C2C2E / #FFFFFF

        final logout = tester.getRect(find.text('Log out'));
        final cancel = tester.getRect(find.text('Cancel'));
        final rows = find.byWidgetPredicate((w) =>
            w is ConstrainedBox && w.constraints.minHeight == 56);
        expect(rows, findsNWidgets(2));
        expect(tester.getSize(rows.first).height, 56);
        final logoutRow = tester.getRect(rows.first);
        final cancelRow = tester.getRect(rows.last);
        expect(logoutRow.left, closeTo(8, 0.01));
        expect(logoutRow.right, closeTo(phone.width - 8, 0.01));
        expect(cancelRow.top - logoutRow.bottom, closeTo(8, 0.01));
        expect(phone.height - cancelRow.bottom, closeTo(8 + 34, 0.01));
        expect(logout.center.dx, closeTo(phone.width / 2, 0.5));
        expect(cancel.center.dx, closeTo(phone.width / 2, 0.5));

        // Group 1: footnote 600 title + footnote message, label2, centred.
        expect(textColor(tester, 'Log out?'), c.label2);
        expect(
            tester
                .widget<Text>(find.text('Log out?'))
                .style
                ?.fontWeight,
            ds.text.footnoteStrong.fontWeight);
        expect(textColor(tester, 'Log out'), c.danger);
        expect(tester.widget<Text>(find.text('Log out')).style?.fontWeight,
            ds.text.headline.fontWeight);
        expect(textColor(tester, 'Cancel'), c.label);
        // Fills of both groups.
        final fills = tester
            .widgetList<ColoredBox>(find.ancestor(
                of: find.text('Cancel'), matching: find.byType(ColoredBox)))
            .map((b) => b.color);
        expect(fills, contains(ds.actionSheetFill));
        final group = tester.widget<ClipRRect>(find
            .ancestor(of: find.text('Log out'), matching: find.byType(ClipRRect))
            .first);
        expect(group.borderRadius, DsRadius.actionGroupAll);
        // Title block 16 padding: 72 tall for two footnote lines + 4.
        expect(
            logoutRow.top -
                tester
                    .getRect(find
                        .ancestor(
                            of: find.text('Log out'),
                            matching: find.byType(ClipRRect))
                        .first)
                    .top,
            closeTo(16 + 18 + 4 + 18 + 16 + 1 / 3, 0.01));
      });
    }

    testWidgets('returns the value; Cancel and the scrim return null',
        (tester) async {
      Future<String?>? result;
      await pumpApp(tester, (ctx) => result = open(ctx));
      await openIt(tester);
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(await result, 'logout');

      await openIt(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isNull);

      await openIt(tester);
      await tester.tapAt(const Offset(200, 100));
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('semantics: rows are buttons with identifiers',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, open);
      await openIt(tester);
      expect(
          tester.getSemantics(find.text('Log out')),
          isSemantics(
              label: 'Log out', identifier: 'logout.confirm', isButton: true));
      expect(
          tester.getSemantics(find.text('Cancel')),
          isSemantics(
              label: 'Cancel', identifier: 'logout.cancel', isButton: true));
      handle.dispose();
    });

    testWidgets('unfolded Duo: inside the anchored half', (tester) async {
      await pumpApp(
        tester,
        (ctx) => showDsActionSheet<int>(ctx,
            title: 'Deny all 3 requests?',
            actions: const [DsSheetAction('Deny all 3', 3, destructive: true)],
            cancelLabel: 'Cancel',
            anchorPoint: const Offset(0, 0)),
        size: spread,
        features: const [fold],
      );
      await openIt(tester);
      final row = tester.getRect(find
          .byWidgetPredicate(
              (w) => w is ConstrainedBox && w.constraints.minHeight == 56)
          .first);
      expect(row.left, closeTo(8, 0.01));
      expect(row.right, closeTo(455 - 8, 0.01));
    });

    testWidgets('AX text 2.0 and RTL: no overflow', (tester) async {
      await pumpApp(tester, open, scale: 2, dir: TextDirection.rtl);
      await openIt(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Log out'), findsOneWidget);
    });
  });

  group('showDsAlert (§5.19)', () {
    // Short labels side by side: the test font draws every glyph 1 em
    // wide ("Cancel" / "Turn off" stack in it; see the AX test).
    Future<bool> open(BuildContext ctx,
            {String cancel = 'Keep', String action = 'Off'}) =>
        showDsAlert(
          ctx,
          title: 'Approve without Face ID?',
          message: 'Anyone holding your unlocked phone could approve sign-ins.',
          cancelLabel: cancel,
          actionLabel: action,
          destructive: true,
          cancelIdentifier: 'alert.cancel',
          actionIdentifier: 'alert.turnOff',
        );

    for (final b in Brightness.values) {
      testWidgets('300 wide, page r 28, padding 20, 48 buttons ($b)',
          (tester) async {
        final ds = Ds.resolve(b);
        final c = ds.colors;
        await pumpApp(tester, open, b: b);
        await openIt(tester);
        expect(barrierColor(tester), c.scrim);
        final card = find
            .ancestor(
                of: find.text('Approve without Face ID?'),
                matching: find.byType(DecoratedBox))
            .first;
        final deco =
            tester.widget<DecoratedBox>(card).decoration as BoxDecoration;
        expect(deco.color, c.page);
        expect(deco.borderRadius, DsRadius.alertAll);
        final rect = tester.getRect(card);
        expect(rect.width, 300);
        expect(rect.center.dx, phone.width / 2);
        final title = tester.getRect(find.text('Approve without Face ID?'));
        expect(title.left - rect.left, 20); // leading-aligned
        expect(title.top - rect.top, 20);
        expect(textColor(tester, 'Approve without Face ID?'), c.label);
        expect(
            textColor(tester,
                'Anyone holding your unlocked phone could approve sign-ins.'),
            c.label2);

        Finder btn(String l) =>
            find.ancestor(of: find.text(l), matching: find.byType(DsButton));
        BoxDecoration fill(String l) => tester
            .widget<DecoratedBox>(find
                .descendant(of: btn(l), matching: find.byType(DecoratedBox))
                .first)
            .decoration as BoxDecoration;
        expect(tester.getSize(btn('Keep')).height, 48);
        expect(tester.getSize(btn('Off')).height, 48);
        expect(tester.getRect(btn('Keep')).right, lessThan(tester.getRect(btn('Off')).left));
        expect(fill('Keep').color, c.control);
        expect(textColor(tester, 'Keep'), c.label);
        // Destructive: danger on page with a 1 px separator edge (R14).
        expect(fill('Off').color, c.page);
        expect(textColor(tester, 'Off'), c.danger);
        final edge = tester
            .widgetList<DecoratedBox>(find.descendant(
                of: btn('Off'), matching: find.byType(DecoratedBox)))
            .map((d) => d.decoration as BoxDecoration)
            .firstWhere((d) => d.border != null);
        expect((edge.border! as Border).top.color, c.separator);
        expect((edge.border! as Border).top.width, 1);
      });
    }

    testWidgets('no default: Return, Space and a scrim tap do nothing',
        (tester) async {
      bool? result;
      await pumpApp(tester, (ctx) => open(ctx).then((v) => result = v));
      await openIt(tester);
      // Nothing inside the alert holds focus.
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<DsButton>(), isNull);
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter,
        LogicalKeyboardKey.space,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Approve without Face ID?'), findsOneWidget);
      expect(result, isNull);

      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await openIt(tester);
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('semantics: header names the route; buttons with ids',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, open);
      await openIt(tester);
      expect(tester.getSemantics(find.text('Approve without Face ID?')),
          isSemantics(isHeader: true, namesRoute: true));
      expect(
          tester.getSemantics(find.text('Off')),
          isSemantics(
              label: 'Off', identifier: 'alert.turnOff', isButton: true));
      handle.dispose();
    });

    testWidgets('RTL: Cancel on the right', (tester) async {
      await pumpApp(tester, open, dir: TextDirection.rtl);
      await openIt(tester);
      expect(tester.getCenter(find.text('Keep')).dx,
          greaterThan(tester.getCenter(find.text('Off')).dx));
    });

    testWidgets('AX text 2.0: buttons stack, nothing overflows',
        (tester) async {
      await pumpApp(
          tester, (ctx) => open(ctx, cancel: 'Cancel', action: 'Turn off'),
          scale: 2);
      await openIt(tester);
      expect(tester.takeException(), isNull);
      final cancel = tester.getRect(find.text('Cancel'));
      final action = tester.getRect(find.text('Turn off'));
      expect(cancel.top, greaterThan(action.bottom)); // Cancel below
    });

    testWidgets('unfolded Duo: centred in the anchored half', (tester) async {
      await pumpApp(
        tester,
        (ctx) => showDsAlert(ctx,
            title: 'Clear history?',
            cancelLabel: 'Keep',
            actionLabel: 'Clear',
            destructive: true,
            anchorPoint: const Offset(951, 0)),
        size: spread,
        features: const [fold],
      );
      await openIt(tester);
      final card = tester.getRect(find
          .ancestor(
              of: find.text('Clear history?'), matching: find.byType(DecoratedBox))
          .first);
      expect(card.left, greaterThanOrEqualTo(495));
      expect(card.center.dx, closeTo((495 + 951) / 2, 0.5));
    });

    // G9: flat, UIKit reports the division as an inactive zero-width line
    // (Apple's kit). What the bridge makes of it still splits the window.
    testWidgets(
        'flat Duo: the zero-width division the bridge reports keeps it in '
        'the anchored half', (tester) async {
      final flat = DuoState.fromMap(const {
        'hinge': 'fullyOpen',
        'window': [951.0, 669.0],
        'division': [
          {'x': 475.5, 'y': 0.0, 'width': 0.0, 'height': 669.0},
        ],
      })!;
      await pumpApp(
        tester,
        (ctx) => showDsAlert(ctx,
            title: 'Clear history?',
            cancelLabel: 'Keep',
            actionLabel: 'Clear',
            destructive: true,
            anchorPoint: const Offset(951, 0)),
        size: spread,
        features: duoDisplayFeatures(flat.geometry, spread),
      );
      await openIt(tester);
      final card = tester.getRect(find
          .ancestor(
              of: find.text('Clear history?'), matching: find.byType(DecoratedBox))
          .first);
      expect(card.left, greaterThanOrEqualTo(495.5));
      expect(card.center.dx, closeTo((495.5 + 951) / 2, 0.5));
    });
  });

  // R8 on Stand / Desk: an overlay opened without an anchor takes the
  // bottom half (the decide zone, where the finger is), not Flutter's
  // fallback (the top sub-screen). An anchor still wins.
  group('Stand / Desk: no anchor, the bottom half', () {
    const size = Size(669, 951);
    const safe = EdgeInsets.only(top: 40, bottom: 20);
    const division = Rect.fromLTRB(0, 455.5, 669, 495.5);
    const horizontal = DisplayFeature(
      bounds: division,
      type: DisplayFeatureType.fold,
      state: DisplayFeatureState.postureHalfOpened,
    );
    for (final hinge in [HingeStatus.flat, HingeStatus.halfOpen]) {
      // The band the app keeps clear: 455.5–495.5 (Stand), 443.5–507.5
      // (Desk).
      final band = hinge == HingeStatus.flat
          ? division
          : const Rect.fromLTRB(0, 443.5, 669, 507.5);
      final name = hinge == HingeStatus.flat ? 'stand' : 'desk';
      Future<void> pump(WidgetTester tester, void Function(BuildContext) open) =>
          pumpApp(tester, open,
              size: size,
              safe: safe,
              features: const [horizontal],
              layout: computeLayout(size, safe,
                  DuoGeometry(fold: division, hinge: hinge)));

      testWidgets('$name: a sheet', (tester) async {
        await pump(
            tester,
            (ctx) => showDsSheet<void>(ctx,
                builder: (_) => const Text('Sheet body')));
        await openIt(tester);
        final rect = tester.getRect(find.byType(BottomSheet));
        expect(rect.top, greaterThanOrEqualTo(band.bottom));
        expect(rect.bottom, size.height);
        expect(tester.getRect(find.text('Sheet body')).top,
            greaterThanOrEqualTo(band.bottom));
      });

      testWidgets('$name: a large sheet keeps off the band', (tester) async {
        await pump(
            tester,
            (ctx) => showDsSheet<void>(ctx,
                large: true,
                builder: (_) => const Column(children: [
                      Text('Secure your account'),
                      Spacer(),
                      Text('Done'),
                    ])));
        await openIt(tester);
        expect(tester.getRect(find.text('Secure your account')).top,
            greaterThanOrEqualTo(band.bottom));
        expect(tester.getRect(find.text('Done')).bottom,
            lessThanOrEqualTo(size.height - safe.bottom));
      });

      testWidgets('$name: an action sheet', (tester) async {
        await pump(
            tester,
            (ctx) => showDsActionSheet<String>(ctx,
                title: 'Log out?',
                actions: const [DsSheetAction('Log out', 'logout')],
                cancelLabel: 'Cancel'));
        await openIt(tester);
        expect(tester.getRect(find.text('Log out?')).top,
            greaterThanOrEqualTo(band.bottom));
        expect(tester.getRect(find.text('Cancel')).bottom,
            lessThanOrEqualTo(size.height - safe.bottom));
      });

      testWidgets('$name: an alert', (tester) async {
        await pump(
            tester,
            (ctx) => showDsAlert(ctx,
                title: 'Turn off?',
                cancelLabel: 'Keep',
                actionLabel: 'Off',
                destructive: true));
        await openIt(tester);
        final card = tester.getRect(find
            .ancestor(
                of: find.text('Turn off?'), matching: find.byType(DecoratedBox))
            .first);
        expect(card.top, greaterThanOrEqualTo(band.bottom));
        expect(card.bottom, lessThanOrEqualTo(size.height - safe.bottom));
      });

      testWidgets('$name: an anchor in the top half still wins',
          (tester) async {
        await pump(
            tester,
            (ctx) => showDsAlert(ctx,
                title: 'Turn off?',
                cancelLabel: 'Keep',
                actionLabel: 'Off',
                anchorPoint: const Offset(334.5, 100)));
        await openIt(tester);
        final card = tester.getRect(find
            .ancestor(
                of: find.text('Turn off?'), matching: find.byType(DecoratedBox))
            .first);
        expect(card.bottom, lessThanOrEqualTo(band.top));
      });
    }

    testWidgets('the spread keeps Flutter\'s choice without an anchor',
        (tester) async {
      const safe = EdgeInsets.only(right: 84, bottom: 20);
      await pumpApp(
        tester,
        (ctx) => showDsAlert(ctx,
            title: 'Turn off?', cancelLabel: 'Keep', actionLabel: 'Off'),
        size: spread,
        safe: safe,
        features: const [fold],
        layout: computeLayout(
            spread,
            safe,
            const DuoGeometry(
                fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
                verticalBarEdge: VerticalBarEdge.trailing,
                hinge: HingeStatus.flat)),
      );
      await openIt(tester);
      final card = tester.getRect(find
          .ancestor(of: find.text('Turn off?'), matching: find.byType(DecoratedBox))
          .first);
      // Left-to-right: the first sub-screen, the left page.
      expect(card.right, lessThanOrEqualTo(455.5));
    });
  });

  group('showDsMenu (§5.19)', () {
    const anchor = Rect.fromLTWH(342, 100, 44, 44); // a trailing ⋯
    Future<String?> open(BuildContext ctx) => showDsMenu<String>(
          ctx,
          anchor: anchor,
          items: const [
            // Short labels: the test font draws every glyph 1 em wide.
            DsMenuItem('All', 'all', checked: true),
            DsMenuItem('Yes', 'approved'),
            DsMenuItem('Clear…', 'clear',
                glyph: AppGlyph.eraser,
                destructive: true,
                semanticsIdentifier: 'history.clear'),
          ],
        );

    testWidgets('glass, rows 44, checkmark on the current item',
        (tester) async {
      final c = colorsOf(Brightness.dark);
      await pumpApp(tester, open);
      await openIt(tester);
      expect(find.byType(Glass), findsOneWidget);
      final rows = find.byWidgetPredicate(
          (w) => w is ConstrainedBox && w.constraints.minHeight == 44);
      expect(rows, findsNWidgets(3));
      for (final r in tester.widgetList(rows)) {
        expect(tester.getSize(find.byWidget(r)).height, 44);
      }
      final check = tester.widgetList<Glyph>(find.byType(Glyph)).toList();
      expect(check.where((g) => g.glyph == AppGlyph.checkmark), hasLength(1));
      expect(check.firstWhere((g) => g.glyph == AppGlyph.checkmark).color,
          c.tint);
      expect(tester.getCenter(find.byType(Glyph).first).dy,
          closeTo(tester.getCenter(find.text('All')).dy, 0.5));
      expect(textColor(tester, 'Clear…'), c.danger);
      // Under the anchor, its trailing edge aligned with the anchor's.
      final menu = tester.getRect(find.byType(Glass));
      expect(menu.top, anchor.bottom + 8);
      expect(menu.right, anchor.right);
      expect(menu.width, 250);
    });

    testWidgets('returns the tapped value; outside tap returns null',
        (tester) async {
      final handle = tester.ensureSemantics();
      Future<String?>? result;
      await pumpApp(tester, (ctx) => result = open(ctx));
      await openIt(tester);
      expect(tester.getSemantics(find.text('All')),
          isSemantics(isButton: true, isSelected: true, label: 'All'));
      expect(tester.getSemantics(find.text('Clear…')),
          isSemantics(isButton: true, identifier: 'history.clear'));
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(await result, 'approved');

      await openIt(tester);
      await tester.tapAt(const Offset(20, 700));
      await tester.pumpAndSettle();
      expect(find.byType(Glass), findsNothing);
      expect(await result, isNull);
      handle.dispose();
    });

    testWidgets('opens above when there is no room below', (tester) async {
      const low = Rect.fromLTWH(16, 800, 44, 44);
      await pumpApp(
          tester,
          (ctx) => showDsMenu<int>(ctx,
              anchor: low,
              items: const [DsMenuItem('One', 1), DsMenuItem('Two', 2)]));
      await openIt(tester);
      final menu = tester.getRect(find.byType(Glass));
      expect(menu.bottom, low.top - 8);
      expect(menu.left, low.left); // leading anchor: leading edges align
    });

    testWidgets('unfolded Duo: stays in the anchor\'s half', (tester) async {
      const nearFold = Rect.fromLTWH(400, 40, 44, 44); // left page, at the seam
      await pumpApp(
        tester,
        (ctx) => showDsMenu<int>(ctx,
            anchor: nearFold,
            items: const [DsMenuItem('One', 1), DsMenuItem('Two', 2)]),
        size: spread,
        features: const [fold],
      );
      await openIt(tester);
      final menu = tester.getRect(find.byType(Glass));
      expect(menu.right, lessThanOrEqualTo(455 - 8));
    });

    testWidgets('AX text 2.0 and RTL: no overflow', (tester) async {
      await pumpApp(tester, open, scale: 2, dir: TextDirection.rtl);
      await openIt(tester);
      expect(tester.takeException(), isNull);
      // RTL: the checkmark leads on the right.
      expect(tester.getCenter(find.byType(Glyph).first).dx,
          greaterThan(tester.getCenter(find.text('All')).dx));
    });
  });
}
