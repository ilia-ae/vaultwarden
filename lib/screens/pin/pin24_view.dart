import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../demo_runtime.dart';
import '../../l10n/app_localizations.dart';
import '../../pin_tools/bip39.dart';
import '../../pin_tools/ledger_pin24.dart' show kPasswordMaxSize, kPinMask;
import '../../services/privacy_service.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/kit/controls.dart';
import '../../ui/kit/rows.dart' hide ltrIsolate;
import '../../ui/kit/signal.dart' show BannerKind;
import '../../ui/pin/pin_kit.dart';
import 'nickname_backup.dart';
import 'nickname_backup_picker.dart';
import 'pin24_engine.dart';
import 'pin24_import_sheet.dart';
import 'pin24_learn.dart';
import 'pin24_parts.dart';
import 'pin24_selftest_hook.dart';
import 'pin24_word_cells.dart';
import 'pin_prefs.dart';
import 'pin_session.dart';
import 'pin_widgets.dart';

export 'pin24_import_sheet.dart' show pin24ChooserMaxHeight;

/// Derivation waits this long after the last edit.
const _debounceDelay = Duration(milliseconds: 250);

/// Copied results leave the clipboard after this long.
const _copyTtl = Duration(seconds: 60);

/// Ledger PIN 24: recovery-only reimplementation of the Ledger Passwords app
/// (BIP39 seed + nickname → the PIN or password the device would type).
///
/// The page (DESIGN.md §9 B13) is one [PinToolLayout]: the "Recovery only"
/// banner, the result plate (hidden by default, Show / Copy), 1 · Seed
/// phrase (long secure field, word cells, passphrase), 2 · Service (the
/// nickname, "From backup"), 3 · Mode (PIN · Password, length, full
/// password or the five charsets), the wipe rows and LEARN.
///
/// Secrets live only in this widget's state and in the section's
/// [PinSeedCache]; they are cleared on every [PinSession] wipe and when the
/// widget goes away. Derivation runs through [pinComputeRunnerProvider]
/// (`Isolate.run`) 250 ms after the last edit.
class Pin24View extends ConsumerStatefulWidget {
  const Pin24View({super.key});

  @override
  ConsumerState<Pin24View> createState() => _Pin24ViewState();
}

/// Output of the last successful derivation (strings cannot be zeroed; the
/// references are dropped on every edit and wipe).
class _Pin24Output {
  const _Pin24Output({
    required this.mode,
    required this.nickname,
    required this.length,
    required this.charsets,
    this.rawMask,
    this.pin,
    this.fullPassword,
    this.digitsInOutput = 0,
    this.paddedZeros = 0,
    this.password,
    this.errorCode,
  });

  final Pin24Mode mode;
  final String nickname;
  final int length;
  final Set<Pin24Charset> charsets;

  /// Password mode with a backup entry's mask the toggles cannot show.
  final int? rawMask;
  final String? pin;
  final String? fullPassword;
  final int digitsInOutput;
  final int paddedZeros;
  final String? password;
  final String? errorCode;

  /// What the plate shows and copies: the PIN or the password.
  String? get value => mode == Pin24Mode.pin ? pin : password;
}

class _Pin24ViewState extends ConsumerState<Pin24View> {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final PinSession _session;
  late final PrivacyService _privacy;
  late final PinComputeRunner _runner;
  late final PinPrefs _prefs;
  VoidCallback? _unregisterProbe;

  final _seedCtrl = TextEditingController();
  final _ppCtrl = TextEditingController();
  final _nickCtrl = TextEditingController();

  String _lastSeedText = '';
  String _lastPpText = '';
  SeedTextAnalysis _analysis = analyzeSeedText('');

  late bool _acknowledged;
  late Pin24Mode _mode;
  late int _length;
  late Set<Pin24Charset> _charsets;

  /// A backup entry's charset mask that the five toggles cannot express
  /// (e.g. `MINUS` alone): Password mode derives with exactly this mask
  /// until the user goes back to the toggles or changes the mode.
  int? _rawMask;

  /// Nickname-list import (the list itself lives in the session).
  bool _importing = false;
  NicknameBackupError? _importError;

  /// Fires whenever the import sheet may show something new.
  final _importChanges = ValueNotifier<int>(0);

  /// The nickname last filled in from the list: while the field still holds
  /// exactly that, another entry may replace it without asking (nothing the
  /// user typed is lost).
  String? _nicknameFromList;

  // Reveal toggles (R11: one at a time, off on every visit and wipe).
  bool _showWords = false;
  bool _ppRevealed = false;
  bool _revealResult = false;
  bool _showFull = false;

  /// The plate's meta reads "Copied · clears in 60 s" until the copy
  /// expires (or the inputs change).
  bool _copied = false;
  Timer? _copiedTimer;

  /// Unpaired surrogates were dropped from the nickname.
  bool _nicknameSanitized = false;

  /// Bumped on every wipe: the fields are rebuilt with an empty undo
  /// history (seed and passphrase on every wipe, nickname on a full one).
  int _seedFieldGen = 0;
  int _nickFieldGen = 0;

  /// Opened from the YubiKey tool to enter the seed: show a way back.
  PinTool? _returnTo;
  final _seedFieldKey = GlobalKey();

  Timer? _debounce;

  /// Bumped by every edit and wipe; results of older runs are dropped.
  int _generation = 0;

  /// Bumped by every wipe; a seed derived before it is never cached.
  int _wipeEpoch = 0;
  bool _busy = false;
  _Pin24Output? _output;

  bool _checkRunning = false;
  String? _checkText;
  bool _checkOk = false;

  @override
  void initState() {
    super.initState();
    _sessionSub = ref.listenManual(pinSessionProvider, (_, __) {});
    _session = _sessionSub.read();
    _session.wipes.addListener(_onWipe);
    _unregisterProbe = _session.registerContentProbe(_hasContent);
    _privacy = ref.read(privacyServiceProvider);
    _runner = ref.read(pinComputeRunnerProvider);
    _prefs = ref.read(pinPrefsProvider).requireValue;
    _acknowledged = _prefs.pin24BannerAcknowledged;
    _mode = _prefs.pin24Mode;
    _length = _prefs.pin24Length;
    _charsets = _prefs.pin24Charsets;
    _session.seed.addListener(_onCachedSeedChanged);
    _returnTo = _session.returnTo;
    if (_returnTo != null) {
      // Sent here to enter the seed: bring the seed field into view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _seedFieldKey.currentContext;
        if (!mounted || target == null) return;
        unawaited(Scrollable.ensureVisible(
          target,
          alignment: 0.15,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : DsMotion.unfold,
          curve: DsPinMotion.spring,
        ));
      });
    }
    if (ref.read(pinDemoFillProvider)) _fillDemo();
    _session.touch();
  }

  /// Screenshot builds (`DEMO_PIN=fill`): the public 24-word test phrase
  /// and the demo nickname, as if typed, in PIN mode at 8 digits, as on B13
  /// (§7 "seed 24 words (hidden), nickname github, output hidden"): the PIN
  /// is derived but stays hidden until Show (R11). Not saved anywhere (the
  /// stored mode and length are not changed); a wipe clears them as usual.
  void _fillDemo() {
    _mode = Pin24Mode.pin;
    _length = clampPin24Length(kDemoPin24Length);
    _seedCtrl.text = kDemoPin24Seed;
    _lastSeedText = kDemoPin24Seed;
    _analysis = analyzeSeedText(kDemoPin24Seed);
    _nickCtrl.text = kDemoPin24Nickname;
    _inputsChanged();
  }

  void _onCachedSeedChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _copiedTimer?.cancel();
    _generation++;
    _wipeEpoch++;
    _session.wipes.removeListener(_onWipe);
    _session.seed.removeListener(_onCachedSeedChanged);
    _unregisterProbe?.call();
    _sessionSub.close();
    _output = null;
    _seedCtrl.clear();
    _ppCtrl.clear();
    _nickCtrl.clear();
    _seedCtrl.dispose();
    _ppCtrl.dispose();
    _nickCtrl.dispose();
    _importChanges.dispose();
    // Never let iOS/Android offer to save what was typed as a password.
    TextInput.finishAutofillContext(shouldSave: false);
    super.dispose();
  }

  bool _hasContent() =>
      _seedCtrl.text.isNotEmpty ||
      _ppCtrl.text.isNotEmpty ||
      _nickCtrl.text.isNotEmpty ||
      _output != null;

  /// A file picker sends the app to the background, and the background wipe
  /// is held off while a picker is open; so the import is offered only
  /// while there is no seed that would sit in memory meanwhile.
  bool get _canImport =>
      _seedCtrl.text.isEmpty && _ppCtrl.text.isEmpty && !_session.seed.hasSeed;

  // ── Wipes ──

  void _onWipe() {
    final event = _session.wipes.value;
    if (event == null || !mounted) return;
    _debounce?.cancel();
    _copiedTimer?.cancel();
    _generation++;
    _wipeEpoch++;
    _seedCtrl.clear();
    _ppCtrl.clear();
    _lastSeedText = '';
    _lastPpText = '';
    if (event.scope == PinWipeScope.all) _nickCtrl.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _seedFieldGen++;
      if (event.scope == PinWipeScope.all) {
        _nickFieldGen++;
        _nicknameSanitized = false;
        _returnTo = null;
        // The session dropped the nickname list; its settings go with it.
        _rawMask = null;
        _importError = null;
        _nicknameFromList = null;
      }
      _analysis = analyzeSeedText('');
      _showWords = false;
      _ppRevealed = false;
      _revealResult = false;
      _showFull = false;
      _copied = false;
      _busy = false;
      _output = null;
      _checkText = null;
    });
    _importChanges.value++;
  }

  Future<void> _confirmWipeAll() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    final confirmed = await confirmPinAction(
      context: context,
      session: _session,
      tone: PinDialogTone.destructive,
      title: l.pin24WipeAllTitle,
      body: l.pin24WipeAllBody,
      confirmLabel: l.pin24WipeEverything,
      confirmId: 'pin24_wipe_all_confirm',
      cancelId: 'pin24_wipe_all_cancel',
    );
    if (confirmed && mounted) {
      unawaited(HapticFeedback.mediumImpact());
      _session.wipe(reason: PinWipeReason.user);
    }
  }

  void _wipeSeed() {
    unawaited(HapticFeedback.mediumImpact());
    _session.wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
  }

  // ── Inputs ──

  void _onSeedChanged(String text) {
    _session.touch();
    if (text.length - _lastSeedText.length >= PinSecretField.pasteThreshold) {
      _session.markPasted();
    }
    final completed = autoAcceptSeedEdit(_lastSeedText, text);
    if (completed != null) {
      unawaited(HapticFeedback.selectionClick());
      _setSeedText(completed);
      return;
    }
    _lastSeedText = text;
    _analysis = analyzeSeedText(text);
    _inputsChanged();
  }

  /// Replaces the whole seed text (suggestion accepted, split, confirm).
  void _setSeedText(String text) {
    _seedCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _lastSeedText = text;
    _analysis = analyzeSeedText(text);
    _session.touch();
    _inputsChanged();
  }

  bool get _hadTrailingSeparator =>
      _analysis.hasText && !_analysis.endsInsideWord;

  void _acceptWord(int index, String word) {
    unawaited(HapticFeedback.selectionClick());
    _setSeedText(replaceSeedWord(
      _analysis.words,
      index,
      word,
      hadTrailingSeparator: _hadTrailingSeparator,
    ));
  }

  void _confirmPendingWord() {
    unawaited(HapticFeedback.selectionClick());
    _setSeedText('${_seedCtrl.text} ');
  }

  void _splitGluedWords() {
    unawaited(HapticFeedback.selectionClick());
    final words = <String>[];
    for (var i = 0; i < _analysis.words.length; i++) {
      words.addAll(_analysis.uniqueSplits[i] ?? [_analysis.words[i]]);
    }
    _setSeedText(words.join(' ') + (_hadTrailingSeparator ? ' ' : ''));
  }

  void _onPassphraseChanged(String text) {
    _session.touch();
    if (text.length - _lastPpText.length >= PinSecretField.pasteThreshold) {
      _session.markPasted();
    }
    _lastPpText = text;
    _inputsChanged();
  }

  void _onNicknameChanged(String nickname) {
    _session.touch();
    if (nickname.isEmpty) _nicknameSanitized = false;
    _inputsChanged();
  }

  void _onMenuPaste() {
    if (mounted) _session.markPasted();
  }

  void _toggle(void Function() change) {
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    setState(change);
  }

  void _backToReturnTool() {
    final to = _returnTo;
    if (to == null) return;
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    _session.returnTo = null;
    PinPlace.maybeOf(context)?.openTool(to, confirm: false);
  }

  void _setMode(Pin24Mode mode) {
    _session.touch();
    _rawMask = null;
    // Every switch to Password restores the device defaults, so separators
    // or specials switched on earlier never surprise the user.
    if (mode == Pin24Mode.password) {
      _charsets = {...kPin24DefaultCharsets};
      unawaited(_prefs.setPin24Charsets(_charsets));
    }
    _mode = mode;
    // Another kind of value: hidden again until asked for.
    _revealResult = false;
    unawaited(_prefs.setPin24Mode(mode));
    _inputsChanged();
  }

  void _setLength(int length) {
    _session.touch();
    _length = clampPin24Length(length);
    unawaited(_prefs.setPin24Length(_length));
    _inputsChanged();
  }

  Future<void> _pickLength() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    final chosen = await showPinPicker<int>(
      context: context,
      session: _session,
      title: l.pin24Length,
      selected: _length,
      choices: [
        for (var n = kPin24MinLength; n <= kPin24MaxLength; n++)
          PinChoice(n, l.pin24LengthDigits(n), identifier: 'pin24_len_$n'),
      ],
    );
    if (chosen != null && mounted && chosen != _length) _setLength(chosen);
  }

  void _toggleCharset(Pin24Charset charset) {
    _session.touch();
    _rawMask = null;
    final next = {..._charsets};
    if (!next.remove(charset)) next.add(charset);
    _charsets = next;
    unawaited(_prefs.setPin24Charsets(next));
    _inputsChanged();
  }

  Future<void> _acknowledge() async {
    unawaited(HapticFeedback.lightImpact());
    _session.touch();
    await _prefs.setPin24BannerAcknowledged();
    if (mounted) setState(() => _acknowledged = true);
  }

  // ── Nickname list (Ledger Passwords backup) ──

  Pin24ImportState _importState() => Pin24ImportState(
        backup: _session.nicknameBackup,
        canImport: _canImport,
        importing: _importing,
        error: _importError,
      );

  Future<void> _importFile() async {
    if (!_canImport || _importing) return;
    _session.touch();
    final pick = ref.read(nicknameBackupPickerProvider);
    setState(() {
      _importing = true;
      _importError = null;
    });
    _importChanges.value++;
    NicknameBackup? backup;
    NicknameBackupError? error;
    try {
      final bytes = await pick();
      if (bytes != null) backup = parseNicknameBackup(bytes);
    } on NicknameBackupException catch (e) {
      error = e.error;
    } catch (_) {
      // Picker or I/O failure: deliberately not logged (it names the file).
      error = NicknameBackupError.unreadable;
    }
    if (!mounted) return;
    _session.touch();
    setState(() {
      _importing = false;
      _importError = error;
      if (backup != null) _session.nicknameBackup = backup;
    });
    _importChanges.value++;
  }

  void _forgetList() {
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _session.nicknameBackup = null;
      _importError = null;
    });
    _importChanges.value++;
  }

  /// Short description of an entry's charsets: the toggle labels when the
  /// toggles can show the mask, else the exact sets.
  String _entryCharsets(AppLocalizations l, int mask) {
    final toggles = pin24CharsetsForMask(mask);
    if (toggles == null) return ledgerCharsetsLabel(mask);
    return [
      for (final c in Pin24Charset.values)
        if (toggles.contains(c)) _charsetLabel(l, c),
    ].join(' + ');
  }

  /// "From backup": the sheet imports the list (before the seed), shows it
  /// and returns the chosen entry.
  Future<void> _openImport() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    final entry = await showPin24ImportSheet(
      context: context,
      session: _session,
      changes: _importChanges,
      state: _importState,
      onImport: () => unawaited(_importFile()),
      onForget: _forgetList,
      charsetsOf: (mask) => _entryCharsets(l, mask),
    );
    final backup = _session.nicknameBackup;
    if (entry == null ||
        !mounted ||
        backup == null ||
        !backup.entries.contains(entry)) {
      return;
    }

    // Never overwrite what the user typed without asking.
    final typed = _nickCtrl.text;
    if (typed.isNotEmpty &&
        typed != entry.nickname &&
        typed != _nicknameFromList) {
      final replace = await confirmPinAction(
        context: context,
        session: _session,
        tone: PinDialogTone.sensitive,
        title: l.pin24ImportReplaceTitle,
        body: l.pin24ImportReplaceBody,
        confirmLabel: l.pin24ImportReplaceConfirm,
        confirmId: 'pin24_import_replace_confirm',
        cancelId: 'pin24_import_replace_cancel',
      );
      if (!replace ||
          !mounted ||
          _session.nicknameBackup != backup ||
          _nickCtrl.text != typed) {
        return;
      }
    }
    _applyEntry(entry);
  }

  /// Fills the nickname and sets the entry's charsets: PIN mode for the
  /// device's PIN mask (numbers + separators), otherwise Password mode with
  /// the matching toggles, or the raw mask when the toggles cannot show it.
  void _applyEntry(NicknameBackupEntry entry) {
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    if (_nickCtrl.text != entry.nickname) {
      _nickCtrl.value = TextEditingValue(
        text: entry.nickname,
        selection: TextSelection.collapsed(offset: entry.nickname.length),
      );
      _nicknameSanitized = false;
    }
    _nicknameFromList = entry.nickname;
    final toggles = pin24CharsetsForMask(entry.mask);
    final mode = entry.mask == kPinMask ? Pin24Mode.pin : Pin24Mode.password;
    if (mode != _mode) _revealResult = false;
    _mode = mode;
    if (mode == Pin24Mode.pin) {
      _rawMask = null;
    } else {
      _rawMask = toggles == null ? entry.mask : null;
      if (toggles != null) {
        _charsets = toggles;
        unawaited(_prefs.setPin24Charsets(toggles));
      }
    }
    unawaited(_prefs.setPin24Mode(_mode));
    _inputsChanged();
  }

  void _useToggles() {
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    _rawMask = null;
    _inputsChanged();
  }

  // ── Derivation ──

  /// Which gate blocks derivation (1: phrase, 2: nickname, 3: charsets), or
  /// 0 when none does. Checked in this order.
  int get _gate {
    if (!_analysis.validation.isValid) return 1;
    if (_nickCtrl.text.isEmpty) return 2;
    if (_mode == Pin24Mode.password && _rawMask == null && _charsets.isEmpty) {
      return 3;
    }
    return 0;
  }

  void _inputsChanged() {
    _debounce?.cancel();
    _copiedTimer?.cancel();
    _generation++;
    final gate = _gate;
    final ready = gate == 0;
    setState(() {
      _output = null;
      _busy = ready;
      _copied = false;
    });
    final generation = _generation;
    if (ready) {
      _debounce = Timer(_debounceDelay, () => _derive(generation));
    } else if (gate != 1) {
      // The phrase is valid but no nickname (or charset) yet: derive and
      // cache the seed now, so the YubiKey tool can use it at once.
      _debounce = Timer(_debounceDelay, () => _cacheSeed(generation));
    }
  }

  /// Whether [key] still describes the phrase and passphrase in the fields.
  bool _keyIsCurrent(Uint8List key) {
    if (!_analysis.validation.isValid) return false;
    final current =
        PinSeedCache.keyFor(_analysis.parsed.canonical, _ppCtrl.text);
    var diff = key.length ^ current.length;
    for (var i = 0; i < key.length && i < current.length; i++) {
      diff |= key[i] ^ current[i];
    }
    return diff == 0;
  }

  /// Derives the seed alone (no nickname needed) and caches it for the
  /// section, unless it is cached already.
  Future<void> _cacheSeed(int generation) async {
    if (!mounted || generation != _generation) return;
    if (!_analysis.validation.isValid) return;
    final epoch = _wipeEpoch;
    final wordCount = _analysis.words.length;
    final canonical = _analysis.parsed.canonical;
    final passphrase = _ppCtrl.text;
    final key = PinSeedCache.keyFor(canonical, passphrase);
    final cached = _session.seed.lookup(key);
    if (cached != null) {
      cached.fillRange(0, cached.length, 0);
      key.fillRange(0, key.length, 0);
      return;
    }
    Pin24Response response;
    try {
      response = await runPin24Seed(
        _runner,
        Pin24SeedRequest(canonicalPhrase: canonical, passphrase: passphrase),
      );
    } catch (_) {
      // Deliberately not logged or rethrown: the error could carry input.
      response = const Pin24Response(errorCode: pin24UnexpectedError);
    }
    final fresh = response.freshSeed;
    if (fresh != null && mounted && epoch == _wipeEpoch && _keyIsCurrent(key)) {
      _session.seed.store(key, fresh, wordCount: wordCount);
    } else {
      fresh?.fillRange(0, fresh.length, 0);
      key.fillRange(0, key.length, 0);
    }
  }

  Future<void> _derive(int generation) async {
    if (!mounted || generation != _generation) return;
    final epoch = _wipeEpoch;
    final mode = _mode;
    final nickname = _nickCtrl.text;
    final length = _length;
    final charsets = {..._charsets};
    final rawMask = mode == Pin24Mode.password ? _rawMask : null;
    final wordCount = _analysis.words.length;
    final canonical = _analysis.parsed.canonical;
    final passphrase = _ppCtrl.text;
    final key = PinSeedCache.keyFor(canonical, passphrase);
    final cached = _session.seed.lookup(key);
    final request = Pin24Request(
      canonicalPhrase: cached == null ? canonical : null,
      passphrase: cached == null ? passphrase : '',
      cachedSeed: cached,
      nickname: nickname,
      mode: mode,
      length: length,
      setMask: rawMask ?? pin24MaskOf(charsets),
    );
    Pin24Response response;
    try {
      response = await runPin24(_runner, request);
    } catch (_) {
      // Deliberately not logged or rethrown: the error could carry input.
      response = const Pin24Response(errorCode: pin24UnexpectedError);
    } finally {
      cached?.fillRange(0, cached.length, 0);
    }
    final fresh = response.freshSeed;
    if (fresh != null && mounted && epoch == _wipeEpoch && _keyIsCurrent(key)) {
      // Keyed by phrase + passphrase, so it is valid even if the nickname
      // or mode changed meanwhile (but not if the phrase did).
      _session.seed.store(key, fresh, wordCount: wordCount);
    } else {
      fresh?.fillRange(0, fresh.length, 0);
      key.fillRange(0, key.length, 0);
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _busy = false;
      _output = _Pin24Output(
        mode: mode,
        nickname: nickname,
        length: length,
        charsets: charsets,
        rawMask: rawMask,
        pin: response.pin,
        fullPassword: response.fullPassword,
        digitsInOutput: response.digitsInOutput,
        paddedZeros: response.paddedZeros,
        password: response.password,
        errorCode: response.errorCode,
      );
    });
  }

  /// The result on the plate, when there is one to show.
  _Pin24Output? get _result {
    final out = _output;
    if (_gate != 0 || _busy || out == null || out.errorCode != null) {
      return null;
    }
    return out.value == null ? null : out;
  }

  Future<bool> _copy(String value) {
    _session.touch();
    return _privacy.copySensitive(value, ttl: _copyTtl);
  }

  /// Copy on the plate (and a tap on the value): the clipboard holds it for
  /// 60 s, and the meta says so meanwhile.
  Future<void> _copyResult() async {
    final value = _result?.value;
    if (value == null) return;
    unawaited(HapticFeedback.lightImpact());
    final ok = await _copy(value);
    if (!mounted) return;
    if (!ok) {
      await showPinCopyResult(context, _privacy, ok: false);
      return;
    }
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(_copyTtl, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _copyFull(String full) async {
    final ok = await _copy(full);
    if (!mounted) return;
    await showPinCopyResult(context, _privacy, ok: ok);
  }

  Future<void> _runEngineCheck() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    setState(() {
      _checkRunning = true;
      _checkText = null;
    });
    Pin24EngineCheckResult result;
    try {
      result = await pin24EngineCheck(
        _runner,
        vectors: ref.read(pin24SelfTestVectorsProvider),
      );
    } catch (_) {
      result = const Pin24EngineCheckResult(passed: 0, total: 0);
    }
    if (!mounted) return;
    setState(() {
      _checkRunning = false;
      _checkOk = result.ok;
      _checkText = result.ok
          ? l.pin24SelfTestOk(result.passed, result.total)
          : l.pin24SelfTestFailed(result.total - result.passed, result.total);
    });
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return PinToolLayout(
      identifier: 'pin24_view',
      banners: _banners(l),
      plate: _plate(l),
      fields: [_seedBlock(l), _serviceBlock(l)],
      rest: [_modeBlock(l), _wipeBlock(l)],
      learn: [
        PinLearnRow(
          label: l.pin24ThreatTitle,
          identifier: 'pin24_threat_model',
          onTap: () => showPin24ThreatModel(context, _session),
        ),
        PinLearnRow(
          label: l.pin24AboutTitle,
          identifier: 'pin24_about',
          onTap: () => showPin24About(context, _session),
        ),
        Pin24CheckRow(
          label: l.pin24SelfTest,
          running: _checkRunning,
          result: _checkText,
          ok: _checkOk,
          onTap: _runEngineCheck,
        ),
      ],
    );
  }

  // Banners: "Recovery only" (first run: Why + I understand), the way back
  // to YubiKey, a seed kept from an earlier visit.
  List<Widget> _banners(AppLocalizations l) {
    final cache = _session.seed;
    final why = Pin24BannerAction(
      label: l.pin24Why,
      semanticLabel: l.pin24WhyTitle,
      identifier: 'pin24_why',
      onPressed: () {
        _session.touch();
        showPin24Why(context, _session);
      },
    );
    return [
      Semantics(
        identifier: 'pin24_banner',
        container: true,
        explicitChildNodes: true,
        child: Pin24Banner(
          text: l.pin24BannerShort,
          trailing: _acknowledged ? why : null,
          actions: _acknowledged
              ? const []
              : [
                  why,
                  DsButton.inline(
                    label: l.pin24Acknowledge,
                    onBanner: true,
                    semanticsIdentifier: 'pin24_ack',
                    onPressed: _acknowledge,
                  ),
                ],
        ),
      ),
      if (_returnTo == PinTool.yubikey)
        Semantics(
          identifier: 'pin24_from_yk',
          container: true,
          explicitChildNodes: true,
          child: Pin24Banner(
            kind: BannerKind.info,
            text: l.pin24FromYubikeyShort,
            actions: [
              DsButton.inline(
                label: l.pin24BackToYubikey,
                glyph: AppGlyph.usbkey,
                onBanner: true,
                semanticsIdentifier: 'pin24_back_to_yk',
                onPressed: _backToReturnTool,
              ),
            ],
          ),
        ),
      // The seed of an earlier visit (the field no longer holds it): the
      // area leaves this banner to PIN 24.
      if (cache.hasSeed && !_analysis.validation.isValid)
        Semantics(
          identifier: 'pin24_seed_in_memory',
          container: true,
          explicitChildNodes: true,
          child: Pin24Banner(
            kind: BannerKind.info,
            text: l.pinSeedInMemory(cache.wordCount),
            actions: [
              DsButton.inline(
                label: l.pin24WipeSeed,
                onBanner: true,
                semanticsIdentifier: 'pin_wipe_cached_seed',
                onPressed: _wipeSeed,
              ),
            ],
          ),
        ),
    ];
  }

  // The plate (§5.26): "PIN · 8 digits" / "Password · 20 characters",
  // hidden by default; Show / Hide and Copy; the padding warning under it.
  Widget _plate(AppLocalizations l) {
    final pinMode = _mode == Pin24Mode.pin;
    final result = _result;
    final out = _output;
    final dir = Directionality.of(context);
    final Widget value;
    if (result != null) {
      value = Pin24ResultValue(
        value: result.value!,
        password: result.mode == Pin24Mode.password,
        hidden: !_revealResult,
        onTap: _copyResult,
      );
    } else if (_gate != 0) {
      value = Pin24PlateMessage(
        direction: dir,
        text: switch (_gate) {
          1 => l.pin24EmptyPhrase,
          2 => l.pin24EmptyNickname,
          _ => l.pin24EmptyCharsets,
        },
      );
    } else if (_busy || out == null) {
      value = Pin24PlateMessage(direction: dir, text: l.pin24Deriving, busy: true);
    } else {
      value = Pin24PlateMessage(
        direction: dir,
        child: PinNotice(_errorText(l, out), kind: PinNoticeKind.error),
      );
    }
    final plate = PinPlate(
      caption: pinMode
          ? l.pin24PlatePin(_length)
          : l.pin24PlatePassword(result?.value?.length ?? kPasswordMaxSize),
      status: result != null && !_revealResult
          ? PinPlate.hiddenStatus(context)
          : null,
      value: value,
      identifier: result != null ? 'pin24_output' : null,
      semanticLabel: result == null ? null : _valueSemantics(l, result),
      actions: result == null
          ? const []
          : [
              // Older id of the reveal (Maestro, tests) kept around it.
              Semantics(
                identifier: 'pin24_reveal_pin',
                container: true,
                child: DsButton.inline(
                  label: _revealResult ? l.pinHide : l.pinShow,
                  semanticLabel: switch ((pinMode, _revealResult)) {
                    (true, false) => l.pin24ShowPin,
                    (true, true) => l.pin24HidePin,
                    (false, false) => l.pin24ShowPassword,
                    (false, true) => l.pin24HidePassword,
                  },
                  semanticsIdentifier: 'pin_result_show',
                  onPressed: () => _toggle(() => _revealResult = !_revealResult),
                ),
              ),
              DsButton.inline(
                label: l.pinCopy,
                semanticLabel: pinMode ? l.pin24CopyPin : l.pin24CopyPassword,
                semanticsIdentifier: 'pin_result_copy',
                onPressed: _copyResult,
              ),
            ],
      meta: result == null
          ? null
          : (_copied ? l.pinCopiedClears : l.pinCopyClearsNote),
    );
    if (result == null || result.paddedZeros == 0) return plate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        plate,
        const SizedBox(height: DsPinSize.inner),
        Semantics(
          identifier: 'pin24_padding_warning',
          container: true,
          child: PinNotice(
            l.pin24PaddingWarning(result.digitsInOutput, result.paddedZeros),
            kind: PinNoticeKind.warning,
          ),
        ),
      ],
    );
  }

  /// Read instead of the value: never the value while it is hidden; the
  /// characters one by one once shown.
  String _valueSemantics(AppLocalizations l, _Pin24Output out) {
    final value = out.value!;
    final name = out.mode == Pin24Mode.pin
        ? l.pin24PinSemantics(value.length)
        : l.pin24PasswordSemantics(value.length);
    if (!_revealResult) return '$name, ${l.pinHiddenChip}';
    return '$name: ${ltrIsolate(value.split('').join(' '))}';
  }

  String _errorText(AppLocalizations l, _Pin24Output out) =>
      switch (pin24ErrorKind(out.errorCode!)) {
        Pin24ErrorKind.bip39Invalid => l.pin24ErrorBip39,
        Pin24ErrorKind.passphraseNotUtf8 => l.pin24ErrorPassphraseUtf8,
        Pin24ErrorKind.nicknameEmpty => l.pin24EmptyNickname,
        Pin24ErrorKind.nicknameNotUtf8 => l.pin24ErrorNicknameUtf8,
        Pin24ErrorKind.bip32Invalid => l.pin24ErrorBip32,
        Pin24ErrorKind.generic => out.mode == Pin24Mode.pin
            ? l.pin24ErrorGeneric
            : l.pin24ErrorGenericShort,
      };

  // 1 · Seed phrase: the long secure field (an eye shows the words in the
  // cells, never in the field), the cells, what is wrong, the passphrase.
  Widget _seedBlock(AppLocalizations l) {
    final a = _analysis;
    return PinBlock(
      title: l.pin24SectionSeed,
      trailing: _seedStatus(l),
      children: [
        KeyedSubtree(
          key: _seedFieldKey,
          child: PinSecretField(
            controller: _seedCtrl,
            identifier: 'pin24_seed',
            wipeGeneration: _seedFieldGen,
            enabled: _acknowledged,
            textDirection: TextDirection.ltr,
            labelText: l.pin24SeedName,
            hintText: l.pin24SeedPlaceholder,
            helperText: _acknowledged ? l.pin24AutoCompleteHint : null,
            mask: _seedMask,
            minHeight: DsPin24Size.seedField,
            suffixIcon: PinEyeToggle(
              shown: _showWords,
              identifier: 'pin24_show_words',
              showLabel: l.pin24ShowWordsEye,
              hideLabel: l.pin24HideWordsEye,
              onPressed: _acknowledged
                  ? () => _toggle(() => _showWords = !_showWords)
                  : null,
            ),
            onChanged: _onSeedChanged,
            onPasted: _onMenuPaste,
            normalizePaste: normalizePastedSeed,
          ),
        ),
        if (!_acknowledged)
          Semantics(
            identifier: 'pin24_ack_required',
            container: true,
            child: PinNotice(l.pin24AckRequired),
          ),
        if (a.hasText)
          PinWordCells(
            words: a.words,
            states: a.states,
            target: a.target,
            reveal: _showWords,
          ),
        ..._seedFeedback(l),
        _passphrase(l),
        if (_session.seed.hasSeed && a.validation.isValid)
          Semantics(
            identifier: 'pin24_seed_kept',
            container: true,
            child: Pin24Footnote(l.pin24SeedKeptShort),
          ),
      ],
    );
  }

  /// The long field's mask: one dot group per word (the cells say which).
  static String _seedMask(String text) =>
      List.filled(parseSeedWords(text).words.length, '•••••').join('  ');

  /// "24 words ✓" once the phrase is valid, else "3 / 12" while typing.
  Widget? _seedStatus(AppLocalizations l) {
    final a = _analysis;
    if (a.validation.isValid) {
      return Pin24WordsOk(
        text: l.pin24WordsOk(a.words.length),
        semanticLabel: l.pin24StatusOk(a.words.length),
      );
    }
    if (a.words.isEmpty) return null;
    final ds = Ds.of(context);
    return Text(
      ltrIsolate(l.pin24WordsCounter(a.words.length, a.target)),
      style: ds.text.footnote.copyWith(color: ds.colors.label2),
    );
  }

  /// Status, invalid / glued / partial / ambiguous / non-ASCII notes and
  /// completions, under the cells.
  List<Widget> _seedFeedback(AppLocalizations l) {
    final a = _analysis;
    final out = <Widget>[];
    final v = a.validation;
    if (a.words.isEmpty) {
      if (a.hasText) out.add(PinNotice(l.pin24StatusEmpty));
    } else if (!v.isValid) {
      final status = switch (v.status) {
        Bip39Status.wrongCount => l.pin24StatusCount(v.wordCount),
        Bip39Status.notInWordlist => l.pin24StatusWordlist,
        Bip39Status.badChecksum => l.pin24StatusChecksum,
        Bip39Status.empty => l.pin24StatusEmpty,
        Bip39Status.ok => null,
      };
      if (status != null) out.add(PinNotice(status));
    }

    String positions(Iterable<int> zeroBased) =>
        ltrIsolate(zeroBased.map((i) => '${i + 1}').join(', '));

    // Invalid words (glued ones get their own, more helpful note).
    final invalid = [
      for (final i in a.parsed.invalidPositions)
        if (!a.gluedPositions.contains(i)) i,
    ];
    if (invalid.isNotEmpty) {
      out.add(PinNotice(
        _showWords
            ? l.pin24InvalidRevealed(ltrIsolate(
                invalid.map((i) => '“${a.words[i]}” (#${i + 1})').join(', ')))
            : l.pin24InvalidMasked(positions(invalid)),
        kind: PinNoticeKind.error,
      ));
    }
    if (a.gluedPositions.isNotEmpty) {
      out.add(PinNotice(
        l.pin24GluedWords(positions(a.gluedPositions)),
        kind: PinNoticeKind.warning,
        action: a.uniqueSplits.isEmpty
            ? null
            : DsButton.inline(
                label: l.pin24GluedSplit,
                semanticsIdentifier: 'pin24_split_glued',
                onPressed: _splitGluedWords,
              ),
      ));
    }

    // Partial words: completions only while the eye is on (they reveal
    // prefixes).
    final partial = a.parsed.partialPositions;
    if (partial.isNotEmpty) {
      if (!_showWords) {
        out.add(PinNotice(
          l.pin24PartialMasked(positions(partial)),
          kind: PinNoticeKind.warning,
        ));
      } else {
        out.add(PinNotice(l.pin24PartialRevealed, kind: PinNoticeKind.warning));
        for (final i in partial) {
          out.add(_suggestionRow(
            l,
            index: i,
            prefix: a.words[i],
            options: suggestionsForPrefix(a.words[i]),
          ));
        }
      }
    }

    // A complete word that also starts longer words: confirm or keep typing.
    final pending = a.pendingAmbiguousPosition;
    if (pending != null) {
      out.add(PinNotice(
        l.pin24AmbiguousWord(pending + 1),
        action: _showWords
            ? null
            : DsButton.inline(
                label: l.pin24ConfirmWord(pending + 1),
                glyph: AppGlyph.checkmark,
                semanticsIdentifier: 'pin24_confirm_word',
                onPressed: _confirmPendingWord,
              ),
      ));
      if (_showWords) {
        out.add(_suggestionRow(
          l,
          index: pending,
          prefix: a.words[pending],
          options: suggestionsForPrefix(a.words[pending]),
        ));
      }
    }

    if (a.hasNonAsciiLetters) {
      out.add(PinNotice(l.pin24NonAscii, kind: PinNoticeKind.warning));
    }
    return out;
  }

  Widget _suggestionRow(
    AppLocalizations l, {
    required int index,
    required String prefix,
    required List<String> options,
  }) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: DsSize.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('#${index + 1} “$prefix” →',
              style: ds.text.monoDataRow.copyWith(color: c.label2)),
          if (options.isEmpty)
            Text(l.pin24NoCompletions,
                style: ds.text.footnote.copyWith(color: c.label2)),
          for (final word in options)
            DsButton.inline(
              label: word,
              semanticsIdentifier: 'pin24_suggest_${index + 1}_$word',
              onPressed: () => _acceptWord(index, word),
            ),
        ],
      ),
    );
  }

  /// The passphrase ("25th word"), always shown; its own eye (R11, per
  /// field) reveals it in place and Paste stays the only menu item.
  Widget _passphrase(AppLocalizations l) {
    return Semantics(
      identifier: 'pin24_passphrase_section',
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PinSecretField(
            controller: _ppCtrl,
            identifier: 'pin24_passphrase',
            wipeGeneration: _seedFieldGen,
            enabled: _acknowledged,
            obscure: !_ppRevealed,
            pasteOnlyMenu: true,
            labelText: l.pin24PassphraseLabel,
            hintText: l.pin24PassphrasePlaceholder,
            helperText: l.pin24PassphraseHelpShort,
            suffixIcon: PinEyeToggle(
              shown: _ppRevealed,
              identifier: 'pin24_passphrase_eye',
              showLabel: l.pin24ShowPassphrase,
              hideLabel: l.pin24HidePassphrase,
              onPressed: _acknowledged
                  ? () => _toggle(() => _ppRevealed = !_ppRevealed)
                  : null,
            ),
            onChanged: _onPassphraseChanged,
            onPasted: _onMenuPaste,
          ),
          if (hasEdgeWhitespace(_ppCtrl.text)) ...[
            const SizedBox(height: DsPinSize.inner),
            Semantics(
              identifier: 'pin24_passphrase_whitespace',
              container: true,
              child: PinNotice(l.pin24PassphraseWhitespace,
                  kind: PinNoticeKind.warning),
            ),
          ],
        ],
      ),
    );
  }

  // 2 · Service: the nickname, "From backup", soft warnings.
  Widget _serviceBlock(AppLocalizations l) {
    final warnings = NicknameWarnings.of(_nickCtrl.text);
    return PinBlock(
      title: l.pin24SectionService,
      trailing: DsButton.text(
        label: l.pin24FromBackup,
        semanticsIdentifier: 'pin24_import',
        onPressed: _openImport,
      ),
      children: [
        PinSecretField(
          controller: _nickCtrl,
          identifier: 'pin24_nickname',
          wipeGeneration: _nickFieldGen,
          obscure: false,
          labelText: l.pin24NicknameLabel,
          hintText: 'github',
          helperText: l.pin24NicknameHelpShort,
          onChanged: _onNicknameChanged,
          onBrokenCharactersRemoved: () => _nicknameSanitized = true,
        ),
        if (_nicknameSanitized)
          PinNotice(l.pin24NicknameBrokenRemoved, kind: PinNoticeKind.warning),
        if (warnings.edgeWhitespace)
          PinNotice(l.pin24NicknameWhitespace, kind: PinNoticeKind.warning),
        if (warnings.nonAscii)
          PinNotice(l.pin24NicknameNonAscii, kind: PinNoticeKind.warning),
        if (warnings.tooLong)
          PinNotice(
            l.pin24NicknameTooLong(warnings.utf8Bytes, kLedgerMaxNicknameBytes),
            kind: PinNoticeKind.warning,
          ),
      ],
    );
  }

  // 3 · Mode: Output PIN · Password; PIN: length and the full password;
  // Password: the five charsets (or a backup entry's raw mask).
  Widget _modeBlock(AppLocalizations l) {
    final pinMode = _mode == Pin24Mode.pin;
    final full = _result?.fullPassword;
    return PinBlock(
      title: l.pin24SectionMode,
      footer: pinMode ? l.pin24ModePinHelp : l.pin24ModePasswordHelp,
      children: [
        Builder(
          builder: (context) {
            final pad = PinGroup.rowPadding(context);
            return PinGroup(children: [
              Pin24SegmentRow(
                label: l.pin24Output,
                control: DsSegmented<Pin24Mode>(
                  semanticLabel: l.pin24Output,
                  selected: _mode,
                  onChanged: _setMode,
                  segments: [
                    DsSegment(Pin24Mode.pin, l.pin24OutputPin,
                        semanticsIdentifier: 'pin24_mode_pin'),
                    DsSegment(Pin24Mode.password, l.pin24OutputPassword,
                        semanticsIdentifier: 'pin24_mode_password'),
                  ],
                ),
              ),
              if (pinMode) ...[
                ValueRow(
                  label: l.pin24Length,
                  value: ltrIsolate('$_length'),
                  identifier: 'pin24_length',
                  padding: pad,
                  onTap: _pickLength,
                ),
                SwitchRow(
                  label: l.pin24ShowFullShort,
                  value: _showFull,
                  identifier: 'pin24_show_full',
                  padding: pad,
                  onChanged: (v) => _toggle(() => _showFull = v),
                ),
                if (_showFull && full != null)
                  Pin24FullPasswordRow(
                    password: full,
                    length: _result!.length,
                    onCopy: () => _copyFull(full),
                  ),
              ] else if (_rawMask == null) ...[
                for (final c in Pin24Charset.values)
                  SwitchRow(
                    label: ltrIsolate(_charsetLabel(l, c)),
                    value: _charsets.contains(c),
                    identifier: 'pin24_cs_${c.name}',
                    padding: pad,
                    onChanged: (_) => _toggleCharset(c),
                  ),
                NavRow(
                  label: l.pin24SpecialsTitle,
                  identifier: 'pin24_charset_help',
                  padding: pad,
                  onTap: () {
                    _session.touch();
                    showPin24Specials(context, _session);
                  },
                ),
              ],
            ]);
          },
        ),
        if (!pinMode && _rawMask != null)
          Semantics(
            identifier: 'pin24_raw_mask',
            container: true,
            explicitChildNodes: true,
            child: PinNotice(
              l.pin24ImportRawMask(ltrIsolate(
                  '${ledgerCharsetsLabel(_rawMask!)} · 0x${_rawMask!.toRadixString(16).padLeft(2, '0').toUpperCase()}')),
              kind: PinNoticeKind.warning,
              action: DsButton.inline(
                label: l.pin24ImportUseToggles,
                semanticsIdentifier: 'pin24_raw_mask_exit',
                onPressed: _useToggles,
              ),
            ),
          ),
        if (!pinMode && _rawMask == null && _charsets.isEmpty)
          PinNotice(l.pin24CharsetNone, kind: PinNoticeKind.warning),
      ],
    );
  }

  String _charsetLabel(AppLocalizations l, Pin24Charset c) => switch (c) {
        Pin24Charset.upper => 'A-Z',
        Pin24Charset.lower => 'a-z',
        Pin24Charset.digits => '0-9',
        Pin24Charset.separators => l.pin24CharsetSeparators,
        Pin24Charset.specials => '#\$%@.[]{}',
      };

  // "Wipe seed" (keeps the nickname) and "Wipe everything" (asks first).
  Widget _wipeBlock(AppLocalizations l) {
    return PinBlock(
      footer: l.pin24WipeHelpShort,
      children: [
        Builder(builder: (context) {
          final pad = PinGroup.rowPadding(context);
          return PinGroup(children: [
            DestructiveRow(
              label: l.pin24WipeSeed,
              identifier: 'pin24_wipe_seed',
              padding: pad,
              onTap: _wipeSeed,
            ),
            DestructiveRow(
              label: l.pin24WipeEverything,
              identifier: 'pin24_wipe_all',
              padding: pad,
              onTap: _confirmWipeAll,
            ),
          ]);
        }),
      ],
    );
  }
}
