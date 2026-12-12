// DUO-11: computeLayout is a pure function of the window size, its safe-area
// insets and the (future) Duo bridge's geometry. Sizes: plan section 6.2.
// Insets marked [I]/[R] are estimates until DUO-04 measures the device.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/layout/panes.dart';

/// The Duo's system side strip in landscape [R: 84 pt].
const _strip = 84.0;

void main() {
  group('tiers', () {
    final cases = <String, (Size, LayoutTier)>{
      'Duo outer, portrait': (const Size(466, 678), LayoutTier.compact),
      'Duo outer, landscape (short)': (
        const Size(678, 466),
        LayoutTier.compact
      ),
      'Duo inner, portrait': (const Size(669, 951), LayoutTier.splitHorizontal),
      'Duo inner, landscape': (const Size(951, 669), LayoutTier.splitVertical),
      'Duo inner, half Split View': (const Size(475, 669), LayoutTier.compact),
      'iPhone 18 Pro Max': (const Size(440, 956), LayoutTier.compact),
      'iPhone 18 Pro Max landscape': (const Size(956, 440), LayoutTier.compact),
      'iPhone 18 Pro': (const Size(402, 874), LayoutTier.compact),
      'iPhone SE': (const Size(375, 667), LayoutTier.compact),
      'iPad 13" portrait': (const Size(1032, 1376), LayoutTier.splitVertical),
      'iPad 13" landscape': (const Size(1376, 1032), LayoutTier.splitVertical),
      // Split View sizes [I]: halves of the screen minus the divider.
      'iPad 13" landscape, half Split View': (
        const Size(683, 1032),
        LayoutTier.splitHorizontal
      ),
      'iPad 13" landscape, 2/3 Split View': (
        const Size(908, 1032),
        LayoutTier.splitVertical
      ),
      'iPad 13" landscape, 1/3 Split View': (
        const Size(460, 1032),
        LayoutTier.compact
      ),
      'iPad 13" portrait, half Split View': (
        const Size(511, 1376),
        LayoutTier.compact
      ),
    };
    cases.forEach((name, c) {
      test('$name ${c.$1.width.toInt()}×${c.$1.height.toInt()} → ${c.$2.name}',
          () {
        expect(tierFor(c.$1), c.$2);
        expect(computeLayout(c.$1, EdgeInsets.zero).tier, c.$2);
      });
    });

    test('boundaries: 600/840 wide, 560 high', () {
      expect(tierFor(const Size(599.9, 900)), LayoutTier.compact);
      expect(tierFor(const Size(600, 900)), LayoutTier.splitHorizontal);
      expect(tierFor(const Size(839.9, 900)), LayoutTier.splitHorizontal);
      expect(tierFor(const Size(840, 900)), LayoutTier.splitVertical);
      expect(tierFor(const Size(900, 559.9)), LayoutTier.compact);
      expect(tierFor(const Size(900, 560)), LayoutTier.splitVertical);
    });

    test('every width up to 466 pt is compact, whatever the height', () {
      for (var w = 300.0; w <= 466; w += 2) {
        for (final h in const <double>[400, 667, 956, 1400]) {
          expect(tierFor(Size(w, h)), LayoutTier.compact, reason: '$w×$h');
        }
      }
    });
  });

  group('compact', () {
    test('one pane: the safe area', () {
      const insets = EdgeInsets.only(top: 54, bottom: 21);
      final layout = computeLayout(const Size(466, 678), insets);
      expect(layout.isCompact, isTrue);
      expect(layout.paneAxis, isNull);
      expect(layout.panes, [const Rect.fromLTRB(0, 54, 466, 657)]);
      expect(layout.seam, isNull);
      expect(layout.foldMeasured, isFalse);
      expect(layout.railEdge, RailEdge.none);
    });

    test('Duo outer landscape with the side strip on either edge', () {
      for (final insets in const [
        EdgeInsets.only(left: _strip, bottom: 21),
        EdgeInsets.only(right: _strip, bottom: 21),
      ]) {
        final layout = computeLayout(const Size(678, 466), insets);
        expect(layout.tier, LayoutTier.compact);
        expect(layout.panes.single,
            insets.deflateRect(const Rect.fromLTWH(0, 0, 678, 466)));
      }
    });
  });

  group('split vertical (side by side)', () {
    test('Duo inner landscape: seam estimated on the fold line x = 475.5', () {
      final layout = computeLayout(const Size(951, 669), EdgeInsets.zero);
      expect(layout.paneAxis, Axis.horizontal);
      expect(layout.seam, const Rect.fromLTRB(463.5, 0, 487.5, 669));
      expect(layout.seam!.center.dx, 475.5);
      expect(layout.foldMeasured, isFalse);
      expect(layout.panes, const [
        Rect.fromLTRB(0, 0, 463.5, 669),
        Rect.fromLTRB(487.5, 0, 951, 669),
      ]);
    });

    test('the side strip shrinks only its own pane; the seam stays put', () {
      final right = computeLayout(
          const Size(951, 669), const EdgeInsets.only(right: _strip));
      expect(right.seam!.center.dx, 475.5);
      expect(right.panes[0], const Rect.fromLTRB(0, 0, 463.5, 669));
      expect(right.panes[1], const Rect.fromLTRB(487.5, 0, 951 - _strip, 669));

      final left = computeLayout(
          const Size(951, 669), const EdgeInsets.only(left: _strip));
      expect(left.seam!.center.dx, 475.5);
      expect(left.panes[0], const Rect.fromLTRB(_strip, 0, 463.5, 669));
      expect(left.panes[1], const Rect.fromLTRB(487.5, 0, 951, 669));
    });

    test('a measured fold (40 pt) replaces the estimate', () {
      const fold = Rect.fromLTRB(455.5, 0, 495.5, 669);
      for (final hinge in HingeStatus.values) {
        final layout = computeLayout(const Size(951, 669), EdgeInsets.zero,
            DuoGeometry(fold: fold, hinge: hinge));
        expect(layout.foldMeasured, isTrue);
        expect(layout.seam, fold, reason: 'same seam when $hinge');
        expect(layout.panes[0].right, 455.5);
        expect(layout.panes[1].left, 495.5);
      }
      expect(fold.width, kFoldWidth);
    });

    test('no control strip overlaps the fold band x 455–495', () {
      final layout = computeLayout(const Size(951, 669), EdgeInsets.zero,
          const DuoGeometry(fold: Rect.fromLTRB(455.5, 0, 495.5, 669)));
      for (final pane in layout.panes) {
        expect(pane.overlaps(const Rect.fromLTRB(456, 0, 495, 669)), isFalse);
      }
    });

    test('a stale or misplaced fold report falls back to the estimate', () {
      const size = Size(951, 669);
      for (final fold in const [
        Rect.fromLTRB(0, 455.5, 669, 495.5), // horizontal: a rotated report
        Rect.fromLTRB(1000, 0, 1040, 669), // outside the window
        Rect.fromLTRB(0, 0, 20, 669), // on the window's edge
        Rect.zero,
      ]) {
        final layout =
            computeLayout(size, EdgeInsets.zero, DuoGeometry(fold: fold));
        expect(layout.foldMeasured, isFalse, reason: '$fold');
        expect(layout.seam!.center.dx, 475.5);
      }
    });

    test('iPad 13" (no fold): even halves around a 24 pt gutter', () {
      const insets = EdgeInsets.only(top: 24, bottom: 20);
      final portrait = computeLayout(const Size(1032, 1376), insets);
      expect(portrait.tier, LayoutTier.splitVertical);
      expect(portrait.panes, const [
        Rect.fromLTRB(0, 24, 504, 1356),
        Rect.fromLTRB(528, 24, 1032, 1356),
      ]);
      final landscape = computeLayout(const Size(1376, 1032), insets);
      expect(landscape.panes[0].width, landscape.panes[1].width);
      expect(landscape.seam!.width, kPaneGap);
    });
  });

  group('split horizontal (stacked)', () {
    test('Duo inner portrait: read on top, decide below; seam y = 475.5', () {
      const insets = EdgeInsets.only(top: 59, bottom: 21);
      final layout = computeLayout(const Size(669, 951), insets);
      expect(layout.paneAxis, Axis.vertical);
      expect(layout.seam, const Rect.fromLTRB(0, 463.5, 669, 487.5));
      expect(layout.panes, const [
        Rect.fromLTRB(0, 59, 669, 463.5),
        Rect.fromLTRB(0, 487.5, 669, 930),
      ]);
    });

    test('measured fold in portrait', () {
      const fold = Rect.fromLTRB(0, 455.5, 669, 495.5);
      final layout = computeLayout(
          const Size(669, 951), EdgeInsets.zero, const DuoGeometry(fold: fold));
      expect(layout.foldMeasured, isTrue);
      expect(layout.seam, fold);
      expect(layout.panes[0].bottom, 455.5);
      expect(layout.panes[1].top, 495.5);
    });

    test('iPad half Split View', () {
      final layout = computeLayout(const Size(683, 1032), EdgeInsets.zero);
      expect(layout.tier, LayoutTier.splitHorizontal);
      expect(layout.panes[0].height, layout.panes[1].height);
    });
  });

  group('rail edge', () {
    test('null geometry or unspecified: no rail', () {
      expect(computeLayout(const Size(466, 678), EdgeInsets.zero).railEdge,
          RailEdge.none);
      expect(
          computeLayout(
                  const Size(466, 678), EdgeInsets.zero, const DuoGeometry())
              .railEdge,
          RailEdge.none);
    });

    test('leading/trailing resolve against the SYSTEM direction', () {
      RailEdge edge(VerticalBarEdge e, TextDirection d) => computeLayout(
              const Size(466, 678),
              EdgeInsets.zero,
              DuoGeometry(verticalBarEdge: e, systemDirection: d))
          .railEdge;
      expect(edge(VerticalBarEdge.trailing, TextDirection.ltr), RailEdge.right);
      expect(edge(VerticalBarEdge.leading, TextDirection.ltr), RailEdge.left);
      expect(edge(VerticalBarEdge.trailing, TextDirection.rtl), RailEdge.left);
      expect(edge(VerticalBarEdge.leading, TextDirection.rtl), RailEdge.right);
    });
  });

  // DUO-31/68: where the side rail goes. The outer display as the Duo
  // simulator shows it: 466 × 678, the system's vertical bar a 91 pt
  // inset on the right, no top inset (375 pt of content).
  group('side rail', () {
    const outer = Size(466, 678);
    const bar = EdgeInsets.only(right: 91, bottom: 21);
    const trailing = DuoGeometry(verticalBarEdge: VerticalBarEdge.trailing);

    test('no bar reported: no rail, the insets untouched', () {
      for (final g in const [null, DuoGeometry()]) {
        final layout = computeLayout(outer, bar, g);
        expect(layout.rail, isNull);
        expect(layout.contentPadding, bar);
        expect(layout.panes.single, const Rect.fromLTRB(0, 0, 375, 657));
        expect(sideRailFor(outer, bar, g), isNull);
      }
    });

    test('outer display: in the 91 pt bar, under the status, 375 pt kept', () {
      final layout = computeLayout(outer, bar, trailing);
      final rail = layout.rail!;
      expect(rail.edge, RailEdge.right);
      expect(rail.inSystemBar, isTrue);
      expect(rail.column, const Rect.fromLTRB(375, 0, 466, 678));
      expect(rail.top,
          kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
      expect(layout.contentPadding, bar);
      expect(layout.panes.single.width, 375);
    });

    test('the camera the bridge reports sets the top, in the column only', () {
      SideRail rail(List<Rect> cameras) => sideRailFor(
          outer,
          bar,
          DuoGeometry(
              verticalBarEdge: VerticalBarEdge.trailing, occlusion: cameras))!;
      expect(rail(const [Rect.fromLTWH(395, 8, 50, 52)]).top,
          60 + kVerticalStatusExtent + kSideRailGap);
      // A camera elsewhere (not in the bar) does not count.
      expect(rail(const [Rect.fromLTWH(100, 0, 50, 300)]).top,
          kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
    });

    test('DUO-68: a longer Island moves it down, a wider bar widens it', () {
      final before = sideRailFor(
          outer,
          const EdgeInsets.only(right: 84),
          const DuoGeometry(
              verticalBarEdge: VerticalBarEdge.trailing,
              occlusion: [Rect.fromLTWH(395, 8, 50, 52)]))!;
      final after = sideRailFor(
          outer,
          const EdgeInsets.only(right: 94),
          const DuoGeometry(
              verticalBarEdge: VerticalBarEdge.trailing,
              occlusion: [Rect.fromLTWH(390, 8, 60, 92)]))!;
      expect(after.top - before.top, 40);
      expect(before.width, 84);
      expect(after.width, 94);
    });

    test('device edge from the SYSTEM direction, never the app locale', () {
      final rtlLeading = sideRailFor(
          outer,
          bar,
          const DuoGeometry(
              verticalBarEdge: VerticalBarEdge.leading,
              systemDirection: TextDirection.rtl))!;
      expect(rtlLeading.edge, RailEdge.right);
      const leftBar = EdgeInsets.only(left: 91);
      final rtlTrailing = sideRailFor(
          outer,
          leftBar,
          const DuoGeometry(
              verticalBarEdge: VerticalBarEdge.trailing,
              systemDirection: TextDirection.rtl))!;
      expect(rtlTrailing.edge, RailEdge.left);
      expect(rtlTrailing.column, const Rect.fromLTRB(0, 0, 91, 678));
    });

    test('no room in the insets: a column of its own, panes clear it', () {
      final layout = computeLayout(
          const Size(375, 678), const EdgeInsets.only(top: 20), trailing);
      final rail = layout.rail!;
      expect(rail.inSystemBar, isFalse);
      expect(rail.column,
          const Rect.fromLTRB(375 - kSideRailMinWidth, 0, 375, 678));
      expect(rail.top, 20);
      expect(layout.contentPadding,
          const EdgeInsets.only(top: 20, right: kSideRailMinWidth));
      expect(layout.panes.single.right, 375 - kSideRailMinWidth);
    });

    // `verticalBarEdge` names the system's preferred edge even when its bar
    // is narrower than the rail: the rail's own column then still overlaps
    // the system's strip, so it clears the Island and the vertical status.
    for (final inset in const [1.0, 40.0, 60.0, 79.0]) {
      test(
          'a bar narrower than the rail ($inset pt): own column, under the '
          'Island and the status', () {
        final layout = computeLayout(const Size(466, 678),
            EdgeInsets.only(right: inset, bottom: 21), trailing);
        final rail = layout.rail!;
        expect(rail.inSystemBar, isFalse);
        expect(rail.column,
            const Rect.fromLTRB(466 - kSideRailMinWidth, 0, 466, 678));
        expect(rail.top,
            kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
        // A reported camera replaces the estimate.
        final withCamera = computeLayout(
            const Size(466, 678),
            EdgeInsets.only(right: inset, bottom: 21),
            const DuoGeometry(
                verticalBarEdge: VerticalBarEdge.trailing,
                occlusion: [Rect.fromLTWH(420, 8, 40, 92)]));
        expect(
            withCamera.rail!.top, 100 + kVerticalStatusExtent + kSideRailGap);
      });
    }

    test('inner landscape: rail in the strip; the fold and panes as before',
        () {
      const fold = Rect.fromLTRB(455.5, 0, 495.5, 669);
      final layout = computeLayout(
          const Size(951, 669),
          const EdgeInsets.only(right: _strip),
          const DuoGeometry(
              fold: fold, verticalBarEdge: VerticalBarEdge.trailing));
      expect(layout.rail!.inSystemBar, isTrue);
      expect(layout.panes[1].right, 951 - _strip);
      expect(layout.seam, fold);
    });

    test('Reduce Transparency reaches the layout', () {
      expect(
          computeLayout(outer, bar, const DuoGeometry(reduceTransparency: true))
              .reduceTransparency,
          isTrue);
      expect(computeLayout(outer, bar).reduceTransparency, isFalse);
    });
  });

  // DUO-32: a measured fold is used exactly; only the estimate keeps the
  // 24 pt clearance around the centre line.
  group('seam band', () {
    test('estimate: ±kSeamClearance around the centre', () {
      final layout = computeLayout(const Size(951, 669), EdgeInsets.zero);
      expect(
          seamBand(layout), (475.5 - kSeamClearance, 475.5 + kSeamClearance));
      final (a, b) = paneRegions(layout, const Size(951, 669));
      expect(a.right, 475.5 - kSeamClearance);
      expect(b.left, 475.5 + kSeamClearance);
    });

    test('measured, half-open or flat: exactly the reserved frame', () {
      // UIKit's frame includes the margins it wants kept free (10 pt here).
      const fold = Rect.fromLTRB(445.5, 0, 505.5, 669);
      for (final hinge in [HingeStatus.halfOpen, HingeStatus.flat]) {
        final layout = computeLayout(const Size(951, 669), EdgeInsets.zero,
            DuoGeometry(fold: fold, hinge: hinge));
        expect(seamBand(layout), (445.5, 505.5), reason: '$hinge');
        final (a, b) = paneRegions(layout, const Size(951, 669));
        expect(a.right, 445.5);
        expect(b.left, 505.5);
        expect(a.overlaps(fold) || b.overlaps(fold), isFalse);
      }
      // A bare 40 pt fold: the panes reach its edges, no 4 pt guess.
      final bare = computeLayout(const Size(951, 669), EdgeInsets.zero,
          const DuoGeometry(fold: Rect.fromLTRB(455.5, 0, 495.5, 669)));
      final (a, b) = paneRegions(bare, const Size(951, 669));
      expect(a.right, 455.5);
      expect(b.left, 495.5);
    });

    test('stacked: the same along y', () {
      const fold = Rect.fromLTRB(0, 450, 669, 500);
      final layout = computeLayout(const Size(669, 951), EdgeInsets.zero,
          const DuoGeometry(fold: fold, hinge: HingeStatus.halfOpen));
      expect(seamBand(layout), (450.0, 500.0));
      final (a, b) = paneRegions(layout, const Size(669, 951));
      expect(a.bottom, 450);
      expect(b.top, 500);
    });
  });

  group('centeredColumnInsets', () {
    test('within the cap: exactly the insets (narrow screens unchanged)', () {
      for (final w in const <double>[375, 402, 440, 466, 560]) {
        expect(centeredColumnInsets(w, EdgeInsets.zero), EdgeInsets.zero);
      }
      const island = EdgeInsets.only(left: 62, right: 62);
      expect(centeredColumnInsets(684, island), island);
    });

    test('wider: the column is centred in the safe area, ≤ 560', () {
      expect(centeredColumnInsets(951, EdgeInsets.zero),
          const EdgeInsets.symmetric(horizontal: 195.5));
      const strip = EdgeInsets.only(right: _strip);
      final insets = centeredColumnInsets(678, strip);
      expect(678 - insets.horizontal, 560);
      expect(insets.left - 0, insets.right - _strip);
      expect(centeredColumnInsets(951, EdgeInsets.zero, maxWidth: 480),
          const EdgeInsets.symmetric(horizontal: 235.5));
    });
  });

  test('computeLayout is pure and value-equal', () {
    const geometry = DuoGeometry(
        fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
        verticalBarEdge: VerticalBarEdge.trailing);
    final a = computeLayout(const Size(951, 669), EdgeInsets.zero, geometry);
    final b = computeLayout(const Size(951, 669), EdgeInsets.zero, geometry);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == computeLayout(const Size(951, 669), EdgeInsets.zero), isFalse);
  });

  group('AdaptiveScope', () {
    Future<List<AdaptiveLayout>> pumpAt(WidgetTester tester, Size size,
        {ValueNotifier<DuoGeometry?>? geometry,
        TextDirection direction = TextDirection.ltr}) async {
      final seen = <AdaptiveLayout>[];
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MediaQuery.fromView(
        view: tester.view,
        child: Directionality(
          textDirection: direction,
          child: AdaptiveRoot(
            geometry: geometry,
            child: Builder(builder: (context) {
              seen.add(AdaptiveScope.of(context));
              return const SizedBox();
            }),
          ),
        ),
      ));
      return seen;
    }

    testWidgets('provides the window layout and follows resizes',
        (tester) async {
      final seen = await pumpAt(tester, const Size(466, 678));
      expect(seen.last.tier, LayoutTier.compact);
      tester.view.physicalSize = const Size(951, 669) * 3;
      await tester.pump();
      expect(seen.last.tier, LayoutTier.splitVertical);
      tester.view.physicalSize = const Size(669, 951) * 3;
      await tester.pump();
      expect(seen.last.tier, LayoutTier.splitHorizontal);
    });

    testWidgets('bridge geometry updates the layout; RTL does not move it',
        (tester) async {
      final geometry = ValueNotifier<DuoGeometry?>(null);
      addTearDown(geometry.dispose);
      final seen = await pumpAt(tester, const Size(951, 669),
          geometry: geometry, direction: TextDirection.rtl);
      expect(seen.last.foldMeasured, isFalse);
      geometry.value = const DuoGeometry(
        fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
        verticalBarEdge: VerticalBarEdge.trailing,
      );
      await tester.pump();
      expect(seen.last.foldMeasured, isTrue);
      // The app's RTL locale does not mirror the physical rail edge.
      expect(seen.last.railEdge, RailEdge.right);
    });

    testWidgets('without a scope: computed from MediaQuery', (tester) async {
      tester.view.physicalSize = const Size(669, 951) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      late AdaptiveLayout layout;
      await tester.pumpWidget(MediaQuery.fromView(
        view: tester.view,
        child: Builder(builder: (context) {
          layout = AdaptiveScope.of(context);
          return const SizedBox();
        }),
      ));
      expect(layout.tier, LayoutTier.splitHorizontal);
      expect(
          AdaptiveScope.maybeOf(tester.element(find.byType(SizedBox))), isNull);
    });
  });
}
