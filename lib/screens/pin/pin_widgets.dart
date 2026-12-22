/// Building blocks shared by the PIN tools: a hardened text field for
/// secrets, the BIP39 word-cell mirror, big digit cells, notices, the orange
/// banner, warning chips, a tap-to-copy output, the clipboard reminder and
/// the dialogs a wipe closes.
///
/// Every widget that shows digits or words forces left-to-right layout, so
/// they read correctly in Arabic. Cells size themselves from the user's text
/// scale ([MediaQuery.textScalerOf]).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../glass.dart';
import '../../l10n/app_localizations.dart';
import '../../pin_tools/bip39.dart';
import '../../pin_tools/python_text.dart' show hasLoneSurrogate;
import '../../services/privacy_service.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/keyboard_dismiss.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/kit/rows.dart' show SwitchRow;
import '../../ui/kit/signal.dart' show SignalTile;
import '../../ui/kit/surface.dart' show SectionHeader;
import '../../ui/pin/pin_kit.dart';
import 'pin_session.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Colours (from the source page, tuned for both themes)
// ─────────────────────────────────────────────────────────────────────────────

/// A PIN tool status colour: the source page's palette (cells' fills,
/// borders and icons) with a text variant each ([AppPalette.pinOk] …
/// [AppPalette.pinInfoText]). [empty] is an empty cell's grey.
enum PinTone { ok, warning, info, empty }

/// The colours of a [PinTone] in a palette.
extension PinTonePalette on AppPalette {
  /// Fill, border and icon colour.
  Color pinSource(PinTone tone) => switch (tone) {
        PinTone.ok => pinOk,
        PinTone.warning => pinWarning,
        PinTone.info => pinInfo,
        PinTone.empty => pinEmptyText,
      };

  /// Text colour: ≥ 4.5:1 on the card and on the tone's own tint.
  Color pinText(PinTone tone) => switch (tone) {
        PinTone.ok => pinOkText,
        PinTone.warning => pinWarningText,
        PinTone.info => pinInfoText,
        PinTone.empty => pinEmptyText,
      };
}

/// Wraps [text] in a left-to-right isolate (U+2066 … U+2069), so maths,
/// arrows, number lists and codes inserted into an Arabic sentence keep
/// their order (`10^4` would otherwise read `4^10`). Invisible elsewhere.
String ltrIsolate(String text) => '\u2066$text\u2069';

/// Monospace text style used for words, digits and passwords
/// ([AppTypography.monoStyle]); [size] defaults to [AppTypography.body].
TextStyle pinMono(BuildContext context,
    {double? size, FontWeight? weight, Color? color, double? letterSpacing}) {
  final type = AppTokens.of(context).text;
  return type.monoStyle(
    size: size ?? type.body,
    weight: weight,
    color: color ?? Theme.of(context).colorScheme.onSurface,
    letterSpacing: letterSpacing,
  );
}

/// The type tokens at [context] (shorthand for the PIN tools' sizes).
AppTypography pinType(BuildContext context) => AppTokens.of(context).text;

// ─────────────────────────────────────────────────────────────────────────────
// Hardened text field
// ─────────────────────────────────────────────────────────────────────────────

/// A text field for secrets and secret-adjacent values.
///
/// * Keyboard learning, suggestions, autocorrect, smart quotes/dashes,
///   spell check, auto-capitalisation, handwriting and autofill are off.
/// * No `restorationId`, so the value never enters state restoration.
/// * [obscure]: masked, with no reveal button of its own; the context menu
///   offers only Paste (copy/cut are impossible on masked fields anyway). On
///   iOS 16+ that is the native menu (no "Allow Paste" prompt), elsewhere a
///   Flutter menu whose Paste keeps line breaks as spaces ([normalizePaste]).
///   Tools whose spec has a per-field eye (PIN Shift, legacy mask) flip
///   [obscure] from a [suffixIcon] and keep [pasteOnlyMenu] on, so a revealed
///   secret still cannot be copied out. The seed field never gets one.
/// * Secret fields ([pasteOnlyMenu], default [obscure]) also ignore the
///   Copy/Cut keyboard shortcuts (Ctrl/Cmd+C/X on a hardware keyboard), which
///   would otherwise put a revealed secret on the plain clipboard, bypassing
///   [PrivacyService.copySensitive].
/// * Undo/Redo shortcuts are off, and every change of [wipeGeneration]
///   rebuilds the field with an empty undo history: a wiped value can never
///   be brought back with Ctrl+Z or the iOS shake / three-finger undo.
/// * [onPasted] fires after a paste through the Flutter menu. Pastes the
///   field cannot see (iOS native menu, keyboard clipboard) are detected by
///   the owner from the size of the edit, see [pasteThreshold].
/// * A visible (not [obscure]) field drops unpaired UTF-16 surrogates, which
///   the text engine cannot lay out, and reports it via
///   [onBrokenCharactersRemoved]. Masked fields keep them (they render as
///   bullets), so the derivation reports them as an error instead.
/// * A keyboard without a return key (the iOS number pad) gets a Done pill
///   from the enclosing [KeyboardDismissRegion]; the field keeps clear of it
///   when the keyboard scrolls it into view.
class PinSecretField extends StatefulWidget {
  const PinSecretField({
    super.key,
    required this.controller,
    required this.identifier,
    this.focusNode,
    this.obscure = true,
    this.enabled = true,
    this.labelText,
    this.hintText,
    this.helperText,
    this.onChanged,
    this.onPasted,
    this.normalizePaste,
    this.onBrokenCharactersRemoved,
    this.monospace = false,
    this.textDirection,
    this.keyboardType,
    this.suffixIcon,
    this.pasteOnlyMenu,
    this.maxLines = 1,
    this.wipeGeneration = 0,
    this.errorText,
  });

  final TextEditingController controller;

  /// Semantics identifier (Maestro), e.g. `pin24_seed`.
  final String identifier;
  final FocusNode? focusNode;
  final bool obscure;
  final bool enabled;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onPasted;

  /// Applied to clipboard text pasted through the Flutter menu.
  final String Function(String pasted)? normalizePaste;
  final VoidCallback? onBrokenCharactersRemoved;
  final bool monospace;

  /// Forces a direction, e.g. LTR for BIP39 words in an RTL locale.
  final TextDirection? textDirection;

  /// Overrides the keyboard (default: text when [obscure], else
  /// visible-password), e.g. [TextInputType.number] for digit secrets.
  final TextInputType? keyboardType;

  /// Trailing widget inside the field, e.g. a show/hide toggle for a secret
  /// the tool lets the user reveal (PIN Shift, legacy mask).
  final Widget? suffixIcon;

  /// Offer only Paste in the context menu and ignore Copy/Cut shortcuts
  /// (default: when [obscure]). Set it for a secret that is currently
  /// revealed, so it still cannot be copied or cut out of the field.
  final bool? pasteOnlyMenu;

  /// Lines of a visible field (a list of serials); masked fields always
  /// have one.
  final int maxLines;

  /// Bump on every wipe and Clear: the field is rebuilt from scratch, so its
  /// undo history (which holds every earlier value in plain text) is gone.
  final int wipeGeneration;

  /// Shown under the field with a `danger` edge (§5.17); null = none.
  final String? errorText;

  /// An insertion this long in one edit is treated as a paste.
  static const pasteThreshold = 8;

  @override
  State<PinSecretField> createState() => _PinSecretFieldState();
}

class _PinSecretFieldState extends State<PinSecretField> {
  /// Owned per [PinSecretField.wipeGeneration]; replaced (and its history
  /// dropped) whenever the generation changes.
  UndoHistoryController _undo = UndoHistoryController();

  /// Ours when the caller gives no focus node (the focus ring needs one).
  FocusNode? _ownFocus;

  @override
  void didUpdateWidget(PinSecretField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wipeGeneration != widget.wipeGeneration) {
      final old = _undo;
      _undo = UndoHistoryController();
      // The old field (and its UndoHistory) is unmounted in this frame and
      // detaches from the controller while doing so.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  @override
  void dispose() {
    _undo.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  static Object? _ignore(Intent _) => null;

  Future<void> _paste(EditableTextState state) async {
    state.hideToolbar();
    ClipboardData? data;
    try {
      data = await Clipboard.getData(Clipboard.kTextPlain);
    } catch (_) {
      return;
    }
    final raw = data?.text;
    if (raw == null || raw.isEmpty || !mounted) return;
    final insert = widget.normalizePaste?.call(raw) ?? raw;
    final value = state.textEditingValue;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    state.userUpdateTextEditingValue(
      value.replaced(selection, insert),
      SelectionChangedCause.toolbar,
    );
    // Reported even when the insert is short: it still came from the clipboard.
    if (!mounted) return;
    widget.onPasted?.call();
  }

  Widget _pasteOnlyMenu(BuildContext context, EditableTextState state) {
    if (SystemContextMenu.isSupportedByField(state)) {
      return SystemContextMenu.editableText(
        editableTextState: state,
        items: const [IOSSystemContextMenuItemPaste()],
      );
    }
    if (!state.pasteEnabled) return const SizedBox.shrink();
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        ContextMenuButtonItem(
          type: ContextMenuButtonType.paste,
          onPressed: () => _paste(state),
        ),
      ],
    );
  }

  /// The platform's usual menu, for fields that are not secret.
  static Widget _defaultMenu(BuildContext context, EditableTextState state) {
    if (SystemContextMenu.isSupportedByField(state)) {
      return SystemContextMenu.editableText(editableTextState: state);
    }
    return AdaptiveTextSelectionToolbar.editableText(editableTextState: state);
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final onPage = PinSurface.onPageOf(context);
    final focus = widget.focusNode ?? (_ownFocus ??= FocusNode());
    final secret = widget.pasteOnlyMenu ?? widget.obscure;
    final keyboardType = widget.keyboardType ??
        (widget.obscure ? TextInputType.text : TextInputType.visiblePassword);
    final style = (widget.monospace ? ds.text.monoTyped : ds.text.body)
        .copyWith(color: c.label);
    final field = TextField(
      // A new key per generation: a fresh EditableText and UndoHistory.
      key: ValueKey<int>(widget.wipeGeneration),
      controller: widget.controller,
      focusNode: focus,
      undoController: _undo,
      enabled: widget.enabled,
      obscureText: widget.obscure,
      obscuringCharacter: '•',
      maxLines: widget.obscure ? 1 : widget.maxLines,
      minLines: 1,
      textDirection: widget.textDirection,
      keyboardType: keyboardType,
      // Default 20, plus the Done pill over a return-less iOS keyboard.
      scrollPadding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 +
            (defaultTargetPlatform == TargetPlatform.iOS &&
                    keyboardLacksReturnKey(keyboardType)
                ? KeyboardDismissRegion.reservedHeight
                : 0.0),
      ),
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
      autofillHints: null,
      stylusHandwritingEnabled: false,
      contextMenuBuilder: secret ? _pasteOnlyMenu : _defaultMenu,
      inputFormatters: widget.obscure
          ? null
          : [_DropLoneSurrogates(widget.onBrokenCharactersRemoved)],
      onChanged: widget.onChanged,
      style: style,
      cursorColor: c.tint,
      keyboardAppearance: ds.brightness,
      decoration: InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        hintText: widget.hintText,
        hintStyle: ds.text.body.copyWith(color: c.label2),
        hintMaxLines: 1,
        // A field forced LTR (seed, digits) keeps its hint on the same side
        // as the typed text, also in RTL locales.
        hintTextDirection: widget.textDirection,
      ),
    );
    final error = widget.errorText;
    final box = ListenableBuilder(
      listenable: focus,
      builder: (context, child) => Container(
        constraints: const BoxConstraints(minHeight: DsSize.field),
        alignment: AlignmentDirectional.centerStart,
        padding: EdgeInsetsDirectional.only(
          start: DsSize.s16,
          end: widget.suffixIcon == null ? DsSize.s16 : 2,
          top: 2,
          bottom: 2,
        ),
        decoration: BoxDecoration(
          color: onPage ? c.control : c.field,
          borderRadius: DsRadius.wellAll,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: DsRadius.wellAll,
          border: error != null
              ? Border.all(color: c.danger)
              : focus.hasFocus
                  ? Border.all(color: c.tint, width: Ds.focusRing)
                  : null,
        ),
        child: child,
      ),
      child: Row(children: [
        Expanded(
          child: Semantics(label: widget.labelText, child: field),
        ),
        if (widget.suffixIcon != null) widget.suffixIcon!,
      ]),
    );
    final helper = widget.helperText;
    return Semantics(
      identifier: widget.identifier,
      // The field's own actions defer to these (they are "overridable"):
      // the shortcut is consumed and nothing happens.
      child: Actions(
        actions: <Type, Action<Intent>>{
          UndoTextIntent: CallbackAction<UndoTextIntent>(onInvoke: _ignore),
          RedoTextIntent: CallbackAction<RedoTextIntent>(onInvoke: _ignore),
          if (secret)
            CopySelectionTextIntent:
                CallbackAction<CopySelectionTextIntent>(onInvoke: _ignore),
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Opacity(
                opacity: widget.enabled ? 1 : Ds.disabledOpacity, child: box),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: PinNotice(error, kind: PinNoticeKind.error),
              )
            else if (helper != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                    start: DsSize.s16, end: DsSize.s16, top: DsSize.s8),
                child: Text(helper,
                    style: ds.text.footnote.copyWith(color: c.label2)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Removes unpaired UTF-16 surrogates (they cannot be painted, and no
/// device could hold them as UTF-8).
class _DropLoneSurrogates extends TextInputFormatter {
  _DropLoneSurrogates(this.onRemoved);

  final VoidCallback? onRemoved;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (!hasLoneSurrogate(text)) return newValue;
    final out = StringBuffer();
    var cursor = newValue.selection.isValid
        ? newValue.selection.extentOffset
        : text.length;
    final originalCursor = cursor;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length) {
        final next = text.codeUnitAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          out.write(text.substring(i, i + 2));
          i++;
          continue;
        }
      }
      if (c >= 0xD800 && c <= 0xDFFF) {
        if (i < originalCursor) cursor--;
        continue;
      }
      out.writeCharCode(c);
    }
    onRemoved?.call();
    final cleaned = out.toString();
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, cleaned.length),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Word-cell mirror
// ─────────────────────────────────────────────────────────────────────────────

/// Mirror of the typed BIP39 words: [target] cells in groups of four, each
/// with its 1-based index and a validation colour.
///
/// With [reveal] off every typed word shows the same fixed mask (`••••`), so
/// neither the word nor its length leaks; colours stay visible. Screen
/// readers get "Word 3, valid" — never the word.
///
/// Cells grow with the text scale; the index sits on its own line above the
/// word, and when a group of four no longer fits one line it wraps to two
/// (or one) cells per line.
class PinWordCells extends StatelessWidget {
  const PinWordCells({
    super.key,
    required this.words,
    required this.states,
    required this.target,
    required this.reveal,
  });

  final List<String> words;
  final List<Bip39WordState> states;
  final int target;
  final bool reveal;

  /// Fixed-width mask for every typed word.
  static const mask = '••••';

  @override
  Widget build(BuildContext context) {
    final type = AppTokens.of(context).text;
    final baseWordSize = type.footnote;
    // The index annotates a cell that shows the word itself.
    final baseIndexSize = type.micro;
    const cellGap = 6.0;
    const groupGap = 12.0;
    final scaler = MediaQuery.textScalerOf(context);
    final wordSize = scaler.scale(baseWordSize);
    final indexSize = scaler.scale(baseIndexSize);
    // An 8-letter word at the user's text size (cells may shrink 10 %; the
    // word then scales down a little).
    final minCell = 62.0 * wordSize / baseWordSize;
    final cellHeight = math.max(42.0, 6 + indexSize * 1.3 + wordSize * 1.4 + 4);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double need(int n) => n * minCell * 0.9 + (n - 1) * cellGap;
          final perLine = need(4) <= width ? 4 : (need(2) <= width ? 2 : 1);
          final groupsPerRow = perLine < 4
              ? 1
              : ((width + groupGap) / (4 * minCell + 3 * cellGap + groupGap))
                  .floor()
                  .clamp(1, 4);
          final groupWidth =
              (width - (groupsPerRow - 1) * groupGap) / groupsPerRow;
          final cellWidth = (groupWidth - (perLine - 1) * cellGap) / perLine;
          Widget cell(int i) => _WordCell(
                index: i,
                width: cellWidth,
                height: cellHeight,
                wordSize: baseWordSize,
                indexSize: baseIndexSize,
                word: i < words.length ? words[i] : null,
                state: i < states.length ? states[i] : null,
                reveal: reveal,
              );
          final groups = <Widget>[];
          for (var g = 0; g < target; g += 4) {
            final end = math.min(g + 4, target);
            final lines = <Widget>[];
            for (var l = g; l < end; l += perLine) {
              lines.add(Row(
                children: [
                  for (var i = l; i < l + perLine && i < end; i++) ...[
                    if (i > l) const SizedBox(width: cellGap),
                    cell(i),
                  ],
                ],
              ));
            }
            groups.add(SizedBox(
              width: groupWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const SizedBox(height: cellGap),
                    lines[i],
                  ],
                ],
              ),
            ));
          }
          return Wrap(
            spacing: groupGap,
            runSpacing: perLine < 4 ? groupGap : cellGap,
            children: groups,
          );
        },
      ),
    );
  }
}

class _WordCell extends StatelessWidget {
  const _WordCell({
    required this.index,
    required this.width,
    required this.height,
    required this.wordSize,
    required this.indexSize,
    required this.word,
    required this.state,
    required this.reveal,
  });

  final int index;
  final double width;
  final double height;
  final double wordSize;
  final double indexSize;
  final String? word;
  final Bip39WordState? state;
  final bool reveal;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final t = AppTokens.of(context);
    final p = t.palette;
    final Color border;
    final Color fill;
    final String stateLabel;
    switch (state) {
      case Bip39WordState.valid:
        border = p.pinOk;
        fill = p.pinOk.withValues(alpha: p.statusTintAlpha);
        stateLabel = l.pinWordStateValid;
      case Bip39WordState.partial:
        border = p.pinWarning;
        fill = p.pinWarning.withValues(alpha: p.statusTintAlpha);
        stateLabel = l.pinWordStatePartial;
      case Bip39WordState.invalid:
        border = p.pinDanger;
        fill = p.pinDanger.withValues(alpha: p.statusTintAlpha);
        stateLabel = l.pinWordStateInvalid;
      case null:
        border = p.pinEmptyBorder;
        fill = Colors.transparent;
        stateLabel = l.pinWordStateEmpty;
    }
    final text = word == null ? '•' : (reveal ? word! : PinWordCells.mask);
    return Semantics(
      label: l.pinWordCellSemantics(index + 1, stateLabel),
      container: true,
      child: ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.fromLTRB(5, 3, 5, 3),
          decoration: ShapeDecoration(
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(t.shapes.cellSmall),
              side: BorderSide(color: border, width: 1.2),
            ),
          ),
          // Index on its own line: it never overlaps the word, at any scale.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${index + 1}',
                maxLines: 1,
                style: TextStyle(
                  fontSize: indexSize,
                  height: 1.1,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text,
                      maxLines: 1,
                      style: pinMono(
                        context,
                        size: wordSize,
                        color: word == null ? p.pinEmptyText : null,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Digit cells
// ─────────────────────────────────────────────────────────────────────────────

/// Large digit (or character) cells, left-to-right, in groups of four.
///
/// Cells grow with the text scale and shrink (down to what the glyph needs)
/// so that as many whole groups as possible share a line: an 8-digit PIN
/// fits one line on a phone. Groups on the same line are joined by a dash;
/// a group that starts a new line gets none, so no dash is left alone.
class PinDigitCells extends StatelessWidget {
  PinDigitCells({
    super.key,
    required String value,
    this.cellWidth = 40,
    this.cellHeight = 56,
    this.fontSize,
    this.tone = PinTone.ok,
  }) : chars = [for (final r in value.runes) String.fromCharCode(r)];

  /// One cell per entry (code points, so an emoji is one cell).
  const PinDigitCells.chars({
    super.key,
    required this.chars,
    this.cellWidth = 40,
    this.cellHeight = 56,
    this.fontSize,
    this.tone = PinTone.ok,
  });

  final List<String> chars;

  /// Width at text scale 1.0 when there is room.
  final double cellWidth;
  final double cellHeight;

  /// Null = [AppTypography.title1].
  final double? fontSize;

  /// The cells' colours: [PinTonePalette.pinSource] for the fill and border,
  /// [PinTonePalette.pinText] for the text.
  final PinTone tone;

  static const _cellGap = 4.0;

  /// The single line's key ([AppComponents.digitLine]).
  static const Key lineKey = ValueKey('pin_digit_line');

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final fontSize = this.fontSize ?? ds.text.title2.fontSize!;
    final textColor = switch (tone) {
      PinTone.empty => c.label2,
      PinTone.warning => c.caution,
      _ => c.label,
    };
    final scaler = MediaQuery.textScalerOf(context);
    final fs = scaler.scale(fontSize);
    final factor = fs / fontSize;
    final height = math.max(cellHeight * math.min(factor, 1.5), fs * 1.5 + 4);
    // Monospace digit ≈ 0.62 em, plus a little air.
    final minWidth = fs * 0.62 + 6;
    final maxWidth = math.max(cellWidth, minWidth);
    final dashWidth = math.max(12.0, fs * 0.45);
    const dashGap = 6.0;
    final style = ds.text.monoDataStrong
        .copyWith(fontSize: fontSize, height: 1.2, color: textColor);
    final groups = <List<String>>[
      for (var g = 0; g < chars.length; g += 4)
        chars.sublist(g, math.min(g + 4, chars.length)),
    ];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        var perLine = 1;
        var cell = maxWidth;
        for (var k = groups.length; k >= 1; k--) {
          final n = groups.take(k).fold<int>(0, (a, g) => a + g.length);
          final w = (width -
                  (n - k) * _cellGap -
                  (k - 1) * (dashWidth + 2 * dashGap)) /
              n;
          if (w >= minWidth || k == 1) {
            perLine = k;
            cell = math.min(w, maxWidth);
            break;
          }
        }
        Widget groupRow(List<String> group) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < group.length; i++) ...[
                  if (i > 0) const SizedBox(width: _cellGap),
                  Container(
                    width: cell,
                    height: height,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: ds.pinCellFill,
                      borderRadius: const BorderRadius.all(DsPinRadius.cell),
                      border: Border.all(color: ds.pinCellEdge),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(group[i], maxLines: 1, style: style),
                    ),
                  ),
                ],
              ],
            );
        final dash = Padding(
          padding: const EdgeInsets.symmetric(horizontal: dashGap),
          child: Container(
            width: dashWidth,
            height: math.max(3.0, fs * 0.1),
            decoration: BoxDecoration(
              color: c.label2,
              borderRadius: DsRadius.capsule(3),
            ),
          ),
        );
        final lines = <Widget>[];
        for (var g = 0; g < groups.length; g += perLine) {
          lines.add(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = g; i < g + perLine && i < groups.length; i++) ...[
                if (i > g) dash,
                groupRow(groups[i]),
              ],
            ],
          ));
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < lines.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              lines[i],
            ],
          ],
        );
      }),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Notices, banner, chips
// ─────────────────────────────────────────────────────────────────────────────

enum PinNoticeKind { ok, info, warning, error }

/// One status line with an icon: green ok, blue info, orange warning, red
/// error. An optional [action] (e.g. "Clear clipboard") sits under the text,
/// aligned to the end, so neither squeezes the other at large text sizes.
class PinNotice extends StatelessWidget {
  const PinNotice(
    this.text, {
    super.key,
    this.kind = PinNoticeKind.info,
    this.action,
  });

  final String text;
  final PinNoticeKind kind;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final (AppGlyph glyph, Color glyphColor, Color textColor) = switch (kind) {
      PinNoticeKind.ok => (AppGlyph.circleCheck, c.success, c.success),
      PinNoticeKind.info => (AppGlyph.infoCircle, c.label2, c.label),
      PinNoticeKind.warning =>
        (AppGlyph.triangleExclamation, c.caution, c.caution),
      PinNoticeKind.error => (AppGlyph.octagonX, c.danger, c.danger),
    };
    final style = (kind == PinNoticeKind.info
            ? ds.text.footnote
            : ds.text.footnoteStrong)
        .copyWith(color: textColor);
    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Glyph(glyph, size: 14, color: glyphColor),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: style)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: action == null
          ? line
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line,
                Align(alignment: AlignmentDirectional.centerEnd, child: action),
              ],
            ),
    );
  }
}

/// The caution banner ("Recovery only…", §5.3): `cautionWash`, caution
/// tile 28, `subhead` 600 text.
class PinBanner extends StatelessWidget {
  const PinBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return ClipRRect(
      borderRadius: DsRadius.boxAll,
      child: ColoredBox(
        color: ds.colors.cautionWash,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SignalTile(SignalKind.caution, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: DefaultTextStyle.merge(
                  style: ds.text.subheadStrong.copyWith(color: ds.colors.label),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A caution chip for a soft, non-blocking warning (§5.12 look; wraps).
class PinWarningChip extends StatelessWidget {
  const PinWarningChip(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Container(
      constraints: const BoxConstraints(minHeight: DsSize.chip),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.cautionWash,
        borderRadius: const BorderRadius.all(DsRadius.well),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Glyph(AppGlyph.triangleExclamation,
                size: 12, color: c.caution, strokeWidth: 2),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text,
                style: ds.text.footnoteStrong.copyWith(color: c.caution)),
          ),
        ],
      ),
    );
  }
}

/// Interim: a section box of a tool not yet laid out with PinToolLayout
/// (caps title over a `page` box, r 16, padding 16).
class PinCard extends StatelessWidget {
  const PinCard({
    super.key,
    this.title,
    this.trailing,
    this.result = false,
    this.resultFrame = false,
    required this.children,
  });

  final bool result;
  final bool resultFrame;
  final String? title;
  final String? trailing;
  final List<Widget> children;

  /// Horizontal margin of every card (the cards' gutter).
  static const double gutter = 0;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSize.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            SectionHeader(
              title!,
              trailing: trailing == null
                  ? null
                  : Text(trailing!,
                      style: ds.text.footnote.copyWith(color: ds.colors.label2)),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
                color: ds.colors.page, borderRadius: DsRadius.boxAll),
            child: Padding(
              padding: const EdgeInsets.all(DsSize.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A caption: `footnote` `label2`.
class PinCaption extends StatelessWidget {
  const PinCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Text(text, style: ds.text.footnote.copyWith(color: ds.colors.label2));
  }
}

/// A collapsible block (passphrase, threat model). Children are built only
/// while expanded. It opens and closes with the app's spring ([appSpring]),
/// instantly when the system asks to reduce motion. An optional [badge]
/// next to the title says what is inside while it is collapsed.
class PinDisclosure extends StatelessWidget {
  const PinDisclosure({
    super.key,
    required this.title,
    required this.children,
    this.identifier,
    this.initiallyExpanded = false,
    this.badge,
  });

  final String title;
  final List<Widget> children;
  final String? identifier;
  final bool initiallyExpanded;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final instant = MediaQuery.disableAnimationsOf(context);
    final titleText = Text(title, style: theme.textTheme.titleSmall);
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: Semantics(
        identifier: identifier,
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          expansionAnimationStyle: instant
              ? AnimationStyle.noAnimation
              : const AnimationStyle(
                  curve: appSpring,
                  reverseCurve: appSpring,
                  duration: Duration(milliseconds: 450),
                  reverseDuration: Duration(milliseconds: 350),
                ),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          shape: const Border(),
          collapsedShape: const Border(),
          title: badge == null
              ? titleText
              : Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [titleText, PinWarningChip(badge!)],
                ),
          children: children,
        ),
      ),
    );
  }
}

/// A switch row (§5.16) with an optional caption under it (≤ 2 lines).
/// [icon] is ignored (rows carry no glyphs, §5.16).
class PinSwitchRow extends StatelessWidget {
  const PinSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.caption,
    this.identifier,
    this.icon,
  });

  final String label;
  final String? caption;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? identifier;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchRow(
          label: label,
          value: value,
          identifier: identifier,
          padding: EdgeInsetsDirectional.zero,
          onChanged: onChanged,
        ),
        if (caption != null)
          Text(caption!,
              style: ds.text.footnote.copyWith(color: ds.colors.label2)),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tap-to-copy output
// ─────────────────────────────────────────────────────────────────────────────

/// Wraps an output: a tap runs [onCopy] (which copies through the privacy
/// channel and reports success) and flashes "✓ Copied!" or "✗ Failed" for
/// 1.2 s.
class PinCopyable extends StatefulWidget {
  const PinCopyable({
    super.key,
    required this.child,
    required this.onCopy,
    required this.semanticLabel,
    this.identifier,
  });

  final Widget child;
  final Future<bool> Function() onCopy;

  /// Read by screen readers instead of the (secret) content.
  final String semanticLabel;
  final String? identifier;

  @override
  State<PinCopyable> createState() => _PinCopyableState();
}

class _PinCopyableState extends State<PinCopyable> {
  bool? _result;
  Timer? _timer;

  Future<void> _copy() async {
    HapticFeedback.lightImpact();
    final ok = await widget.onCopy();
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _result = ok);
    _timer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _result = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Semantics(
      identifier: widget.identifier,
      button: true,
      label: widget.semanticLabel,
      hint: l.pinCopyHint,
      container: true,
      child: Pressable(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _copy,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(child: widget.child),
              if (_result != null)
                Positioned.fill(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(
                          alpha: AppTokens.of(context).palette.scrimAlpha),
                      borderRadius: BorderRadius.circular(
                          AppTokens.of(context).shapes.banner),
                    ),
                    child: Builder(builder: (context) {
                      final color = _result!
                          ? AppTokens.of(context).palette.pinOkText
                          : theme.colorScheme.error;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_result! ? Icons.check : Icons.close,
                              color: color),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _result! ? l.pinCopied : l.pinCopyFailed,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: color,
                                fontWeight: AppTokens.of(context).text.bold,
                              ),
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dialogs
// ─────────────────────────────────────────────────────────────────────────────

/// [showDialog] for the PIN tools: the dialog is registered with [session],
/// so every full wipe (inactivity, background, 🚨, leaving the tab) closes
/// it and its future completes with `null` — no dialog can act on values
/// that were wiped underneath it.
Future<T?> showPinDialog<T>({
  required BuildContext context,
  required PinSession session,
  required WidgetBuilder builder,
}) {
  BuildContext? dialogContext;
  final unregister = session.registerDialog(() {
    final c = dialogContext;
    if (c == null || !c.mounted) return;
    final route = ModalRoute.of(c);
    if (route != null && route.isActive) {
      route.navigator?.removeRoute(route);
    }
  });
  return showDialog<T>(
    context: context,
    builder: (context) {
      dialogContext = context;
      return builder(context);
    },
  ).whenComplete(unregister);
}

/// How a confirmation looks: [destructive] (red icon and button: the values
/// are gone for good) or [sensitive] (amber warning, normal button: the
/// action exposes secrets but destroys nothing).
enum PinDialogTone { destructive, sensitive }

/// The one confirmation of the PIN tools (§5.19 alert, no default):
/// `true` only when confirmed. Both buttons carry Semantics identifiers
/// ([confirmId], [cancelId]); every full wipe closes it. [tone] destructive
/// paints the action in `danger`; [icon] is ignored (alerts carry none).
Future<bool> confirmPinAction({
  required BuildContext context,
  required PinSession session,
  required PinDialogTone tone,
  required String title,
  required String body,
  required String confirmLabel,
  required String confirmId,
  required String cancelId,
  IconData? icon,
}) =>
    showPinAlert(
      context: context,
      session: session,
      title: title,
      body: body,
      confirmLabel: confirmLabel,
      confirmId: confirmId,
      cancelId: cancelId,
      destructive: tone == PinDialogTone.destructive,
    );

/// What the clipboard does with a copied secret on this platform: iOS keeps
/// it on this device (no Universal Clipboard) and expires it; Android marks
/// it sensitive and clears it after 60 s, which does not stop clipboard-sync
/// apps.
String pinClipboardPrivacyNote(AppLocalizations l) =>
    defaultTargetPlatform == TargetPlatform.iOS
        ? l.pinClipboardNoteIos
        : l.pinClipboardNoteAndroid;

/// Tells the user how a copy through [PrivacyService.copySensitive] went: a
/// failure always, a success only where the system does not confirm it
/// itself. Android 13+ shows its own clipboard overlay for every copy, and a
/// SnackBar on top of it would say the same thing twice (the tapped control's
/// own "Copied!" flash stays).
Future<void> showPinCopyResult(
  BuildContext context,
  PrivacyService privacy, {
  required bool ok,
}) async {
  if (ok && await privacy.systemShowsCopyConfirmation()) return;
  if (!context.mounted) return;
  final l = AppLocalizations.of(context)!;
  ProviderScope.containerOf(context, listen: false)
      .read(pinMessagesProvider.notifier)
      .show(PinMessage(
        ok ? l.pinCopiedTtl : l.pinCopyFailed,
        kind: ok ? PinMessageKind.info : PinMessageKind.danger,
        identifier: 'pin_copy_result',
      ));
}

// ─────────────────────────────────────────────────────────────────────────────
// Clipboard reminder
// ─────────────────────────────────────────────────────────────────────────────

/// Kept for older call sites: the PIN area itself shows "The pasted text
/// is still on the clipboard — Clear clipboard" above every tool while
/// [PinSession.clipboardHoldsPaste] is set (it survives wipes).
class PinClipboardReminder extends StatelessWidget {
  const PinClipboardReminder({
    super.key,
    required this.session,
    required this.identifier,
  });

  final PinSession session;
  final String identifier;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
