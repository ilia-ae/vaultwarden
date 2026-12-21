import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double contrast(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  group('DESIGN.md §3.1 text pairs reach 4.5:1 in every colour set', () {
    for (final entry in dsColorSets.entries) {
      final c = entry.value;
      final light = entry.key.startsWith('light');
      test(entry.key, () {
        final pairs = <String, (Color, Color)>{
          'label/ground': (c.label, c.ground),
          'label/page': (c.label, c.page),
          'label/control': (c.label, c.control),
          'label/well': (c.label, c.well),
          'label2/ground': (c.label2, c.ground),
          'label2/page': (c.label2, c.page),
          'label2/control': (c.label2, c.control),
          'label2/well': (c.label2, c.well),
          'tint/ground': (c.tint, c.ground),
          'tint/page': (c.tint, c.page),
          'tint/selectWash': (c.tint, c.selectWash),
          'onApprove/approve': (c.onApprove, c.approve),
          'caution/cautionWash': (c.caution, c.cautionWash),
          'danger/dangerWash': (c.danger, c.dangerWash),
          'success/successWash': (c.success, c.successWash),
          'label/cautionWash': (c.label, c.cautionWash),
          'label/dangerWash': (c.label, c.dangerWash),
          'label/successWash': (c.label, c.successWash),
          'caution/timerFill': (c.caution, c.timerFill),
          'label/timerFill': (c.label, c.timerFill),
          'danger/page': (c.danger, c.page),
          'danger/ground': (c.danger, c.ground),
          'caution/ground': (c.caution, c.ground),
          'caution/page': (c.caution, c.page),
          'success/ground': (c.success, c.ground),
          'success/page': (c.success, c.page),
        };
        // R14: in Light, danger and tint text never sit on `control`.
        if (!light) {
          pairs['danger/control'] = (c.danger, c.control);
          pairs['tint/control'] = (c.tint, c.control);
        }
        for (final p in pairs.entries) {
          expect(contrast(p.value.$1, p.value.$2), greaterThanOrEqualTo(4.5),
              reason: '${entry.key} ${p.key}');
        }
        // label2 is ≥ 4.77:1 on every surface (§3.1).
        for (final bg in [c.ground, c.page, c.well]) {
          expect(contrast(c.label2, bg), greaterThanOrEqualTo(4.77),
              reason: '${entry.key} label2');
        }
      });
    }
  });

  test('signal tile glyphs reach 3:1 on their fill (non-text)', () {
    for (final b in Brightness.values) {
      for (final hc in [false, true]) {
        final ds = Ds.resolve(b, highContrast: hc);
        for (final k in SignalKind.values) {
          final t = ds.tile(k);
          expect(contrast(t.glyph, t.fill), greaterThanOrEqualTo(3),
              reason: '$b hc=$hc $k');
        }
      }
    }
  });

  test('values match the §3.1 table at its anchors', () {
    final d = Ds.resolve(Brightness.dark).colors;
    final l = Ds.resolve(Brightness.light).colors;
    expect(d.ground, const Color(0xFF000000));
    expect(d.page, const Color(0xFF1C1C1E));
    expect(d.approve, const Color(0xFF0A68F0));
    expect(l.ground, const Color(0xFFF2F2F7));
    expect(l.caution, const Color(0xFFB25000));
    expect(Ds.resolve(Brightness.dark, highContrast: true).colors.tint,
        const Color(0xFF5CB8FF));
  });

  test('appSpring is response 0.40 s, damping 0.80', () {
    const s = DsMotion.spring;
    final omega = math.sqrt(s.stiffness / s.mass);
    expect(2 * math.pi / omega, closeTo(0.40, 0.001));
    expect(s.damping / (2 * math.sqrt(s.stiffness * s.mass)), closeTo(0.80, 0.001));
  });

  test('phrase auto-fit sizes keep their line heights', () {
    final t = Ds.resolve(Brightness.dark).text;
    for (final (size, line) in [(22.0, 28.0), (24.0, 30.0), (28.0, 34.0), (30.0, 36.0)]) {
      final s = t.monoPhrase(size);
      expect(s.fontSize! * s.height!, closeTo(line, 0.001));
    }
  });
}
