// The controls kit (DESIGN.md §5.16–§5.18, §13 A3): sizes, token colours
// in Dark and Light, press / disabled / busy, semantics, RTL, AX text.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/theme/ds_overlays.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/surface.dart';

Widget host(
  Widget child, {
  Brightness b = Brightness.dark,
  TextDirection dir = TextDirection.ltr,
  double scale = 1,
  double width = 343,
  bool reduceMotion = false,
}) =>
    MaterialApp(
      theme: ThemeData(brightness: b, extensions: [Ds.resolve(b)]),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: const Size(402, 874),
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduceMotion,
          ),
          child: Directionality(
            textDirection: dir,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [child]),
                ),
              ),
            ),
          ),
        ),
      ),
    );

DsColors colorsOf(Brightness b) => Ds.resolve(b).colors;

/// The fill Pressable paints under [of] (its first DecoratedBox).
BoxDecoration fillOf(WidgetTester tester, Finder of) => tester
    .widget<DecoratedBox>(find
        .descendant(of: of, matching: find.byType(DecoratedBox))
        .first)
    .decoration as BoxDecoration;

Color? textColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

void main() {
  group('DsButton (§5.18)', () {
    for (final b in Brightness.values) {
      testWidgets('kinds use their tokens ($b)', (tester) async {
        final c = colorsOf(b);
        await tester.pumpWidget(host(
          Column(children: [
            DsButton.approve(
                label: 'Approve', glyph: AppGlyph.faceid, onPressed: () {}),
            DsButton.primary(label: 'Continue', onPressed: () {}),
            DsButton.neutral(label: 'Deny', onPressed: () {}),
            Wrap(children: [
              DsButton.inline(label: 'Show', glyph: AppGlyph.eye, onPressed: () {}),
              DsButton.inline(
                  label: 'Deny all',
                  destructive: true,
                  onBanner: true,
                  onPressed: () {}),
              DsButton.inline(
                  label: 'Remove', destructive: true, onPressed: () {}),
            ]),
            DsButton.text(label: 'Check now', onPressed: () {}),
            DsButton.text(label: 'Log out', destructive: true, onPressed: () {}),
          ]),
          b: b,
        ));
        Finder btn(String l) =>
            find.ancestor(of: find.text(l), matching: find.byType(DsButton));

        expect(fillOf(tester, btn('Approve')).color, c.approve);
        expect(textColor(tester, 'Approve'), c.onApprove);
        expect(fillOf(tester, btn('Continue')).color, c.approve);
        expect(fillOf(tester, btn('Deny')).color, c.control);
        expect(textColor(tester, 'Deny'), c.label);
        expect(fillOf(tester, btn('Show')).color, c.control);
        expect(textColor(tester, 'Show'), c.label);
        // R14: destructive inline buttons sit on page, never on control.
        expect(fillOf(tester, btn('Deny all')).color, c.page);
        expect(textColor(tester, 'Deny all'), c.danger);
        expect(fillOf(tester, btn('Remove')).color, c.page);
        expect(textColor(tester, 'Check now'), c.tint);
        expect(textColor(tester, 'Log out'), c.danger);
        // Glyph 20 on the 50 capsule, 17 on inline.
        final glyphs = tester.widgetList<Glyph>(find.byType(Glyph)).toList();
        expect(glyphs.firstWhere((g) => g.glyph == AppGlyph.faceid).size, 20);
        expect(glyphs.firstWhere((g) => g.glyph == AppGlyph.eye).size, 17);
        // Approve label is white headline.
        final ds = Ds.resolve(b);
        expect(tester.widget<Text>(find.text('Approve')).style?.fontSize,
            ds.text.headline.fontSize);
        expect(tester.widget<Text>(find.text('Show')).style?.fontWeight,
            ds.text.subheadStrong.fontWeight);
      });
    }

    testWidgets('sizes: 50 capsules, 36 inline, text hit ≥ 44', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(Column(children: [
        DsButton.approve(label: 'Approve', onPressed: () {}),
        const SizedBox(height: 40),
        Row(children: [
          DsButton.inline(label: 'Copy', onPressed: () {}),
        ]),
        const SizedBox(height: 40),
        Row(children: [
          DsButton.text(label: 'Check now', onPressed: () => taps++),
        ]),
        const SizedBox(height: 40),
      ])));
      Size sizeOf(String l) => tester.getSize(find
          .descendant(
              of: find.ancestor(
                  of: find.text(l), matching: find.byType(DsButton)),
              matching: find.byType(DecoratedBox))
          .first);
      expect(sizeOf('Approve').height, 50);
      expect(sizeOf('Approve').width, 343); // expands by default
      expect(sizeOf('Copy').height, 36);
      final r = fillOf(tester,
              find.ancestor(of: find.text('Approve'), matching: find.byType(DsButton)))
          .borderRadius! as BorderRadius;
      expect(r.topLeft.x, 25); // capsule

      // Text button: 20 tall visual, 44 hit.
      final text = tester.getRect(find.text('Check now'));
      expect(text.height, lessThan(44));
      await tester.tapAt(text.center.translate(0, 20));
      expect(taps, 1);
      await tester.tapAt(text.center.translate(0, 24));
      expect(taps, 1);
    });

    testWidgets('maxWidth caps a primary at 340', (tester) async {
      await tester.pumpWidget(host(
        DsButton.primary(
            label: 'Sign in',
            maxWidth: DsButton.primaryMaxWidth,
            onPressed: () {}),
        width: 460,
      ));
      final box = find
          .descendant(of: find.byType(DsButton), matching: find.byType(DecoratedBox))
          .first;
      expect(tester.getSize(box).width, 340);
    });

    testWidgets('pressed: scale 0.97 + approvePressed / controlPressed',
        (tester) async {
      final c = colorsOf(Brightness.dark);
      await tester.pumpWidget(host(Column(children: [
        DsButton.approve(label: 'Approve', onPressed: () {}),
        const SizedBox(height: 12),
        DsButton.neutral(label: 'Deny', onPressed: () {}),
      ])));
      for (final (label, pressed) in [
        ('Approve', c.approvePressed),
        ('Deny', c.controlPressed),
      ]) {
        final btn = find.ancestor(
            of: find.text(label), matching: find.byType(DsButton));
        final g = await tester.startGesture(tester.getCenter(btn));
        await tester.pump();
        expect(fillOf(tester, btn).color, pressed, reason: label);
        expect(
            tester
                .widget<AnimatedScale>(find.descendant(
                    of: btn, matching: find.byType(AnimatedScale)))
                .scale,
            0.97);
        await g.up();
        await tester.pump();
      }
    });

    testWidgets('disabled: locked approve look, faded neutral, no taps',
        (tester) async {
      final c = colorsOf(Brightness.dark);
      await tester.pumpWidget(host(const Column(children: [
        DsButton.approve(
            label: 'Approve', glyph: AppGlyph.faceid, onPressed: null),
        SizedBox(height: 12),
        DsButton.neutral(label: 'Deny', onPressed: null),
      ])));
      final approve = find.ancestor(
          of: find.text('Approve'), matching: find.byType(DsButton));
      // The dock's "locked" state: control fill, label2, no glyph.
      expect(fillOf(tester, approve).color, c.control);
      expect(textColor(tester, 'Approve'), c.label2);
      expect(find.byType(Glyph), findsNothing);
      final deny =
          find.ancestor(of: find.text('Deny'), matching: find.byType(DsButton));
      expect(
          tester
              .widget<Opacity>(
                  find.descendant(of: deny, matching: find.byType(Opacity)))
              .opacity,
          Ds.disabledOpacity);
      expect(
          tester.getSemantics(approve),
          isSemantics(
              isButton: true, hasEnabledState: true, isEnabled: false));
    });

    testWidgets('busy: spinner 20 + busy label, taps ignored', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(DsButton.approve(
        label: 'Approve',
        busyLabel: 'Approving…',
        glyph: AppGlyph.faceid,
        busy: true,
        onPressed: () => taps++,
      )));
      expect(find.text('Approving…'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.byType(Glyph), findsNothing);
      expect(tester.getSize(find.byType(DsSpinner)), const Size(20, 20));
      await tester.tap(find.byType(DsButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 0);
      final c = colorsOf(Brightness.dark);
      expect(fillOf(tester, find.byType(DsButton)).color, c.approve);
    });

    testWidgets('semantics: one button node with label and identifier',
        (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(host(DsButton.approve(
        label: 'Approve',
        glyph: AppGlyph.faceid,
        semanticsIdentifier: 'verify.approve',
        onPressed: () => taps++,
      )));
      final node = tester.getSemantics(find.byType(DsButton));
      expect(
          node,
          isSemantics(
            label: 'Approve',
            identifier: 'verify.approve',
            isButton: true,
            isEnabled: true,
            hasTapAction: true,
          ));
      tester.semantics.tap(find.semantics
          .byPredicate((n) => n.identifier == 'verify.approve'));
      expect(taps, 1);
      handle.dispose();
    });
  });

  group('GlassCircle', () {
    testWidgets('44 (40 in the Stand bar), glyph label, label + hit ≥ 44',
        (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(host(Column(children: [
        Row(children: [
          GlassCircle(
              glyph: AppGlyph.chevronBackward,
              semanticLabel: 'Back',
              onPressed: () {}),
        ]),
        const SizedBox(height: 40),
        Row(children: [
          GlassCircle(
              glyph: AppGlyph.ellipsis,
              semanticLabel: 'More',
              size: DsSize.glassCircleStand,
              semanticsIdentifier: 'history.more',
              onPressed: () => taps++),
        ]),
        const SizedBox(height: 40),
      ])));
      final back = find.byType(Glass).first;
      final more = find.byType(Glass).last;
      expect(tester.getSize(back), const Size.square(44));
      expect(tester.getSize(more), const Size.square(40));
      expect(tester.widget<Glyph>(find.byType(Glyph).first).color,
          colorsOf(Brightness.dark).label);
      // A 40 circle still answers 44: 21 from its centre.
      await tester.tapAt(tester.getCenter(more).translate(0, 21));
      expect(taps, 1);
      expect(
          tester.getSemantics(find.byType(GlassCircle).last),
          isSemantics(
              label: 'More', identifier: 'history.more', isButton: true));
      handle.dispose();
    });
  });

  group('DsSegmented (§5.17)', () {
    // Short labels: the test font draws every glyph 1 em wide.
    const segs = [
      DsSegment('all', 'All'),
      DsSegment('approved', 'Yes'),
      DsSegment('denied', 'No'),
      DsSegment('expired', 'Old'),
    ];

    Finder segBox(int i) => find
        .descendant(
            of: find.byType(DsSegmented<String>),
            matching: find.byType(DecoratedBox))
        .at(i);

    for (final b in Brightness.values) {
      testWidgets('32 track control, page thumb, label colours ($b)',
          (tester) async {
        final ds = Ds.resolve(b);
        final c = ds.colors;
        await tester.pumpWidget(host(
          DsSegmented<String>(
              segments: segs, selected: 'all', onChanged: (_) {}),
          b: b,
        ));
        // Laid out 44 (hit area), the track drawn 32 in the middle.
        expect(tester.getSize(find.byType(DsSegmented<String>)).height, 44);
        expect(tester.getSize(segBox(0)).height, 32);
        final track = tester.widget<DecoratedBox>(segBox(0)).decoration
            as BoxDecoration;
        final thumb = tester.widget<DecoratedBox>(segBox(1)).decoration
            as BoxDecoration;
        expect(track.color, c.control);
        expect(track.borderRadius, DsRadius.capsule(32));
        expect(thumb.color, c.page);
        expect(thumb.boxShadow, ds.segmentedThumbShadow);
        expect(textColor(tester, 'All'), c.label);
        expect(textColor(tester, 'Yes'), c.label2);
        expect(tester.widget<Text>(find.text('All')).style?.fontWeight,
            ds.text.footnoteStrong.fontWeight);
        expect(tester.widget<Text>(find.text('All')).style?.fontSize,
            ds.text.footnote.fontSize);
      });
    }

    testWidgets('equal segments, thumb inset 2, tap + haptic + 44 hit',
        (tester) async {
      final haptics = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        haptics.add(call);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      var selected = 'all';
      await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, set) => DsSegmented<String>(
          segments: segs,
          selected: selected,
          onChanged: (v) => set(() => selected = v),
        ),
      )));
      final track = tester.getRect(segBox(0));
      final thumb = tester.getRect(segBox(1));
      expect(thumb.left - track.left, 2);
      expect(thumb.top - track.top, 2);
      expect(thumb.height, 28);
      expect(thumb.width, closeTo((343 - 4) / 4, 0.01));

      // 5 above the 32 track still hits "No" (44 tall hit area).
      final no = tester.getCenter(find.text('No'));
      await tester.tapAt(Offset(no.dx, track.top - 5));
      await tester.pumpAndSettle();
      expect(selected, 'denied');
      expect(
          haptics.where((c) =>
              c.method == 'HapticFeedback.vibrate' &&
              c.arguments == 'HapticFeedbackType.selectionClick'),
          hasLength(1));
      final moved = tester.getRect(segBox(1));
      expect(moved.left - track.left, closeTo(2 + 2 * (343 - 4) / 4, 0.01));
      // Tapping the selected one again: no change, no haptic.
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(haptics.where((c) => c.method == 'HapticFeedback.vibrate'),
          hasLength(1));
    });

    testWidgets('semantics: selectable buttons, one selected', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(DsSegmented<String>(
          segments: segs, selected: 'approved', onChanged: (_) {})));
      expect(
          tester.getSemantics(find.text('Yes')),
          isSemantics(
              label: 'Yes',
              isButton: true,
              isSelected: true,
              hasSelectedState: true,
              isInMutuallyExclusiveGroup: true));
      expect(tester.getSemantics(find.text('All')),
          isSemantics(label: 'All', isButton: true, isSelected: false));
      handle.dispose();
    });

    testWidgets('RTL: the first segment is on the right', (tester) async {
      await tester.pumpWidget(host(
          DsSegmented<String>(
              segments: segs, selected: 'all', onChanged: (_) {}),
          dir: TextDirection.rtl));
      final track = tester.getRect(find.byType(DsSegmented<String>));
      expect(tester.getCenter(find.text('All')).dx, greaterThan(track.center.dx));
      final thumb = tester.getRect(segBox(1));
      expect(tester.getRect(segBox(0)).right - thumb.right, 2);
    });
  });

  group('DsSwitch (§5.16)', () {
    for (final b in Brightness.values) {
      testWidgets('51×31, switchOn / control, white thumb 27 ($b)',
          (tester) async {
        final c = colorsOf(b);
        var on = true;
        await tester.pumpWidget(host(
          Row(children: [
            StatefulBuilder(
              builder: (context, set) => DsSwitch(
                value: on,
                semanticLabel: 'Live Activity',
                onChanged: (v) => set(() => on = v),
              ),
            ),
          ]),
          b: b,
        ));
        final track = find.descendant(
            of: find.byType(DsSwitch), matching: find.byType(AnimatedContainer));
        expect(tester.getSize(track), const Size(51, 31));
        BoxDecoration deco() =>
            tester.widget<AnimatedContainer>(track).decoration! as BoxDecoration;
        expect(deco().color, c.switchOn);
        final thumbBox = find.descendant(
            of: find.byType(AnimatedAlign), matching: find.byType(Container));
        expect(tester.getSize(thumbBox), const Size.square(27));
        expect(
            (tester.widget<Container>(thumbBox).decoration! as BoxDecoration)
                .color,
            c.switchThumb);
        // On: thumb at the trailing end.
        expect(tester.getRect(thumbBox).right, tester.getRect(track).right - 2);
        await tester.tap(find.byType(DsSwitch));
        await tester.pumpAndSettle();
        expect(on, isFalse);
        expect(deco().color, c.control);
        expect(tester.getRect(thumbBox).left, tester.getRect(track).left + 2);
      });
    }

    testWidgets('RTL mirrors the thumb; hit area 44; toggled semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      var on = true;
      await tester.pumpWidget(host(
        Row(children: [
          StatefulBuilder(
            builder: (context, set) => DsSwitch(
              value: on,
              semanticLabel: 'Live Activity',
              semanticsIdentifier: 'settings.live',
              onChanged: (v) => set(() => on = v),
            ),
          ),
        ]),
        dir: TextDirection.rtl,
      ));
      final track = find.descendant(
          of: find.byType(DsSwitch), matching: find.byType(AnimatedContainer));
      final thumbBox = find.descendant(
          of: find.byType(AnimatedAlign), matching: find.byType(Container));
      expect(tester.getRect(thumbBox).left, tester.getRect(track).left + 2);
      expect(
          tester.getSemantics(find.byType(DsSwitch)),
          isSemantics(
              label: 'Live Activity',
              identifier: 'settings.live',
              hasToggledState: true,
              isToggled: true,
              hasTapAction: true));
      // 31 tall visual, tap 20 above the centre still toggles.
      await tester.tapAt(tester.getCenter(track).translate(0, -20));
      await tester.pumpAndSettle();
      expect(on, isFalse);
      handle.dispose();
    });
  });

  group('DsField (§5.17)', () {
    for (final b in Brightness.values) {
      testWidgets('48, r 12, field on ground / control on page ($b)',
          (tester) async {
        final c = colorsOf(b);
        await tester.pumpWidget(host(
          const Column(children: [
            DsField(placeholder: 'Email'),
            SizedBox(height: 8),
            DsField(placeholder: 'Word', onPage: true),
          ]),
          b: b,
        ));
        final boxes = find.descendant(
            of: find.byType(DsField), matching: find.byType(Container));
        final ground = tester.widget<Container>(boxes.first);
        final page = tester.widget<Container>(boxes.last);
        expect(tester.getSize(boxes.first).height, 48);
        expect((ground.decoration! as BoxDecoration).color, c.field);
        expect((page.decoration! as BoxDecoration).color, c.control);
        expect((ground.decoration! as BoxDecoration).borderRadius,
            DsRadius.wellAll);
        final hint = tester
            .widget<TextField>(find.byType(TextField).first)
            .decoration!
            .hintStyle!;
        expect(hint.color, c.label2);
      });
    }

    testWidgets('focus: 2 px tint ring; error: 1 px danger + line',
        (tester) async {
      final c = colorsOf(Brightness.dark);
      await tester.pumpWidget(host(const DsField(placeholder: 'Server URL')));
      Border? edge() => (tester
              .widget<Container>(find
                  .descendant(
                      of: find.byType(DsField), matching: find.byType(Container))
                  .first)
              .foregroundDecoration as BoxDecoration?)
          ?.border as Border?;
      expect(edge(), isNull);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(edge()!.top.color, c.tint);
      expect(edge()!.top.width, Ds.focusRing);

      await tester.pumpWidget(host(const DsField(
          placeholder: 'Server URL', error: "Can't reach this server.")));
      await tester.pump();
      expect(edge()!.top.color, c.danger);
      expect(edge()!.top.width, 1);
      expect(find.text("Can't reach this server."), findsOneWidget);
      expect(textColor(tester, "Can't reach this server."), c.danger);
      final glyph = tester.widget<Glyph>(find.byType(Glyph));
      expect((glyph.glyph, glyph.size, glyph.color),
          (AppGlyph.octagonX, 14, c.danger));
      final field = tester.getRect(find.byType(Container).first);
      final line = tester.getRect(find.text("Can't reach this server."));
      expect(line.top - field.bottom, 6);
    });

    testWidgets('passes options through; mono data; LTR URL', (tester) async {
      final ctl = TextEditingController();
      String? submitted;
      await tester.pumpWidget(host(DsField(
        controller: ctl,
        text: DsFieldText.data,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.go,
        autofillHints: const [AutofillHints.url],
        textDirection: TextDirection.ltr,
        onSubmitted: (v) => submitted = v,
      ), dir: TextDirection.rtl));
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.keyboardType, TextInputType.url);
      expect(tf.textInputAction, TextInputAction.go);
      expect(tf.textDirection, TextDirection.ltr);
      expect(tf.style?.fontFamily, kDsMono);
      await tester.enterText(find.byType(TextField), 'https://vault.example.com');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      expect(submitted, 'https://vault.example.com');
      expect(ctl.text, 'https://vault.example.com');
    });

    testWidgets('semantics label and identifier on the text field',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(const DsField(
          semanticLabel: 'Email', semanticsIdentifier: 'setup.email')));
      expect(
          tester.getSemantics(find.byType(TextField)),
          isSemantics(
              label: 'Email', identifier: 'setup.email', isTextField: true));
      handle.dispose();
    });
  });

  group('DsSecureField', () {
    testWidgets('dots, eye toggle 44 with Show/Hide labels', (tester) async {
      final handle = tester.ensureSemantics();
      final ctl = TextEditingController();
      await tester.pumpWidget(host(DsSecureField(
        controller: ctl,
        showLabel: 'Show password',
        hideLabel: 'Hide password',
        placeholder: 'Master password',
      )));
      expect(ctl.text, isEmpty); // never prefilled
      expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
      final eye = find.bySemanticsLabel('Show password');
      expect(eye, findsOneWidget);
      expect(tester.getSize(find.byType(Pressable)), const Size.square(44));
      expect(tester.widget<Glyph>(find.byType(Glyph)).glyph, AppGlyph.eye);
      expect(tester.widget<Glyph>(find.byType(Glyph)).size, 20);
      await tester.tap(find.byType(Pressable));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isFalse);
      expect(find.bySemanticsLabel('Hide password'), findsOneWidget);
      expect(tester.widget<Glyph>(find.byType(Glyph)).glyph, AppGlyph.eyeSlash);
      handle.dispose();
    });
  });

  group('DsLongSecureField', () {
    testWidgets('≥ 96 tall; hidden = dot groups, value out of semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ctl = TextEditingController();
      await tester.pumpWidget(host(DsLongSecureField(
        controller: ctl,
        showLabel: 'Show words',
        hideLabel: 'Hide words',
        placeholder: 'Recovery words',
        semanticLabel: 'Recovery words',
      )));
      final box = find
          .descendant(
              of: find.byType(DsLongSecureField),
              matching: find.byType(Container))
          .first;
      expect(tester.getSize(box).height, greaterThanOrEqualTo(96));
      await tester.enterText(find.byType(TextField), 'lantern tundra quartz');
      await tester.pump();
      expect(find.text('•••••  •••••  •••••'), findsOneWidget);
      expect(textColor(tester, '•••••  •••••  •••••'),
          colorsOf(Brightness.dark).label2);
      expect(
          tester.getSemantics(find.byType(TextField)),
          isSemantics(isTextField: true, isObscured: true));
      expect(find.bySemanticsLabel(RegExp('lantern')), findsNothing);
      await tester.tap(find.bySemanticsLabel('Show words'));
      await tester.pump();
      expect(find.text('•••••  •••••  •••••'), findsNothing);
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.obscureText, isFalse);
      expect(tf.maxLines, isNull);
      expect(ctl.text, 'lantern tundra quartz');
      handle.dispose();
    });

    testWidgets('a 24-word mask grows the box (nothing spills out)',
        (tester) async {
      final ctl = TextEditingController(
          text: List.filled(24, 'word').join(' '));
      await tester.pumpWidget(host(Column(children: [
        DsLongSecureField(
            controller: ctl, showLabel: 'Show', hideLabel: 'Hide'),
        const Text('below'),
      ])));
      final box = tester.getRect(find
          .descendant(
              of: find.byType(DsLongSecureField),
              matching: find.byType(Container))
          .first);
      final mask = tester.getRect(find.textContaining('•••••'));
      expect(mask.bottom, lessThanOrEqualTo(box.bottom));
      expect(box.height, greaterThan(96));
      expect(tester.getRect(find.text('below')).top,
          greaterThanOrEqualTo(box.bottom));
    });

    testWidgets('dragging the switch towards on turns it on', (tester) async {
      var on = false;
      await tester.pumpWidget(host(Row(children: [
        StatefulBuilder(
          builder: (context, set) =>
              DsSwitch(value: on, onChanged: (v) => set(() => on = v)),
        ),
      ])));
      await tester.drag(find.byType(DsSwitch), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(on, isTrue);
      await tester.drag(find.byType(DsSwitch), const Offset(-30, 0));
      await tester.pumpAndSettle();
      expect(on, isFalse);
    });

    test('mask: one group per word', () {
      expect(DsLongSecureField.mask(''), '');
      expect(DsLongSecureField.mask('  a  b\nc '), '•••••  •••••  •••••');
    });
  });

  group('DsCodeBoxes (§5.17)', () {
    testWidgets('6 × 48×56, gap 8 + 8, 336 wide, tint ring, onCompleted',
        (tester) async {
      final handle = tester.ensureSemantics();
      final c = colorsOf(Brightness.dark);
      String? done;
      await tester.pumpWidget(host(Center(
        child: DsCodeBoxes(
          semanticLabel: '6-digit code',
          semanticsIdentifier: 'setup.code',
          onCompleted: (v) => done = v,
        ),
      )));
      expect(DsCodeBoxes.widthFor(6), 336);
      final boxes = find.descendant(
          of: find.byType(DsCodeBoxes), matching: find.byType(Container));
      expect(boxes, findsNWidgets(6));
      expect(tester.getSize(boxes.first), const Size(48, 56));
      final first = tester.getRect(boxes.at(0));
      final last = tester.getRect(boxes.at(5));
      expect(last.right - first.left, 336);
      expect(tester.getRect(boxes.at(1)).left - first.right, 8);
      expect(tester.getRect(boxes.at(3)).left - tester.getRect(boxes.at(2)).right,
          16);
      expect(
          (tester.widget<Container>(boxes.first).decoration! as BoxDecoration)
              .color,
          c.field);

      await tester.tap(find.byType(DsCodeBoxes));
      await tester.pump();
      Border? ring(int i) => (tester.widget<Container>(boxes.at(i))
              .foregroundDecoration as BoxDecoration?)
          ?.border as Border?;
      expect(ring(0)!.top.color, c.tint);
      expect(ring(0)!.top.width, 2);
      expect(ring(1), isNull);

      await tester.enterText(find.byType(TextField), '48a2');
      await tester.pump();
      expect(find.text('4'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(ring(3)!.top.color, c.tint); // the next box to type
      expect(done, isNull);
      await tester.enterText(find.byType(TextField), '4829071');
      await tester.pump();
      expect(done, '482907');
      expect(
          tester.getSemantics(find.byType(TextField)),
          isSemantics(
              label: '6-digit code',
              identifier: 'setup.code',
              isTextField: true));
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.keyboardType, TextInputType.number);
      expect(tf.autofillHints, contains(AutofillHints.oneTimeCode));
      handle.dispose();
    });

    testWidgets('code boxes stay LTR in RTL', (tester) async {
      await tester.pumpWidget(host(
          Center(child: DsCodeBoxes(controller: TextEditingController(text: '12'))),
          dir: TextDirection.rtl));
      expect(tester.getCenter(find.text('1')).dx,
          lessThan(tester.getCenter(find.text('2')).dx));
    });
  });

  testWidgets('AX text 2.0: every control lays out without overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(host(
      SingleChildScrollView(
        child: Column(children: [
          DsButton.approve(
              label: 'Approve', glyph: AppGlyph.faceid, onPressed: () {}),
          DsButton.neutral(label: 'Back to requests', onPressed: () {}),
          Wrap(children: [
            DsButton.inline(label: 'Show', glyph: AppGlyph.eye, onPressed: () {}),
            DsButton.text(label: 'Check now', onPressed: () {}),
          ]),
          DsSegmented<int>(
            segments: const [
              DsSegment(0, 'All'),
              DsSegment(1, 'Approved'),
              DsSegment(2, 'Denied'),
              DsSegment(3, 'Expired'),
            ],
            selected: 0,
            onChanged: (_) {},
          ),
          Row(children: [
            const Expanded(child: Text('Live Activity')),
            DsSwitch(value: true, onChanged: (_) {}),
          ]),
          const DsField(placeholder: 'Server URL', error: "Can't reach it."),
          const DsSecureField(showLabel: 'Show', hideLabel: 'Hide'),
          const DsLongSecureField(showLabel: 'Show', hideLabel: 'Hide'),
          const DsCodeBoxes(),
        ]),
      ),
      scale: 2,
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(DsButton).first).height,
        greaterThanOrEqualTo(50));
  });

  testWidgets('Reduce Motion: the segmented thumb jumps', (tester) async {
    var selected = 0;
    await tester.pumpWidget(host(
      StatefulBuilder(
        builder: (context, set) => DsSegmented<int>(
          segments: const [DsSegment(0, 'A'), DsSegment(1, 'B')],
          selected: selected,
          onChanged: (v) => set(() => selected = v),
        ),
      ),
      reduceMotion: true,
    ));
    await tester.tap(find.text('B'));
    await tester.pump();
    final pos = tester.widget<AnimatedPositionedDirectional>(
        find.byType(AnimatedPositionedDirectional));
    expect(pos.duration, Duration.zero);
  });
}
