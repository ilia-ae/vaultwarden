// Plan STY-02: every visual decision lives in the token system
// (lib/theme/). This lint fails when a colour, radius, font size, tracking,
// font family, weight, shadow or glass literal shows up anywhere else in
// lib/ — read it from `AppTokens.of(context)` instead.
//
// Genuinely non-visual or style-independent exceptions are allow-listed
// below, each with its reason. Comments are ignored.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A forbidden literal: what it is, and how to spot it.
typedef _Rule = ({String name, RegExp pattern});

final List<_Rule> _rules = [
  (name: 'Color(0x…) literal', pattern: RegExp(r'\bColor\(\s*0x')),
  (
    name: 'Color.from… literal',
    pattern: RegExp(r'\bColor\.from(ARGB|RGBO)?\(')
  ),
  // Colors.transparent is "no colour", not a design decision.
  (
    name: 'Material Colors.* constant',
    pattern: RegExp(r'\bColors\.(?!transparent\b)[a-zA-Z]')
  ),
  (
    name: 'radius literal',
    pattern: RegExp(r'\b(BorderRadius|Radius)\.circular\(\s*-?\.?\d')
  ),
  // A glass shape's radius (LiquidRoundedSuperellipse/Rectangle). 0 is
  // "no rounding" (the edge-to-edge bar), not a design value.
  (
    name: 'glass shape radius literal',
    pattern: RegExp(r'\bborderRadius:\s*(?:[1-9]|0\.\d*[1-9])')
  ),
  (name: 'fontSize literal', pattern: RegExp(r'\bfontSize:\s*-?\.?\d')),
  (
    name: 'letterSpacing literal',
    pattern: RegExp(r'\bletterSpacing:\s*-?\.?\d')
  ),
  (name: 'font family literal', pattern: RegExp(r'''\bfontFamily:\s*['"]''')),
  (
    name: 'font weight literal',
    pattern: RegExp(r'\bFontWeight\.(w[1-9]00|bold|normal)\b')
  ),
  (name: 'BoxShadow literal', pattern: RegExp(r'\bBoxShadow\(')),
  (name: 'glass settings literal', pattern: RegExp(r'\bLiquidGlassSettings\(')),
];

/// Allowed exceptions: file → line fragments that may match, with why.
const Map<String, List<({String fragment, String reason})>> _allow = {
  'lib/screens/pin/pin_viewport.dart': [
    (
      fragment: 'Color(0xFFFFFFFF)',
      reason: 'alpha stops of a dstIn ShaderMask that fades the scroll '
          'edge: only the alpha is used, the colour never shows',
    ),
    (
      fragment: 'Color(0x00FFFFFF)',
      reason: 'alpha stops of a dstIn ShaderMask (see above)',
    ),
  ],
  'lib/glass.dart': [
    (
      fragment: 'FontWeight.bold',
      reason: "withSystemBold mirrors the platform's Bold Text setting "
          '(what a Text paints under it), not a style decision',
    ),
  ],
  'lib/debug/duo_probe.dart': [
    (
      fragment: "fontFamily: 'Menlo'",
      reason: 'the diagnostics probe (TestFlight only) reads like a '
          'terminal in every style',
    ),
  ],
};

/// [source] without comments (`//`, `///`, `/* … */`), line numbers kept.
String _stripComments(String source) {
  final noBlocks = source.replaceAllMapped(
    RegExp(r'/\*[\s\S]*?\*/'),
    (m) => '\n' * '\n'.allMatches(m[0]!).length,
  );
  return noBlocks
      .split('\n')
      .map((line) => line.replaceFirst(RegExp(r'(^|\s)//.*$'), ''))
      .join('\n');
}

/// Every violation in lib/ outside lib/theme/ and lib/l10n/.
List<String> _violations() {
  final found = <String>[];
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final path = file.path.replaceAll(r'\', '/');
    if (path.startsWith('lib/theme/') || path.startsWith('lib/l10n/')) {
      continue;
    }
    final lines = _stripComments(file.readAsStringSync()).split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final rule in _rules) {
        if (!rule.pattern.hasMatch(line)) continue;
        final allowed =
            (_allow[path] ?? const []).any((a) => line.contains(a.fragment));
        if (!allowed) found.add('$path:${i + 1}: ${rule.name}: ${line.trim()}');
      }
    }
  }
  return found;
}

void main() {
  test('no visual literals outside lib/theme/ (use AppTokens.of(context))', () {
    final found = _violations();
    expect(found, isEmpty, reason: found.join('\n'));
  });

  test('every allow-list entry still matches something', () {
    for (final MapEntry(key: path, value: entries) in _allow.entries) {
      final text = _stripComments(File(path).readAsStringSync());
      for (final entry in entries) {
        expect(text.contains(entry.fragment), isTrue,
            reason: '$path no longer has "${entry.fragment}"; drop it from '
                'the allow-list');
      }
    }
  });

  test('the lint catches each kind of literal', () {
    const samples = {
      'Color(0x…) literal': 'color: Color(0xFF112233),',
      'Color.from… literal': 'Color.fromARGB(255, 1, 2, 3)',
      'Material Colors.* constant': 'color: Colors.white,',
      'radius literal': 'BorderRadius.circular(14)',
      'glass shape radius literal':
          'LiquidRoundedSuperellipse(borderRadius: 20)',
      'fontSize literal': 'TextStyle(fontSize: 22)',
      'letterSpacing literal': 'letterSpacing: -0.5,',
      'font family literal': "fontFamily: 'monospace',",
      'font weight literal': 'fontWeight: FontWeight.w600,',
      'BoxShadow literal': 'BoxShadow(blurRadius: 4)',
      'glass settings literal': 'LiquidGlassSettings(blur: 4)',
    };
    for (final rule in _rules) {
      expect(rule.pattern.hasMatch(samples[rule.name]!), isTrue,
          reason: rule.name);
    }
    // And lets token reads and "no colour" through.
    for (final ok in [
      'color: Colors.transparent,',
      'BorderRadius.circular(t.shapes.card)',
      'LiquidRoundedRectangle(borderRadius: 0)',
      'fontSize: t.text.title2,',
    ]) {
      expect(_rules.any((r) => r.pattern.hasMatch(ok)), isFalse, reason: ok);
    }
  });
}
