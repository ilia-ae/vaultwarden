// Plan STY-07: WCAG 2.x contrast of every style's palette, light and dark,
// with and without Increase Contrast. The pairs are the ones the widgets
// actually paint (token × the surfaces it sits on):
//
// * text — primary, secondary and faint (primary at the muted-label alpha:
//   inactive tabs on the bar and rail) — ≥ 4.5:1;
// * the accent's label on the accent (Approve) ≥ 4.5:1;
// * status text (Known IP, PIN tools' ok / warning / info, errors) on the
//   card, the scene and the pane, and on its own tint ≥ 4.5:1;
// * the SnackBar's text ≥ 4.5:1;
// * non-text that carries state — the accent indicator on the bar, the
//   Approve fill on its surface, status icons, Increase Contrast's edges —
//   ≥ 3:1.
//
// A failing pair is fixed in the palette, not here. Night Glass's one
// exception is listed in [_nightGlassExceptions] with its reason: white on
// the system blue (Approve), the platform's own pairing. Its other former
// shortfalls (the empty cell's dot, green / orange status icons on white,
// the swipe-to-delete icon, the light Increase Contrast card edge) are
// fixed (FIN-P11). Console and Daylight have none.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/glass.dart' show solidChromeColor;
import 'package:vault_approver/theme/app_tokens.dart';

/// WCAG relative luminance of an opaque colour.
double _luminance(Color c) {
  double lin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

/// [fg] composited over the opaque [bg].
Color _over(Color fg, Color bg) =>
    Color.alphaBlend(fg, bg).withValues(alpha: 1);

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Night Glass pairs below the bar that the owner keeps as they are
/// (Night Glass must not change, STY-02/04): each documented where the
/// colour is defined.
const Map<String, String> _nightGlassExceptions = {
  // app_colors.dart: white on system blue, the platform's own filled
  // button; Increase Contrast switches to the accessible blues (7.4:1+).
  'label on accent': 'documented: white on #007AFF / #0A84FF (4.02 / 3.65)',
};

void main() {
  for (final style in AppStyle.values) {
    for (final brightness in Brightness.values) {
      for (final hc in [false, true]) {
        final name =
            '${style.name} ${brightness.name}${hc ? ' high contrast' : ''}';
        test(name, () {
          final t = tokensFor(style, brightness, highContrast: hc);
          final p = t.palette;
          final cs = t.colorScheme;
          final scene = p.sceneBase;
          final card = _over(p.card, scene);
          final pane = p.paneTint == null ? scene : _over(p.paneTint!, scene);
          final bar = _over(solidChromeColor(t.chrome.barGlass), scene);
          final rail = _over(solidChromeColor(t.chrome.railGlass), scene);
          final overlay = _over(solidChromeColor(t.chrome.overlayGlass), scene);
          final raised = _over(p.surfaceRaised, card);
          final dialog = _over(cs.surfaceContainerHigh, scene);
          final track = _over(p.segmentTrack, card);
          final thumb = _over(p.segmentThumb, track);
          final muted = hc ? p.mutedLabelAlphaHighContrast : p.mutedLabelAlpha;

          final failures = <String>[];
          void check(String pair, Color fg, Color bg, double min) {
            final opaque = _over(fg, bg);
            final ratio = contrast(opaque, bg);
            if (ratio + 1e-9 >= min) return;
            if (style == AppStyle.nightGlass &&
                _nightGlassExceptions.keys.any(pair.startsWith)) {
              return;
            }
            failures.add('$pair: ${ratio.toStringAsFixed(2)} < $min');
          }

          final surfaces = {
            'scene': scene,
            'card': card,
            'pane': pane,
            'raised': raised,
            'dialog': dialog,
            'overlay': overlay,
          };
          // Text on every surface it appears on.
          for (final e in surfaces.entries) {
            check('primary text on ${e.key}', p.textPrimary, e.value, 4.5);
            check('secondary text on ${e.key}', p.textSecondary, e.value, 4.5);
          }
          check('primary text on bar', p.textPrimary, bar, 4.5);
          check('primary text on rail', p.textPrimary, rail, 4.5);
          for (final e in {'bar': bar, 'rail': rail}.entries) {
            check('faint text on ${e.key}',
                p.textPrimary.withValues(alpha: muted), e.value, 4.5);
          }
          check('secondary text on segment track', p.textSecondary, track, 4.5);
          check('primary text on segment thumb', p.textPrimary, thumb, 4.5);
          check('primary text on selected pill', p.textPrimary,
              _over(p.pillSelected, card), 4.5);

          // The accent.
          check('label on accent', p.onAccent, p.accent, 4.5);
          check('accent indicator on bar', p.accent, bar, 3);
          check('accent indicator on rail', p.accent, rail, 3);
          check('accent fill on pane', p.accent, pane, 3);
          check('accent fill on card', p.accent, card, 3);

          // Status text on the surfaces and on its own tints.
          final statusText = {
            'success text': p.successText,
            'ok text': p.pinOkText,
            'warning text': p.pinWarningText,
            'info text': p.pinInfoText,
            'error text': p.danger,
          };
          for (final s in statusText.entries) {
            for (final bg
                in {'card': card, 'scene': scene, 'pane': pane}.entries) {
              check('${s.key} on ${bg.key}', s.value, bg.value, 4.5);
            }
            for (final alpha in [p.statusTintAlpha, p.noticeTintAlpha]) {
              final tint = _over(s.value.withValues(alpha: alpha), card);
              check('${s.key} on its ${(alpha * 100).round()} % tint', s.value,
                  tint, 4.5);
            }
          }
          // The trust chip: the text-safe green on the success tint.
          check('success text on the success tint', p.successText,
              _over(p.success.withValues(alpha: p.statusTintAlpha), pane), 4.5);
          check('empty cell text on card', p.pinEmptyText, card, 4.5);

          // Status icons and frames (non-text, 3:1).
          // Status icons use the text-safe tones (FIN-P11); the plain
          // success / warning colours only frame and tint.
          check('success icon on card', p.successText, card, 3);
          check('warning icon on card', p.pinWarningText, card, 3);
          check('approved mark on card', p.approvedMark, card, 4.5);
          check('danger icon on card', p.danger, card, 3);
          check('icon on danger fill', p.onDangerFill, p.danger, 3);

          // Filled fields (FIN-V3): the value and its label inside the box,
          // and, under Increase Contrast, the box's edge.
          if (t.components.filledFields) {
            final field = _over(p.fieldFill ?? p.surfaceRaised, card);
            check('primary text on field', p.textPrimary, field, 4.5);
            check('secondary text on field', p.textSecondary, field, 4.5);
            if (hc) {
              check(
                  'high-contrast field edge', p.hairlineHighContrast, field, 3);
            }
          }

          // A PIN result's inverse card (FIN-P3): this palette's text and
          // status colours on the surface it takes there.
          final inverse = p.inverseCard;
          if (inverse != null) {
            for (final e in {
              'primary text': p.textPrimary,
              'secondary text': p.textSecondary,
              'ok text': p.pinOkText,
              'warning text': p.pinWarningText,
              'info text': p.pinInfoText,
              'error text': p.danger,
            }.entries) {
              check('${e.key} on the inverse card', e.value, inverse, 4.5);
            }
          }

          // SnackBar.
          check('snack bar text', p.onSnackBar, _over(p.snackBar, scene), 4.5);

          // Increase Contrast's edges.
          if (hc) {
            check('high-contrast card edge', p.hairlineHighContrast, scene, 3);
          }

          expect(failures, isEmpty, reason: failures.join('\n'));
        });
      }
    }
  }

  test('the documented exceptions are only Night Glass ones', () {
    // Console and Daylight pass every pair; the map above only applies to
    // Night Glass at the default contrast.
    expect(_nightGlassExceptions, hasLength(1));
  });

  test('ratios: known WCAG values', () {
    expect(contrast(Colors.white, Colors.black), closeTo(21, 0.01));
    expect(
        contrast(Colors.white, const Color(0xFF007AFF)), closeTo(4.02, 0.01));
  });
}
