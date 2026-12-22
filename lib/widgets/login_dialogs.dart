// Two-step login and new-device verification as Setup steps (DESIGN.md
// B21, B22; RD-61a): the method list and the code entry are pages of the
// flow, not dialogs. The Setup screen shows them inside its own frame;
// [showTwoFactorProviderPicker] / [showVerificationCodeDialog] push the same
// steps as pages for callers outside it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../theme/ds.dart';
import '../theme/ds_setup.dart';
import '../ui/kit/controls.dart';
import '../ui/kit/rows.dart' show SwitchRow, ltrIsolate;
import '../ui/kit/signal.dart';
import '../ui/setup/setup_frame.dart';
import '../ui/setup/setup_rows.dart';

/// Bitwarden `TwoFactorProviderType` ids.
abstract final class TwoFactorProvider {
  static const authenticator = 0;
  static const email = 1;
  static const duo = 2;
  static const yubiKey = 3;
  static const u2f = 4;
  static const remember = 5;
  static const organizationDuo = 6;
  static const webAuthn = 7;
  static const recoveryCode = 8;

  /// Providers this app can complete (a typed code). Duo, U2F and WebAuthn
  /// need a browser/platform flow the app does not implement.
  static bool isSupported(int id) =>
      id == authenticator || id == email || id == yubiKey || id == recoveryCode;

  /// The choices to offer for a server's provider list: "remember" is never
  /// offered (the app tries a stored remember token on its own, A6), the
  /// recovery code is always offered last (both servers accept it even when
  /// it is not listed), supported methods come before unsupported ones.
  static List<int> choices(List<int> serverProviders) {
    final listed = <int>[];
    for (final id in serverProviders) {
      if (id == remember || id == recoveryCode || listed.contains(id)) continue;
      listed.add(id);
    }
    return [
      ...listed.where(isSupported),
      ...listed.where((id) => !isSupported(id)),
      recoveryCode,
    ];
  }

  /// The single method to use without asking, or null when the user has to
  /// pick (several usable methods, or none besides the recovery code).
  static int? automaticChoice(List<int> choices) {
    final usable =
        choices.where((id) => isSupported(id) && id != recoveryCode).toList();
    return usable.length == 1 ? usable.single : null;
  }
}

/// Localised name of a 2FA provider.
String twoFactorProviderName(int id, AppLocalizations l) => switch (id) {
      TwoFactorProvider.authenticator => l.twoFactorProviderAuthenticator,
      TwoFactorProvider.email => l.twoFactorProviderEmail,
      TwoFactorProvider.duo ||
      TwoFactorProvider.organizationDuo =>
        l.twoFactorProviderDuo,
      TwoFactorProvider.yubiKey => l.twoFactorProviderYubiKey,
      TwoFactorProvider.u2f => l.twoFactorProviderU2f,
      TwoFactorProvider.webAuthn => l.twoFactorProviderWebAuthn,
      TwoFactorProvider.recoveryCode => l.twoFactorProviderRecoveryCode,
      _ => l.twoFactorProviderUnknown(id),
    };

/// The glyph of a 2FA method row (§3.9).
AppGlyph twoFactorProviderGlyph(int id) => switch (id) {
      TwoFactorProvider.authenticator => AppGlyph.numberSquare,
      TwoFactorProvider.email => AppGlyph.envelope,
      TwoFactorProvider.yubiKey => AppGlyph.usbkey,
      TwoFactorProvider.recoveryCode => AppGlyph.lifepreserver,
      TwoFactorProvider.webAuthn ||
      TwoFactorProvider.u2f =>
        AppGlyph.keyHorizontal,
      _ => AppGlyph.shieldCheck,
    };

/// "Step 3 of 4": the two-step stage of the Setup flow.
String twoFactorStepLabel(AppLocalizations l) => l.setupUiStepOf(3, 4);

/// The two-step method list (F12, B21): `title1` "Two-step login", one
/// 56 pt row per method (tile 36 · name · what it takes · chevron). Methods
/// this app cannot complete stay in the list, inactive, with "Not supported
/// in this app"; when none is usable a caution line says what to do. No
/// primary: a row moves on. Rows keep `twofactor_provider_<id>`.
class TwoFactorMethodStep extends StatelessWidget {
  const TwoFactorMethodStep({
    super.key,
    required this.chrome,
    required this.choices,
    required this.onPick,
    this.obscuredEmail,
    this.stepLabel,
    this.busy,
  });

  final SetupChrome chrome;

  /// From [TwoFactorProvider.choices].
  final List<int> choices;
  final ValueChanged<int> onPick;
  final String? obscuredEmail;
  final String? stepLabel;

  /// While the chosen method gets ready ("Sending code…"): shown as the
  /// status line, and the rows wait.
  final String? busy;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final noneUsable = !choices.any((id) =>
        TwoFactorProvider.isSupported(id) &&
        id != TwoFactorProvider.recoveryCode);

    String hint(int id) => switch (id) {
          TwoFactorProvider.authenticator => l.setupUi2faTotpHint,
          TwoFactorProvider.email => obscuredEmail == null
              ? l.setupUi2faEmailHint
              : l.setupUi2faEmailHintTo(ltrIsolate(obscuredEmail!)),
          TwoFactorProvider.yubiKey => l.setupUi2faYubiHint,
          TwoFactorProvider.recoveryCode => l.setupUi2faRecoveryHint,
          _ => l.twoFactorNotSupported,
        };
    // B21: a passkey or security key on the account is explained under the
    // list; with nothing usable the caution line above says it instead.
    final passkeyOffered = choices.any((id) =>
        id == TwoFactorProvider.webAuthn || id == TwoFactorProvider.u2f);

    return SetupFrame(
      chrome: chrome,
      stepLabel: stepLabel,
      title: l.twoFactorTitle,
      subtitle: l.setupUiTwoStepBody,
      status: busy == null ? null : SetupProgressLine(text: busy!),
      body: [
        if (noneUsable) ...[
          SetupLine(
            text: l.twoFactorNoSupportedMethod,
            glyph: AppGlyph.triangleExclamation,
            color: c.caution,
            textColor: c.label,
            live: true,
          ),
          const SizedBox(height: DsSize.s16),
        ],
        SetupGroup(leading: DsSetupSize.methodTile + DsSize.s12, children: [
          for (final id in choices)
            SetupRow(
              identifier: 'twofactor_provider_$id',
              minHeight: DsSetupSize.methodRow,
              onTap: TwoFactorProvider.isSupported(id)
                  ? (busy == null ? () => onPick(id) : () {})
                  : null,
              leading: GlyphTile(twoFactorProviderGlyph(id),
                  size: DsSetupSize.methodTile),
              title: Text(twoFactorProviderName(id, l),
                  style: ds.text.headline.copyWith(color: c.label)),
              subtitle: Text(hint(id),
                  style: ds.text.footnote.copyWith(color: c.label2)),
              trailing: TwoFactorProvider.isSupported(id)
                  ? const SetupChevron()
                  : null,
            ),
        ]),
        if (passkeyOffered && !noneUsable)
          SetupFooter(l.setupUi2faPasskeyFooter),
      ],
    );
  }
}

/// Lets the user choose a two-step login method (F12) on a page of its
/// own. [choices] come from [TwoFactorProvider.choices]. Returns the chosen
/// id, or null after Back.
Future<int?> showTwoFactorProviderPicker(
  BuildContext context, {
  required List<int> choices,
  String? obscuredEmail,
}) {
  return Navigator.of(context).push<int>(_stepRoute(
    (context) => TwoFactorMethodStep(
      chrome: SetupChrome(onBack: () => Navigator.of(context).pop()),
      choices: choices,
      obscuredEmail: obscuredEmail,
      onPick: (id) => Navigator.of(context).pop(id),
    ),
  ));
}

/// What the code step asks for.
enum VerificationCodeKind {
  /// Authenticator (TOTP): exactly 6 digits, submitted automatically.
  totp,

  /// E-mailed 2FA code: 6+ digits (Vaultwarden's size is configurable).
  email,

  /// YubiKey OTP: 44 modhex characters typed by the key (it presses Enter).
  yubiKey,

  /// Account recovery code (turns 2FA off on the server).
  recoveryCode,

  /// bitwarden.com new-device verification code: 6 or 8 digits.
  newDeviceOtp;

  bool get numeric => this == totp || this == email || this == newDeviceOtp;

  int get minLength => switch (this) {
        totp => 6,
        email => 6,
        yubiKey => 44,
        recoveryCode => 1,
        newDeviceOtp => 6,
      };

  int get maxLength => switch (this) {
        totp => 6,
        email => 19,
        yubiKey => 44,
        recoveryCode => 64,
        newDeviceOtp => 8,
      };

  /// Submitted as soon as the code is complete (fixed-length codes).
  bool get autoSubmit => this == totp || this == yubiKey;

  /// The code as the server expects it.
  String normalize(String input) => switch (this) {
        // Recovery codes are shown in groups; servers compare lowercase
        // without spaces.
        recoveryCode => input.replaceAll(RegExp(r'\s'), '').toLowerCase(),
        _ => input.trim(),
      };
}

/// Outcome of one code submission (see [VerificationCodeStep]).
sealed class CodeSubmitResult {
  const CodeSubmitResult();
}

/// The server accepted the code — the step is done.
final class CodeAccepted extends CodeSubmitResult {
  const CodeAccepted();
}

/// Wrong/expired code or a transient error: shown inline, the step stays
/// for another try (A3/A4).
final class CodeRejected extends CodeSubmitResult {
  const CodeRejected(this.message);
  final String message;
}

/// The server wants something else now (e.g. new-device verification after
/// 2FA): the step ends and hands [error] to the caller.
final class CodeFlowChanged extends CodeSubmitResult {
  const CodeFlowChanged(this.error);
  final Object error;
}

enum VerificationDialogOutcome {
  accepted,
  cancelled,
  anotherMethod,
  flowChanged
}

class VerificationDialogResult {
  const VerificationDialogResult(this.outcome, [this.error]);
  final VerificationDialogOutcome outcome;

  /// Set for [VerificationDialogOutcome.flowChanged].
  final Object? error;
}

/// Code entry for 2FA and new-device verification on a page of its own
/// (B22): pushes a [VerificationCodeStep] and returns how it ended; Back
/// counts as cancelled.
Future<VerificationDialogResult> showVerificationCodeDialog(
  BuildContext context, {
  required VerificationCodeKind kind,
  required String title,
  required String message,
  required Future<CodeSubmitResult> Function(String code, bool remember)
      onSubmit,
  Future<String?> Function()? onResend,
  bool showRemember = false,
  bool initialRemember = true,
  bool offerAnotherMethod = false,
  String? initialError,
  String? initialInfo,
}) async {
  final result = await Navigator.of(context).push<VerificationDialogResult>(
    _stepRoute(
      (context) => VerificationCodeStep(
        chrome: SetupChrome(
          onBack: () => Navigator.of(context).pop(
              const VerificationDialogResult(
                  VerificationDialogOutcome.cancelled)),
        ),
        kind: kind,
        title: title,
        message: message,
        onSubmit: onSubmit,
        onResend: onResend,
        showRemember: showRemember,
        initialRemember: initialRemember,
        offerAnotherMethod: offerAnotherMethod,
        initialError: initialError,
        initialInfo: initialInfo,
        onDone: (r) => Navigator.of(context).pop(r),
      ),
    ),
  );
  return result ??
      const VerificationDialogResult(VerificationDialogOutcome.cancelled);
}

/// A full page for a step outside the Setup screen.
PageRoute<T> _stepRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
      transitionDuration: DsMotion.push,
      reverseTransitionDuration: DsMotion.push,
      pageBuilder: (context, _, __) => builder(context),
      transitionsBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );

/// The code step (B22): `title1` [title], [message], then the input —
/// six code boxes for an authenticator code (submitted on the sixth
/// digit), a mono field for the other kinds (a YubiKey's 44 characters
/// submit on their own) — "Remember this device" (on by default; hidden for
/// the recovery code), Resend (email, new device), Another method, and
/// the primary Verify. A rejected code stays with an inline error; an
/// accepted one, a flow change, Back and Another method end the step
/// through [onDone]. Ids: `input_totp`, `chk_remember_device`,
/// `btn_resend_code`, `btn_another_method`, `btn_totp_verify`.
class VerificationCodeStep extends StatefulWidget {
  const VerificationCodeStep({
    super.key,
    required this.chrome,
    required this.kind,
    required this.title,
    required this.message,
    required this.onSubmit,
    required this.onDone,
    this.onResend,
    this.showRemember = false,
    this.initialRemember = true,
    this.offerAnotherMethod = false,
    this.initialError,
    this.initialInfo,
    this.initialCode,
    this.stepLabel,
    this.progress,
    this.onBusy,
  });

  final SetupChrome chrome;
  final VerificationCodeKind kind;
  final String title;
  final String message;
  final Future<CodeSubmitResult> Function(String code, bool remember) onSubmit;

  /// Called once when the step ends (never for a rejected code).
  final ValueChanged<VerificationDialogResult> onDone;

  /// Null on success, else the error text.
  final Future<String?> Function()? onResend;
  final bool showRemember;
  final bool initialRemember;
  final bool offerAnotherMethod;
  final String? initialError;
  final String? initialInfo;

  /// Digits already typed (store screenshots).
  final String? initialCode;
  final String? stepLabel;

  /// The sign-in progress line while a code is checked ("Securing keys…").
  final String? progress;

  /// Told when a code starts and stops being checked (Back waits).
  final ValueChanged<bool>? onBusy;

  @override
  State<VerificationCodeStep> createState() => _VerificationCodeStepState();
}

class _VerificationCodeStepState extends State<VerificationCodeStep> {
  late final _controller = TextEditingController(text: widget.initialCode);
  final _focus = FocusNode();
  late bool _remember = widget.initialRemember;
  late String? _error = widget.initialError;
  late String? _info = widget.initialInfo;
  bool _busy = false;
  bool _resending = false;
  bool _done = false;

  VerificationCodeKind get _kind => widget.kind;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setBusy(bool busy) {
    _busy = busy;
    widget.onBusy?.call(busy);
  }

  void _close(VerificationDialogResult result) {
    if (_done || !mounted) return;
    _done = true;
    widget.onDone(result);
  }

  Future<void> _submit() async {
    if (_busy || _done) return;
    final l = AppLocalizations.of(context)!;
    final code = _kind.normalize(_controller.text);
    if (code.length < _kind.minLength) {
      setState(() {
        _error = _kind == VerificationCodeKind.totp
            ? l.twoFactorCodeError
            : l.codeIncomplete;
        _info = null;
      });
      return;
    }
    setState(() {
      _setBusy(true);
      _error = null;
      _info = null;
    });
    final CodeSubmitResult result;
    try {
      result = await widget.onSubmit(code, _remember);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _setBusy(false);
        _error = e.toString();
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case CodeAccepted():
        _setBusy(false);
        _close(
            const VerificationDialogResult(VerificationDialogOutcome.accepted));
      case CodeFlowChanged(:final error):
        _setBusy(false);
        _close(VerificationDialogResult(
            VerificationDialogOutcome.flowChanged, error));
      case CodeRejected(:final message):
        setState(() {
          _setBusy(false);
          _error = message;
          _controller.clear();
        });
        _focus.requestFocus();
    }
  }

  Future<void> _resend() async {
    final onResend = widget.onResend;
    if (onResend == null || _resending) return;
    final l = AppLocalizations.of(context)!;
    setState(() {
      _resending = true;
      _info = null;
      _error = null;
    });
    String? error;
    try {
      error = await onResend();
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    setState(() {
      _resending = false;
      if (error == null) {
        _info = l.codeSent;
      } else {
        _error = error;
      }
    });
  }

  void _onChanged(String v) {
    if (_error != null) setState(() => _error = null);
    // Auto-submit fixed-length codes (typed or pasted; a YubiKey types all
    // 44 characters at once). The code boxes submit on their sixth digit.
    if (_kind == VerificationCodeKind.yubiKey &&
        _kind.normalize(v).length == _kind.maxLength) {
      _submit();
    }
  }

  Widget _input(BuildContext context, AppLocalizations l) {
    final onPage = SetupSurface.onPageOf(context);
    if (_kind == VerificationCodeKind.totp) {
      // B22: the boxes sit 24 under the subhead (222 after 198), 8 more
      // than the header's usual gap.
      return Padding(
        padding: const EdgeInsetsDirectional.only(top: DsSize.s8),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: DsCodeBoxes(
            controller: _controller,
            focusNode: _focus,
            length: _kind.maxLength,
            autofocus: true,
            enabled: !_busy,
            onPage: onPage,
            error: _error,
            // A rejected code clears the boxes; only typing clears its error.
            onChanged: (v) {
              if (v.isNotEmpty && _error != null) setState(() => _error = null);
            },
            onCompleted: (_) => _submit(),
            semanticLabel: l.setupUi2faTotpHint,
            semanticsIdentifier: 'input_totp',
          ),
        ),
      );
    }
    return DsField(
      controller: _controller,
      focusNode: _focus,
      autofocus: true,
      enabled: !_busy,
      onPage: onPage,
      error: _error,
      text: DsFieldText.data,
      textDirection: TextDirection.ltr,
      keyboardType:
          _kind.numeric ? TextInputType.number : TextInputType.visiblePassword,
      autofillHints: _kind.numeric ? const [AutofillHints.oneTimeCode] : null,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        if (_kind.numeric) FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(_kind.maxLength),
      ],
      onChanged: _onChanged,
      onSubmitted: (_) => _submit(),
      semanticLabel: widget.title,
      semanticsIdentifier: 'input_totp',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final chrome = widget.chrome;
    final info = _info;
    final progress = widget.progress;
    return SetupFrame(
      chrome: SetupChrome(
        onBack: _busy ? null : chrome.onBack,
        onLanguage: chrome.onLanguage,
        progress: chrome.progress,
        version: chrome.version,
        onVersionTap: chrome.onVersionTap,
      ),
      stepLabel: widget.stepLabel,
      title: widget.title,
      subtitle: widget.message,
      body: [
        Builder(builder: (context) => _input(context, l)),
        if (info != null) ...[
          const SizedBox(height: DsSize.s8),
          SetupLine(
            text: info,
            glyph: AppGlyph.circleCheck,
            color: c.success,
            textColor: c.label2,
            live: true,
          ),
        ],
        if (widget.showRemember) ...[
          const SizedBox(height: DsSize.s16),
          SetupGroup(children: [
            SwitchRow(
              padding: EdgeInsetsDirectional.symmetric(
                  horizontal: setupInset(context)),
              label: l.twoFactorRemember,
              value: _remember,
              identifier: 'chk_remember_device',
              onChanged: _busy ? null : (v) => setState(() => _remember = v),
            ),
          ]),
        ],
        if (widget.onResend != null || widget.offerAnotherMethod) ...[
          const SizedBox(height: DsSize.s8),
          Wrap(spacing: DsSize.s8, children: [
            if (widget.onResend != null)
              DsButton.text(
                label: l.resendCode,
                busy: _resending,
                onPressed: _busy ? null : _resend,
                semanticsIdentifier: 'btn_resend_code',
              ),
            if (widget.offerAnotherMethod)
              DsButton.text(
                label: l.twoFactorAnotherMethod,
                onPressed: _busy
                    ? null
                    : () => _close(const VerificationDialogResult(
                        VerificationDialogOutcome.anotherMethod)),
                semanticsIdentifier: 'btn_another_method',
              ),
          ]),
        ],
      ],
      status:
          _busy && progress != null ? SetupProgressLine(text: progress) : null,
      primary: DsButton.primary(
        label: l.verify,
        busy: _busy,
        onPressed: _submit,
        semanticsIdentifier: 'btn_totp_verify',
      ),
    );
  }
}

/// The sign-in progress by the primary (RD-61a): a 14 spinner and the step
/// ("Deriving master key…"), announced as it changes.
class SetupProgressLine extends StatelessWidget {
  const SetupProgressLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Semantics(
      liveRegion: true,
      identifier: 'text_setup_progress',
      container: true,
      child: Row(children: [
        DsSpinner(size: DsSetupSize.lineGlyph, color: ds.colors.label2),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: ds.text.footnote.copyWith(color: ds.colors.label2)),
        ),
      ]),
    );
  }
}
