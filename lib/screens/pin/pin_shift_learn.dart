// PIN Shift's Learn pages (DESIGN.md §6: anything longer than two lines
// lives here): the per-digit breakdown, the paper walkthrough and the
// threat model. Large sheets; every full wipe closes them.
part of 'pin_shift_view.dart';

/// Worked example `1234 + 3719 = 4943` (source page / README).
const _encodeExample = '  base:   1 2 3 4\n'
    '+ vec:    3 7 1 9\n'
    '  ─────────────\n'
    '  raw:    4 9 4 13\n'
    '  mod10:  4 9 4 3\n'
    '  new:    4 9 4 3';

/// Worked example `4943 − 3719 = 1234`.
const _decodeExample = '  new:    4 9 4 3\n'
    '− vec:    3 7 1 9\n'
    '  ─────────────\n'
    '  raw:    1 2 3 -6\n'
    '  mod10:  1 2 3 4\n'
    '  base:   1 2 3 4';

/// The masked character: a saved vector's digits, hidden values.
const String _mask = '•';

/// The per-digit breakdown: the base PIN, the vector and the result as
/// rows, then the table. Each value is shown only as far as its own reveal
/// allows: the inputs with "Show base PIN and vector" (the switch is here
/// too), the result with the plate's Show; a saved vector never.
class _BreakdownPage extends StatelessWidget {
  const _BreakdownPage({required this.view});

  final _PinShiftViewState view;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: view._sheets,
        builder: (context, _) => Builder(builder: _body),
      );

  Widget _body(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final v = view;
    final pad = PinGroup.rowPadding(context);
    final r = v._state(l).outcome;
    final saved = v._usingSaved;
    final length = v._length;
    final digits = l.pinShiftDigitsCount(length);
    final children = <Widget>[
      PinGroup(children: [
        SwitchRow(
          label: v._revealLabel(l),
          value: v._reveal,
          identifier: 'pin_shift_breakdown_reveal',
          padding: pad,
          onChanged: v._setReveal,
        ),
      ]),
      const SizedBox(height: DsSize.s16),
    ];
    if (!r.ready) {
      children.add(PinLearnText(
          r.state == _Plate.errors ? l.pinShiftFixFields : v._emptyText(l),
          muted: true));
    } else {
      final decode = v._decode;
      if (v._reveal) {
        children.addAll([
          PinGroup(children: [
            _Readout(
              label: decode ? l.pinShiftRowInputDerived : l.pinShiftRowInputBase,
              value: r.input!,
              identifier: 'pin_shift_input_row',
              padding: pad,
            ),
            _Readout(
              label: l.pinShiftRowVector(decode ? '−' : '+'),
              value: saved ? _mask * length : r.vector!,
              identifier: 'pin_shift_vector_row',
              semanticLabel:
                  saved ? l.pinShiftVectorSavedSemantics(length) : null,
              padding: pad,
            ),
            _Readout(
              label:
                  decode ? l.pinShiftRowOutputBase : l.pinShiftRowOutputDerived,
              value: v._showResult ? r.output! : _mask * length,
              identifier: 'pin_shift_output_row',
              semanticLabel: v._showResult
                  ? null
                  : l.pinShiftResultHiddenSemantics(digits),
              padding: pad,
            ),
          ]),
          const SizedBox(height: DsSize.s16),
        ]);
      }
      children.add(_table(context, l, r,
          showInput: v._reveal,
          showVector: v._reveal && !saved,
          showOutput: v._showResult,
          decode: decode));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  /// One row per digit: `#`, input, vector, formula, output (masked as far
  /// as their reveals say), left-to-right, scrolling sideways when wide.
  Widget _table(
    BuildContext context,
    AppLocalizations l,
    _Outcome r, {
    required bool showInput,
    required bool showVector,
    required bool showOutput,
    required bool decode,
  }) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final sign = decode ? '−' : '+';
    final rows = shiftBreakdown(r.input!, r.vector!, decode: decode);
    Widget cell(String text, {bool header = false, bool masked = false}) {
      final t = Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: DsSize.s8, vertical: DsSize.s4),
        child: Text(text,
            style: header
                ? ds.text.footnote.copyWith(color: c.label2)
                : ds.text.monoDataRow
                    .copyWith(color: masked ? c.label2 : c.label)),
      );
      return masked ? ExcludeSemantics(child: t) : t;
    }

    final hairline = 1 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 3);
    return Semantics(
      identifier: 'pin_shift_breakdown_table',
      container: true,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(
              horizontalInside:
                  BorderSide(color: c.separator, width: hairline),
            ),
            children: [
              TableRow(children: [
                cell('#', header: true),
                cell(l.pinShiftColInput, header: true),
                cell(l.pinShiftColVector, header: true),
                cell(l.pinShiftColFormula, header: true),
                cell(l.pinShiftColOutput, header: true),
              ]),
              for (final row in rows)
                TableRow(children: [
                  cell('${row.position}', header: true),
                  cell(showInput ? '${row.input}' : _mask, masked: !showInput),
                  cell(showVector ? '${row.vector}' : _mask,
                      masked: !showVector),
                  cell(
                      '(${showInput ? row.input : _mask} $sign '
                      '${showVector ? row.vector : _mask}) mod 10',
                      masked: !showInput && !showVector),
                  cell(showOutput ? '${row.output}' : _mask,
                      masked: !showOutput),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// A value row of the breakdown: label · digits in groups of four (LTR
/// `monoData`). Read as one phrase; masked values say so instead.
class _Readout extends StatelessWidget {
  const _Readout({
    required this.label,
    required this.value,
    required this.identifier,
    required this.padding,
    this.semanticLabel,
  });

  final String label;
  final String value;
  final String identifier;
  final EdgeInsetsDirectional padding;

  /// Read instead of the value (a masked one).
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      identifier: identifier,
      container: true,
      label: semanticLabel ?? '$label: ${value.split('').join(' ')}',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
        child: Padding(
          padding: padding.add(const EdgeInsets.symmetric(vertical: 10)),
          child: Row(children: [
            Expanded(
              child: Text(label, style: ds.text.body.copyWith(color: c.label)),
            ),
            const SizedBox(width: DsSize.s8),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(pinGroups(value).join(' '),
                  style: ds.text.monoData.copyWith(
                      color: semanticLabel == null ? c.label : c.label2)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// "How to compute this on paper": the formula, a template for the chosen
/// length and direction (blanks only, never the user's or a saved vector's
/// digits), the worked examples, the rules and what not to do.
List<Widget> _paperPage(AppLocalizations l,
    {required int length, required bool decode}) {
  final blanks = List.filled(length, '_').join(' ');
  final unknown = List.filled(length, '?').join(' ');
  final rule = '─' * (2 * length + 7);
  final template = decode
      ? '  new:   $blanks\n− vec:   $blanks\n  $rule\n  base:  $unknown'
      : '  base:  $blanks\n+ vec:   $blanks\n  $rule\n  new:   $unknown';
  return [
    PinLearnText(decode ? l.pinShiftDecodeHelp : l.pinShiftEncodeHelp),
    PinLearnText(
        decode ? l.pinShiftPaperIntroDecode : l.pinShiftPaperIntroEncode),
    PinCodeBlock(template, identifier: 'pin_shift_paper_template'),
    PinLearnText(l.pinShiftPaperLegend(length), muted: true),
    PinLearnText(l.pinShiftPaperExampleEncode, heading: true),
    const PinCodeBlock(_encodeExample),
    PinLearnText(l.pinShiftPaperExampleEncodeNote, muted: true),
    PinLearnText(l.pinShiftPaperExampleDecode, heading: true),
    const PinCodeBlock(_decodeExample),
    PinLearnText(l.pinShiftPaperExampleDecodeNote, muted: true),
    PinLearnText(l.pinShiftPaperRulesTitle, heading: true),
    PinLearnText(l.pinShiftPaperRules(
        decode ? l.pinShiftDirectionDecode : l.pinShiftDirectionEncode)),
    PinLearnText(l.pinShiftPaperDontTitle, heading: true),
    PinLearnText(l.pinShiftPaperDontBody),
    PinLearnText(l.pinShiftNoCopyNote, muted: true),
  ];
}

/// "Threat model and limits": what it is (not a cipher), the threat model
/// (with the note on the briefly shown last character), when to use it and
/// when not, and why the vector is as long as the PIN (the keyspace).
List<Widget> _threatPage(AppLocalizations l,
        {required int length, required String keyspace}) =>
    [
      PinLearnText(l.pinShiftSummary),
      Semantics(
        identifier: 'pin_shift_not_cipher',
        container: true,
        child: PinLearnText(l.pinShiftNotCipher, muted: true),
      ),
      PinLearnText('${l.pinShiftThreatBody(length)}\n• ${l.pinHiddenLastCharNote}'),
      PinLearnText(l.pinShiftUseTitle, heading: true),
      PinLearnText(l.pinShiftUseBody),
      PinLearnText(l.pinShiftDontUseTitle, heading: true),
      PinLearnText(l.pinShiftDontUseBody),
      PinLearnText(l.pinShiftWhyShape, heading: true),
      Semantics(
        identifier: 'pin_shift_keyspace',
        container: true,
        child: PinLearnText(l.pinShiftWhyShapeBody(length, keyspace),
            muted: true),
      ),
    ];
