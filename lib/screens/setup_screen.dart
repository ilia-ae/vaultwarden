// First sign-in, step by step (DESIGN.md §8.3, boards B17–B22, B38, B46;
// plan RD-61, RD-61a, RD-61b): Welcome → Server (+ client certificate) →
// Account → [Two-step: method → code] → Touch ID → Requests. Shown outside
// the signed-in shell, so the steps draw their own frame (lib/ui/setup/).
//
// The sign-in itself runs in two halves (SessionNotifier.prepareSetup /
// commitSetup): Account and Two-step get the keys into memory only; the
// Touch ID step stores them once the biometric check succeeds, and Back or
// leaving Setup drops them (nothing reaches the keychain before that).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app.dart';
import '../demo_fixtures.dart';
import '../l10n/app_localizations.dart';
import '../models/api_error.dart';
import '../models/server_environment.dart';
import '../providers/service_providers.dart';
import '../providers/session_provider.dart';
import '../services/biometric_service.dart';
import '../services/client_cert_service.dart';
import '../theme/ds.dart';
import '../theme/ds_setup.dart';
import '../ui/frame.dart';
import '../ui/haptics.dart';
import '../ui/kit/controls.dart';
import '../ui/kit/faces.dart';
import '../ui/kit/overlays.dart';
import '../ui/kit/rows.dart' show ltrIsolate;
import '../ui/kit/signal.dart';
import '../ui/requests/request_view.dart'
    show BiometricKind, biometricKindProvider, BiometricKindX;
import '../ui/setup/setup_frame.dart';
import '../utils/error_formatter.dart';
import '../widgets/client_cert_section.dart';
import '../widgets/login_dialogs.dart';
import '../widgets/server_selector.dart';

/// The pages of the Setup flow.
enum SetupPage {
  welcome,
  server,
  certificate,
  account,
  twoStepMethod,
  code,

  /// Step 4: Touch ID (Face ID / fingerprint) stores the keys.
  biometric,
}

/// A Setup state to open with, for store screenshots (DEMO_MODE=setup →
/// B18, DEMO_MODE=totp → B22) and the design check: the page and what is
/// typed. With a preview nothing reaches a server or the keychain.
@immutable
class SetupPreview {
  const SetupPreview({
    required this.page,
    this.region = ServerRegion.selfHosted,
    this.serverUrl = 'https://vault.example.com',
    this.email = '',
    this.password = '',
    this.wrongPassword = false,
    this.methods = const [0, 1, 3, 8],
    this.obscuredEmail = 'a•••@example.com',
    this.code = '',
    this.certificate,
    this.version,
  });

  final SetupPage page;
  final ServerRegion region;
  final String serverUrl;
  final String email;
  final String password;

  /// Shows "Wrong email or master password." under the password (B46).
  final bool wrongPassword;

  /// The two-step methods offered (B21).
  final List<int> methods;
  final String? obscuredEmail;

  /// Digits already typed in the authenticator code (B22: "481").
  final String code;

  /// The certificate on the server step and page (B18, B19).
  final ClientCertificateInfo? certificate;

  /// Replaces the build's version line ("1.2.0 (42)").
  final String? version;

  /// The demo certificate of §7: `client.p12`, Example CA, 9 days left.
  static ClientCertificateInfo demoCertificate() => demoClientCertificate();

  /// The screenshot state for a DEMO_MODE (null: start at Welcome).
  static SetupPreview? forDemoMode(String mode) => switch (mode) {
        'setup' =>
          SetupPreview(page: SetupPage.server, certificate: demoCertificate()),
        'totp' => const SetupPreview(page: SetupPage.code, code: '481'),
        _ => null,
      };
}

/// Inputs of one login attempt. Snapshotted when the user taps Sign in, so
/// the 2FA / new-device retries always repeat the same request.
class _LoginAttempt {
  const _LoginAttempt({
    required this.serverUrl,
    required this.email,
    required this.password,
    this.twoFactorToken,
    this.twoFactorProvider,
    this.rememberTwoFactor = true,
    this.newDeviceOtp,
  });

  final String serverUrl;
  final String email;
  final String password;
  final String? twoFactorToken;
  final int? twoFactorProvider;
  final bool rememberTwoFactor;
  final String? newDeviceOtp;

  _LoginAttempt withTwoFactor(String token, int provider, bool remember) =>
      _LoginAttempt(
        serverUrl: serverUrl,
        email: email,
        password: password,
        twoFactorToken: token,
        twoFactorProvider: provider,
        rememberTwoFactor: remember,
        newDeviceOtp: newDeviceOtp,
      );

  _LoginAttempt withNewDeviceOtp(String otp) => _LoginAttempt(
        serverUrl: serverUrl,
        email: email,
        password: password,
        twoFactorToken: twoFactorToken,
        twoFactorProvider: twoFactorProvider,
        rememberTwoFactor: rememberTwoFactor,
        newDeviceOtp: otp,
      );
}

/// What the code step asks for (one 2FA method or the new-device code).
class _CodeRequest {
  const _CodeRequest({
    required this.kind,
    required this.title,
    required this.message,
    required this.onSubmit,
    this.onResend,
    this.showRemember = false,
    this.offerAnotherMethod = false,
    this.initialError,
    this.initialInfo,
    this.initialCode,
  });

  final VerificationCodeKind kind;
  final String title;
  final String message;
  final Future<CodeSubmitResult> Function(String code, bool remember) onSubmit;
  final Future<String?> Function()? onResend;
  final bool showRemember;
  final bool offerAnotherMethod;
  final String? initialError;
  final String? initialInfo;
  final String? initialCode;
}

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.preview});

  /// Opens on a given step with sample values (screenshots, design check).
  final SetupPreview? preview;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _serverUrlController = TextEditingController(text: 'https://');
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _urlFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();

  /// Bitwarden cloud (US/EU) or a self-hosted URL (F16).
  ServerRegion _region = ServerRegion.selfHosted;
  SetupPage _page = SetupPage.welcome;

  /// Counts page changes: each shown page gets its own key, so a page left
  /// and reopened within the cross-fade never meets its fading copy.
  int _pageSerial = 0;

  void _show(SetupPage page) {
    if (page != _page) _pageSerial++;
    _page = page;
  }

  bool _isLoading = false;
  SetupStep? _step;
  String? _statusMessage;

  // Errors: under their field, or under the form (no SnackBars).
  String? _urlError;
  String? _emailError;
  String? _passwordError;
  String? _formError;
  bool _formErrorIsCert = false;

  /// The server demanded (or rejected) a client certificate (F1).
  bool _certHighlight = false;

  /// Server URL handed to the certificate row, debounced while typing.
  String _certUrl = '';
  Timer? _certUrlDebounce;

  // Build-version line + hidden 5-tap demo gesture (for testers).
  String _appVersion = '';
  int _demoTapCount = 0;
  DateTime? _lastDemoTap;

  // Two-step and new-device steps: the flow awaits what the page answers.
  List<int> _methodChoices = const [];
  String? _obscuredEmail;
  Completer<int?>? _methodPick;
  bool _methodShown = false;
  _CodeRequest? _code;
  Completer<VerificationDialogResult>? _codeDone;
  int _codeSession = 0;
  bool _codeBusy = false;

  // Step 4 (Touch ID): the prompt or the keychain writes are under way; the
  // line under the text after a cancelled or failed check.
  bool _bioBusy = false;
  String? _bioError;

  /// Where the sign-in is prepared; kept so leaving Setup can discard it
  /// (`ref` is gone by `dispose`). Read in [initState].
  late final SessionNotifier _session;

  late final SetupPreview? _preview =
      widget.preview ?? SetupPreview.forDemoMode(demoMode);
  bool _previewApplied = false;

  AppLocalizations get _l => AppLocalizations.of(context)!;

  /// Screenshot builds and previews never reach a server or the keychain.
  bool get _offline => demoActive || _preview != null;

  @override
  void initState() {
    super.initState();
    final p = _preview;
    if (p != null) {
      _page = p.page;
      _region = p.region;
      _serverUrlController.text = p.serverUrl;
      _emailController.text = p.email;
      _passwordController.text = p.password;
      _methodChoices = p.methods;
      _obscuredEmail = p.obscuredEmail;
      _methodShown = p.page == SetupPage.code;
    }
    _session = ref.read(sessionProvider.notifier);
    _certUrl = _serverUrlController.text;
    _serverUrlController.addListener(_onServerUrlChanged);
    _loadVersion();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = _preview;
    if (p == null || _previewApplied) return;
    _previewApplied = true;
    final l = _l;
    if (p.wrongPassword) _passwordError = l.setupUiWrongPassword;
    if (p.page == SetupPage.code) {
      _code = _CodeRequest(
        kind: VerificationCodeKind.totp,
        title: l.setupUiCodeTitle,
        message: l.setupUiCodeFromApp,
        showRemember: true,
        initialCode: p.code,
        onSubmit: (_, __) async => CodeRejected(l.errorInvalidTwoFactorCode),
      );
    }
  }

  Future<void> _loadVersion() async {
    final preset = _preview?.version;
    if (preset != null) {
      _appVersion = preset;
      return;
    }
    // Store screenshots stay valid across releases: no version line.
    if (storeScreenshotBuild) return;
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => _appVersion = '${info.version} (${info.buildNumber})');
      }
    } catch (_) {
      // Version is a nicety — never block the setup screen on it.
    }
  }

  /// Tap the version 5× (within 2 s between taps) to drop into demo mode.
  void _onVersionTap() {
    // Not while a sign-in is under way (its keys are in memory): the
    // spread's steps page shows the version on every step.
    if (_isLoading ||
        _bioBusy ||
        _page == SetupPage.twoStepMethod ||
        _page == SetupPage.code ||
        _page == SetupPage.biometric) {
      return;
    }
    final now = DateTime.now();
    if (_lastDemoTap == null ||
        now.difference(_lastDemoTap!) > DsSetupSize.demoTapWindow) {
      _demoTapCount = 0;
    }
    _lastDemoTap = now;
    _demoTapCount++;
    if (_demoTapCount >= 3 && _demoTapCount < 5) {
      HapticFeedback.selectionClick(); // subtle "keep going" feedback
    }
    if (_demoTapCount >= 5) {
      _demoTapCount = 0;
      _activateDemo();
    }
  }

  void _activateDemo() {
    HapticFeedback.mediumImpact();
    // Stops and forgets everything real (storage untouched), then the App
    // moves the whole UI into the demo's own provider container — which
    // starts unlocked on fixtures and shows the "demo mode" notice (F7).
    ref.read(sessionProvider.notifier).enterRuntimeDemo();
  }

  void _onServerUrlChanged() {
    if (_certHighlight) setState(() => _certHighlight = false);
    _certUrlDebounce?.cancel();
    _certUrlDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && _certUrl != _serverUrlController.text) {
        setState(() => _certUrl = _serverUrlController.text);
      }
    });
  }

  @override
  void dispose() {
    // A flow waiting for a step's answer ends (it checks `mounted`).
    _answerMethod(null);
    _answerCode(
        const VerificationDialogResult(VerificationDialogOutcome.cancelled));
    // Leaving Setup before the Touch ID step stored the keys: keep nothing.
    // (After a commit the session is signed in and nothing is prepared.)
    if (!_offline && _session.hasPreparedSetup) _session.discardSetup();
    _certUrlDebounce?.cancel();
    _serverUrlController.removeListener(_onServerUrlChanged);
    _serverUrlController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _urlFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// The server URL for the selected region.
  String get _serverUrl => switch (_region) {
        ServerRegion.us => ServerEnvironment.us.baseUrl,
        ServerRegion.eu => ServerEnvironment.eu.baseUrl,
        ServerRegion.selfHosted => _serverUrlController.text.trim(),
      };

  /// "vault.example.com" (with a port when there is one), or null while
  /// the URL is not valid.
  String? get _host {
    try {
      final uri = Uri.parse(ServerEnvironment.normalizeBaseUrl(_serverUrl));
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    } on FormatException {
      return null;
    }
  }

  // ── Navigation between steps ──

  void _go(SetupPage page, {bool keepError = false}) {
    if (!mounted) return;
    setState(() {
      _show(page);
      if (!keepError) {
        _formError = null;
        _formErrorIsCert = false;
      }
    });
  }

  bool get _canGoBack =>
      _page != SetupPage.welcome && !_isLoading && !_codeBusy && !_bioBusy;

  void _back() {
    if (!_canGoBack) return;
    FocusManager.instance.primaryFocus?.unfocus();
    switch (_page) {
      case SetupPage.welcome:
        return;
      case SetupPage.server:
        _go(SetupPage.welcome);
      case SetupPage.certificate:
        _go(SetupPage.server);
      case SetupPage.account:
        _go(SetupPage.server);
      case SetupPage.twoStepMethod:
        final pick = _methodPick;
        if (pick == null || pick.isCompleted) {
          _go(SetupPage.account); // a preview: no sign-in is waiting
        } else {
          _answerMethod(null);
        }
      case SetupPage.biometric:
        // The sign-in is dropped: the account step again, nothing stored.
        _discardSetup();
        setState(() => _bioError = null);
        _go(SetupPage.account);
      case SetupPage.code:
        final done = _codeDone;
        if (done == null || done.isCompleted) {
          _go(_methodShown ? SetupPage.twoStepMethod : SetupPage.account);
          return;
        }
        // Back to the method list when there was one, else to the account.
        _answerCode(VerificationDialogResult(
            _methodShown && (_code?.offerAnotherMethod ?? false)
                ? VerificationDialogOutcome.anotherMethod
                : VerificationDialogOutcome.cancelled));
    }
  }

  void _answerMethod(int? id) {
    final pick = _methodPick;
    if (pick != null && !pick.isCompleted) pick.complete(id);
  }

  void _answerCode(VerificationDialogResult result) {
    final done = _codeDone;
    if (done != null && !done.isCompleted) done.complete(result);
  }

  Future<int?> _pickMethod(List<int> choices, String? obscuredEmail) {
    final pick = Completer<int?>();
    setState(() {
      _methodChoices = choices;
      _obscuredEmail = obscuredEmail;
      _methodPick = pick;
      _methodShown = true;
      _show(SetupPage.twoStepMethod);
      _formError = null;
    });
    return pick.future;
  }

  Future<VerificationDialogResult> _askCode(_CodeRequest request) {
    final done = Completer<VerificationDialogResult>();
    setState(() {
      _code = request;
      _codeDone = done;
      _codeSession++;
      _codeBusy = false;
      _pageSerial++; // a new code session is a new page
      _show(SetupPage.code);
      _formError = null;
    });
    return done.future;
  }

  /// Brings a field with an error into view (it may sit above the keyboard
  /// or under the pinned primary).
  void _reveal(FocusNode node) {
    final target = node.context;
    if (target == null) return;
    unawaited(Scrollable.ensureVisible(
      target,
      alignment: 0.2,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : DsMotion.push,
      curve: Curves.easeOutCubic,
    ));
  }

  /// The half of the unfolded Duo that holds the form (R8: dialogs open in
  /// one half).
  Offset? get _anchor {
    final g = FrameGeometry.fromContext(context);
    return switch (g.frame) {
      UiFrame.spread => g.right?.center,
      UiFrame.stand || UiFrame.desk => g.left?.center,
      UiFrame.phone || UiFrame.cover => null,
    };
  }

  // ── Server step ──

  String? _validateUrl(String raw) {
    final l = _l;
    final value = raw.trim();
    if (value.isEmpty || value == 'https://' || value == 'http://') {
      return l.serverUrlRequired;
    }
    try {
      ServerEnvironment.normalizeBaseUrl(value);
    } on FormatException {
      return l.serverUrlInvalid;
    }
    return null;
  }

  Future<void> _continueFromServer() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_region == ServerRegion.selfHosted) {
      final error = _validateUrl(_serverUrlController.text);
      if (error != null) {
        setState(() => _urlError = error);
        _reveal(_urlFocus);
        return;
      }
      if (!await _confirmPlainHttp()) return;
    }
    if (!mounted) return;
    setState(() => _certUrl = _serverUrlController.text);
    _go(SetupPage.account);
  }

  /// `http://` to anything but this device sends the master-password hash,
  /// tokens and approvals in the clear: go on only after a warning with no
  /// default (§5.19).
  Future<bool> _confirmPlainHttp() async {
    if (_region != ServerRegion.selfHosted) return true;
    try {
      if (!ServerEnvironment.isPlaintextRemote(_serverUrl)) return true;
    } on FormatException {
      return true; // the validator already reported it
    }
    final l = _l;
    final proceed = await showDsAlert(
      context,
      title: l.setupUiHttpTitle,
      message: l.plainHttpMessage,
      cancelLabel: l.cancel,
      actionLabel: l.setupUiUseAnyway,
      destructive: true,
      cancelIdentifier: 'btn_plain_http_cancel',
      actionIdentifier: 'btn_plain_http_continue',
      anchorPoint: _anchor,
    );
    return proceed && mounted;
  }

  // ── Account step and the login flow ──

  bool _validateAccount() {
    final l = _l;
    final email = _emailController.text.trim();
    final emailError = email.isEmpty
        ? l.emailRequired
        : (!email.contains('@') ? l.emailInvalid : null);
    final passwordError =
        _passwordController.text.isEmpty ? l.masterPasswordRequired : null;
    setState(() {
      _emailError = emailError;
      _passwordError = passwordError;
      _formError = null;
    });
    if (emailError != null) {
      _reveal(_emailFocus);
    } else if (passwordError != null) {
      _reveal(_passwordFocus);
    }
    return emailError == null && passwordError == null;
  }

  Future<void> _signIn() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_isLoading) return;
    if (!_validateAccount()) return;
    // Screenshot builds (DEMO_MODE=setup/totp) and previews show this
    // screen with the real providers: never reach a server or the keychain
    // from there.
    if (_offline) return;
    // Biometrics guard the stored keys: checked before any server contact.
    if (!await _ensureBiometrics()) return;
    if (!mounted) return;
    await _attemptLogin(_LoginAttempt(
      serverUrl: _serverUrl,
      email: _emailController.text.trim(),
      password: _passwordController.text,
    ));
  }

  /// The app stores the keys behind biometrics: refuse to set up without.
  Future<bool> _ensureBiometrics() async {
    final biometric = ref.read(biometricServiceProvider);
    while (mounted) {
      final available = await biometric.isAvailable();
      if (available) return true;
      if (!mounted) return false;
      final l = _l;
      final retry = await showDsAlert(
        context,
        title: l.biometricRequiredTitle,
        message: l.biometricRequiredMessage,
        cancelLabel: l.cancel,
        actionLabel: l.biometricRetry,
        cancelIdentifier: 'btn_biometric_cancel',
        actionIdentifier: 'btn_biometric_retry',
        anchorPoint: _anchor,
      );
      if (!retry) return false;
    }
    return false;
  }

  void _setLoading(bool loading, {String? status}) {
    if (!mounted) return;
    setState(() {
      _isLoading = loading;
      _statusMessage = status;
      if (!loading) _step = null;
    });
  }

  /// One password grant with [attempt]. Success leaves the sign-in waiting
  /// in memory for the Touch ID step. Throws the typed server errors.
  Future<void> _runSetup(_LoginAttempt attempt) async {
    await _session.prepareSetup(
      serverUrl: attempt.serverUrl,
      email: attempt.email,
      masterPassword: attempt.password,
      onStep: (step) {
        if (mounted) setState(() => _step = step);
      },
      twoFactorToken: attempt.twoFactorToken,
      twoFactorProvider: attempt.twoFactorProvider,
      rememberTwoFactor: attempt.rememberTwoFactor,
      newDeviceOtp: attempt.newDeviceOtp,
    );
  }

  bool get _prepared => _session.hasPreparedSetup;

  Future<void> _attemptLogin(_LoginAttempt attempt) async {
    _setLoading(true);
    _methodShown = false;
    try {
      await _runSetup(attempt);
      _setLoading(false);
    } on TwoFactorRequiredException catch (e) {
      _setLoading(false);
      await _twoFactorFlow(e, attempt);
    } on NewDeviceVerificationRequiredException {
      _setLoading(false);
      await _newDeviceFlow(attempt);
    } catch (e) {
      _setLoading(false);
      _discardSetup();
      _showLoginError(e);
      return;
    }
    if (!mounted) return;
    if (_prepared) {
      // The server took it (directly or after a code step): step 4.
      setState(() => _bioError = null);
      _go(SetupPage.biometric);
    } else if (_page == SetupPage.twoStepMethod || _page == SetupPage.code) {
      _go(SetupPage.account, keepError: true);
    }
  }

  /// Drops the sign-in under way: cached login keys and a prepared (not
  /// yet stored) session.
  void _discardSetup() {
    if (!mounted) return;
    _session.discardSetup();
  }

  // ── Step 4: Touch ID ──

  /// Asks for Touch ID (Face ID, fingerprint) and, once it succeeds, stores
  /// the prepared sign-in: the keys, the session, the "remember" token. The
  /// App then replaces Setup with Requests. Cancel or failure stores
  /// nothing and keeps the step with a line saying so.
  Future<void> _turnOnBiometrics() async {
    if (_bioBusy || _offline) return;
    final notifier = _session;
    if (!notifier.hasPreparedSetup) {
      _go(SetupPage.account);
      return;
    }
    final l = _l;
    final kind = ref.read(biometricKindProvider);
    final biometric = ref.read(biometricServiceProvider);
    setState(() {
      _bioBusy = true;
      _bioError = null;
    });
    String? problem;
    try {
      final confirmed = await biometric.authenticate(
        reason: l.biometricReason,
        alerts: BiometricAlerts(lockedOut: l.biometricLockedOutAlert, ok: l.ok),
      );
      if (!confirmed) problem = l.setupUiBioNotConfirmed(kind.labelStart(l));
    } catch (_) {
      problem = await _biometricProblem(biometric, l, kind);
    }
    if (!mounted) return; // leaving Setup discarded it
    if (problem != null || !notifier.hasPreparedSetup) {
      Haptics.error();
      setState(() {
        _bioBusy = false;
        _bioError = problem ?? l.setupUiBioNotConfirmed(kind.labelStart(l));
      });
      if (!notifier.hasPreparedSetup) _go(SetupPage.account);
      return;
    }
    try {
      await notifier.commitSetup(onStep: (step) {
        if (mounted) setState(() => _step = step);
      });
      // Signed in: the App replaces this screen. Until then nothing here
      // may start anything else (_bioBusy stays on).
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _bioBusy = false;
        _step = null;
      });
      _showLoginError(e);
    }
  }

  /// Why the biometric check failed with an error, read the way the
  /// Approve check reads it: locked after too many tries (the passcode
  /// still works), not set up at all, or just not confirmed.
  Future<String> _biometricProblem(BiometricService biometric,
      AppLocalizations l, BiometricKind kind) async {
    final method = kind.labelStart(l);
    try {
      if (await biometric.isAvailable()) {
        return l.setupUiBioNotConfirmed(method);
      }
      return await biometric.isDeviceSupported()
          ? l.setupUiBioLockedOut(method)
          : l.setupUiBioUnavailable(method);
    } catch (_) {
      return l.setupUiBioUnavailable(method);
    }
  }

  void _noteCertificateError(Object e) {
    if (isClientCertificateError(e) &&
        _region == ServerRegion.selfHosted &&
        mounted) {
      setState(() => _certHighlight = true);
    }
  }

  /// Wrong credentials go under the password field; everything else
  /// (network, server, KDF) is a line under the form.
  void _showLoginError(Object e) {
    if (!mounted) return;
    _noteCertificateError(e);
    final l = _l;
    setState(() {
      if (e is InvalidCredentialsException) {
        _passwordError = l.setupUiWrongPassword;
        _formError = null;
        _formErrorIsCert = false;
      } else {
        _formError = formatError(e, l);
        _formErrorIsCert =
            isClientCertificateError(e) && _region == ServerRegion.selfHosted;
      }
    });
    _go(SetupPage.account, keepError: true);
  }

  /// Submits a code from the 2FA / new-device step. Wrong codes stay on the
  /// step (A3/A4); a different server demand ends it.
  Future<CodeSubmitResult> _submitCode(
    _LoginAttempt attempt, {
    required bool newDevice,
  }) async {
    final l = _l;
    try {
      await _runSetup(attempt);
      return const CodeAccepted();
    } on InvalidTwoFactorCodeException catch (e) {
      return CodeRejected(formatError(e, l));
    } on InvalidNewDeviceOtpException catch (e) {
      return CodeRejected(formatError(e, l));
    } on NewDeviceVerificationRequiredException catch (e) {
      if (newDevice) return CodeRejected(formatError(e, l));
      return CodeFlowChanged(e);
    } on TwoFactorRequiredException catch (e) {
      // After a 2FA code this means the code/provider was not accepted.
      if (!newDevice) {
        final m = e.serverMessage;
        return CodeRejected(
            m == null || m.toLowerCase() == 'two factor required.'
                ? l.errorInvalidTwoFactorCode
                : m);
      }
      return CodeFlowChanged(e);
    } catch (e) {
      _noteCertificateError(e);
      return CodeRejected(formatError(e, l));
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  /// POST send-email-login (F12): null on success, else the error text.
  Future<String?> _sendEmailCode(_LoginAttempt attempt) async {
    final l = _l;
    try {
      await ref.read(sessionProvider.notifier).sendEmailLoginCode(
            serverUrl: attempt.serverUrl,
            email: attempt.email,
            masterPassword: attempt.password,
          );
      return null;
    } catch (e) {
      return formatError(e, l);
    }
  }

  Future<String?> _resendNewDeviceOtp(_LoginAttempt attempt) async {
    final l = _l;
    try {
      await ref.read(sessionProvider.notifier).resendNewDeviceOtp(
            serverUrl: attempt.serverUrl,
            email: attempt.email,
            masterPassword: attempt.password,
          );
      return null;
    } catch (e) {
      return formatError(e, l);
    }
  }

  /// Method step → (e-mail: send code) → code step (F12, A4, A6).
  Future<void> _twoFactorFlow(
    TwoFactorRequiredException e,
    _LoginAttempt base,
  ) async {
    final choices = TwoFactorProvider.choices(e.availableProviders);
    int? provider = TwoFactorProvider.automaticChoice(choices);
    final email = e.obscuredEmail == null ? null : ltrIsolate(e.obscuredEmail!);
    while (true) {
      if (!mounted) return;
      provider ??= await _pickMethod(choices, e.obscuredEmail);
      if (!mounted) return;
      if (provider == null) {
        _discardSetup();
        return;
      }
      final chosen = provider;
      final l = _l;

      String? initialError;
      String? initialInfo;
      if (chosen == TwoFactorProvider.email) {
        _setLoading(true, status: l.sendingCode);
        initialError = await _sendEmailCode(base);
        _setLoading(false);
        if (!mounted) return;
        if (initialError == null) {
          initialInfo = email == null ? l.codeSent : l.codeSentTo(email);
        }
      }

      var last = base;
      final result = await _askCode(_CodeRequest(
        kind: switch (chosen) {
          TwoFactorProvider.email => VerificationCodeKind.email,
          TwoFactorProvider.yubiKey => VerificationCodeKind.yubiKey,
          TwoFactorProvider.recoveryCode => VerificationCodeKind.recoveryCode,
          _ => VerificationCodeKind.totp,
        },
        title: switch (chosen) {
          TwoFactorProvider.yubiKey ||
          TwoFactorProvider.recoveryCode =>
            twoFactorProviderName(chosen, l),
          _ => l.setupUiCodeTitle,
        },
        message: switch (chosen) {
          TwoFactorProvider.email => email == null
              ? l.twoFactorPromptEmail
              : l.twoFactorPromptEmailTo(email),
          TwoFactorProvider.yubiKey => l.twoFactorPromptYubiKey,
          TwoFactorProvider.recoveryCode => l.twoFactorPromptRecoveryCode,
          _ => l.setupUiCodeFromApp,
        },
        showRemember: chosen != TwoFactorProvider.recoveryCode,
        offerAnotherMethod: choices.length > 1,
        initialError: initialError,
        initialInfo: initialInfo,
        onResend: chosen == TwoFactorProvider.email
            ? () => _sendEmailCode(base)
            : null,
        onSubmit: (code, remember) {
          last = base.withTwoFactor(code, chosen, remember);
          return _submitCode(last, newDevice: false);
        },
      ));
      if (!mounted) return;
      switch (result.outcome) {
        case VerificationDialogOutcome.accepted:
          return;
        case VerificationDialogOutcome.cancelled:
          _discardSetup();
          return;
        case VerificationDialogOutcome.anotherMethod:
          provider = null;
        case VerificationDialogOutcome.flowChanged:
          final error = result.error;
          if (error is NewDeviceVerificationRequiredException) {
            await _newDeviceFlow(last);
          } else if (error != null) {
            _discardSetup();
            _showLoginError(error);
          }
          return;
      }
    }
  }

  /// bitwarden.com new-device verification (F6): the e-mailed code is sent
  /// back with the same device id; a wrong code keeps the step (A3).
  Future<void> _newDeviceFlow(_LoginAttempt base) async {
    if (!mounted) return;
    final l = _l;
    var last = base;
    final result = await _askCode(_CodeRequest(
      kind: VerificationCodeKind.newDeviceOtp,
      title: l.newDeviceTitle,
      message: l.newDevicePrompt,
      onResend: () => _resendNewDeviceOtp(base),
      onSubmit: (code, _) {
        last = base.withNewDeviceOtp(code);
        return _submitCode(last, newDevice: true);
      },
    ));
    if (!mounted) return;
    switch (result.outcome) {
      case VerificationDialogOutcome.accepted:
        return;
      case VerificationDialogOutcome.cancelled:
      case VerificationDialogOutcome.anotherMethod:
        _discardSetup();
        return;
      case VerificationDialogOutcome.flowChanged:
        final error = result.error;
        if (error is TwoFactorRequiredException) {
          await _twoFactorFlow(error, last);
        } else if (error != null) {
          _discardSetup();
          _showLoginError(error);
        }
    }
  }

  String _progressLabel(AppLocalizations l) {
    final status = _statusMessage;
    if (status != null) return status;
    return switch (_step) {
      SetupStep.serverParameters => l.setupStepServerParameters,
      SetupStep.derivingKey => l.setupStepDerivingKey,
      SetupStep.authenticating => l.setupStepAuthenticating,
      SetupStep.decryptingKey => l.setupStepDecryptingKey,
      SetupStep.securingKeys => l.setupStepSecuringKeys,
      null => l.settingUp,
    };
  }

  // ── Language (Welcome, `globe`) ──

  /// The settings' language choices, stored the same way ([localeProvider],
  /// persisted by the App), so the form switches at once and the choice
  /// carries into the signed-in app.
  Future<void> _openLanguageMenu(BuildContext button) async {
    final l = _l;
    final options = appLanguageOptions(l);
    final current = ref.read(localeProvider);
    final chosen = await showDsMenu<int>(
      context,
      anchor: dsAnchorRect(button),
      items: [
        for (var i = 0; i < options.length; i++)
          DsMenuItem(
            options[i].label,
            i,
            checked: options[i].value == current,
            semanticsIdentifier:
                'lang_${options[i].value?.toLanguageTag() ?? 'system'}',
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    Haptics.selection();
    ref.read(localeProvider.notifier).state = options[chosen].value;
  }

  // ── UI ──

  SetupChrome _chrome(AppLocalizations l) {
    final kind = ref.watch(biometricKindProvider);
    final stage = switch (_page) {
      SetupPage.welcome => null,
      SetupPage.server || SetupPage.certificate => SetupStage.server,
      SetupPage.account => SetupStage.account,
      SetupPage.twoStepMethod || SetupPage.code => SetupStage.twoStep,
      SetupPage.biometric => SetupStage.biometric,
    };
    return SetupChrome(
      onBack: _page == SetupPage.welcome
          ? null
          : (_isLoading || _codeBusy || _bioBusy ? null : _back),
      onLanguage: _page == SetupPage.welcome ? _openLanguageMenu : null,
      progress: SetupProgress(
        current: stage,
        biometricLabel: kind.labelStart(l),
        serverHost: _host,
      ),
      version: _appVersion,
      onVersionTap: _onVersionTap,
    );
  }

  /// [build] with the surface the field lands on (`control` on page).
  Widget _onSurface(Widget Function(bool onPage) build) =>
      Builder(builder: (context) => build(SetupSurface.onPageOf(context)));

  Widget _welcome(AppLocalizations l, SetupChrome chrome) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final notice = ref.watch(sessionEndNoticeProvider);
    final kind = ref.watch(biometricKindProvider);
    Widget fact(SignalKind tile, AppGlyph glyph, String text) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSetupSize.factRow),
          child: Row(children: [
            ExcludeSemantics(
              child: SignalTile(tile, size: DsSetupSize.factTile, glyph: glyph),
            ),
            const SizedBox(width: DsSize.s12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(text, style: ds.text.body.copyWith(color: c.label)),
              ),
            ),
          ]),
        );
    return SetupFrame(
      chrome: chrome,
      showVersion: true,
      lead: [
        if (notice != null) ...[
          Semantics(
            identifier: 'text_session_notice',
            container: true,
            child: DsBanner(
              kind: BannerKind.info,
              text: switch (notice) {
                SessionEndNotice.sessionEnded => l.sessionEndedOnServer,
                SessionEndNotice.signedOutByServer => l.signedOutByServer,
              },
            ),
          ),
          const SizedBox(height: DsSize.s8),
        ],
        const SizedBox(height: DsSize.s16),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppMark(size: DsSetupSize.markWelcome),
        ),
        const SizedBox(height: DsSize.s16),
        Semantics(
          header: true,
          child:
              Text(l.appTitle, style: ds.text.title1.copyWith(color: c.label)),
        ),
        const SizedBox(height: DsSize.s8),
        Text(l.setupUiWelcomeBody,
            style: ds.text.body.copyWith(color: c.label2)),
        const SizedBox(height: DsSize.s24),
        fact(SignalKind.neutral, AppGlyph.shieldCheck, l.setupUiFactPrivate),
        fact(SignalKind.neutral, kind.glyph,
            l.setupUiFactBiometric(kind.label(l))),
        fact(SignalKind.caution, AppGlyph.triangleExclamation,
            l.setupUiFactRisky),
      ],
      body: const [],
      primary: DsButton.primary(
        label: l.setupUiContinue,
        onPressed: () => _go(SetupPage.server),
        semanticsIdentifier: 'btn_continue',
      ),
    );
  }

  /// "Encrypted connection (HTTPS)" or the caution "Not encrypted (HTTP)"
  /// under the server choice (B18).
  Widget _encryptionLine(AppLocalizations l) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _serverUrlController,
      builder: (context, _, __) {
        String? normalized;
        try {
          normalized = ServerEnvironment.normalizeBaseUrl(_serverUrl);
        } on FormatException {
          normalized = null;
        }
        if (normalized == null) return const SizedBox.shrink();
        final https = normalized.startsWith('https://');
        final inset = setupInset(context);
        return Padding(
          padding: EdgeInsetsDirectional.only(
              start: inset, end: inset, top: DsSize.s8),
          child: https
              ? SetupLine(
                  text: l.setupUiHttps,
                  glyph: AppGlyph.shieldCheck,
                  color: c.label2,
                  identifier: 'text_server_encryption',
                )
              : SetupLine(
                  text: l.setupUiHttp,
                  glyph: AppGlyph.triangleExclamation,
                  color: c.caution,
                  textColor: c.label,
                  identifier: 'text_server_encryption',
                ),
        );
      },
    );
  }

  bool get _showCertificate =>
      _region == ServerRegion.selfHosted &&
      // Not in demo builds: importing would write the real keychain.
      (!demoActive || _preview?.certificate != null);

  Widget _server(AppLocalizations l, SetupChrome chrome) {
    final selfHosted = _region == ServerRegion.selfHosted;
    // Between sections: 24 (B18); 16 on the Duo cover, whose page is
    // shorter (B38: box ends 268, "SERVER URL" at 284).
    final section = FrameGeometry.fromContext(context).frame == UiFrame.cover
        ? DsSize.s16
        : DsSize.s24;
    return SetupFrame(
      chrome: chrome,
      stepLabel: l.setupUiStepOf(1, 4),
      title: l.setupUiServerTitle,
      subtitle: l.setupUiServerBody,
      body: [
        ServerSelector(
          region: _region,
          enabled: !_isLoading,
          onChanged: (r) => setState(() {
            _region = r;
            _certHighlight = false;
            _urlError = null;
          }),
        ),
        if (selfHosted) ...[
          SizedBox(height: section),
          SetupHeader(l.serverUrlLabel),
          _onSurface((onPage) => DsField(
                controller: _serverUrlController,
                focusNode: _urlFocus,
                onPage: onPage,
                text: DsFieldText.data,
                // An address reads left to right in every language (in
                // Arabic "https://" came out as "//:https").
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.url],
                textInputAction: TextInputAction.done,
                placeholder: l.serverUrlHint,
                error: _urlError,
                enabled: !_isLoading,
                onChanged: (_) {
                  if (_urlError != null) setState(() => _urlError = null);
                },
                onSubmitted: (_) {
                  setState(() => _certUrl = _serverUrlController.text);
                  _continueFromServer();
                },
                semanticLabel: l.serverUrlLabel,
                semanticsIdentifier: 'input_server_url',
              )),
        ],
        _encryptionLine(l),
        if (_showCertificate) ...[
          SizedBox(height: section),
          SetupHeader(l.setupUiCertHeader),
          ClientCertificateSection(
            serverUrl: _certUrl,
            enabled: !_isLoading,
            highlight: _certHighlight,
            fixedInfo: _preview?.certificate,
            onOpen: () {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _certUrl = _serverUrlController.text);
              _go(SetupPage.certificate);
            },
            onChanged: () => setState(() => _certHighlight = false),
          ),
          SetupFooter(l.setupUiCertFooter),
        ],
      ],
      primary: DsButton.primary(
        label: l.setupUiContinue,
        onPressed: _isLoading ? null : _continueFromServer,
        semanticsIdentifier: 'btn_continue',
      ),
    );
  }

  Widget _certificate(AppLocalizations l, SetupChrome chrome) => SetupFrame(
        chrome: chrome,
        pageTitle: l.setClientCert,
        body: [
          SetupHeader(l.setupUiCertStatus),
          ClientCertificateSection(
            serverUrl: _certUrl,
            enabled: !_isLoading,
            highlight: _certHighlight,
            fixedInfo: _preview?.certificate,
            onChanged: () => setState(() => _certHighlight = false),
          ),
        ],
      );

  Widget _account(AppLocalizations l, SetupChrome chrome) {
    final host = _host;
    final formError = _formError;
    return SetupFrame(
      chrome: chrome,
      stepLabel: l.setupUiStepOf(2, 4),
      title: l.setupUiSignInTitle,
      subtitle: host == null ? null : l.setupUiSignInTo(ltrIsolate(host)),
      body: [
        SetupHeader(l.emailLabel),
        _onSurface((onPage) => DsField(
              controller: _emailController,
              focusNode: _emailFocus,
              onPage: onPage,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [
                AutofillHints.email,
                AutofillHints.username
              ],
              textInputAction: TextInputAction.next,
              error: _emailError,
              enabled: !_isLoading,
              onChanged: (_) {
                if (_emailError != null || _formError != null) {
                  setState(() {
                    _emailError = null;
                    _formError = null;
                  });
                }
              },
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              semanticLabel: l.emailLabel,
              semanticsIdentifier: 'input_email',
            )),
        const SizedBox(height: DsSize.s16),
        SetupHeader(l.masterPasswordLabel),
        _onSurface((onPage) => DsSecureField(
              controller: _passwordController,
              focusNode: _passwordFocus,
              onPage: onPage,
              error: _passwordError,
              enabled: !_isLoading,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_passwordError != null || _formError != null) {
                  setState(() {
                    _passwordError = null;
                    _formError = null;
                  });
                }
              },
              onSubmitted: (_) => _signIn(),
              showLabel: l.setupUiShowPassword,
              hideLabel: l.setupUiHidePassword,
              semanticLabel: l.masterPasswordLabel,
              semanticsIdentifier: 'input_master_password',
            )),
        if (formError != null) ...[
          const SizedBox(height: DsSize.s16),
          Padding(
            padding:
                const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s4),
            child: SetupLine.error(context, formError,
                identifier: 'text_setup_error'),
          ),
          if (_formErrorIsCert && _showCertificate)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DsButton.text(
                label: l.setupUiCertImport,
                onPressed: () => _go(SetupPage.certificate),
                semanticsIdentifier: 'btn_setup_open_cert',
              ),
            ),
        ],
      ],
      status: _isLoading ? SetupProgressLine(text: _progressLabel(l)) : null,
      primary: DsButton.primary(
        label: l.setupUiSignIn,
        busy: _isLoading,
        busyLabel: l.setupUiSigningIn,
        onPressed: _signIn,
        semanticsIdentifier: 'btn_submit_setup',
      ),
    );
  }

  Widget _codeStep(AppLocalizations l, SetupChrome chrome) {
    final request = _code;
    if (request == null) return _account(l, chrome);
    return VerificationCodeStep(
      key: ValueKey('code_$_codeSession'),
      chrome: chrome,
      stepLabel: twoFactorStepLabel(l),
      kind: request.kind,
      title: request.title,
      message: request.message,
      onSubmit: request.onSubmit,
      onResend: request.onResend,
      showRemember: request.showRemember,
      offerAnotherMethod: request.offerAnotherMethod,
      initialError: request.initialError,
      initialInfo: request.initialInfo,
      initialCode: request.initialCode,
      progress: _step == null ? null : _progressLabel(l),
      onBusy: (busy) => _codeBusy = busy,
      onDone: _answerCode,
    );
  }

  /// Step 4 (§8.3): "Touch ID" (Face ID / Fingerprint), what it guards, and
  /// the one primary that asks for it. After a cancelled or failed check
  /// the line under the text says so and the primary reads "Try again".
  Widget _biometricStep(AppLocalizations l, SetupChrome chrome) {
    final kind = ref.watch(biometricKindProvider);
    final error = _bioError;
    final committing = _step == SetupStep.securingKeys;
    return SetupFrame(
      chrome: chrome,
      stepLabel: l.setupUiStepOf(4, 4),
      title: kind.labelStart(l),
      // "Touch ID" / "Face ID" never break inside the sentence.
      subtitle: l.setupUiBioBody(kind.label(l).replaceAll(' ', '\u00A0')),
      body: [
        if (error != null)
          Padding(
            padding:
                const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s4),
            child:
                SetupLine.error(context, error, identifier: 'text_setup_error'),
          ),
      ],
      status: committing ? SetupProgressLine(text: _progressLabel(l)) : null,
      primary: DsButton.primary(
        label: error == null
            ? l.setupUiBioTurnOn(kind.label(l))
            : l.setupUiTryAgain,
        // No glyph: the label names the method, and the spread's 200 pt
        // primary keeps it on one line.
        busy: _bioBusy,
        // While the keys are stored, the line above says so.
        busyLabel: l.setupUiBioPending(kind.labelStart(l)),
        onPressed: _turnOnBiometrics,
        semanticsIdentifier: 'btn_setup_biometric',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final chrome = _chrome(l);
    final view = switch (_page) {
      SetupPage.welcome => _welcome(l, chrome),
      SetupPage.server => _server(l, chrome),
      SetupPage.certificate => _certificate(l, chrome),
      SetupPage.account => _account(l, chrome),
      SetupPage.twoStepMethod => TwoFactorMethodStep(
          chrome: chrome,
          stepLabel: twoFactorStepLabel(l),
          choices: _methodChoices,
          obscuredEmail: _obscuredEmail,
          busy: _isLoading ? _progressLabel(l) : null,
          onPick: (id) => _answerMethod(id),
        ),
      SetupPage.code => _codeStep(l, chrome),
      SetupPage.biometric => _biometricStep(l, chrome),
    };
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return PopScope(
      canPop: _page == SetupPage.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnimatedSwitcher(
        duration: reduce ? DsMotion.reducedFade : DsMotion.paneSwap,
        child: KeyedSubtree(
          key: ValueKey(_pageSerial),
          child: view,
        ),
      ),
    );
  }
}
