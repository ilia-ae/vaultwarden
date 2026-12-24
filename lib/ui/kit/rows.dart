// List rows of "Cover & Signal" (DESIGN.md §5.10 request row, §5.11
// history row, §5.13 status header, §5.16 settings rows). Rows never draw
// their box or hairlines: put them in an InsetBox (on ground) or RuledRows
// (on page) with the divider indent of the row's text start.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/ds.dart';
import '../../theme/ds_nav.dart';
import 'controls.dart' show DsSpinner;
import 'motion.dart' show LiveGlyph, SpinGlyph;
import 'signal.dart';
import 'surface.dart';

/// Wraps [s] in a Unicode left-to-right isolate (IPs, emails, serials and
/// digits stay LTR inside RTL text, §3.4).
String ltrIsolate(String s) => '\u2066$s\u2069';

/// [text] shortened in the middle ("alex.long…example.com") so that it fits
/// [maxWidth] on one line in [style]. Returns [text] when it fits.
String middleEllipsize(
  String text, {
  required TextStyle style,
  required double maxWidth,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
  String ellipsis = '…',
}) {
  final painter = TextPainter(
      textDirection: textDirection, textScaler: textScaler, maxLines: 1);
  double widthOf(String s) {
    painter.text = TextSpan(text: s, style: style);
    painter.layout();
    return painter.width;
  }

  try {
    if (widthOf(text) <= maxWidth) return text;
    final chars = text.characters.toList();
    String cut(int keep) {
      final head = (keep + 1) ~/ 2;
      final tail = keep - head;
      return chars.take(head).join() +
          ellipsis +
          chars.skip(chars.length - tail).join();
    }

    var lo = 0, hi = chars.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (widthOf(cut(mid)) <= maxWidth) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return cut(lo);
  } finally {
    painter.dispose();
  }
}

/// One line of text truncated in the middle (emails, §5.13). Screen readers
/// get the whole text.
class MiddleEllipsisText extends StatelessWidget {
  const MiddleEllipsisText(this.text,
      {super.key, required this.style, this.isolateLtr = true});

  final String text;
  final TextStyle style;

  /// Keep the text an LTR isolate (emails, URLs) in RTL locales.
  final bool isolateLtr;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final full = DefaultTextStyle.of(context).style.merge(style);
      // An LTR run (emails, URLs) is its own LTR paragraph, not an isolate
      // inside an RTL one: laid out at its own width, an RTL paragraph with
      // the isolate marks cut the last character ("alex@example.co", the
      // 1.2.0 (46) Arabic store captures).
      final direction =
          isolateLtr ? TextDirection.ltr : Directionality.of(context);
      final shown = constraints.maxWidth.isFinite
          ? middleEllipsize(
              text,
              style: full,
              maxWidth: constraints.maxWidth,
              textScaler: MediaQuery.textScalerOf(context),
              textDirection: direction,
            )
          : text;
      return Semantics(
        label: text,
        excludeSemantics: true,
        child: Text(
          shown,
          style: style,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
          textDirection: direction,
        ),
      );
    });
  }
}

/// The 13 pt row chevron (`label2`, stroke 2), mirrored in RTL.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key, this.glyph = AppGlyph.chevronForward});

  final AppGlyph glyph;

  @override
  Widget build(BuildContext context) => Glyph(glyph,
      size: DsNavSize.chevron,
      color: Ds.of(context).colors.label2,
      strokeWidth: 2);
}

/// The selected-row wash: `selectWash`, inset 4, radius 12 (§5.10).
class _Wash extends StatelessWidget {
  const _Wash();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(DsNavSize.selectInset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Ds.of(context).colors.selectWash,
            borderRadius: const BorderRadius.all(DsNavRadius.selectWash),
          ),
        ),
      );
}

/// A tappable row: [Pressable] with the `controlPressed` fill, one
/// semantics node carrying [identifier] and the selected / toggled state.
class _RowShell extends StatelessWidget {
  const _RowShell({
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.identifier,
    this.selected,
    this.toggled,
    this.button = true,
    this.wash,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final String? identifier;
  final bool? selected;
  final bool? toggled;
  final bool button;

  /// Drawn behind the content (selected wash, arrival highlight).
  final Widget? wash;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    return Semantics(
      container: true,
      identifier: identifier,
      selected: selected,
      toggled: toggled,
      child: Pressable(
        onTap: onTap,
        color: Colors.transparent,
        pressedColor: c.controlPressed,
        semanticLabel: semanticLabel,
        excludeChildSemantics: semanticLabel != null,
        button: button,
        child: wash == null
            ? child
            : Stack(children: [Positioned.fill(child: wash!), child]),
      ),
    );
  }
}

// ───────────────────────────── §5.10 request row ─────────────────────────────

/// A waiting request (§5.10): signal tile, device title, countdown, IP and
/// the level chip. 72 tall (60 in the Stand "Also waiting" list).
class RequestRow extends StatefulWidget {
  const RequestRow({
    super.key,
    required this.kind,
    required this.title,
    required this.ip,
    required this.left,
    this.chip,
    required this.semanticLabel,
    this.identifier,
    this.selected = false,
    this.highlight = false,
    this.growIn = false,
    this.alsoWaiting = false,
    this.onTap,
  });

  /// The signal level of the request's IP.
  final SignalKind kind;

  /// "Chrome · macOS".
  final String title;
  final String ip;

  /// Time left; the ring and digits turn `caution` under 1:00.
  final Duration left;

  /// The level chip (e.g. `DsChip(ChipKind.newIp, 'New IP')`).
  final Widget? chip;

  /// One phrase for the whole row: "Chrome · macOS, 203.0.113.42, New IP,
  /// 4 minutes 32 seconds left".
  final String semanticLabel;

  /// e.g. `request_row_0`.
  final String? identifier;

  /// Inner display: `selectWash` (inset 4, r 12) and the title in `tint`.
  final bool selected;

  /// A new arrival: a 1 s `selectWash` that fades out (none under Reduce
  /// Motion). Plays on first build and whenever it turns true.
  final bool highlight;

  /// A new arrival at the top of a list that is not scrolled: the row grows
  /// in over 250 ms (§3.8 row insert; none under Reduce Motion). Plays on
  /// first build only.
  final bool growIn;

  /// Stand "Also waiting": 60 tall, tile 28.
  final bool alsoWaiting;
  final VoidCallback? onTap;

  /// Where the hairline between rows starts (the text start).
  static const double dividerIndent = 60;
  static const double dividerIndentAlso = 52;

  @override
  State<RequestRow> createState() => _RequestRowState();
}

class _RequestRowState extends State<RequestRow> with TickerProviderStateMixin {
  late final AnimationController _flash =
      AnimationController(vsync: this, duration: DsMotion.rowHighlight);
  late final AnimationController _grow =
      AnimationController(vsync: this, duration: DsMotion.rowInsert, value: 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      if (widget.highlight) _play();
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (widget.growIn && !reduce) _grow.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(RequestRow old) {
    super.didUpdateWidget(old);
    if (widget.highlight && !old.highlight) _play();
  }

  void _play() {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) return;
    _flash
      ..value = 1
      ..animateTo(0, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _flash.dispose();
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final also = widget.alsoWaiting;
    final tile = also ? 28.0 : 36.0;

    final line1 = Row(children: [
      Expanded(
        child: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ds.text.headline
              .copyWith(color: widget.selected ? c.tint : c.label),
        ),
      ),
      const SizedBox(width: 8),
      TimerInline(left: widget.left),
      const SizedBox(width: 8),
      const RowChevron(),
    ]);
    final line2 = Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(widget.ip,
            textDirection: TextDirection.ltr,
            style: ds.text.monoDataRow.copyWith(color: c.label2)),
        if (widget.chip != null)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DsSize.chip),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              // A chip wider than the row (large text) shrinks to fit.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: widget.chip,
              ),
            ),
          ),
      ],
    );

    final content = ConstrainedBox(
      constraints: BoxConstraints(
          minHeight: also ? DsSize.rowRequestAlso : DsSize.rowRequest),
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          SignalTile(widget.kind, size: tile),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [line1, SizedBox(height: also ? 2 : 1), line2],
            ),
          ),
        ]),
      ),
    );

    Widget? wash;
    if (widget.selected) {
      wash = const _Wash();
    } else if (widget.highlight || _flash.isAnimating) {
      wash = FadeTransition(opacity: _flash, child: const _Wash());
    }
    // The row insert (§3.8): the content grows in; the row's one
    // semantics node stays its outermost box.
    final growing = AnimatedBuilder(
      animation: _grow,
      builder: (context, child) => ClipRect(
        clipBehavior: _grow.value >= 1 ? Clip.none : Clip.hardEdge,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          heightFactor: Curves.easeOut.transform(_grow.value),
          child: child,
        ),
      ),
      child: content,
    );
    return _RowShell(
      onTap: widget.onTap,
      semanticLabel: widget.semanticLabel,
      identifier: widget.identifier,
      selected: widget.selected ? true : null,
      wash: wash,
      child: growing,
    );
  }
}

// ───────────────────────────── §5.11 history row ─────────────────────────────

/// How a past request ended.
enum HistoryOutcome { approved, denied, expired }

/// An answered request (§5.11): outcome glyph 22, device, time, outcome
/// word · IP (· answer time). 60 tall.
class HistoryRow extends StatelessWidget {
  const HistoryRow({
    super.key,
    required this.outcome,
    required this.title,
    required this.time,
    required this.outcomeWord,
    required this.ip,
    this.answerTime,
    required this.semanticLabel,
    this.identifier,
    this.selected = false,
    this.onTap,
  });

  final HistoryOutcome outcome;

  /// "Safari · macOS".
  final String title;

  /// "09:40", "Dec 14".
  final String time;

  /// "Approved" / "Denied" / "Expired".
  final String outcomeWord;
  final String ip;

  /// "3 s" when the answer time is known.
  final String? answerTime;

  /// "Safari · macOS, approved at 09:02, 192.0.2.50, in 3 seconds".
  final String semanticLabel;
  final String? identifier;
  final bool selected;
  final VoidCallback? onTap;

  /// Where the hairline between rows starts (the text start).
  static const double dividerIndent = 46;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final (glyph, tone) = switch (outcome) {
      HistoryOutcome.approved => (AppGlyph.circleCheck, c.success),
      HistoryOutcome.denied => (AppGlyph.circleX, c.danger),
      HistoryOutcome.expired => (AppGlyph.clock, c.label2),
    };
    final line2Style = ds.text.footnote.copyWith(color: c.label2);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsSize.rowHistory),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 8),
        child: Row(children: [
          Glyph(glyph, size: 22, color: tone),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The time keeps at most half the line: a long date at
                // large text ("١٤ ديسمبر" at ×2) never pushes the row past
                // its page.
                LayoutBuilder(
                  builder: (context, box) => Row(children: [
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ds.text.headline
                              .copyWith(color: selected ? c.tint : c.label)),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                      child: Text(time,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: ds.text.subhead.copyWith(color: c.label2)),
                    ),
                    const SizedBox(width: 8),
                    const RowChevron(),
                  ]),
                ),
                const SizedBox(height: 2),
                // Separate runs, so the IP keeps its own LTR paragraph in
                // every locale (no bidi isolates needed).
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(outcomeWord,
                        style: ds.text.footnoteStrong.copyWith(color: tone)),
                    Text(' · ', style: line2Style),
                    Text(ip,
                        textDirection: TextDirection.ltr,
                        style: ds.text.monoDataRow.copyWith(color: c.label2)),
                    if (answerTime != null)
                      Text(' · $answerTime', style: line2Style),
                  ],
                ),
              ],
            ),
          ),
        ]),
      ),
    );
    return _RowShell(
      onTap: onTap,
      semanticLabel: semanticLabel,
      identifier: identifier,
      selected: selected ? true : null,
      wash: selected ? const _Wash() : null,
      child: content,
    );
  }
}

// ─────────────────────────── §5.13 status header ────────────────────────────

/// What the Requests root's watch line says.
enum WatchState { listening, offline, checking }

/// The watch line (§5.13): the listening glyph (breathing), offline or a
/// spinner, then "Listening · checked 12 s ago" in `footnote`.
class WatchLine extends StatelessWidget {
  const WatchLine({
    super.key,
    required this.text,
    this.state = WatchState.listening,
    this.maxLines,
  });

  final String text;
  final WatchState state;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final tone = state == WatchState.offline ? c.caution : c.label2;
    final Widget lead = switch (state) {
      WatchState.listening =>
        LiveGlyph(child: Glyph(AppGlyph.radiowaves, size: 14, color: tone)),
      WatchState.offline => Glyph(AppGlyph.wifiSlash, size: 14, color: tone),
      WatchState.checking => DsSpinner(size: 14, color: tone),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 18),
      child: Row(children: [
        lead,
        const SizedBox(width: 6),
        Flexible(
          child: Text(text,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: ds.text.footnote.copyWith(color: tone)),
        ),
      ]),
    );
  }
}

/// "Check now" / "Try again" (§13 A11): a `selectWash` capsule, 32 tall
/// inside a 44 pt hit, `tint` label after a clockwise arrow that turns
/// while a check runs.
class CheckNowButton extends StatelessWidget {
  const CheckNowButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.checking = false,
    this.identifier,
  });

  final String label;
  final VoidCallback? onPressed;

  /// A check is running: the arrow turns.
  final bool checking;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    // Pressable lays the 44 pt hit out around the capsule (§13 A3): give
    // it the room (the header's line 1 is 44 tall).
    return Semantics(
      container: true,
      identifier: identifier,
      child: Opacity(
        opacity: onPressed == null ? Ds.disabledOpacity : 1,
        child: Pressable(
          onTap: onPressed,
          color: c.selectWash,
          pressedColor: c.controlPressed,
          borderRadius: DsRadius.capsule(DsSize.checkNow),
          semanticLabel: label,
          excludeChildSemantics: true,
          child: ConstrainedBox(
            // Taller with larger text, never cut.
            constraints: const BoxConstraints(minHeight: DsSize.checkNow),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 12, 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SpinGlyph(
                  spinning: checking,
                  child: Glyph(AppGlyph.arrowClockwise,
                      size: 15, color: c.tint, strokeWidth: 2),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        maxLines: 1,
                        style: ds.text.subheadStrong.copyWith(color: c.tint)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Requests root header (§5.13, §13 A11): email (middle-truncated) +
/// DEMO pill, the watch line under it, and the "Check now" capsule at the
/// trailing end, centred on the two lines.
class StatusHeader extends StatelessWidget {
  const StatusHeader({
    super.key,
    required this.email,
    required this.watchLine,
    required this.actionLabel,
    this.onAction,
    this.state = WatchState.listening,
    this.demoLabel,
    this.actionIdentifier,
  });

  final String email;

  /// "Listening · vault.example.com · 12 s ago" / "Offline · last checked
  /// 2 min ago" / "Checking…".
  final String watchLine;

  /// "Check now" (or "Try again" when offline).
  final String actionLabel;
  final VoidCallback? onAction;
  final WatchState state;

  /// "Demo" — shown upper-cased in a pill after the email.
  final String? demoLabel;
  final String? actionIdentifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    // Line 1: the email (and DEMO) with the capsule at its end, centred on
    // it; line 2: the watch line, the header's whole width. Larger text in
    // a narrow column: the capsule takes its own line under the watch line.
    final scaler = MediaQuery.textScalerOf(context);
    final large = scaler.scale(17) > 17 * 1.35;
    final button = CheckNowButton(
      label: actionLabel,
      onPressed: onAction,
      checking: state == WatchState.checking,
      identifier: actionIdentifier,
    );
    return LayoutBuilder(builder: (context, outer) {
      final width = outer.maxWidth;
      // Only a narrow column moves it (a phone on its side keeps it inline:
      // the list keeps its rows in view).
      final big = large && width < 480;
      final line1 = math.max(big ? 22.0 : DsSize.hit, scaler.scale(22));
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: line1,
            child: Row(children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Row(children: [
                    Flexible(
                      child: Semantics(
                        header: true,
                        child: MiddleEllipsisText(email,
                            style: ds.text.headline.copyWith(color: c.label)),
                      ),
                    ),
                    if (demoLabel != null) ...[
                      const SizedBox(width: 8),
                      // The email keeps at least 60 % of the line.
                      ConstrainedBox(
                        constraints:
                            BoxConstraints(maxWidth: box.maxWidth * 0.4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _DemoPill(demoLabel!),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
              if (!big) ...[
                const SizedBox(width: 12),
                // The email keeps at least half of the line.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width / 2),
                  child: button,
                ),
              ],
            ]),
          ),
          const SizedBox(height: 4),
          WatchLine(text: watchLine, state: state),
          if (big) ...[
            const SizedBox(height: 8),
            Align(alignment: AlignmentDirectional.centerStart, child: button),
          ],
        ],
      );
    });
  }
}

class _DemoPill extends StatelessWidget {
  const _DemoPill(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: DsNavSize.demoPill),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: ds.colors.control,
        borderRadius: DsRadius.capsule(DsNavSize.demoPill),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(text.toUpperCase(),
            maxLines: 1,
            style: ds.text.caption2Strong.copyWith(color: ds.colors.label2)),
      ),
    );
  }
}

// ─────────────────────────── §5.16 settings rows ────────────────────────────

const EdgeInsetsDirectional _rowPad =
    EdgeInsetsDirectional.symmetric(horizontal: 16);

/// The shared anatomy: [leading] · label · trailing widgets, 44 tall (64
/// when the label wraps to two lines).
class _SettingsLine extends StatelessWidget {
  const _SettingsLine({
    required this.label,
    this.leading,
    this.trailing = const [],
    this.valueIndex,
    this.padding = _rowPad,
    this.centered = false,
  });

  final Widget label;
  final Widget? leading;
  final List<Widget> trailing;

  /// The trailing widget at this index is a value text: cap it at half the
  /// row so the label keeps room.
  final int? valueIndex;
  final EdgeInsetsDirectional padding;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    Widget line(double width) => Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: centered ? Center(child: label) : label,
            ),
          ),
          for (final (i, t) in trailing.indexed) ...[
            const SizedBox(width: 8),
            if (i == valueIndex)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.max(0, width / 2)),
                child: t,
              )
            else
              t,
          ],
        ]);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
      child: Padding(
        padding: padding,
        child: valueIndex != null
            ? LayoutBuilder(builder: (context, c) => line(c.maxWidth))
            : line(0),
      ),
    );
  }
}

Widget _weakenedMark(BuildContext context) =>
    Glyph(AppGlyph.triangleExclamation,
        size: 14, color: Ds.of(context).colors.caution);

/// Account card (§5.16): avatar circle with the initial, email, server line,
/// chevron. 72 tall (64 [compact]: OUT / spread). On the spread it is
/// marked while Account fills the right page, as a selected [CategoryRow]:
/// `selectWash` + a `tint` email.
class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.initial,
    required this.email,
    required this.subtitle,
    this.compact = false,
    this.selected,
    this.onTap,
    this.semanticLabel,
    this.identifier,
    this.padding = _rowPad,
  });

  final String initial;
  final String email;

  /// "vault.example.com · Certificate valid".
  final String subtitle;
  final bool compact;

  /// Spread: whether Account is the page shown beside the list; null where
  /// the card opens a page of its own (no selected state).
  final bool? selected;
  final VoidCallback? onTap;

  /// Defaults to "email, subtitle".
  final String? semanticLabel;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final a = compact ? DsNavSize.avatarCompact : DsNavSize.avatar;
    final marked = selected ?? false;
    return _RowShell(
      onTap: onTap,
      identifier: identifier,
      selected: selected,
      semanticLabel: semanticLabel ?? '$email, $subtitle',
      wash: marked ? const _Wash() : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            minHeight:
                compact ? DsNavSize.rowAccountCompact : DsNavSize.rowAccount),
        child: Padding(
          padding: padding.add(const EdgeInsets.symmetric(vertical: 8)),
          child: Row(children: [
            Container(
              width: a,
              height: a,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: c.control, borderRadius: DsRadius.capsule(a)),
              child: Text(initial,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: ds.text.title3.copyWith(color: c.label)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiddleEllipsisText(email,
                      style: ds.text.headline
                          .copyWith(color: marked ? c.tint : c.label)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ds.text.subhead.copyWith(color: c.label2)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const RowChevron(),
          ]),
        ),
      ),
    );
  }
}

/// Value row (§5.16): label · value (`label2`) · chevron.
class ValueRow extends StatelessWidget {
  const ValueRow({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.weakened = false,
    this.weakenedLabel,
    this.identifier,
    this.padding = _rowPad,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  /// A `triangle.exclamation` 14 `caution` before the value (the footer
  /// says why).
  final bool weakened;

  /// Read with the warning glyph, e.g. "Weakened".
  final String? weakenedLabel;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return _RowShell(
      onTap: onTap,
      identifier: identifier,
      semanticLabel: [
        label,
        if (weakened && weakenedLabel != null) weakenedLabel!,
        value
      ].join(', '),
      child: _SettingsLine(
        padding: padding,
        valueIndex: weakened ? 1 : 0,
        label: Text(label, style: ds.text.body.copyWith(color: c.label)),
        trailing: [
          if (weakened) _weakenedMark(context),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: ds.text.body.copyWith(color: c.label2)),
          const RowChevron(),
        ],
      ),
    );
  }
}

/// Switch row (§5.16): label · switch 51×31. The whole row toggles.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.weakened = false,
    this.weakenedLabel,
    this.trailing,
    this.identifier,
    this.padding = _rowPad,
  });

  final String label;
  final bool value;

  /// Null disables the row.
  final ValueChanged<bool>? onChanged;

  /// A `triangle.exclamation` 14 `caution` before the switch.
  final bool weakened;
  final String? weakenedLabel;

  /// Replaces the built-in switch visual (it must not handle taps itself).
  final Widget? trailing;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return _RowShell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      identifier: identifier,
      toggled: value,
      button: false,
      semanticLabel: [
        label,
        if (weakened && weakenedLabel != null) weakenedLabel!
      ].join(', '),
      child: _SettingsLine(
        padding: padding,
        label:
            Text(label, style: ds.text.body.copyWith(color: ds.colors.label)),
        trailing: [
          if (weakened) _weakenedMark(context),
          trailing ?? DsSwitchVisual(value: value),
        ],
      ),
    );
  }
}

/// The platform switch look (§5.16): track 51×31 `switchOn` / `control`,
/// white thumb 27 with a shadow. A visual only: the row handles the tap.
class DsSwitchVisual extends StatelessWidget {
  const DsSwitchVisual({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final d = reduce ? Duration.zero : DsNavMotion.switchToggle;
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: d,
        width: DsNavSize.switchW,
        height: DsNavSize.switchH,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? c.switchOn : c.control,
          borderRadius: DsRadius.capsule(DsNavSize.switchH),
        ),
        child: AnimatedAlign(
          duration: d,
          curve: Curves.easeOut,
          alignment: value
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: Container(
            width: DsNavSize.switchThumb,
            height: DsNavSize.switchThumb,
            decoration: BoxDecoration(
              color: c.switchThumb,
              shape: BoxShape.circle,
              boxShadow: ds.switchThumbShadow,
            ),
          ),
        ),
      ),
    );
  }
}

/// Option row (§5.16): label · `checkmark` 17 `tint` on the chosen row.
class OptionRow extends StatelessWidget {
  const OptionRow({
    super.key,
    required this.label,
    required this.chosen,
    this.onTap,
    this.identifier,
    this.weakened = false,
    this.weakenedLabel,
    this.padding = _rowPad,
  });

  final String label;
  final bool chosen;
  final VoidCallback? onTap;
  final String? identifier;

  /// The choice weakens a protection (§8.3 Auto-lock "Never ▲"): a
  /// `triangle.exclamation` 14 `caution` before the checkmark slot, whether
  /// or not the row is chosen (it warns about the choice).
  final bool weakened;
  final String? weakenedLabel;
  final EdgeInsetsDirectional padding;

  static const double _checkSize = 17;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return _RowShell(
      onTap: onTap == null
          ? null
          : () {
              if (!chosen) HapticFeedback.selectionClick();
              onTap!();
            },
      identifier: identifier,
      selected: chosen,
      semanticLabel: [
        label,
        if (weakened && weakenedLabel != null) weakenedLabel!
      ].join(', '),
      child: _SettingsLine(
        padding: padding,
        label:
            Text(label, style: ds.text.body.copyWith(color: ds.colors.label)),
        trailing: [
          if (weakened) _weakenedMark(context),
          if (chosen)
            Glyph(AppGlyph.checkmark,
                size: _checkSize, color: ds.colors.tint, strokeWidth: 2)
          // The mark keeps its place when the row is chosen.
          else if (weakened)
            const SizedBox(width: _checkSize),
        ],
      ),
    );
  }
}

/// Navigation row (§5.16): label · chevron, or `arrow.up.right` for an
/// external link.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.label,
    this.external = false,
    this.link = false,
    this.onTap,
    this.semanticLabel,
    this.identifier,
    this.padding = _rowPad,
  });

  final String label;
  final bool external;

  /// The label in `tint` (e.g. "All history" under a history box).
  final bool link;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return _RowShell(
      onTap: onTap,
      identifier: identifier,
      semanticLabel: semanticLabel ?? label,
      child: _SettingsLine(
        padding: padding,
        label: Text(label,
            style: ds.text.body.copyWith(color: link ? c.tint : c.label)),
        trailing: [
          RowChevron(
              glyph:
                  external ? AppGlyph.arrowUpRight : AppGlyph.chevronForward),
        ],
      ),
    );
  }
}

/// Info row (§5.16): label · `monoData` value (`label2`), no chevron, not
/// tappable.
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.identifier,
    this.padding = _rowPad,
  });

  final String label;

  /// Version, serial, URL — an LTR isolate.
  final String value;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      container: true,
      identifier: identifier,
      label: '$label, $value',
      excludeSemantics: true,
      child: _SettingsLine(
        padding: padding,
        valueIndex: 0,
        label: Text(label, style: ds.text.body.copyWith(color: c.label)),
        trailing: [
          Text(ltrIsolate(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: ds.text.monoData.copyWith(color: c.label2)),
        ],
      ),
    );
  }
}

/// Destructive row (§5.16): centred `body` `danger` ("Log out"). Put it in
/// its own InsetBox.
class DestructiveRow extends StatelessWidget {
  const DestructiveRow({
    super.key,
    required this.label,
    this.onTap,
    this.identifier,
    this.padding = _rowPad,
  });

  final String label;
  final VoidCallback? onTap;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return _RowShell(
      onTap: onTap,
      identifier: identifier,
      semanticLabel: label,
      child: _SettingsLine(
        padding: padding,
        centered: true,
        label: Text(label,
            textAlign: TextAlign.center,
            style: ds.text.body.copyWith(color: ds.colors.danger)),
      ),
    );
  }
}

/// Category row (§5.16, spread only): glyph tile 28 (`control`, r 7, glyph
/// 17 `label`) · 12 · label · chevron; selected = `selectWash` + `tint`.
class CategoryRow extends StatelessWidget {
  const CategoryRow({
    super.key,
    required this.glyph,
    required this.label,
    this.selected = false,
    this.onTap,
    this.identifier,
    this.padding = const EdgeInsetsDirectional.only(start: 16, end: 12),
  });

  final AppGlyph glyph;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? identifier;
  final EdgeInsetsDirectional padding;

  /// Where the hairline between rows starts (the text start).
  static const double dividerIndent = 56;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final t = ds.glyphTile;
    return _RowShell(
      onTap: onTap,
      identifier: identifier,
      selected: selected,
      semanticLabel: label,
      wash: selected ? const _Wash() : null,
      child: _SettingsLine(
        padding: padding,
        leading: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.fill,
            borderRadius: const BorderRadius.all(DsRadius.categoryTile),
          ),
          child: Glyph(glyph, size: 17, color: t.glyph),
        ),
        label: Text(label,
            style: ds.text.body.copyWith(color: selected ? c.tint : c.label)),
        trailing: const [RowChevron()],
      ),
    );
  }
}
