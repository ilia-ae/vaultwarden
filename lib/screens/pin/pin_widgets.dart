/// Building blocks shared by the PIN tools: a hardened text field for
/// secrets, notices, the caution banner, the confirmation a wipe closes and
/// the copy result. (Layout, plate, sheets and pickers: lib/ui/pin/pin_kit.dart;
/// PIN 24's BIP39 word-cell mirror: `pin24_word_cells.dart`.)
///
/// Every widget that shows digits or words forces left-to-right layout, so
/// they read correctly in Arabic. Cells size themselves from the user's text
/// scale ([MediaQuery.textScalerOf]).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../pin_tools/python_text.dart' show hasLoneSurrogate;
import '../../services/privacy_service.dart';
import '../../widgets/keyboard_dismiss.dart';
import '../../theme/ds.dart';
import '../../ui/kit/rows.dart' show SwitchRow;
import '../../ui/kit/signal.dart' show SignalTile;
import '../../ui/pin/pin_kit.dart';
import 'pin_session.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Text direction
// ─────────────────────────────────────────────────────────────────────────────

/// Wraps [text] in a left-to-right isolate (U+2066 … U+2069), so maths,
/// arrows, number lists and codes inserted into an Arabic sentence keep
/// their order (`10^4` would otherwise read `4^10`). Invisible elsewhere.
String ltrIsolate(String text) => '\u2066$text\u2069';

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
/// * [mask] makes it the long secure field of §5.17 (PIN 24's seed): while
///   [obscure], the value is drawn as `mask(text)` (one dot group per word,
///   several lines) over the field's own obscured line, whose ink and caret
///   are cleared; the box grows with the groups (at least [minHeight]) and a
///   tap anywhere in it focuses the field. The value never reaches VoiceOver.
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
    this.mask,
    this.minHeight = DsSize.field,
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

  /// The long secure field's mask of the value (see the class comment):
  /// e.g. one "•••••" group per word. Used only while [obscure].
  final String Function(String text)? mask;

  /// The least height of the box: [DsSize.field] (48), 96 for a long field.
  final double minHeight;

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
    // A long secure field: the single obscured line is ink-free under the
    // mask (Flutter cannot obscure several lines), so neither its bullets
    // nor a caret at an unrelated place show through.
    final masked = widget.obscure && widget.mask != null;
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
      style: masked ? style.copyWith(color: Colors.transparent) : style,
      cursorColor: masked ? Colors.transparent : c.tint,
      keyboardAppearance: ds.brightness,
      decoration: InputDecoration(
        isCollapsed: true,
        // The box around draws the field (fill, focus ring, error edge):
        // none of the app theme's outlines or fills may show inside it.
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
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
    Widget input = Semantics(label: widget.labelText, child: field);
    if (masked) {
      // The mask is a second unpositioned child: the box grows with it,
      // and the field keeps its place in the tree (and its focus).
      input = Stack(
        alignment: AlignmentDirectional.topStart,
        children: [
          input,
          IgnorePointer(
            child: ExcludeSemantics(
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Text(
                    widget.mask!(widget.controller.text),
                    textDirection: widget.textDirection,
                    style: ds.text.monoData.copyWith(color: c.label2),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    Widget box = ListenableBuilder(
      listenable: focus,
      builder: (context, child) => Container(
        constraints: BoxConstraints(minHeight: widget.minHeight),
        alignment: masked
            ? AlignmentDirectional.topStart
            : AlignmentDirectional.centerStart,
        padding: EdgeInsetsDirectional.only(
          start: DsSize.s16,
          end: widget.suffixIcon == null ? DsSize.s16 : 2,
          top: masked ? 7 : 2,
          bottom: masked ? 7 : 2,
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
      child: Row(
        crossAxisAlignment:
            masked ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Expanded(child: input),
          if (widget.suffixIcon != null) widget.suffixIcon!,
        ],
      ),
    );
    if (masked) {
      // A tap anywhere in the tall box (not only on the one-line field at
      // its top) focuses the field.
      box = GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.enabled ? focus.requestFocus : null,
        child: box,
      );
    }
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

/// A switch row (§5.16) with an optional caption under it (≤ 2 lines).
/// Only the pre-shell settings sheet (lib/screens/requests_screen.dart)
/// still uses it; [icon] is ignored (rows carry no glyphs, §5.16).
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
// Dialogs
// ─────────────────────────────────────────────────────────────────────────────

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
/// banner on top of it would say the same thing twice (the tapped control's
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

