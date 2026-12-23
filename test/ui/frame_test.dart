// lib/ui/frame.dart: the five frames of DESIGN.md §4 come from measurements
// (window size, safe-area insets, what the Duo bridge reports), never from
// the device's name (plan RD-30, RD-30a). Plus the hinge value that
// lib/layout/adaptive.dart carries for Stand vs Desk (§4.4, RD-34).
//
// Numbers of the frames table (§4) are whole points; the Duo's fold lies on
// the half point (x or y = 475.5), so they are compared within 0.5.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';

import 'ui_harness.dart';

/// The Duo cover in landscape: the system's vertical bar is an 84 pt inset.
const _coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// iPhone in landscape: the Dynamic Island at a side edge.
const _phoneLandscape = UiWindow('iPhone landscape 956×440', Size(956, 440),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

const _trailing = DuoGeometry(verticalBarEdge: VerticalBarEdge.trailing);

AdaptiveLayout _layout(UiWindow w) =>
    computeLayout(w.size, w.padding, w.geometry);

FrameGeometry _geometry(UiWindow w) => FrameGeometry.of(_layout(w));

UiFrame _frame(Size size, [EdgeInsets padding = EdgeInsets.zero, DuoGeometry? g]) =>
    frameFor(computeLayout(size, padding, g));

Matcher _near(Rect r) => rectMoreOrLessEquals(r, epsilon: 0.5);

void main() {
  group('frameFor', () {
    test('every window of the harness', () {
      expect(frameFor(_layout(phone)), UiFrame.phone);
      expect(frameFor(_layout(cover)), UiFrame.cover);
      expect(frameFor(_layout(spread)), UiFrame.spread);
      expect(frameFor(_layout(stand)), UiFrame.stand);
      expect(frameFor(_layout(desk)), UiFrame.desk);
      expect(frameFor(_layout(ipadLandscape)), UiFrame.spread);
      expect([for (final w in allWindows) frameFor(_layout(w))], UiFrame.values,
          reason: 'allWindows lists the five frames in order');
    });

    test('cover = the system\'s vertical bar holds the strip (inset ≥ 80)', () {
      const size = Size(466, 678);
      // The Duo before the bridge's first report, or without a bar: a phone.
      expect(_frame(size, cover.padding), UiFrame.phone);
      expect(_frame(size, cover.padding, const DuoGeometry()), UiFrame.phone);
      expect(_frame(size, cover.padding, _trailing), UiFrame.cover);
      // The bar's inset decides, not the window size.
      for (final inset in const [80.0, 84.0, 91.0, 94.0]) {
        expect(_frame(size, EdgeInsets.only(right: inset), _trailing),
            UiFrame.cover,
            reason: '$inset pt bar');
      }
      // A bar without room for the strip (RD-30: OUT needs ≥ 80 pt).
      for (final inset in const [0.0, 1.0, 40.0, 79.0]) {
        expect(_frame(size, EdgeInsets.only(right: inset), _trailing),
            UiFrame.phone,
            reason: '$inset pt bar');
      }
      expect(_frame(const Size(375, 678), EdgeInsets.zero, _trailing),
          UiFrame.phone);
      // Either system edge.
      expect(
          _frame(
              size,
              const EdgeInsets.only(left: 91),
              const DuoGeometry(verticalBarEdge: VerticalBarEdge.leading)),
          UiFrame.cover);
    });

    test('the cover in landscape keeps its strip', () {
      expect(frameFor(_layout(_coverLandscape)), UiFrame.cover);
      expect(_frame(_coverLandscape.size, _coverLandscape.padding),
          UiFrame.phone,
          reason: 'no bar reported');
    });

    test('iPhone landscape, Android and narrow splits = phone (RD-30a)', () {
      expect(frameFor(_layout(_phoneLandscape)), UiFrame.phone);
      for (final size in const [
        Size(402, 874), // iPhone
        Size(440, 956), // the largest iPhone
        Size(375, 667), // the smallest
        Size(874, 402), // landscape
        Size(956, 440),
        Size(412, 915), // Android
        Size(475, 669), // half of the Duo's inner display (Split View)
        Size(460, 1032), // a third of an iPad
        Size(511, 1376), // half of an iPad in portrait
        Size(599.9, 900),
        Size(900, 559.9), // wide but short
      ]) {
        expect(_frame(size), UiFrame.phone, reason: '$size');
      }
    });

    test('iPad and wide windows = spread, also without the bridge', () {
      for (final size in const [
        Size(951, 669),
        Size(1032, 1376), // iPad 13" portrait
        Size(1376, 1032),
        Size(1180, 820),
        Size(908, 1032), // two thirds of an iPad
        Size(840, 560), // the smallest
        Size(1600, 1000), // a desktop window
      ]) {
        expect(_frame(size), UiFrame.spread, reason: '$size');
        expect(_frame(size, EdgeInsets.zero, const DuoGeometry()),
            UiFrame.spread);
      }
    });

    test('Stand = the stacked tier; Desk = Stand half-open (RD-34)', () {
      for (final hinge in HingeStatus.values) {
        final want =
            hinge == HingeStatus.halfOpen ? UiFrame.desk : UiFrame.stand;
        expect(
            _frame(stand.size, stand.padding,
                DuoGeometry(fold: stand.geometry!.fold, hinge: hinge)),
            want,
            reason: '$hinge');
        // The fold report is not what makes it Desk: the hinge is.
        expect(
            _frame(stand.size, stand.padding, DuoGeometry(hinge: hinge)), want,
            reason: '$hinge, no fold');
      }
      // No bridge (half of an iPad): Stand.
      expect(_frame(const Size(683, 1032)), UiFrame.stand);
      expect(_frame(const Size(600, 560)), UiFrame.stand);
      expect(_frame(const Size(839.9, 900)), UiFrame.stand);
    });

    test('half-open changes nothing in the other frames', () {
      const halfOpen = HingeStatus.halfOpen;
      expect(
          _frame(
              spread.size,
              spread.padding,
              DuoGeometry(
                  fold: spread.geometry!.fold,
                  verticalBarEdge: VerticalBarEdge.trailing,
                  hinge: halfOpen)),
          UiFrame.spread);
      expect(
          _frame(
              cover.size,
              cover.padding,
              const DuoGeometry(
                  verticalBarEdge: VerticalBarEdge.trailing, hinge: halfOpen)),
          UiFrame.cover);
      expect(_frame(phone.size, phone.padding, const DuoGeometry(hinge: halfOpen)),
          UiFrame.phone);
    });
  });

  group('UiFrameX', () {
    test('compact and stacked frames', () {
      expect([for (final f in UiFrame.values) if (f.isCompact) f],
          [UiFrame.phone, UiFrame.cover]);
      expect([for (final f in UiFrame.values) if (f.isStacked) f],
          [UiFrame.stand, UiFrame.desk]);
    });

    test('§5.5: the phrase size of each frame', () {
      expect(UiFrame.phone.phraseSize, 24);
      expect(UiFrame.cover.phraseSize, 22);
      expect(UiFrame.spread.phraseSize, 22);
      expect(UiFrame.stand.phraseSize, 28);
      expect(UiFrame.desk.phraseSize, 30);
      // R3: never below 22.
      for (final f in UiFrame.values) {
        expect(f.phraseSize, greaterThanOrEqualTo(22), reason: '$f');
      }
    });

    test('§3.5: margins 16 · 16 · 20 · 24 · 24', () {
      expect(UiFrame.phone.margin, 16);
      expect(UiFrame.cover.margin, 16);
      expect(UiFrame.spread.margin, 20);
      expect(UiFrame.stand.margin, 24);
      expect(UiFrame.desk.margin, 24);
    });
  });

  group('FrameGeometry.of, the windows of the harness (§4 frames table)', () {
    test('PH 402×874: one column, no strip, no fold', () {
      final g = _geometry(phone);
      expect(g.frame, UiFrame.phone);
      expect(g.content, const Rect.fromLTRB(0, 0, 402, 874));
      expect(g.strip, isNull);
      expect(g.left, isNull);
      expect(g.right, isNull);
      expect(g.fold, isNull);
      expect(g.size, phone.size);
      expect(g.padding, phone.padding);
    });

    test('OUT 466×678: content x 0–375, strip x 375–466', () {
      final g = _geometry(cover);
      expect(g.frame, UiFrame.cover);
      expect(g.content, const Rect.fromLTRB(0, 0, 375, 678));
      expect(g.strip, const Rect.fromLTRB(375, 0, 466, 678));
      // The content keeps its 375 pt: the strip is the system's own inset.
      expect(g.content.width, 375);
      expect(g.layout.contentPadding, cover.padding);
      expect(g.left, isNull);
      expect(g.right, isNull);
      expect(g.fold, isNull);
      // The strip's app column x 398.5–442.5 is centred in it.
      expect(g.strip!.center.dx, 420.5);
    });

    test('INL 951×669: left page | right page | strip, fold band 455–495', () {
      final g = _geometry(spread);
      expect(g.frame, UiFrame.spread);
      expect(g.left, _near(const Rect.fromLTRB(0, 0, 475, 669)));
      expect(g.right, _near(const Rect.fromLTRB(475, 0, 867, 669)));
      expect(g.strip, const Rect.fromLTRB(867, 0, 951, 669));
      expect(g.fold, _near(const Rect.fromLTRB(455, 0, 495, 669)));
      expect(g.content, const Rect.fromLTRB(0, 0, 867, 669));
      // The pages meet exactly on the fold; the band is ±20 around it.
      expect(g.left!.right, 475.5);
      expect(g.right!.left, 475.5);
      expect(g.fold!.center.dx, 475.5);
      expect(g.fold!.width, 2 * DsSize.foldClear);
      // The strip's app column x 887–931 is centred in it.
      expect(g.strip!.center.dx, 909);
    });

    test('INP 669×951: page on top, ground below, fold band y 455–495', () {
      final g = _geometry(stand);
      expect(g.frame, UiFrame.stand);
      expect(g.content, const Rect.fromLTRB(0, 0, 669, 951));
      expect(g.strip, isNull);
      expect(g.left, _near(const Rect.fromLTRB(0, 0, 669, 475)),
          reason: 'the read zone (top half)');
      expect(g.right, _near(const Rect.fromLTRB(0, 475, 669, 951)),
          reason: 'the decide zone (bottom half)');
      expect(g.fold, _near(const Rect.fromLTRB(0, 455, 669, 495)));
      expect(g.fold!.center.dy, 475.5);
      expect(g.fold!.height, 2 * DsSize.foldClear);
    });

    test('DESK: the Stand with the active band y 443–507', () {
      final g = _geometry(desk);
      final s = _geometry(stand);
      expect(g.frame, UiFrame.desk);
      expect(g.fold, _near(const Rect.fromLTRB(0, 443, 669, 507)));
      expect(g.fold!.center.dy, 475.5);
      expect(g.fold!.height, 2 * DsSize.foldClearDesk);
      // Everything else is the Stand's.
      expect(g.content, s.content);
      expect(g.left, s.left);
      expect(g.right, s.right);
      expect(g.strip, isNull);
      // §8.2: fold margins ±20 → ±32.
      expect(DsSize.foldClear, 20);
      expect(DsSize.foldClearDesk, 32);
    });

    test('iPad landscape 1180×820: a spread with a strip column of its own',
        () {
      final g = _geometry(ipadLandscape);
      expect(g.frame, UiFrame.spread);
      expect(g.layout.rail, isNull, reason: 'no bridge, no system bar');
      expect(g.strip, const Rect.fromLTRB(1096, 0, 1180, 820));
      expect(g.content, const Rect.fromLTRB(0, 0, 1096, 820));
      expect(g.left, const Rect.fromLTRB(0, 0, 590, 820));
      expect(g.right, const Rect.fromLTRB(590, 0, 1096, 820));
      expect(g.fold, const Rect.fromLTRB(570, 0, 610, 820));
    });

    test('no rect of a frame leaves the window or overlaps the strip', () {
      for (final w in [
        ...allWindows,
        ipadLandscape,
        _coverLandscape,
        _phoneLandscape,
      ]) {
        final g = _geometry(w);
        final window = Offset.zero & w.size;
        for (final (name, r) in [
          ('content', g.content),
          ('strip', g.strip),
          ('left', g.left),
          ('right', g.right),
          ('fold', g.fold),
        ]) {
          if (r == null) continue;
          expect(r.width, greaterThan(0), reason: '$w $name $r');
          expect(r.height, greaterThan(0), reason: '$w $name $r');
          expect(window.expandToInclude(r), window, reason: '$w $name $r');
        }
        final strip = g.strip;
        if (strip != null) {
          expect(g.content.overlaps(strip), isFalse, reason: '$w');
          expect(g.left?.overlaps(strip) ?? false, isFalse, reason: '$w');
          expect(g.right?.overlaps(strip) ?? false, isFalse, reason: '$w');
        }
      }
    });
  });

  group('a measured fold vs the estimate', () {
    test('spread: the pages meet on the measured fold, wherever it is', () {
      // Off the centre line on purpose: only a measurement puts it there.
      const fold = Rect.fromLTRB(440, 0, 480, 669);
      final measured = FrameGeometry.of(computeLayout(spread.size,
          spread.padding, const DuoGeometry(fold: fold, hinge: HingeStatus.flat)));
      expect(measured.layout.foldMeasured, isTrue);
      expect(measured.fold, fold);
      expect(measured.left!.right, 460);
      expect(measured.right!.left, 460);

      // No report: the window's centre line.
      final estimate = FrameGeometry.of(
          computeLayout(spread.size, spread.padding, const DuoGeometry()));
      expect(estimate.layout.foldMeasured, isFalse);
      expect(estimate.fold, const Rect.fromLTRB(455.5, 0, 495.5, 669));
      expect(estimate.left!.right, 475.5);
      expect(estimate.right!.left, 475.5);
    });

    test('Stand and Desk: the same along y', () {
      const fold = Rect.fromLTRB(0, 480, 669, 520);
      for (final (hinge, clear) in const [
        (HingeStatus.flat, 20.0),
        (HingeStatus.halfOpen, 32.0),
      ]) {
        final g = FrameGeometry.of(computeLayout(
            stand.size, stand.padding, DuoGeometry(fold: fold, hinge: hinge)));
        expect(g.layout.foldMeasured, isTrue);
        expect(g.left!.bottom, 500, reason: '$hinge');
        expect(g.right!.top, 500, reason: '$hinge');
        expect(g.fold, Rect.fromLTRB(0, 500 - clear, 669, 500 + clear),
            reason: '$hinge');
        final estimate = FrameGeometry.of(
            computeLayout(stand.size, stand.padding, DuoGeometry(hinge: hinge)));
        expect(estimate.layout.foldMeasured, isFalse);
        expect(estimate.fold,
            Rect.fromLTRB(0, 475.5 - clear, 669, 475.5 + clear),
            reason: '$hinge');
      }
    });

    test('a stale report (the fold of the other orientation) is ignored', () {
      // Rotated to landscape while the last report still has the portrait
      // fold: the estimate, never a band across the wrong axis.
      final g = FrameGeometry.of(computeLayout(
          spread.size, spread.padding, DuoGeometry(fold: stand.geometry!.fold)));
      expect(g.layout.foldMeasured, isFalse);
      expect(g.fold, const Rect.fromLTRB(455.5, 0, 495.5, 669));
      final s = FrameGeometry.of(computeLayout(
          stand.size, stand.padding, DuoGeometry(fold: spread.geometry!.fold)));
      expect(s.layout.foldMeasured, isFalse);
      expect(s.fold, const Rect.fromLTRB(0, 455.5, 669, 495.5));
    });

    test('the band is never narrower than ±20 (±32 on the Desk)', () {
      // A fold reported as a hairline still keeps the clearance of R8.
      const thin = Rect.fromLTRB(475, 0, 476, 669);
      final g = FrameGeometry.of(
          computeLayout(spread.size, spread.padding, const DuoGeometry(fold: thin)));
      expect(g.fold, const Rect.fromLTRB(455.5, 0, 495.5, 669));
    });

    test(
        'a measured fold frame wider than the clearance is the band exactly '
        '(§8.2: the fold comes from the bridge, never hand-computed)', () {
      // UIKit's division frame with the 10 pt margins it wants kept free.
      const wide = Rect.fromLTRB(445.5, 0, 505.5, 669);
      for (final hinge in const [HingeStatus.flat, HingeStatus.halfOpen]) {
        final g = FrameGeometry.of(computeLayout(
            spread.size,
            spread.padding,
            DuoGeometry(
                fold: wide,
                hinge: hinge,
                verticalBarEdge: VerticalBarEdge.trailing)));
        expect(g.fold, wide, reason: '$hinge');
        expect(g.fold!.overlaps(g.strip!), isFalse);
      }
      // Stacked: a 90 pt frame is wider than the Desk's ±32 too.
      const tall = Rect.fromLTRB(0, 430.5, 669, 520.5);
      for (final hinge in const [HingeStatus.flat, HingeStatus.halfOpen]) {
        final g = FrameGeometry.of(computeLayout(
            stand.size, stand.padding, DuoGeometry(fold: tall, hinge: hinge)));
        expect(g.fold, tall, reason: '$hinge');
      }
    });
  });

  group('the Duo bar on the trailing and on the leading system edge', () {
    const size = Size(466, 678);
    const rightBar = EdgeInsets.only(right: 91, bottom: 21);
    const leftBar = EdgeInsets.only(left: 91, bottom: 21);

    DuoGeometry bar(VerticalBarEdge edge, TextDirection system) =>
        DuoGeometry(verticalBarEdge: edge, systemDirection: system);

    test('cover: the strip takes the bar\'s physical edge', () {
      // A left-to-right system: trailing is the right edge.
      var g = FrameGeometry.of(computeLayout(
          size, rightBar, bar(VerticalBarEdge.trailing, TextDirection.ltr)));
      expect(g.frame, UiFrame.cover);
      expect(g.strip, const Rect.fromLTRB(375, 0, 466, 678));
      expect(g.content, const Rect.fromLTRB(0, 0, 375, 678));

      // … leading is the left edge.
      g = FrameGeometry.of(computeLayout(
          size, leftBar, bar(VerticalBarEdge.leading, TextDirection.ltr)));
      expect(g.frame, UiFrame.cover);
      expect(g.strip, const Rect.fromLTRB(0, 0, 91, 678));
      expect(g.content, const Rect.fromLTRB(91, 0, 466, 678));
      expect(g.content.width, 375);

      // A right-to-left system: "leading" is the right edge, "trailing" the
      // left one.
      g = FrameGeometry.of(computeLayout(
          size, rightBar, bar(VerticalBarEdge.leading, TextDirection.rtl)));
      expect(g.strip, const Rect.fromLTRB(375, 0, 466, 678));
      expect(g.content, const Rect.fromLTRB(0, 0, 375, 678));
      g = FrameGeometry.of(computeLayout(
          size, leftBar, bar(VerticalBarEdge.trailing, TextDirection.rtl)));
      expect(g.strip, const Rect.fromLTRB(0, 0, 91, 678));
      expect(g.content, const Rect.fromLTRB(91, 0, 466, 678));
    });

    test('cover in landscape, the bar on either edge', () {
      const landscape = Size(678, 466);
      var g = FrameGeometry.of(computeLayout(
          landscape,
          const EdgeInsets.only(right: 84, bottom: 21),
          bar(VerticalBarEdge.trailing, TextDirection.ltr)));
      expect(g.strip, const Rect.fromLTRB(594, 0, 678, 466));
      expect(g.content, const Rect.fromLTRB(0, 0, 594, 466));
      g = FrameGeometry.of(computeLayout(
          landscape,
          const EdgeInsets.only(left: 84, bottom: 21),
          bar(VerticalBarEdge.leading, TextDirection.ltr)));
      expect(g.strip, const Rect.fromLTRB(0, 0, 84, 466));
      expect(g.content, const Rect.fromLTRB(84, 0, 678, 466));
    });

    test('spread: the bar on the trailing edge', () {
      final g = _geometry(spread);
      expect(g.layout.rail!.edge, RailEdge.right);
      expect(g.strip, const Rect.fromLTRB(867, 0, 951, 669));
      expect(g.right!.right, 867);
      expect(g.left!.left, 0);
    });

    test(
        'spread: the bar on the leading edge (the other landscape '
        'orientation): strip left, both pages clear of it', () {
      for (final duo in [
        DuoGeometry(
            fold: spread.geometry!.fold,
            hinge: HingeStatus.flat,
            verticalBarEdge: VerticalBarEdge.leading),
        DuoGeometry(
            fold: spread.geometry!.fold,
            hinge: HingeStatus.flat,
            verticalBarEdge: VerticalBarEdge.trailing,
            systemDirection: TextDirection.rtl),
      ]) {
        final g = FrameGeometry.of(computeLayout(
            spread.size, const EdgeInsets.only(left: 84, bottom: 20), duo));
        expect(g.frame, UiFrame.spread);
        expect(g.layout.rail!.edge, RailEdge.left);
        expect(g.strip, const Rect.fromLTRB(0, 0, 84, 669));
        expect(g.content, const Rect.fromLTRB(84, 0, 951, 669));
        // The pages stay physical: left of the fold, right of the fold.
        expect(g.left, const Rect.fromLTRB(84, 0, 475.5, 669));
        expect(g.right, const Rect.fromLTRB(475.5, 0, 951, 669));
        expect(g.fold, const Rect.fromLTRB(455.5, 0, 495.5, 669));
      }
    });
  });

  group('Dynamic Island growth moves the strip\'s lanes (DUO-68)', () {
    FrameGeometry withCameras(List<Rect> cameras,
            [EdgeInsets padding = const EdgeInsets.only(right: 91, bottom: 21)]) =>
        FrameGeometry.of(computeLayout(
            cover.size,
            padding,
            DuoGeometry(
                verticalBarEdge: VerticalBarEdge.trailing, occlusion: cameras)));

    test('no camera reported: under the estimate and the vertical status',
        () {
      final g = _geometry(cover);
      expect(g.stripTop,
          kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
      expect(g.stripTop, 164);
    });

    test('the lanes start under the reported camera and the status', () {
      const camera = Rect.fromLTWH(395, 8, 50, 52);
      final g = withCameras(const [camera]);
      expect(g.stripTop, camera.bottom + kVerticalStatusExtent + kSideRailGap);
      expect(g.stripTop, 140);
    });

    test('a Live Activity lengthens the Island: the lanes move down with it',
        () {
      final before = withCameras(const [Rect.fromLTWH(395, 8, 50, 52)]);
      final after = withCameras(const [Rect.fromLTWH(390, 8, 60, 92)]);
      expect(after.stripTop - before.stripTop, 40);
      expect(after.stripTop, 180);
      // The lowest region in the column counts.
      final two = withCameras(const [
        Rect.fromLTWH(395, 8, 50, 52),
        Rect.fromLTWH(395, 70, 50, 60),
      ]);
      expect(two.stripTop, 130 + kVerticalStatusExtent + kSideRailGap);
    });

    test('a camera outside the strip\'s column does not count', () {
      final g = withCameras(const [Rect.fromLTWH(100, 0, 50, 300)]);
      expect(g.stripTop, 164);
    });

    test('never above y 112 (§4.2: the system zone ends at 104)', () {
      final g = withCameras(const [Rect.fromLTWH(395, 0, 50, 10)]);
      expect(g.layout.rail!.top, lessThan(112));
      expect(g.stripTop, 112);
    });

    test('a wider bar widens the strip, the content gives way', () {
      final g = withCameras(
          const [Rect.fromLTWH(390, 8, 60, 92)],
          const EdgeInsets.only(right: 94, bottom: 21));
      expect(g.strip, const Rect.fromLTRB(372, 0, 466, 678));
      expect(g.content, const Rect.fromLTRB(0, 0, 372, 678));
    });
  });

  // G4: closed in landscape the bar follows the camera (Apple), so with the
  // camera edge down the camera sits at the bottom of the bar.
  group('cover in landscape, a camera at the bottom of the bar (G4)', () {
    FrameGeometry withCamera(Rect camera) => FrameGeometry.of(computeLayout(
        _coverLandscape.size,
        _coverLandscape.padding,
        DuoGeometry(
            verticalBarEdge: VerticalBarEdge.trailing,
            hinge: HingeStatus.closed,
            occlusion: [camera])));
    const low = Rect.fromLTWH(610, 394.5, 52, 52);
    const high = Rect.fromLTWH(610, 19.5, 52, 52);

    test('the strip ends above the camera; the top lane stays in the window',
        () {
      final g = withCamera(low);
      expect(g.frame, UiFrame.cover);
      expect(g.stripBottom, low.top - kSideRailGap);
      expect(g.stripBottom, 386.5);
      // Before: 526.5, under the window (466).
      expect(g.stripTop, 112);
      expect(g.stripTop + DsSize.stripTopLane,
          lessThanOrEqualTo(g.stripBottom));
    });

    test('the camera at the top: as before, the strip ends at the inset', () {
      final g = withCamera(high);
      expect(g.stripTop, 151.5);
      expect(g.stripBottom, 466 - 21);
      expect(g.stripTop + DsSize.stripTopLane,
          lessThanOrEqualTo(g.stripBottom));
    });

    test('no camera reported: the strip ends at the inset in both poses', () {
      expect(_geometry(_coverLandscape).stripBottom, 466 - 21);
      expect(_geometry(_coverLandscape).stripTop, 164);
      expect(_geometry(cover).stripBottom, 678 - 21);
      expect(_geometry(cover).stripTop, 164);
    });
  });

  group('iPad and wide windows without the bridge (RD-30a)', () {
    test('the strip column: 84 pt at the right edge of the safe area', () {
      for (final (size, padding) in const [
        (Size(1180, 820), EdgeInsets.only(top: 24, bottom: 20)),
        (Size(1032, 1376), EdgeInsets.only(top: 24, bottom: 20)),
        (Size(1376, 1032), EdgeInsets.only(top: 24, bottom: 20)),
        (Size(1600, 1000), EdgeInsets.zero),
        // A side inset: the column stays inside the safe area.
        (Size(1180, 820), EdgeInsets.only(right: 20, bottom: 20)),
      ]) {
        final g = FrameGeometry.of(computeLayout(size, padding));
        final reason = '$size $padding';
        expect(g.frame, UiFrame.spread, reason: reason);
        final strip = g.strip!;
        expect(strip.width, 84, reason: reason);
        expect(strip.right, size.width - padding.right, reason: reason);
        expect(strip.top, 0, reason: reason);
        expect(strip.bottom, size.height, reason: reason);
        expect(g.content.right, strip.left, reason: reason);
        expect(g.right!.right, strip.left, reason: reason);
        // The pages meet on the window's centre line.
        expect(g.left!.right, size.width / 2, reason: reason);
        expect(g.right!.left, size.width / 2, reason: reason);
        expect(g.fold!.center.dx, size.width / 2, reason: reason);
        expect(g.fold!.width, 40, reason: reason);
        expect(g.layout.foldMeasured, isFalse, reason: reason);
      }
    });

    test('a bridge without a bar or a fold changes nothing (iOS 27 iPad)',
        () {
      final plain = _geometry(ipadLandscape);
      final bridged = FrameGeometry.of(computeLayout(
          ipadLandscape.size, ipadLandscape.padding, const DuoGeometry()));
      expect(bridged.strip, plain.strip);
      expect(bridged.left, plain.left);
      expect(bridged.right, plain.right);
      expect(bridged.fold, plain.fold);
    });
  });

  group('iPhone landscape and narrow splits (RD-30a)', () {
    test('landscape: the content clears the Island\'s side insets', () {
      final g = _geometry(_phoneLandscape);
      expect(g.frame, UiFrame.phone);
      expect(g.content, const Rect.fromLTRB(62, 0, 894, 440));
      expect(g.strip, isNull);
      expect(g.fold, isNull);
    });

    test('half of the Duo\'s inner display, a third of an iPad', () {
      for (final size in const [Size(475, 669), Size(460, 1032)]) {
        final g = FrameGeometry.of(
            computeLayout(size, const EdgeInsets.only(top: 24, bottom: 21)));
        expect(g.frame, UiFrame.phone, reason: '$size');
        expect(g.content, Offset.zero & size, reason: '$size');
        expect(g.strip, isNull);
        expect(g.fold, isNull);
      }
    });
  });

  group('the hinge in AdaptiveLayout (lib/layout/adaptive.dart)', () {
    test('computeLayout carries the bridge\'s hinge in every tier', () {
      for (final w in [phone, cover, spread, stand, ipadLandscape]) {
        for (final hinge in HingeStatus.values) {
          final layout = computeLayout(
              w.size,
              w.padding,
              DuoGeometry(
                  fold: w.geometry?.fold,
                  verticalBarEdge: w.geometry?.verticalBarEdge ??
                      VerticalBarEdge.unspecified,
                  hinge: hinge));
          expect(layout.hinge, hinge, reason: '$w');
        }
      }
    });

    test('unknown without the bridge and by default', () {
      for (final w in [phone, ipadLandscape, stand]) {
        expect(computeLayout(w.size, w.padding).hinge, HingeStatus.unknown);
        expect(computeLayout(w.size, w.padding, const DuoGeometry()).hinge,
            HingeStatus.unknown);
      }
      expect(
          const AdaptiveLayout(
            size: Size(402, 874),
            padding: EdgeInsets.zero,
            tier: LayoutTier.compact,
            panes: [Rect.fromLTRB(0, 0, 402, 874)],
            seam: null,
            foldMeasured: false,
            railEdge: RailEdge.none,
          ).hinge,
          HingeStatus.unknown);
    });

    test('the hinge alone makes two layouts different (Stand ≠ Desk)', () {
      final flat = _layout(stand);
      final halfOpen = _layout(desk);
      expect(flat.hinge, HingeStatus.flat);
      expect(halfOpen.hinge, HingeStatus.halfOpen);
      expect(flat == halfOpen, isFalse);
      // Same input, same value.
      expect(flat, _layout(stand));
      expect(flat.hashCode, _layout(stand).hashCode);
      expect(halfOpen, _layout(desk));
      // Nothing else moved: same seam, same panes (the fold does not move
      // between flat and half-open).
      expect(halfOpen.seam, flat.seam);
      expect(halfOpen.panes, flat.panes);
      expect(halfOpen.tier, flat.tier);
    });

    testWidgets(
        'AdaptiveScope tells its dependents when only the hinge changes',
        (tester) async {
      tester.view.physicalSize = stand.size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final geometry = ValueNotifier<DuoGeometry?>(stand.geometry);
      addTearDown(geometry.dispose);
      final seen = <UiFrame>[];
      await tester.pumpWidget(MediaQuery.fromView(
        view: tester.view,
        child: AdaptiveRoot(
          geometry: geometry,
          child: Builder(builder: (context) {
            seen.add(FrameGeometry.fromContext(context).frame);
            return const SizedBox();
          }),
        ),
      ));
      expect(seen, [UiFrame.stand]);
      geometry.value = desk.geometry;
      await tester.pump();
      expect(seen, [UiFrame.stand, UiFrame.desk]);
      // The same report again: no rebuild.
      geometry.value = DuoGeometry(
          fold: desk.geometry!.fold, hinge: HingeStatus.halfOpen);
      await tester.pump();
      expect(seen, [UiFrame.stand, UiFrame.desk]);
      geometry.value = stand.geometry;
      await tester.pump();
      expect(seen, [UiFrame.stand, UiFrame.desk, UiFrame.stand]);
    });
  });

  group('FrameGeometry.fromContext', () {
    testWidgets('reads the AdaptiveScope of the app frame', (tester) async {
      tester.view.physicalSize = cover.size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding =
          const FakeViewPadding(right: 91 * 3, bottom: 21 * 3);
      addTearDown(tester.view.reset);
      final geometry = ValueNotifier<DuoGeometry?>(null);
      addTearDown(geometry.dispose);
      late FrameGeometry g;
      await tester.pumpWidget(MediaQuery.fromView(
        view: tester.view,
        child: AdaptiveRoot(
          geometry: geometry,
          child: Builder(builder: (context) {
            g = FrameGeometry.fromContext(context);
            return const SizedBox();
          }),
        ),
      ));
      // Before the first report: a phone, the insets as measured.
      expect(g.frame, UiFrame.phone);
      expect(g.padding, cover.padding);
      geometry.value = cover.geometry;
      await tester.pump();
      expect(g.frame, UiFrame.cover);
      expect(g.strip, const Rect.fromLTRB(375, 0, 466, 678));
      expect(g.size, cover.size);
    });

    testWidgets('without a scope: from the MediaQuery, no bridge',
        (tester) async {
      tester.view.physicalSize = ipadLandscape.size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      late FrameGeometry g;
      await tester.pumpWidget(MediaQuery.fromView(
        view: tester.view,
        child: Builder(builder: (context) {
          g = FrameGeometry.fromContext(context);
          return const SizedBox();
        }),
      ));
      expect(g.frame, UiFrame.spread);
      expect(g.strip!.width, 84);
    });
  });
}
