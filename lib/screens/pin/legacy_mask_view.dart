import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../pin_tools/mask_pin.dart';
import '../../pin_tools/pin_shift.dart' show normalizeInputDigits;
import '../../pin_tools/python_text.dart' show hasLoneSurrogate, pythonStrip;
import '../../theme/ds.dart';
import '../../ui/frame.dart' show UiFrame;
import '../../ui/kit/controls.dart' show DsButton;
import '../../ui/kit/rows.dart' show DestructiveRow, SwitchRow;
import '../../ui/kit/signal.dart' show BannerKind, DsBanner;
import '../../ui/pin/pin_kit.dart';
import 'legacy_walk.dart';
import 'pin_session.dart';
import 'pin_widgets.dart';

/// Legacy mask (`pass_pin`, DESIGN.md §9 B15): an 8-digit mask walked over
/// a 20-character string (core in `lib/pin_tools/mask_pin.dart`). Shown only
/// with "Show legacy tools" on.
///
/// Superseded by PIN Shift (personal-crypto-tools `pin/README.md`); kept to
/// recover PINs made with the archived script. Generate-only. The page: an
/// info banner, the output plate (hidden until Show), "1 · Mask" and
/// "2 · Input string" (secure fields with an eye and an n / 8, n / 20
/// counter), "Show the walk", Learn pages, and "Wipe everything".
///
/// The mask accepts ASCII `0`–`9` only, on purpose (the Python `int()` also
/// took other digit scripts). Both inputs live only in this widget and are
/// cleared by every section wipe, by "Wipe everything" and when the widget
/// goes away; every reveal (the plate, the two eyes, the walk) is off on
/// each visit and after each wipe. Errors come from [MaskPinException.code]
/// as fixed localized strings and never quote the input.
class LegacyMaskView extends ConsumerStatefulWidget {
  const LegacyMaskView({super.key});

  @override
  ConsumerState<LegacyMaskView> createState() => _LegacyMaskViewState();
}

/// State of the mask field.
enum _MaskState { empty, incomplete, invalid, ok }

class _LegacyMaskViewState extends ConsumerState<LegacyMaskView> {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final PinSession _session;
  VoidCallback? _unregisterProbe;

  final _maskCtrl = TextEditingController();
  final _inputCtrl = TextEditingController();

  // Reveal toggles: off on every visit, after every wipe and on Wipe
  // everything.
  bool _showMask = false;
  bool _showInput = false;
  bool _showOutput = false;
  bool _reveal = false;

  /// Bumped by every wipe and Wipe everything: the fields are rebuilt with
  /// an empty undo history.
  int _fieldGen = 0;

  @override
  void initState() {
    super.initState();
    _sessionSub = ref.listenManual(pinSessionProvider, (_, __) {});
    _session = _sessionSub.read();
    _session.wipes.addListener(_onWipe);
    _unregisterProbe = _session.registerContentProbe(_hasContent);
    _session.touch();
  }

  @override
  void dispose() {
    _session.wipes.removeListener(_onWipe);
    _unregisterProbe?.call();
    _sessionSub.close();
    _maskCtrl.clear();
    _inputCtrl.clear();
    _maskCtrl.dispose();
    _inputCtrl.dispose();
    TextInput.finishAutofillContext(shouldSave: false);
    super.dispose();
  }

  bool _hasContent() => _maskCtrl.text.isNotEmpty || _inputCtrl.text.isNotEmpty;

  void _onWipe() {
    final event = _session.wipes.value;
    if (event == null || !mounted) return;
    if (event.scope == PinWipeScope.seed) return; // nothing seed-related here
    _clearInputs();
  }

  void _clearInputs() {
    _maskCtrl.clear();
    _inputCtrl.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _fieldGen++;
      _showMask = false;
      _showInput = false;
      _showOutput = false;
      _reveal = false;
    });
  }

  /// "Wipe everything": both fields of this tool, at once (as the old
  /// Clear: nothing here exists only in this tool, so it does not ask).
  void _onClearPressed() {
    _session.touch();
    HapticFeedback.mediumImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    _clearInputs();
    _session.userCleared();
  }

  void _edited(String _) {
    _session.touch();
    setState(() {});
  }

  String _errorText(AppLocalizations l, MaskPinException e) => switch (e.code) {
        MaskPinException.codeMaskFormat => l.pinLegacyErrMaskFormat,
        MaskPinException.codeInputLength => l.pinLegacyErrInputLength,
        MaskPinException.codeMaskValueRange =>
          l.pinLegacyErrMaskValueRange(e.position ?? 0),
        _ => l.pinFixErrorsAbove,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;

    // Mask: stripped like the script's main() (generate_pin itself does not
    // strip), then checked by the core.
    final mask = pythonStrip(_maskCtrl.text);
    final maskLength = mask.runes.length;
    final otherScriptDigits = normalizeInputDigits(mask) != mask;
    _MaskState maskState;
    String? maskError;
    var maskHasZero = false;
    List<int> positions = const [];
    if (mask.isEmpty) {
      maskState = _MaskState.empty;
    } else if (maskLength < kMaskLength &&
        mask.runes.every((r) => r >= 0x30 && r <= 0x39)) {
      maskState = _MaskState.incomplete;
    } else {
      try {
        positions = maskPinPositions(mask);
        maskState = _MaskState.ok;
      } on MaskPinException catch (e) {
        maskState = _MaskState.invalid;
        maskError = _errorText(l, e);
        maskHasZero = e.code == MaskPinException.codeMaskValueRange;
      }
    }

    final input = _inputCtrl.text;
    final inputCount = maskInputLength(input);
    final broken = hasLoneSurrogate(input);
    String? inputError;
    if (broken) {
      inputError = l.pinLegacyInputBroken;
    } else if (inputCount > kMaskInputLength) {
      inputError = l.pinLegacyErrInputLength;
    }
    final inputReady = !broken && inputCount == kMaskInputLength;
    final hasErrors = maskError != null || inputError != null;

    String? output;
    String? outputError;
    if (maskState == _MaskState.ok && inputReady) {
      try {
        output = maskPin(mask, input);
      } on MaskPinException catch (e) {
        outputError = _errorText(l, e);
      }
    }

    // Revisits force '0' — a property of the mask alone, so it is warned
    // about as soon as the mask is valid (the steps only with the walk).
    final validMask = maskState == _MaskState.ok && !hasErrors;
    final revisits =
        validMask ? maskPinRevisitSteps(mask) : const <int>[];

    // A2: on the phone and the cover, the plate and the focused field stay
    // above the keyboard; the banner steps aside while typing.
    final frame = PinPlace.frameOf(context);
    final typing = pinKeyboardUp(context) &&
        (frame == UiFrame.phone || frame == UiFrame.cover);
    return PinToolLayout(
      identifier: 'legacy_mask_view',
      banners: [
        if (!typing)
          Semantics(
            identifier: 'legacy_mask_banner',
            container: true,
            child:
                DsBanner(kind: BannerKind.info, text: l.pinLegacyBannerShort),
          ),
      ],
      plate: _plate(l,
          hasErrors: hasErrors, output: output, outputError: outputError),
      fields: [
        _maskBlock(l, maskLength, maskError, otherScriptDigits, maskHasZero,
            revisits.length),
        _inputBlock(l, inputCount, inputError,
            output != null && !output.runes.every(_isAsciiDigitRune)),
      ],
      rest: [
        _walkBlock(l,
            mask: validMask ? mask : null,
            positions: positions,
            revisits: revisits,
            input: input,
            output: output),
      ],
      learn: [
        PinLearnRow(
          label: l.pinLegacyAboutTitle,
          identifier: 'legacy_mask_about',
          onTap: () => showPinLearn(
            context: context,
            session: _session,
            title: l.pinLegacyAboutTitle,
            identifier: 'legacy_mask_about_page',
            children: (context) => [PinLearnText(l.pinLegacyAboutBody)],
          ),
        ),
        PinLearnRow(
          label: l.pinLegacyHowTitle,
          identifier: 'legacy_mask_how',
          onTap: () => showPinLearn(
            context: context,
            session: _session,
            title: l.pinLegacyHowTitle,
            identifier: 'legacy_mask_how_page',
            children: (context) => [
              PinLearnText(l.pinLegacyBanner),
              PinLearnText(l.pinLegacyHow),
              PinLearnText(l.pinLegacyMaskHelp),
              PinLearnText(l.pinLegacyInputHelp),
              PinLearnText(l.pinLegacyOutputCaption),
              PinLearnText(l.pinLegacyRevealHelp),
              PinLearnText(l.pinLegacyNotPorted, muted: true),
            ],
          ),
        ),
      ],
      footer: [
        PinGroup(children: [
          _Padded((pad) => DestructiveRow(
                label: l.pinLegacyWipeAll,
                identifier: 'legacy_mask_clear',
                padding: pad,
                onTap: _onClearPressed,
              )),
        ]),
      ],
    );
  }

  /// B15 plate: "OUTPUT" · "Hidden"; the 8 characters (dots until Show);
  /// "8 characters". Before there is one: what to enter, or what to fix.
  Widget _plate(
    AppLocalizations l, {
    required bool hasErrors,
    required String? output,
    required String? outputError,
  }) {
    final ds = Ds.of(context);
    // The plate lays its value out left-to-right; a sentence keeps the
    // page's direction.
    final direction = Directionality.of(context);
    Widget sentence(String text, String identifier) => Semantics(
          identifier: identifier,
          container: true,
          child: Directionality(
            textDirection: direction,
            child: Text(text,
                style: ds.text.body.copyWith(color: ds.colors.label2)),
          ),
        );
    if (output == null) {
      return PinPlate(
        caption: l.pinLegacyPlateCaption,
        value: hasErrors
            ? sentence(l.pinLegacyPlateFix, 'legacy_mask_fix_errors')
            : outputError != null
                ? Directionality(
                    textDirection: direction,
                    child: PinNotice(outputError, kind: PinNoticeKind.error),
                  )
                : sentence(l.pinLegacyPlateEmpty, 'legacy_mask_incomplete'),
      );
    }
    final chars = [for (final r in output.runes) String.fromCharCode(r)];
    final shown = _showOutput;
    final plate = PinPlate(
      caption: l.pinLegacyPlateCaption,
      status: shown ? null : PinPlate.hiddenStatus(context),
      value: LegacyOutputValue(chars: chars, shown: shown),
      hidden: !shown,
      identifier: 'legacy_mask_output',
      // Read aloud only while shown (one rule for every PIN tool).
      semanticLabel: shown
          ? l.pinLegacyOutputSemantics(chars.join(' '))
          : l.pinSecretHiddenSemantics(l.pinLegacyPlateCaption, chars.length),
      meta: l.pinLegacyOutputLength(chars.length),
      actions: [
        DsButton.inline(
          label: shown ? l.pinHide : l.pinShow,
          glyph: shown ? AppGlyph.eyeSlash : AppGlyph.eye,
          semanticsIdentifier: 'pin_result_show',
          onPressed: () {
            _session.touch();
            setState(() => _showOutput = !_showOutput);
          },
        ),
      ],
    );
    return plate;
  }

  static bool _isAsciiDigitRune(int r) => r >= 0x30 && r <= 0x39;

  /// "7 / 8" in the block header: `success` with a checkmark when complete,
  /// `danger` when over, `label2` while typing.
  Widget _counter(String identifier, int count, int target) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final color = count == target
        ? c.success
        : (count > target ? c.danger : c.label2);
    return Semantics(
      identifier: identifier,
      container: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text('$count / $target',
              style: ds.text.footnoteStrong.copyWith(color: color)),
        ),
        if (count == target) ...[
          const SizedBox(width: DsSize.s4),
          Glyph(AppGlyph.checkmark, size: 14, color: color, strokeWidth: 2),
        ],
      ]),
    );
  }

  PinEyeToggle _eye({
    required AppLocalizations l,
    required String identifier,
    required String field,
    required bool shown,
    required VoidCallback onPressed,
  }) =>
      PinEyeToggle(
        shown: shown,
        identifier: identifier,
        showLabel: l.pinShowField(field),
        hideLabel: l.pinHideField(field),
        onPressed: () {
          _session.touch();
          onPressed();
        },
      );

  Widget _maskBlock(
    AppLocalizations l,
    int maskLength,
    String? error,
    bool otherScriptDigits,
    bool hasZero,
    int revisits,
  ) {
    return PinBlock(
      title: l.pinLegacySectionMask,
      trailing: _counter('legacy_mask_mask_count', maskLength, kMaskLength),
      children: [
        PinSecretField(
          controller: _maskCtrl,
          identifier: 'legacy_mask_mask',
          wipeGeneration: _fieldGen,
          obscure: !_showMask,
          pasteOnlyMenu: true,
          monospace: true,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.number,
          labelText: l.pinLegacyMaskLabel,
          helperText: l.pinLegacyMaskFooter,
          errorText: error,
          onChanged: _edited,
          suffixIcon: _eye(
            l: l,
            identifier: 'legacy_mask_mask_eye',
            field: l.pinLegacyMaskLabel,
            shown: _showMask,
            onPressed: () => setState(() => _showMask = !_showMask),
          ),
        ),
        // The script's message names a 1–20 range nobody can type in a
        // one-digit mask; say what to change.
        if (hasZero)
          _Notice(l.pinLegacyMaskZeroHint, identifier: 'legacy_mask_zero_hint'),
        if (otherScriptDigits)
          _Notice(l.pinLegacyMaskAsciiOnly,
              kind: PinNoticeKind.warning,
              identifier: 'legacy_mask_mask_ascii_hint'),
        if (revisits > 0)
          _Notice(l.pinLegacyRevisitWarning(revisits),
              kind: PinNoticeKind.warning,
              identifier: 'legacy_mask_revisit_warning'),
      ],
    );
  }

  Widget _inputBlock(
      AppLocalizations l, int count, String? error, bool notNumeric) {
    return PinBlock(
      title: l.pinLegacySectionInput,
      trailing:
          _counter('legacy_mask_input_count', count, kMaskInputLength),
      children: [
        PinSecretField(
          controller: _inputCtrl,
          identifier: 'legacy_mask_input',
          wipeGeneration: _fieldGen,
          obscure: !_showInput,
          pasteOnlyMenu: true,
          monospace: true,
          textDirection: TextDirection.ltr,
          labelText: l.pinLegacyInputLabel,
          helperText: l.pinLegacyInputFooter,
          errorText: error,
          onChanged: _edited,
          suffixIcon: _eye(
            l: l,
            identifier: 'legacy_mask_input_eye',
            field: l.pinLegacyInputLabel,
            shown: _showInput,
            onPressed: () => setState(() => _showInput = !_showInput),
          ),
        ),
        // The string decides what the output is made of.
        if (notNumeric)
          _Notice(l.pinLegacyNotNumeric,
              identifier: 'legacy_mask_not_numeric'),
      ],
    );
  }

  /// "Show the walk": the visited positions in order, the forced zeros and
  /// the string with the walk drawn over it — this reveals the mask and the
  /// string, so it is off on every visit.
  Widget _walkBlock(
    AppLocalizations l, {
    required String? mask,
    required List<int> positions,
    required List<int> revisits,
    required String input,
    required String? output,
  }) {
    final details = _reveal && mask != null;
    return PinBlock(
      identifier: 'legacy_mask_walk_block',
      children: [
        PinGroup(children: [
          _Padded((pad) => SwitchRow(
                label: l.pinLegacyReveal,
                value: _reveal,
                identifier: 'legacy_mask_reveal',
                padding: pad,
                onChanged: (v) {
                  _session.touch();
                  setState(() => _reveal = v);
                },
              )),
        ]),
        _Footnote(l.pinLegacyWalkFooter),
        if (details && revisits.isNotEmpty)
          _Footnote(
            l.pinLegacyRevisitSteps(
                ltrIsolate(revisits.map((i) => '${i + 1}').join(', '))),
            identifier: 'legacy_mask_revisit_steps',
          ),
        if (details)
          _Footnote(
            l.pinLegacyVisited(
                ltrIsolate(positions.map((p) => '${p + 1}').join(', '))),
            identifier: 'legacy_mask_positions',
          ),
        if (details && output != null)
          LegacyWalkGrid(input: input, positions: positions),
      ],
    );
  }
}

/// [row] built with the row padding of the group it sits in (box on
/// ground, ruled on page), which only the context under the page knows.
class _Padded extends StatelessWidget {
  const _Padded(this.row);

  final Widget Function(EdgeInsetsDirectional padding) row;

  @override
  Widget build(BuildContext context) => row(PinGroup.rowPadding(context));
}

/// A footnote 16 in, like a section footer (`footnote` `label2`).
class _Footnote extends StatelessWidget {
  const _Footnote(this.text, {this.identifier});

  final String text;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final note = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
      child: Text(text, style: ds.text.footnote.copyWith(color: ds.colors.label2)),
    );
    if (identifier == null) return note;
    return Semantics(identifier: identifier, container: true, child: note);
  }
}

/// A [PinNotice] lined up with the footnotes (16 in).
class _Notice extends StatelessWidget {
  const _Notice(this.text,
      {this.kind = PinNoticeKind.info, required this.identifier});

  final String text;
  final PinNoticeKind kind;
  final String identifier;

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: identifier,
        container: true,
        child: Padding(
          padding:
              const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
          child: PinNotice(text, kind: kind),
        ),
      );
}
