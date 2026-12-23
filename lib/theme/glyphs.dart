// The app's glyph set, drawn from the path data of docs/design/DESIGN.md §3.9
// (the same SVG paths as the mockups), so the app and the boards match on
// iOS and Android alike. Outline glyphs on a 24-unit grid, stroke 1.75
// (2 inside signal tiles), round caps and joins.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// One drawable piece of a glyph.
sealed class _Part {
  const _Part({this.fill = false, this.fillable = false});

  /// Drawn filled (solid dots), not stroked.
  final bool fill;

  /// Gets the 20 % "filled look" when the glyph is shown selected (§5.20).
  final bool fillable;

  void addTo(Path path);
}

class _D extends _Part {
  const _D(this.d, {super.fillable});
  final String d;
  @override
  void addTo(Path path) => path.addPath(SvgPathParser.parse(d), Offset.zero);
}

class _Circle extends _Part {
  const _Circle(this.cx, this.cy, this.r, {super.fill, super.fillable});
  final double cx, cy, r;
  @override
  void addTo(Path path) =>
      path.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
}

class _Ellipse extends _Part {
  const _Ellipse(this.cx, this.cy, this.rx, this.ry);
  final double cx, cy, rx, ry;
  @override
  void addTo(Path path) => path.addOval(
      Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2));
}

class _Rect extends _Part {
  const _Rect(this.x, this.y, this.w, this.h, this.rx, {super.fillable});
  final double x, y, w, h, rx;
  @override
  void addTo(Path path) => path.addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(x, y, w, h), Radius.circular(rx)));
}

/// The glyphs of §3.9 (names follow the SF Symbols they stand in for).
enum AppGlyph {
  chevronBackward([_D('M15 5l-7 7 7 7')]),
  chevronForward([_D('M9 5l7 7-7 7')]),
  chevronDown([_D('M6 9l6 6 6-6')]),
  ellipsis([
    _Circle(6, 12, 1.7, fill: true),
    _Circle(12, 12, 1.7, fill: true),
    _Circle(18, 12, 1.7, fill: true),
  ]),
  xmark([_D('M6 6l12 12M18 6L6 18')]),
  checkmark([_D('M5 12.5l4.5 4.5L19 7.5')]),
  shieldCheck([
    _D('M12 3l7 3v5.5c0 4.4-3 8-7 9.5-4-1.5-7-5.1-7-9.5V6z', fillable: true),
    _D('M8.8 12.2l2.2 2.2 4.2-4.4'),
  ]),
  triangleExclamation([
    _D('M12 4L2.8 19.5h18.4z', fillable: true),
    _D('M12 10v4.5'),
    _Circle(12, 17, 1, fill: true),
  ]),
  octagonX([
    _D('M8.3 3h7.4L21 8.3v7.4L15.7 21H8.3L3 15.7V8.3z', fillable: true),
    _D('M9.5 9.5l5 5M14.5 9.5l-5 5'),
  ]),
  rectangleStack([
    _D('M4 9h16v11H4z', fillable: true),
    _D('M6.5 6h11'),
    _D('M9 3h6'),
  ]),
  circleCheck([
    _Circle(12, 12, 9, fillable: true),
    _D('M8 12.3l2.7 2.7L16 9.6'),
  ]),
  circleX([
    _Circle(12, 12, 9, fillable: true),
    _D('M9 9l6 6M15 9l-6 6'),
  ]),
  clock([_Circle(12, 12, 9, fillable: true), _D('M12 7v5l3.5 2')]),
  hourglass([
    _D('M7 3h10M7 21h10M8 3v2.5c0 2.5 4 4 4 6.5s-4 4-4 6.5V21'
        'M16 3v2.5c0 2.5-4 4-4 6.5s4 4 4 6.5V21'),
  ]),
  tray([
    _D('M3 13l2.5-7h13L21 13v6H3z', fillable: true),
    _D('M3 13h5l1.5 2.5h5L16 13h5'),
  ]),
  keyHorizontal([
    _Circle(7.5, 12, 3.5, fillable: true),
    _D('M11 12h10M17 12v3M20 12v2.5'),
  ]),
  gearshape([
    _Circle(12, 12, 3),
    _Circle(12, 12, 7, fillable: true),
    _D('M12 2.5v2.5M12 19v2.5M2.5 12H5M19 12h2.5M5.3 5.3l1.8 1.8'
        'M16.9 16.9l1.8 1.8M5.3 18.7l1.8-1.8M16.9 7.1l1.8-1.8'),
  ]),
  laptopcomputer([_D('M5 6h14v9H5z'), _D('M2.5 18h19')]),
  desktopcomputer([_D('M3 4.5h18v11H3z'), _D('M9 20h6M12 15.5V20')]),
  iphone([_Rect(7, 2.5, 10, 19, 2.5), _D('M11 5h2')]),
  globe([_Circle(12, 12, 9), _D('M3 12h18'), _Ellipse(12, 12, 4, 9)]),
  network([
    _Circle(12, 5, 2),
    _Circle(5, 19, 2),
    _Circle(19, 19, 2),
    _D('M12 7v5M5 17v-2.5h14V17'),
  ]),
  touchid([
    _D('M12 4a7 7 0 0 1 7 7v1.5M5 11a7 7 0 0 1 3.5-6'
        'M12 8a3.5 3.5 0 0 1 3.5 3.5V14c0 2-.6 3.8-1.6 5.3'
        'M8.5 11.5A3.5 3.5 0 0 1 9.4 9M12 11.5V14c0 2.6-.9 4.9-2.4 6.5'
        'M8.5 14c0 1.7-.6 3.2-1.6 4.4M5 14.5c0 .9-.2 1.7-.5 2.5'),
  ]),
  faceid([
    _D('M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2'
        'M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2'
        'M9 9.5v1M15 9.5v1M12 9.5v3.5h-1M9 15.5a4 4 0 0 0 6 0'),
  ]),
  lock([
    _Rect(5, 10.5, 14, 10, 2.5, fillable: true),
    _D('M8 10.5V8a4 4 0 0 1 8 0v2.5'),
  ]),
  eye([
    _D('M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z'),
    _Circle(12, 12, 3),
  ]),
  eyeSlash([
    _D('M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z'),
    _Circle(12, 12, 3),
    _D('M4 4l16 16'),
  ]),
  rectangleSlash([
    _D('M3.5 6h17v10.5h-17z'),
    _D('M8 20h8'),
    _D('M4 4l16 16'),
  ]),
  radiowaves([
    _Circle(12, 12, 1.8, fill: true),
    _D('M8.5 8.5a5 5 0 0 0 0 7M15.5 8.5a5 5 0 0 1 0 7'
        'M5.6 5.6a9 9 0 0 0 0 12.8M18.4 5.6a9 9 0 0 1 0 12.8'),
  ]),
  wifiSlash([
    _D('M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0'
        'M8.6 15.8a5 5 0 0 1 6.8 0'),
    _Circle(12, 19, 1, fill: true),
    _D('M4 4l16 16'),
  ]),
  arrowUpRight([_D('M8 16L16 8M9 8h7v7')]),
  // "Check now" (§13 A11): a clockwise turn with its head at the top.
  arrowClockwise([
    _D('M21.2 5.3v5h-5'),
    _D('M19.1 14.5a7.5 7.5 0 1 1-1.8-7.8l3.9 3.6'),
  ]),
  eraser([
    _D('M14.5 4.5l5 5-9 9H6l-2.5-2.5z', fillable: true),
    _D('M9 9.5l5 5'),
    _D('M10.5 18.5h9'),
  ]),
  docOnDoc([_D('M9 8h10v12H9z'), _D('M5 16V4h10')]),
  infoCircle([
    _Circle(12, 12, 9, fillable: true),
    _D('M12 11v5.5'),
    _Circle(12, 7.8, 1, fill: true),
  ]),
  arrowsSwap([
    _D('M4 8h14M14.5 4.5L18 8l-3.5 3.5M20 16H6M9.5 12.5L6 16l3.5 3.5'),
  ]),
  listNumber([
    _D('M10 6h10M10 12h10M10 18h10M5 4.5v3.5M4 14h2l-2 3h2'),
  ]),
  usbkey([
    _Rect(3, 8, 12, 8, 2, fillable: true),
    _D('M15 10h5v4h-5'),
    _Circle(8, 12, 1.5),
  ]),
  grid([
    _Circle(6, 6, 1.2, fill: true),
    _Circle(12, 6, 1.2, fill: true),
    _Circle(18, 6, 1.2, fill: true),
    _Circle(6, 12, 1.2, fill: true),
    _Circle(12, 12, 1.2, fill: true),
    _Circle(18, 12, 1.2, fill: true),
    _Circle(6, 18, 1.2, fill: true),
    _Circle(12, 18, 1.2, fill: true),
    _Circle(18, 18, 1.2, fill: true),
  ]),
  envelope([_D('M3.5 6h17v12h-17z'), _D('M3.5 6.5l8.5 6 8.5-6')]),
  numberSquare([_Rect(4, 4, 16, 16, 4), _D('M9 9h6M9 12h6M9 15h4')]),
  lifepreserver([
    _Circle(12, 12, 9),
    _Circle(12, 12, 4),
    _D('M5.6 5.6l3.6 3.6M14.8 14.8l3.6 3.6M18.4 5.6l-3.6 3.6'
        'M9.2 14.8l-3.6 3.6'),
  ]),
  server([
    _Rect(4, 4, 16, 7, 2),
    _Rect(4, 13, 16, 7, 2),
    _Circle(8, 7.5, 1, fill: true),
    _Circle(8, 16.5, 1, fill: true),
  ]),
  docBadge([_D('M6 3h8l4 4v14H6z'), _D('M14 3v4h4'), _Circle(12, 14, 2.5)]);

  const AppGlyph(this._parts);
  final List<_Part> _parts;

  /// Glyphs that point along the reading direction and mirror in RTL.
  bool get mirrorsInRtl =>
      this == chevronBackward || this == chevronForward || this == arrowUpRight;
}

/// Draws an [AppGlyph] at [size] (logical px, square) in [color].
class Glyph extends StatelessWidget {
  const Glyph(
    this.glyph, {
    super.key,
    this.size = 20,
    this.color,
    this.strokeWidth = 1.75,
    this.filled = false,
    this.semanticLabel,
    this.progress = 1,
  });

  final AppGlyph glyph;
  final double size;

  /// How much of each stroke is drawn, 0 → 1 (the outcome tile draws its
  /// check on, §13 A10); solid parts fade in with it.
  final double progress;

  /// Defaults to the ambient [IconTheme] colour.
  final Color? color;

  /// In 24-unit glyph space (§3.9: 1.75, 2 inside signal tiles).
  final double strokeWidth;

  /// The "filled look" of a selected tab (§5.20): stroke + 20 % fill.
  final bool filled;

  /// Null = decorative (excluded from semantics).
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFF000000);
    final rtl = Directionality.maybeOf(context) == TextDirection.rtl;
    Widget paint = CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(glyph, c, strokeWidth, filled, progress),
    );
    if (rtl && glyph.mirrorsInRtl) {
      paint = Transform.flip(flipX: true, child: paint);
    }
    if (semanticLabel == null) return ExcludeSemantics(child: paint);
    return Semantics(label: semanticLabel, image: true, child: paint);
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(
      this.glyph, this.color, this.strokeWidth, this.filled, this.progress);

  final AppGlyph glyph;
  final Color color;
  final double strokeWidth;
  final bool filled;
  final double progress;

  static final Map<AppGlyph, List<Path>> _cache = {};

  List<Path> _paths() => _cache.putIfAbsent(glyph, () {
        return [
          for (final p in glyph._parts) Path()..also(p.addTo),
        ];
      });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.save();
    canvas.scale(s, s);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color
      ..isAntiAlias = true;
    final solid = Paint()
      ..style = PaintingStyle.fill
      ..color = color
      ..isAntiAlias = true;
    final wash = Paint()
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: color.a * 0.2)
      ..isAntiAlias = true;
    final paths = _paths();
    final p = progress.clamp(0.0, 1.0);
    if (p < 1) {
      solid.color = color.withValues(alpha: color.a * p);
      wash.color = color.withValues(alpha: color.a * 0.2 * p);
    }
    for (var i = 0; i < paths.length; i++) {
      final part = glyph._parts[i];
      if (part.fill) {
        canvas.drawPath(paths[i], solid);
        continue;
      }
      if (filled && part.fillable) canvas.drawPath(paths[i], wash);
      canvas.drawPath(p < 1 ? _partial(paths[i], p) : paths[i], stroke);
    }
    canvas.restore();
  }

  /// The first [p] of every contour of [path].
  static Path _partial(Path path, double p) {
    final out = Path();
    for (final m in path.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * p), Offset.zero);
    }
    return out;
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.filled != filled ||
      old.progress != progress;
}

extension on Path {
  void also(void Function(Path) f) => f(this);
}

/// A small SVG path-data parser (M L H V C S Q T A Z, absolute and relative),
/// enough for the glyph paths of §3.9.
class SvgPathParser {
  SvgPathParser._(this._src);

  final String _src;
  int _i = 0;

  static final Map<String, Path> _memo = {};

  static Path parse(String d) =>
      Path.from(_memo.putIfAbsent(d, () => SvgPathParser._(d)._run()));

  bool get _done {
    _skipSeparators();
    return _i >= _src.length;
  }

  void _skipSeparators() {
    while (_i < _src.length) {
      final c = _src.codeUnitAt(_i);
      if (c == 0x20 || c == 0x2C || c == 0x0A || c == 0x0D || c == 0x09) {
        _i++;
      } else {
        break;
      }
    }
  }

  double _number() {
    _skipSeparators();
    final start = _i;
    if (_i < _src.length && (_src[_i] == '-' || _src[_i] == '+')) _i++;
    var seenDot = false;
    while (_i < _src.length) {
      final c = _src[_i];
      if (c == '.') {
        if (seenDot) break;
        seenDot = true;
        _i++;
      } else if ('0123456789'.contains(c)) {
        _i++;
      } else if (c == 'e' || c == 'E') {
        _i++;
        if (_i < _src.length && (_src[_i] == '-' || _src[_i] == '+')) _i++;
      } else {
        break;
      }
    }
    return double.parse(_src.substring(start, _i));
  }

  bool _flag() {
    _skipSeparators();
    final c = _src[_i++];
    return c == '1';
  }

  Path _run() {
    final path = Path();
    var cx = 0.0, cy = 0.0; // current point
    var sx = 0.0, sy = 0.0; // subpath start
    double? lastCtrlX, lastCtrlY; // for S / T reflection
    String? lastCmd;
    String? cmd;
    while (!_done) {
      final ch = _src[_i];
      if (RegExp(r'[MmLlHhVvCcSsQqTtAaZz]').hasMatch(ch)) {
        cmd = ch;
        _i++;
      } else if (cmd == null) {
        throw FormatException('path data must start with a command', _src);
      } else if (cmd == 'M') {
        cmd = 'L'; // implicit lineto after moveto
      } else if (cmd == 'm') {
        cmd = 'l';
      }
      final rel = cmd.toLowerCase() == cmd && cmd != 'z';
      final ox = rel ? cx : 0.0, oy = rel ? cy : 0.0;
      switch (cmd.toUpperCase()) {
        case 'M':
          cx = ox + _number();
          cy = oy + _number();
          path.moveTo(cx, cy);
          sx = cx;
          sy = cy;
          lastCtrlX = lastCtrlY = null;
        case 'L':
          cx = ox + _number();
          cy = oy + _number();
          path.lineTo(cx, cy);
          lastCtrlX = lastCtrlY = null;
        case 'H':
          cx = (rel ? cx : 0) + _number();
          path.lineTo(cx, cy);
          lastCtrlX = lastCtrlY = null;
        case 'V':
          cy = (rel ? cy : 0) + _number();
          path.lineTo(cx, cy);
          lastCtrlX = lastCtrlY = null;
        case 'C':
          final x1 = ox + _number(), y1 = oy + _number();
          final x2 = ox + _number(), y2 = oy + _number();
          cx = ox + _number();
          cy = oy + _number();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
          lastCtrlX = x2;
          lastCtrlY = y2;
        case 'S':
          final reflect = lastCmd != null && 'CcSs'.contains(lastCmd);
          final x1 = reflect ? 2 * cx - lastCtrlX! : cx;
          final y1 = reflect ? 2 * cy - lastCtrlY! : cy;
          final x2 = ox + _number(), y2 = oy + _number();
          cx = ox + _number();
          cy = oy + _number();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
          lastCtrlX = x2;
          lastCtrlY = y2;
        case 'Q':
          final x1 = ox + _number(), y1 = oy + _number();
          cx = ox + _number();
          cy = oy + _number();
          path.quadraticBezierTo(x1, y1, cx, cy);
          lastCtrlX = x1;
          lastCtrlY = y1;
        case 'T':
          final reflect = lastCmd != null && 'QqTt'.contains(lastCmd);
          final x1 = reflect ? 2 * cx - lastCtrlX! : cx;
          final y1 = reflect ? 2 * cy - lastCtrlY! : cy;
          cx = ox + _number();
          cy = oy + _number();
          path.quadraticBezierTo(x1, y1, cx, cy);
          lastCtrlX = x1;
          lastCtrlY = y1;
        case 'A':
          final rx = _number(), ry = _number();
          final rot = _number();
          final large = _flag();
          final sweep = _flag();
          cx = ox + _number();
          cy = oy + _number();
          path.arcToPoint(
            Offset(cx, cy),
            radius: Radius.elliptical(rx, ry),
            rotation: rot * math.pi / 180,
            largeArc: large,
            clockwise: sweep,
          );
          lastCtrlX = lastCtrlY = null;
        case 'Z':
          path.close();
          cx = sx;
          cy = sy;
          lastCtrlX = lastCtrlY = null;
      }
      // Coordinates that follow without a new letter repeat the command.
      lastCmd = cmd;
    }
    return path;
  }
}
