// The phrase plate and the type-word field (DESIGN.md §5.5, §5.6, §13 A11):
// the hero of Verify. The phrase is always LTR, all five words look the
// same, none is highlighted, and the words are the largest type on the
// screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/ds.dart';
import '../haptics.dart';
import 'motion.dart';

/// Grid of the phrase wells.
enum WellGrid {
  /// 2 + 2 + 1 (iPhone, Duo cover, spread right page).
  compact,

  /// 3 + 2 (Stand / Desk).
  stand,

  /// One column (accessibility text sizes).
  single,
}

/// Picks the phrase size (§5.5 auto-fit): the largest of {22, 24, 28, 30}
/// not above [maxSize] with `0.6 × size × 9 + 42 ≤ wellWidth` (Desk:
/// + 37 with padding 10).
double fitPhraseSize(double wellWidth,
    {double maxSize = 24, bool desk = false}) {
  for (final s in const [30.0, 28.0, 24.0, 22.0]) {
    if (s > maxSize) continue;
    if (0.6 * s * 9 + (desk ? 37 : 42) <= wellWidth) return s;
  }
  return 22;
}

/// Well height for a phrase size (§5.5 table); [typing] = 40.
double wellHeightFor(double size, {bool typing = false}) {
  if (typing) return 40;
  return switch (size) { >= 30 => 60, >= 28 => 56, >= 24 => 52, _ => 48 };
}

/// The five numbered words in recessed wells.
class PhraseWells extends StatelessWidget {
  const PhraseWells({
    super.key,
    required this.words,
    this.maskedIndex,
    this.grid = WellGrid.compact,
    this.maxSize = 24,
    this.desk = false,
    this.typing = false,
    this.dimmed = false,
    required this.maskedHint,
    required this.wordLabel,
    this.maskedSemantics,
    this.revealMasked = false,
    this.entranceFrom,
  });

  /// The phrase words in order (normally five).
  final List<String> words;

  /// The word was typed right: the masked well shows it (§13 A10).
  final bool revealMasked;

  /// The first well's slot in the surrounding [EntranceScope]; the wells
  /// cascade from there, one slot each. Null: no entrance.
  final int? entranceFrom;

  /// 0-based index of the word to type from the other screen; null = none.
  final int? maskedIndex;
  final WellGrid grid;

  /// The frame's phrase size (OUT/INL 22, PH 24, INP 28, Desk 30).
  final double maxSize;
  final bool desk;

  /// Compare-and-type mode: wells 40 tall at 22 pt.
  final bool typing;

  /// Record of an answered/vanished request: words in label2.
  final bool dimmed;

  /// "other screen" inside the masked well.
  final String maskedHint;

  /// Semantics per word: (number, word) → "Word 1, lantern".
  final String Function(int number, String word) wordLabel;

  /// Semantics of the masked well, e.g. "Word 3, hidden. Type it from the
  /// other screen."
  final String Function(int number)? maskedSemantics;

  @override
  Widget build(BuildContext context) {
    final grid = MediaQuery.textScalerOf(context).scale(17) > 17 * 1.6
        ? WellGrid.single
        : this.grid;
    // The phrase is LTR in every locale (R3), for screen readers too: its
    // container orders the words left to right (1 … 5), not the locale's
    // way.
    return Semantics(
      identifier: 'fingerprint_phrase',
      container: true,
      textDirection: TextDirection.ltr,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: grid == WellGrid.single ? _column(context) : _plate(context),
      ),
    );
  }

  /// The masked word: hidden (dashed capsule) or, typed right, the word
  /// flipping in (§13 A10, A11).
  Widget _maybeMasked(
      BuildContext context, int k, Widget plain, Widget hidden) {
    if (k != maskedIndex) return plain;
    final masked = revealMasked
        ? KeyedSubtree(key: const ValueKey('masked_revealed'), child: plain)
        : hidden;
    if (!Motion.on(context)) return masked;
    return AnimatedSwitcher(
      duration: DsMotion.reveal,
      switchInCurve: DsMotion.enterCurve,
      transitionBuilder: (child, a) => AnimatedBuilder(
        animation: a,
        child: child,
        builder: (context, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateX((1 - a.value) * math.pi / 2),
          child: Opacity(opacity: a.value.clamp(0.0, 1.0), child: child),
        ),
      ),
      child: masked,
    );
  }

  Widget _entering(int k, Widget w) => entranceFrom == null
      ? w
      : EntranceItem(
          index: entranceFrom! + k, scaleFrom: DsMotion.wordFrom, child: w);

  /// §13 A11: one plate (`well`, radius 20) with the words in centred
  /// lines, 2 + 2 + 1 (3 + 2 on Stand / Desk). All words look the same; the
  /// masked one is a dashed `tint` capsule.
  Widget _plate(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return LayoutBuilder(builder: (context, box) {
      final inner = box.maxWidth - 2 * DsSize.cardInset;
      final gap = typing ? 8.0 : 14.0;
      final size = typing ? 22.0 : maxSize;
      final tokenH = typing ? 34.0 : (size * 1.55).roundToDouble();
      final numberStyle = ds.text.monoNumeral.copyWith(color: c.label2);
      final wordStyle =
          ds.text.monoPhrase(size).copyWith(color: dimmed ? c.label2 : c.label);
      final hintStyle = ds.text.footnote.copyWith(color: c.label2);
      // 2 + 2 + 1 (compact, the spread's page), 3 + 2 (Stand / Desk); a
      // line too wide for the plate is drawn smaller, never cut.
      final per = grid == WellGrid.stand ? 3 : 2;
      final lines = <List<int>>[
        for (var i = 0; i < words.length; i += per)
          [for (var k = i; k < i + per && k < words.length; k++) k],
      ];
      Widget token(int k) {
        final plain = _Word(
          key: ValueKey('fingerprint_tile_$k'),
          number: k + 1,
          word: words[k],
          height: tokenH,
          numberStyle: numberStyle,
          wordStyle: wordStyle,
          semantics: wordLabel(k + 1, words[k]),
        );
        final hidden = _MaskedWord(
          key: const ValueKey('masked_hidden'),
          number: k + 1,
          height: tokenH,
          numberStyle: numberStyle,
          markStyle: wordStyle.copyWith(color: c.tint),
          hintStyle: hintStyle,
          hint: maskedHint,
          semantics: maskedSemantics?.call(k + 1),
        );
        return _entering(k, _maybeMasked(context, k, plain, hidden));
      }

      // One scale for every line (R3: no word smaller than another): the
      // lines are drawn as one block, made smaller only if a line is
      // wider than the plate.
      final rows = <Widget>[];
      for (final line in lines) {
        if (rows.isNotEmpty) rows.add(SizedBox(height: typing ? 2 : 6));
        rows.add(Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, k) in line.indexed) ...[
            if (i > 0) SizedBox(width: gap),
            token(k),
          ],
        ]));
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.well,
          borderRadius: DsRadius.cardAll,
          border: Border.all(color: c.wellEdge),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: DsSize.cardInset, vertical: typing ? 6 : 12),
          child: Center(
            child: SizedBox(
              width: inner,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: rows),
              ),
            ),
          ),
        ),
      );
    });
  }

  /// Accessibility text sizes: one word per well, one column.
  Widget _column(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final size =
          typing ? 22.0 : fitPhraseSize(w, maxSize: maxSize, desk: desk);
      final h = wellHeightFor(size, typing: typing);
      final rows = <Widget>[];
      for (var k = 0; k < words.length; k++) {
        final plain = _Well(
            key: ValueKey('fingerprint_tile_$k'),
            number: k + 1,
            word: words[k],
            size: size,
            dimmed: dimmed,
            padding: desk ? 10 : 12,
            semantics: wordLabel(k + 1, words[k]));
        final hidden = _MaskedWell(
            key: const ValueKey('masked_hidden'),
            number: k + 1,
            size: size,
            hint: maskedHint,
            semantics: maskedSemantics?.call(k + 1));
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
        rows.add(SizedBox(
            width: w,
            height: h,
            child: _entering(k, _maybeMasked(context, k, plain, hidden))));
      }
      return Column(mainAxisSize: MainAxisSize.min, children: rows);
    });
  }
}

/// One word on the plate (§13 A11): its number in `monoNumeral` `label2`,
/// then the word in `monoPhrase`, on one baseline.
class _Word extends StatelessWidget {
  const _Word({
    super.key,
    required this.number,
    required this.word,
    required this.height,
    required this.numberStyle,
    required this.wordStyle,
    required this.semantics,
  });

  static const double padH = 4, gap = 5;

  final int number;
  final String word;
  final double height;
  final TextStyle numberStyle, wordStyle;
  final String semantics;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: semantics,
        excludeSemantics: true,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: padH),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$number',
                    key: ValueKey('fingerprint_number_${number - 1}'),
                    style: numberStyle),
                const SizedBox(width: gap),
                Text(word, maxLines: 1, softWrap: false, style: wordStyle),
              ],
            ),
          ),
        ),
      );
}

/// The word to type, hidden (§13 A11): a dashed `tint` capsule with its
/// number, a "?" and "other screen". Its width says nothing about the
/// word's length.
class _MaskedWord extends StatelessWidget {
  const _MaskedWord({
    super.key,
    required this.number,
    required this.height,
    required this.numberStyle,
    required this.markStyle,
    required this.hintStyle,
    required this.hint,
    this.semantics,
  });

  static const double padH = 12;

  final int number;
  final double height;
  final TextStyle numberStyle, markStyle, hintStyle;
  final String hint;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: semantics != null,
      child: CustomPaint(
        painter: _DashedBorder(color: c.tint, radius: height / 2),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: padH),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$number', style: numberStyle),
                const SizedBox(width: _Word.gap),
                Text('?', style: markStyle),
                const SizedBox(width: 6),
                Text(hint, maxLines: 1, style: hintStyle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Well extends StatelessWidget {
  const _Well({
    super.key,
    required this.number,
    required this.word,
    required this.size,
    required this.dimmed,
    required this.padding,
    required this.semantics,
  });

  final int number;
  final String word;
  final double size;
  final bool dimmed;
  final double padding;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.well,
          borderRadius: DsRadius.wellAll,
          border: Border.all(color: c.wellEdge),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          child: Row(children: [
            SizedBox(
              width: 12,
              child: Text('$number',
                  key: ValueKey('fingerprint_number_${number - 1}'),
                  style: ds.text.monoNumeral.copyWith(color: c.label2)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(word,
                    maxLines: 1,
                    softWrap: false,
                    style: ds.text
                        .monoPhrase(size)
                        .copyWith(color: dimmed ? c.label2 : c.label)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MaskedWell extends StatelessWidget {
  const _MaskedWell({
    super.key,
    required this.number,
    required this.size,
    required this.hint,
    this.semantics,
  });

  final int number;
  final double size;
  final String hint;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: semantics != null,
      child: CustomPaint(
        painter: _DashedBorder(color: c.label2, radius: DsRadius.well.x),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            SizedBox(
              width: 12,
              child: Text('$number',
                  style: ds.text.monoNumeral.copyWith(color: c.label2)),
            ),
            const SizedBox(width: 6),
            Text('?',
                style: ds.text.monoPhrase(size).copyWith(color: c.label2)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ds.text.footnote.copyWith(color: c.label2)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    const w = Ds.maskedBorder;
    final rect = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(w / 2), Radius.circular(radius));
    final path = Path()..addRRect(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = color;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// Small read-only wells for History detail (§5.5): 36 tall, 3 + 2.
class SmallWells extends StatelessWidget {
  const SmallWells({super.key, required this.words, required this.wordLabel});

  final List<String> words;
  final String Function(int number, String word) wordLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(builder: (context, box) {
        const gap = 8.0;
        final w = (box.maxWidth - gap * 2) / 3;
        Widget well(int k) => Semantics(
              container: true,
              label: wordLabel(k + 1, words[k]),
              excludeSemantics: true,
              child: Container(
                width: w,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: c.well,
                  borderRadius: DsRadius.wellAll,
                  border: Border.all(color: c.wellEdge),
                ),
                child: Row(children: [
                  Text('${k + 1}',
                      style: ds.text.monoNumeral.copyWith(color: c.label2)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(words[k], style: ds.text.monoDataStrong),
                    ),
                  ),
                ]),
              ),
            );
        final rows = <Widget>[];
        for (var i = 0; i < words.length; i += 3) {
          if (rows.isNotEmpty) rows.add(const SizedBox(height: gap));
          rows.add(Row(children: [
            for (var j = i; j < i + 3 && j < words.length; j++) ...[
              if (j > i) const SizedBox(width: gap),
              well(j),
            ],
          ]));
        }
        return Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: rows);
      }),
    );
  }
}

/// Normalises a typed word for comparison: trimmed, case-insensitive.
String normalizeWord(String s) => s.trim().toLowerCase();

/// The type-word field (§5.6): typing word N from the other screen unlocks
/// Approve. Matching is case-insensitive and trimmed; a mismatch shows after
/// Done or 9 characters.
class TypeWordField extends StatefulWidget {
  const TypeWordField({
    super.key,
    required this.expected,
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    required this.mismatchText,
    required this.onMatchChanged,
    this.onPage = true,
  });

  /// The masked word.
  final String expected;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// "Type word 3 from the other screen".
  final String placeholder;

  /// "Doesn't match word 3. Check the other screen."
  final String mismatchText;
  final ValueChanged<bool> onMatchChanged;

  /// On page (Verify) the field is `control`; on ground (Stand decide zone)
  /// it is `field`.
  final bool onPage;

  @override
  State<TypeWordField> createState() => _TypeWordFieldState();
}

class _TypeWordFieldState extends State<TypeWordField> {
  bool _submitted = false;
  bool _matched = false;

  /// Each new "doesn't match" shakes the field once (§13 A11).
  bool _wasMismatch = false;
  int _shakes = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    widget.focusNode.addListener(_onFocus);
    _matched = _match();
  }

  @override
  void didUpdateWidget(TypeWordField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
    if (old.expected != widget.expected) _onText();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  bool _match() =>
      normalizeWord(widget.controller.text) == normalizeWord(widget.expected);

  void _onText() {
    final m = _match();
    if (m != _matched) {
      _matched = m;
      widget.onMatchChanged(m);
      if (m) Haptics.success();
    }
    if (mounted) setState(() {});
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final text = widget.controller.text;
    final showMismatch = !_matched &&
        text.trim().isNotEmpty &&
        (_submitted || text.trim().length >= 9);
    if (showMismatch && !_wasMismatch) {
      _shakes++;
      Haptics.warning();
    }
    _wasMismatch = showMismatch;
    final focused = widget.focusNode.hasFocus;
    final field = Container(
      height: DsSize.field,
      decoration: BoxDecoration(
        color: widget.onPage ? c.control : c.field,
        borderRadius: DsRadius.wellAll,
        border: focused
            ? Border.all(color: c.tint, width: Ds.focusRing)
            : (showMismatch ? Border.all(color: c.danger) : null),
      ),
      padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
      alignment: AlignmentDirectional.centerStart,
      child: Row(children: [
        Expanded(
          child: Stack(alignment: AlignmentDirectional.centerStart, children: [
            // The placeholder is body text, not the typed word's mono face.
            if (text.isEmpty)
              IgnorePointer(
                child: Text(widget.placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ds.text.body.copyWith(color: c.label2)),
              ),
            TextField(
              controller: widget.controller,
              focusNode: widget.focusNode,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(32)],
              textDirection: TextDirection.ltr,
              style: ds.text.monoTyped,
              cursorColor: c.tint,
              onSubmitted: (_) => setState(() => _submitted = true),
              // The hint stays for screen readers; the visible one is above.
              // The field draws its own ring: no theme border reaches the
              // collapsed TextField (no second outline inside the ring).
              decoration: InputDecoration.collapsed(
                hintText: widget.placeholder,
                hintStyle: const TextStyle(color: Colors.transparent),
              ).copyWith(
                filled: false,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
            ),
          ]),
        ),
        if (_matched)
          PopOnChange(
            value: true,
            child: Glyph(AppGlyph.circleCheck, size: 20, color: c.success),
          ),
      ]),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShakeOnChange(trigger: _shakes == 0 ? null : _shakes, child: field),
        if (showMismatch)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Row(children: [
                Glyph(AppGlyph.octagonX, size: 14, color: c.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(widget.mismatchText,
                      style: ds.text.footnote.copyWith(color: c.danger)),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}
