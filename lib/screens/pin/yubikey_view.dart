import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../demo_runtime.dart' show kDemoPin24Seed, kDemoYkSerials;
import '../../l10n/app_localizations.dart';
import '../../pin_tools/python_text.dart' show hasLoneSurrogate;
import '../../pin_tools/yubikey_ledger.dart';
import '../../pin_tools/yubikey_secrets.dart';
import '../../services/privacy_service.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/frame.dart' show UiFrame;
import '../../ui/kit/controls.dart';
import '../../ui/kit/rows.dart'
    show DsSwitchVisual, NavRow, OptionRow, SwitchRow, ValueRow;
import '../../ui/pin/pin_kit.dart';
import 'pin24_engine.dart';
import 'pin_session.dart';
import 'pin_widgets.dart';
import 'yubikey_engine.dart';
import 'yubikey_learn.dart';
import 'yubikey_parts.dart';

/// Computation waits this long after the last edit.
const _debounceDelay = Duration(milliseconds: 250);

/// Copied values and CSVs leave the clipboard after this long.
const _copyTtl = Duration(seconds: 60);

/// Why nothing is computed yet, checked in this order.
enum _Gate {
  none,
  badSerials,
  noSerials,
  noSeed,
  noMask,
  masterMissing,
  masterBroken,
  masterShort,
}

/// YubiKey secrets for one or more keys (DESIGN.md §9 B14): from Ledger
/// Passwords entries (`yk-<serial>-pins/-puk/-admin`, yubikey-fleet
/// `docs/BITWARDEN.md`), from a master key (the fleet script's derived mode)
/// or at random.
///
/// The page: a context box ("2 keys · Ledger seed", the serials, why nothing
/// is computed yet) heads it; then the serial list, "1 · Source" (Ledger
/// seed · Master key · Random, the master key field when needed), the
/// Ledger options, "2 · Applets", one "3 · Values · `serial`" box per key
/// and "Copy all as CSV…"; Learn pages hold the long notes. On the spread
/// the values sit on the right page under the context box.
///
/// Values are computed off the UI isolate ([pinComputeRunnerProvider]) and
/// live only in this widget: the master key in its text controller, results
/// and random values in state. Every section wipe clears them (a seed-only
/// wipe clears Ledger results), as does Clear and leaving the tool; Clear
/// asks first while random values exist, and so do the area's Wipe and tool
/// switch ([PinSession.registerUnsavedProbe]). The non-secret settings
/// (source, serials, applets, charsets, toggles) live in the session
/// ([PinSession.yk]) and survive a trip to PIN 24. Values are hidden by
/// default and shown one at a time (R11), and copied only through
/// [PrivacyService.copySensitive] (60 s, sensitive; local only on iOS). YAML
/// manifests and ykman provisioning stay desktop-only.
class YubikeyView extends ConsumerStatefulWidget {
  const YubikeyView({super.key});

  @override
  ConsumerState<YubikeyView> createState() => _YubikeyViewState();
}

class _YubikeyViewState extends ConsumerState<YubikeyView> {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final ProviderSubscription<PinSeedCache> _seedSub;
  late final PinSession _session;
  late final PinSeedCache _seed;
  late final PrivacyService _privacy;
  late final PinComputeRunner _runner;
  late final YkSettings _s;
  final List<VoidCallback> _unregister = [];

  late final TextEditingController _serialsCtrl;
  final _masterCtrl = TextEditingController();
  String _lastMasterText = '';
  int _masterBytes = 0;

  /// Random values generated so far (serial → field → value): reused so
  /// they stay put until Regenerate, Clear or a wipe.
  final Map<String, Map<String, String>> _randomValues = {};

  /// The one shown value, as `serial/field` (R11: one at a time).
  String? _revealed;

  /// What was copied last (`serial/field`, or [_csvKey]): its "Copied ·
  /// clears in 60 s" line stays for as long as the clipboard holds it.
  String? _copied;
  Timer? _copiedTimer;
  static const _csvKey = 'csv';

  /// Why the last "Copy all as CSV…" was refused (shown under it).
  String? _csvRefusal;

  /// Bumped by every wipe and Clear: the fields are rebuilt with an empty
  /// undo history.
  int _fieldGen = 0;

  Timer? _debounce;

  /// Bumped by every edit and wipe; results of older runs are dropped.
  int _generation = 0;

  /// Bumped by every wipe and Clear; a dialog opened before one must not
  /// act on what it showed.
  int _wipeEpoch = 0;
  bool _busy = false;
  YkResponse? _result;

  @override
  void initState() {
    super.initState();
    _sessionSub = ref.listenManual(pinSessionProvider, (_, __) {});
    _session = _sessionSub.read();
    _seedSub = ref.listenManual(pinSeedProvider, (_, __) {});
    _seed = _seedSub.read();
    _s = _session.yk;
    _runner = ref.read(pinComputeRunnerProvider);
    // Screenshot builds: B14, unless the session still holds serials from
    // an earlier visit (a full wipe clears them; the demo comes back then).
    final demo = ref.read(pinDemoFillProvider) && _s.serials.isEmpty;
    if (demo) _fillDemoSettings();
    _serialsCtrl = TextEditingController(text: _s.serials);
    _seed.addListener(_onSeedChanged);
    _session.wipes.addListener(_onWipe);
    _unregister
      ..add(_session.registerContentProbe(_hasContent))
      ..add(_session.registerUnsavedProbe(() => _randomValues.isNotEmpty));
    _privacy = ref.read(privacyServiceProvider);
    _session.touch();
    if (demo && !_seed.hasSeed) unawaited(_cacheDemoSeed());
    // Settings kept from an earlier visit: compute right away.
    if (_serialsCtrl.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputsChanged();
      });
    }
  }

  /// Screenshot builds (`DEMO_PIN=fill`), B14 / §7: the two demo serials,
  /// Ledger seed, OpenPGP and FIDO2 on, OATH (and OTP) off. Session
  /// settings only, as if chosen by hand: nothing is saved, and a full wipe
  /// clears the serials like typed ones. Every value stays hidden (R11):
  /// §7's revealed OpenPGP User PIN "482913" is a board example that no
  /// Ledger derivation of the demo phrase gives, so none is shown.
  void _fillDemoSettings() {
    _s
      ..source = YkSource.ledger
      ..serials = kDemoYkSerials
      ..separateAdmin = false;
    _s.phases
      ..clear()
      ..addAll(const {YkPhase.openpgp, YkPhase.fido2});
    _s.handSet.clear();
  }

  /// The seed the Ledger values come from, as if the demo phrase had been
  /// typed in PIN 24 (where the YubiKey tool takes it from): derived off the
  /// UI isolate and cached in the session, so every wipe zeroes it. Only
  /// when no seed is cached: a phrase typed in PIN 24 is never replaced.
  Future<void> _cacheDemoSeed() async {
    final analysis = analyzeSeedText(kDemoPin24Seed);
    if (!analysis.validation.isValid) return;
    // Any wipe meanwhile (a seed-only one too) drops the seed derived now.
    final wipe = _session.wipes.value?.serial;
    final canonical = analysis.parsed.canonical;
    Pin24Response response;
    try {
      response = await runPin24Seed(
          _runner, Pin24SeedRequest(canonicalPhrase: canonical));
    } catch (_) {
      response = const Pin24Response(errorCode: pin24UnexpectedError);
    }
    final fresh = response.freshSeed;
    if (fresh == null) return;
    if (!mounted || _session.wipes.value?.serial != wipe || _seed.hasSeed) {
      fresh.fillRange(0, fresh.length, 0);
      return;
    }
    _seed.store(PinSeedCache.keyFor(canonical, ''), fresh,
        wordCount: analysis.words.length);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _copiedTimer?.cancel();
    _generation++;
    _seed.removeListener(_onSeedChanged);
    _session.wipes.removeListener(_onWipe);
    for (final f in _unregister) {
      f();
    }
    _seedSub.close();
    _sessionSub.close();
    _result = null;
    _randomValues.clear();
    _serialsCtrl.clear();
    _masterCtrl.clear();
    _serialsCtrl.dispose();
    _masterCtrl.dispose();
    TextInput.finishAutofillContext(shouldSave: false);
    super.dispose();
  }

  bool _hasContent() =>
      _serialsCtrl.text.isNotEmpty ||
      _masterCtrl.text.isNotEmpty ||
      _result != null ||
      _randomValues.isNotEmpty;

  // ── Wipes ──

  void _onWipe() {
    final event = _session.wipes.value;
    if (event == null || !mounted) return;
    if (event.scope == PinWipeScope.seed) {
      // Only what came from the seed: the Ledger results. Master-key and
      // random values stay (and a computation in flight for them runs on),
      // hidden again like after every wipe.
      if (_s.source != YkSource.ledger) {
        if (_revealed != null) setState(() => _revealed = null);
        return;
      }
      _debounce?.cancel();
      _generation++;
      _wipeEpoch++;
      _copiedTimer?.cancel();
      setState(() {
        _result = null;
        _busy = false;
        _revealed = null;
        _copied = null;
        _csvRefusal = null;
      });
      return;
    }
    _clearAll();
  }

  void _clearAll() {
    _debounce?.cancel();
    _copiedTimer?.cancel();
    _generation++;
    _wipeEpoch++;
    _serialsCtrl.clear();
    _s.serials = '';
    _masterCtrl.clear();
    _lastMasterText = '';
    _masterBytes = 0;
    _randomValues.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _fieldGen++;
      _result = null;
      _busy = false;
      _revealed = null;
      _copied = null;
      _csvRefusal = null;
    });
  }

  /// Clear: the serials, the master key and every value of this tool (the
  /// settings and the seed in memory stay). Asks first while random values
  /// exist, which nothing could bring back.
  Future<void> _onClearPressed() async {
    _session.touch();
    if (_randomValues.isNotEmpty) {
      final l = AppLocalizations.of(context)!;
      final ok = await confirmPinAction(
        context: context,
        session: _session,
        tone: PinDialogTone.destructive,
        title: l.pinYkRandomLoseTitle,
        body: l.pinYkRandomLoseBody,
        confirmLabel: l.pinYkRandomLoseConfirm,
        confirmId: 'yk_clear_confirm',
        cancelId: 'yk_clear_cancel',
      );
      if (!ok || !mounted) return;
    }
    unawaited(HapticFeedback.mediumImpact());
    FocusManager.instance.primaryFocus?.unfocus();
    _clearAll();
    _session.userCleared();
  }

  /// The cached seed appeared or was wiped: only the Ledger source uses it.
  void _onSeedChanged() {
    if (!mounted || _s.source != YkSource.ledger) return;
    _inputsChanged();
  }

  // ── Inputs ──

  bool get _needsMaster =>
      _s.source == YkSource.master ||
      (_s.source == YkSource.ledger &&
          _s.ledgerRest == YkMode.derived &&
          ykLedgerNeedsRest(_s.phases, otpFromSerial: true));

  bool get _effectiveOtpFromSerial =>
      _s.source == YkSource.ledger || _s.otpFromSerial;

  _Gate _gate(YkSerialList serials) {
    if (serials.invalid.isNotEmpty) return _Gate.badSerials;
    if (serials.serials.isEmpty) return _Gate.noSerials;
    if (_s.source == YkSource.ledger) {
      if (!_seed.hasSeed) return _Gate.noSeed;
      if (_s.mask.isEmpty) return _Gate.noMask;
    }
    if (_needsMaster) {
      if (_masterCtrl.text.isEmpty) return _Gate.masterMissing;
      if (hasLoneSurrogate(_masterCtrl.text)) return _Gate.masterBroken;
      if (_masterBytes < ykMinMasterKeyLength) return _Gate.masterShort;
    }
    return _Gate.none;
  }

  static int _countMasterBytes(String text) {
    final bytes = utf8.encode(text);
    final n = ykStrippedLength(bytes);
    bytes.fillRange(0, bytes.length, 0);
    return n;
  }

  void _onSerialsChanged(String text) {
    _session.touch();
    _s.serials = text;
    _inputsChanged();
  }

  void _onMasterChanged(String text) {
    _session.touch();
    if (text.length - _lastMasterText.length >= PinSecretField.pasteThreshold) {
      _session.markPasted();
    }
    _lastMasterText = text;
    _masterBytes = _countMasterBytes(text);
    _inputsChanged();
  }

  void _onMenuPaste() {
    if (mounted) _session.markPasted();
  }

  void _setSource(YkSource source) {
    _session.touch();
    _s.source = source;
    _revealed = null;
    _inputsChanged();
  }

  void _togglePhase(YkPhase phase) {
    _session.touch();
    if (!_s.phases.remove(phase)) _s.phases.add(phase);
    _inputsChanged();
  }

  void _toggleMask(Pin24Charset charset) {
    _session.touch();
    final next = {..._s.mask};
    if (!next.remove(charset)) next.add(charset);
    _s.mask = next;
    _inputsChanged();
  }

  void _toggleHandSet(String field, bool byHand) {
    _session.touch();
    if (byHand) {
      _s.handSet.add(field);
    } else {
      _s.handSet.remove(field);
    }
    if (_revealed?.endsWith('/$field') ?? false) _revealed = null;
    _inputsChanged();
  }

  /// The seed is entered in PIN 24 (no seed input here): PIN 24 scrolls to
  /// its seed field and offers the way back. The area asks first while
  /// random values exist ("Switch to PIN 24? Values in YubiKey will be
  /// wiped.").
  void _openPin24() {
    _session.touch();
    unawaited(HapticFeedback.selectionClick());
    _session.returnTo = PinTool.yubikey;
    final place = PinPlace.maybeOf(context);
    if (place != null) {
      place.openTool(PinTool.pin24, confirm: false);
    } else {
      ref.read(pinToolProvider.notifier).state = PinTool.pin24;
    }
  }

  Future<void> _pickLedgerRest() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    final chosen = await showPinPicker<YkMode>(
      context: context,
      session: _session,
      title: l.pinYkLedgerRest,
      footer: l.pinYkLedgerRestFooter,
      selected: _s.ledgerRest,
      choices: [
        PinChoice(YkMode.derived, l.pinYkSourceMaster,
            identifier: 'yk_rest_master'),
        PinChoice(YkMode.random, l.pinYkSourceRandom,
            identifier: 'yk_rest_random'),
      ],
    );
    if (chosen == null || !mounted || chosen == _s.ledgerRest) return;
    _session.touch();
    _s.ledgerRest = chosen;
    _inputsChanged();
  }

  /// The charsets the `yk-<serial>-*` entries were created with: a sheet
  /// of checkmark rows (several may be on), live as they change.
  Future<void> _openCharsets() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    await showPinSheet<void>(
      context: context,
      session: _session,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final ds = Ds.of(context);
          final nonDefault = pin24MaskOf(_s.mask) != ykLedgerDefaultMask;
          return PinSurface(
            onPage: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(l.pinYkLedgerMask, style: ds.text.title3),
                ),
                const SizedBox(height: DsSize.s12),
                PinGroup(children: [
                  for (final c in Pin24Charset.values)
                    YkPadded((pad) => OptionRow(
                          label: _charsetLabel(l, c),
                          chosen: _s.mask.contains(c),
                          identifier: 'yk_mask_${c.name}',
                          padding: pad,
                          onTap: () {
                            _toggleMask(c);
                            setSheet(() {});
                          },
                        )),
                ]),
                if (_s.mask.isEmpty || nonDefault) ...[
                  const SizedBox(height: DsSize.s8),
                  PinNotice(
                    _s.mask.isEmpty
                        ? l.pin24CharsetNone
                        : l.pinYkLedgerMaskNonDefault,
                    kind: PinNoticeKind.warning,
                  ),
                ],
                const SizedBox(height: DsSize.s20),
                DsButton.neutral(
                  label: l.done,
                  maxWidth: DsButton.primaryMaxWidth,
                  semanticsIdentifier: 'yk_mask_done',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── Computation ──

  void _inputsChanged() {
    _debounce?.cancel();
    _generation++;
    final ready = _gate(ykParseSerials(_serialsCtrl.text)) == _Gate.none;
    _copiedTimer?.cancel();
    setState(() {
      _result = null;
      _busy = ready;
      _copied = null;
      _csvRefusal = null;
    });
    if (!ready) return;
    final generation = _generation;
    _debounce = Timer(_debounceDelay, () => _compute(generation));
  }

  Future<void> _compute(int generation) async {
    if (!mounted || generation != _generation) return;
    final serials = ykParseSerials(_serialsCtrl.text).serials;
    final seed = _s.source == YkSource.ledger ? _seed.copySeed() : null;
    final Uint8List? master =
        _needsMaster ? utf8.encode(_masterCtrl.text) : null;
    final request = YkRequest(
      source: _s.source,
      serials: serials,
      phases: {..._s.phases},
      otpFromSerial: _effectiveOtpFromSerial,
      masterBytes: master,
      seed: seed,
      setMask: pin24MaskOf(_s.mask),
      separateAdmin: _s.separateAdmin,
      ledgerRest: _s.ledgerRest,
      handSet: {..._s.handSet},
      randomValues: {
        for (final e in _randomValues.entries) e.key: {...e.value},
      },
    );
    YkResponse response;
    try {
      response = await runYubikey(_runner, request);
    } catch (_) {
      // Deliberately not logged or rethrown: the error could carry input.
      response = const YkResponse(errorCode: YkComputeError.unexpected);
    } finally {
      seed?.fillRange(0, seed.length, 0);
      master?.fillRange(0, master.length, 0);
    }
    if (!mounted || generation != _generation) return;
    // Keep random values stable across recomputations.
    for (final k in response.keys) {
      for (final MapEntry(key: f, value: origin) in k.origins.entries) {
        if (origin == YkOrigin.random) {
          (_randomValues[k.serial] ??= {})[f] = k.values[f]!;
        }
      }
    }
    setState(() {
      _busy = false;
      _result = response;
    });
  }

  Future<void> _confirmRegenerate() async {
    final l = AppLocalizations.of(context)!;
    _session.touch();
    final confirmed = await confirmPinAction(
      context: context,
      session: _session,
      tone: PinDialogTone.destructive,
      title: l.pinYkRegenerateTitle,
      body: l.pinYkRegenerateBody,
      confirmLabel: l.pinYkRegenerateConfirm,
      confirmId: 'yk_regenerate_confirm',
      cancelId: 'yk_regenerate_cancel',
    );
    if (!confirmed || !mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    _randomValues.clear();
    _revealed = null;
    _inputsChanged();
  }

  void _toggleReveal(String key) {
    _session.touch();
    setState(() => _revealed = _revealed == key ? null : key);
  }

  /// Shows "Copied · clears in 60 s" at [key] for as long as the clipboard
  /// keeps the copy (null: nothing).
  void _markCopied(String? key) {
    _copiedTimer?.cancel();
    setState(() => _copied = key);
    if (key == null) return;
    _copiedTimer = Timer(_copyTtl, () {
      if (mounted) setState(() => _copied = null);
    });
  }

  Future<void> _copyValue(String key, String value) async {
    _session.touch();
    final ok = await _privacy.copySensitive(value, ttl: _copyTtl);
    if (!mounted) return;
    _markCopied(ok ? key : null);
    await showPinCopyResult(context, _privacy, ok: ok);
  }

  /// Why the current result cannot be exported, or `null` if it can. Builds
  /// the CSV only to validate it and drops it at once: the CSV that is
  /// copied is built after the confirmation, from the result shown then.
  String? _csvRefusalFor(AppLocalizations l, List<YkKeyResult> keys) {
    if (keys.isEmpty) return l.pinYkCsvRefusedGeneric;
    if (keys.any((k) => k.errorCode != null)) return l.pinYkCsvRefusedKeys;
    try {
      ykBitwardenCsv([for (final k in keys) k.secrets]);
      return null;
    } on YkException catch (e) {
      if (e.code == YkException.serialInvalid) return l.pinYkCsvRefusedSerial;
      final otp = keys.any((k) => [
            for (final f in ['45', '46']) ...?k.valueProblems[f],
          ].isNotEmpty);
      final ledger = keys.any((k) => k.ledgerProblems.values.any(
            (p) => p.isNotEmpty,
          ));
      return [
        l.pinYkCsvRefusedValues,
        if (otp) l.pinYkCsvRefusedOtp,
        if (ledger && _s.source == YkSource.ledger) l.pinYkCsvRefusedLedgerHint,
      ].join(' ');
    } catch (_) {
      return l.pinYkCsvRefusedGeneric;
    }
  }

  Future<void> _copyCsv() async {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    final keys = _result?.keys ?? const <YkKeyResult>[];
    final refusal = _csvRefusalFor(l, keys);
    if (refusal != null) {
      // Said where it was asked for, in place of a dialog.
      unawaited(HapticFeedback.heavyImpact());
      _copiedTimer?.cancel();
      setState(() {
        _csvRefusal = refusal;
        _copied = null;
      });
      return;
    }
    if (_csvRefusal != null) setState(() => _csvRefusal = null);
    final count = keys.fold<int>(0, (n, k) => n + k.values.length);
    final epoch = _wipeEpoch;
    final generation = _generation;
    final confirmed = await confirmPinAction(
      context: context,
      session: _session,
      tone: PinDialogTone.sensitive,
      title: l.pinYkCsvConfirmTitle,
      body: '${l.pinYkCsvConfirmBody(count)}\n\n${pinClipboardPrivacyNote(l)}',
      confirmLabel: l.pinYkCsvConfirm,
      confirmId: 'yk_csv_confirm',
      cancelId: 'yk_csv_cancel',
    );
    // Nothing is copied if anything was wiped, cleared or recomputed while
    // the dialog was open (the wipe also closes the dialog).
    final current = _result;
    if (!confirmed ||
        !mounted ||
        epoch != _wipeEpoch ||
        generation != _generation ||
        current == null) {
      return;
    }
    String csv;
    try {
      csv = ykBitwardenCsv([for (final k in current.keys) k.secrets]);
    } catch (_) {
      return;
    }
    final ok = await _privacy.copySensitive(csv, ttl: _copyTtl);
    if (!mounted) return;
    _markCopied(ok ? _csvKey : null);
    await showPinCopyResult(context, _privacy, ok: ok);
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final serials = ykParseSerials(_serialsCtrl.text);
    final gate = _gate(serials);
    final result = gate == _Gate.none && !_busy ? _result : null;
    final values = result != null && result.errorCode == null
        ? _valueBlocks(l, result)
        : const <Widget>[];
    final anyRandom = values.isNotEmpty &&
        result!.keys
            .any((k) => k.origins.values.any((o) => o == YkOrigin.random));
    final box = _contextBox(l, serials, gate, result);
    // On the spread the values are what the right page is for (§1: what
    // you read sits on page); elsewhere they follow the options.
    final frame = PinPlace.frameOf(context);
    final spread = frame == UiFrame.spread;
    // A2: on the phone and the cover the field being typed stays above the
    // keyboard; the random-values banner steps aside while typing.
    final typing = pinKeyboardUp(context) &&
        (frame == UiFrame.phone || frame == UiFrame.cover);
    return PinToolLayout(
      identifier: 'yk_view',
      banners: [if (anyRandom && !typing) _randomBanner(l)],
      plate: spread && values.isNotEmpty
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: pinSpaced([box, ...values], DsPinSize.blockGap),
            )
          : box,
      fields: [
        _serialsBlock(l, serials),
        _sourceBlock(l),
      ],
      rest: [
        if (_s.source == YkSource.ledger) ..._ledgerBlocks(l),
        _appletsBlock(l),
        if (!spread) ...values,
      ],
      learn: [
        PinLearnRow(
          label: l.pinYkNotesTitle,
          identifier: 'yk_notes',
          onTap: () => showYkNotes(context, _session),
        ),
        PinLearnRow(
          label: l.pinYkAboutTitle,
          identifier: 'yk_about',
          onTap: () => showYkAbout(context, _session),
        ),
        PinLearnRow(
          label: l.pinYkLedgerLearnTitle,
          identifier: 'yk_ledger_learn',
          onTap: () => showYkLedgerLearn(context, _session),
        ),
      ],
      footer: [YkFootnote(l.pinYkDesktopFooter, identifier: 'yk_desktop')],
    );
  }

  String _sourceLabel(AppLocalizations l, YkSource source) => switch (source) {
        YkSource.ledger => l.pinYkSourceLedger,
        YkSource.master => l.pinYkSourceMaster,
        YkSource.random => l.pinYkSourceRandom,
      };

  /// B14 context box: how many keys, from which source, which serials, and
  /// why there are no values yet.
  Widget _contextBox(AppLocalizations l, YkSerialList serials, _Gate gate,
      YkResponse? result) {
    final n = serials.serials.length;
    final source = _sourceLabel(l, _s.source);
    Widget? status;
    final gateText = switch (gate) {
      _Gate.none || _Gate.noSerials => null,
      _Gate.badSerials => l.pinYkGateFixSerials,
      _Gate.noSeed => l.pinYkGateNoSeed,
      _Gate.noMask => l.pin24CharsetNone,
      _Gate.masterMissing => l.pinYkMasterMissing,
      _Gate.masterBroken => l.pinYkMasterBroken,
      _Gate.masterShort => l.pinYkMasterShort(ykMinMasterKeyLength),
    };
    if (gateText != null) {
      status = Semantics(
        identifier: 'yk_gate',
        container: true,
        child: PinNotice(gateText),
      );
    } else if (result?.errorCode != null) {
      status = Semantics(
        identifier: 'yk_error',
        container: true,
        child: PinNotice(
          switch (result!.errorCode) {
            YkComputeError.noSeed => l.pinYkGateNoSeed,
            YkComputeError.masterMissing => l.pinYkMasterMissing,
            YkComputeError.masterTooShort =>
              l.pinYkMasterShort(ykMinMasterKeyLength),
            _ => l.pinYkComputeFailed,
          },
          kind: PinNoticeKind.error,
        ),
      );
    }
    return YkContextBox(
      headline: n == 0 ? source : '${l.pinYkContextKeys(n)} · $source',
      serials: n == 0 ? null : serials.serials.join(' · '),
      prompt: gate == _Gate.badSerials ? null : l.pinYkNoSerials,
      status: status,
      busy: gate == _Gate.none && (_busy || _result == null),
      busyLabel: l.pinYkComputing,
    );
  }

  /// The serial list (not drawn on B14): a visible multi-line field; what
  /// is wrong with it shows as its error line and notices under it.
  Widget _serialsBlock(AppLocalizations l, YkSerialList serials) {
    final otpOn = _s.phases.contains(YkPhase.otp) && _effectiveOtpFromSerial;
    final canClear = _hasContent();
    return PinBlock(
      title: l.pinYkSerialsLabel,
      identifier: 'yk_serials_block',
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: DsButton.text(
          label: l.clear,
          semanticsIdentifier: 'yk_clear',
          onPressed: canClear ? _onClearPressed : null,
        ),
      ),
      children: [
        PinSecretField(
          controller: _serialsCtrl,
          identifier: 'yk_serials',
          wipeGeneration: _fieldGen,
          obscure: false,
          maxLines: 3,
          monospace: true,
          textDirection: TextDirection.ltr,
          labelText: l.pinYkSerialsLabel,
          hintText: '31415926, 27182818',
          helperText: l.pinYkSerialsHelp,
          errorText: serials.invalid.isEmpty
              ? null
              : l.pinYkSerialsInvalid(ltrIsolate(_quoteList(serials.invalid))),
          onChanged: _onSerialsChanged,
        ),
        if (serials.duplicates.isNotEmpty)
          YkNotice(
            l.pinYkSerialsDuplicates(ltrIsolate(serials.duplicates.join(', '))),
            identifier: 'yk_serials_duplicates',
          ),
        if (serials.leadingZero.isNotEmpty)
          YkNotice(
            l.pinYkSerialsLeadingZero(
                ltrIsolate(serials.leadingZero.join(', '))),
            kind: PinNoticeKind.warning,
            identifier: 'yk_serials_leading_zero',
          ),
        if (serials.tooMany)
          YkNotice(
            l.pinYkSerialsTooMany(kYkMaxSerials),
            kind: PinNoticeKind.warning,
            identifier: 'yk_serials_too_many',
          ),
        if (otpOn && serials.tooLongForOtp.isNotEmpty)
          YkNotice(
            l.pinYkSerialsOtpTooLong(
                ltrIsolate(serials.tooLongForOtp.join(', '))),
            kind: PinNoticeKind.warning,
            identifier: 'yk_serials_otp_too_long',
          ),
      ],
    );
  }

  /// Serial tokens are public, but anything pasted by mistake is shortened.
  static String _quoteList(List<String> tokens) => tokens
      .take(5)
      .map((t) => '“${t.length > 16 ? '${t.substring(0, 16)}…' : t}”')
      .join(', ');

  /// "1 · Source": Ledger seed · Master key · Random, one line on what it
  /// means; for Ledger the seed (or the way to PIN 24), and the master key
  /// whenever the values need one.
  Widget _sourceBlock(AppLocalizations l) {
    final ledger = _s.source == YkSource.ledger;
    return PinBlock(
      title: l.pinYkSectionSource,
      identifier: 'yk_source',
      children: [
        DsSegmented<YkSource>(
          segments: [
            DsSegment(YkSource.ledger, l.pinYkSourceLedger,
                semanticsIdentifier: 'yk_source_ledger'),
            DsSegment(YkSource.master, l.pinYkSourceMaster,
                semanticsIdentifier: 'yk_source_master'),
            DsSegment(YkSource.random, l.pinYkSourceRandom,
                semanticsIdentifier: 'yk_source_random'),
          ],
          selected: _s.source,
          onChanged: _setSource,
        ),
        YkFootnote(switch (_s.source) {
          YkSource.ledger => l.pinYkSourceLedgerFooter,
          YkSource.master => l.pinYkSourceMasterFooter,
          YkSource.random => l.pinYkSourceRandomFooter,
        }),
        if (ledger && _seed.hasSeed)
          YkNotice(
            l.pinYkUsingSeed(_seed.wordCount),
            kind: PinNoticeKind.ok,
            identifier: 'yk_seed_status',
          ),
        if (ledger && !_seed.hasSeed)
          PinGroup(children: [
            YkPadded((pad) => NavRow(
                  label: l.pinYkGoToPin24,
                  link: true,
                  identifier: 'yk_go_pin24',
                  padding: pad,
                  onTap: _openPin24,
                )),
          ]),
        if (_needsMaster) ..._masterField(l),
      ],
    );
  }

  /// The master key: pasted, masked, never shown; only whether it is long
  /// enough is said (no exact length while masked).
  List<Widget> _masterField(AppLocalizations l) {
    final text = _masterCtrl.text;
    Widget? status;
    if (text.isNotEmpty) {
      if (hasLoneSurrogate(text)) {
        status = PinNotice(l.pinYkMasterBroken, kind: PinNoticeKind.error);
      } else if (_masterBytes < ykMinMasterKeyLength) {
        status = PinNotice(l.pinYkMasterShort(ykMinMasterKeyLength),
            kind: PinNoticeKind.error);
      } else {
        status = PinNotice(l.pinYkMasterOk(ykMinMasterKeyLength),
            kind: PinNoticeKind.ok);
      }
    }
    return [
      PinSecretField(
        controller: _masterCtrl,
        identifier: 'yk_master_key',
        wipeGeneration: _fieldGen,
        textDirection: TextDirection.ltr,
        labelText: l.pinYkMasterLabel,
        hintText: l.pinYkMasterLabel,
        helperText: l.pinYkMasterFooter,
        onChanged: _onMasterChanged,
        onPasted: _onMenuPaste,
      ),
      if (status != null)
        Semantics(
          identifier: 'yk_master_bytes',
          container: true,
          child: Padding(
            padding:
                const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
            child: status,
          ),
        ),
    ];
  }

  String _charsetLabel(AppLocalizations l, Pin24Charset c) => switch (c) {
        Pin24Charset.upper => 'A-Z',
        Pin24Charset.lower => 'a-z',
        Pin24Charset.digits => '0-9',
        Pin24Charset.separators => l.pin24CharsetSeparators,
        Pin24Charset.specials => '#\$%@.[]{}',
      };

  /// The Ledger options: charsets (a sheet), the separate admin entry,
  /// where 25 and 41 come from (a picker), and the PINs still set by hand.
  List<Widget> _ledgerBlocks(AppLocalizations l) {
    final needsRest = ykLedgerNeedsRest(_s.phases, otpFromSerial: true);
    final nonDefault = pin24MaskOf(_s.mask) != ykLedgerDefaultMask;
    final needed = ykNeededFields(_s.phases);
    final charsets = _s.mask.isEmpty
        ? l.pinYkCharsetsNone
        : ltrIsolate([
            for (final c in Pin24Charset.values)
              if (_s.mask.contains(c)) _charsetLabel(l, c),
          ].join(' · '));
    final handSettable = [
      for (final f in kYkHandSettableFields)
        if (needed.contains(f)) f,
    ];
    return [
      PinBlock(
        title: l.pinYkSectionLedger,
        identifier: 'yk_ledger',
        children: [
          PinGroup(children: [
            YkPadded((pad) => ValueRow(
                  label: l.pinYkCharsets,
                  value: charsets,
                  weakened: _s.mask.isEmpty || nonDefault,
                  identifier: 'yk_mask',
                  padding: pad,
                  onTap: _openCharsets,
                )),
            YkPadded((pad) => SwitchRow(
                  label: l.pinYkSeparateAdmin,
                  value: _s.separateAdmin,
                  identifier: 'yk_separate_admin',
                  padding: pad,
                  onChanged: (v) {
                    _session.touch();
                    _s.separateAdmin = v;
                    _inputsChanged();
                  },
                )),
            if (needsRest)
              YkPadded((pad) => ValueRow(
                    label: l.pinYkLedgerRestRow,
                    value: _s.ledgerRest == YkMode.derived
                        ? l.pinYkSourceMaster
                        : l.pinYkSourceRandom,
                    identifier: 'yk_rest',
                    padding: pad,
                    onTap: _pickLedgerRest,
                  )),
          ]),
          if (_s.mask.isEmpty)
            YkNotice(l.pin24CharsetNone, kind: PinNoticeKind.warning)
          else if (nonDefault)
            YkNotice(
              l.pinYkLedgerMaskNonDefault,
              kind: PinNoticeKind.warning,
              identifier: 'yk_mask_nondefault',
            ),
          YkFootnote(l.pinYkSeparateAdminHelp),
        ],
      ),
      if (handSettable.isNotEmpty)
        PinBlock(
          title: l.pinYkHandSetTitle,
          identifier: 'yk_hand_set',
          footer: l.pinYkHandSetFooter,
          children: [
            PinGroup(children: [
              for (final f in handSettable)
                YkPadded((pad) => SwitchRow(
                      label: _fieldName(l, f),
                      value: _s.handSet.contains(f),
                      identifier: 'yk_hand_$f',
                      padding: pad,
                      onChanged: (v) => _toggleHandSet(f, v),
                    )),
            ]),
          ],
        ),
    ];
  }

  /// "2 · Applets": PIV always; OpenPGP, FIDO2, OATH and OTP switches; the
  /// OTP access code from the serial (fixed on with a Ledger seed).
  Widget _appletsBlock(AppLocalizations l) {
    const phases = [
      (YkPhase.openpgp, 'OpenPGP'),
      (YkPhase.fido2, 'FIDO2'),
      (YkPhase.oath, 'OATH'),
      (YkPhase.otp, 'OTP'),
    ];
    final ledger = _s.source == YkSource.ledger;
    final otp = _s.phases.contains(YkPhase.otp);
    return PinBlock(
      title: l.pinYkSectionApplets,
      identifier: 'yk_applets',
      children: [
        PinGroup(children: [
          YkStaticRow(
            label: 'PIV (PIN, PUK)',
            value: l.pinYkAlways,
            identifier: 'yk_phase_piv',
          ),
          for (final (phase, label) in phases)
            YkPadded((pad) => SwitchRow(
                  label: label,
                  value: _s.phases.contains(phase),
                  identifier: 'yk_phase_${phase.name}',
                  padding: pad,
                  onChanged: (_) => _togglePhase(phase),
                )),
          if (otp)
            YkPadded((pad) => SwitchRow(
                  label: l.pinYkOtpFromSerial,
                  value: _effectiveOtpFromSerial,
                  identifier: 'yk_otp_from_serial',
                  padding: pad,
                  // With a Ledger seed the codes always come from the serial.
                  trailing: ledger
                      ? Opacity(
                          opacity: Ds.disabledOpacity,
                          child: DsSwitchVisual(value: _effectiveOtpFromSerial),
                        )
                      : null,
                  onChanged: ledger
                      ? null
                      : (v) {
                          _session.touch();
                          _s.otpFromSerial = v;
                          _inputsChanged();
                        },
                )),
        ]),
        if (otp)
          YkFootnote(
              ledger ? l.pinYkOtpLedgerFooter : l.pinYkOtpFromSerialFooter),
      ],
    );
  }

  /// Random values exist nowhere else: say so on top, with Regenerate.
  Widget _randomBanner(AppLocalizations l) => Semantics(
        identifier: 'yk_random_warning',
        container: true,
        child: PinBanner(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.pinYkRandomBanner),
              const SizedBox(height: DsSize.s8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: DsButton.inline(
                  label: l.pinYkRegenerate,
                  onBanner: true,
                  semanticsIdentifier: 'yk_regenerate',
                  onPressed: _confirmRegenerate,
                ),
              ),
            ],
          ),
        ),
      );

  // ── Values ──

  /// A field's name on its row: "PIV PIN", "OpenPGP User PIN" … (product
  /// terms stay as they are; the rest is translated).
  String _fieldName(AppLocalizations l, String field) => switch (field) {
        '00' => 'PIV PIN',
        '14' => 'PIV PUK',
        '23' => l.pinYkFieldUserPin,
        '24' => l.pinYkFieldAdminPin,
        '25' => l.pinYkFieldResetCode,
        '34' => 'FIDO2 PIN',
        '41' => l.pinYkFieldOath,
        '45' => l.pinYkFieldOtp(1),
        '46' => l.pinYkFieldOtp(2),
        _ => '$field ${ykFields[field]?.name ?? ''}',
      };

  /// One "3 · Values · `serial`" box per key, then "Copy all as CSV…".
  List<Widget> _valueBlocks(AppLocalizations l, YkResponse result) {
    final handSet = {for (final k in result.keys) ...k.handSetFields}.toList()
      ..sort();
    final keys = result.keys;
    return [
      if (handSet.isNotEmpty)
        YkNotice(
          l.pinYkHandSetNote(ltrIsolate(handSet.join(', '))),
          identifier: 'yk_hand_set_note',
        ),
      for (var i = 0; i < keys.length; i++)
        PinBlock(
          identifier: 'yk_result_${keys[i].serial}',
          title: l.pinYkSectionValues(ltrIsolate(keys[i].serial)),
          footer: keys[i].entryNames.isNotEmpty
              ? l.pinYkEntries(ltrIsolate(keys[i].entryNames.join(' · ')))
              : (i == keys.length - 1 && _s.source != YkSource.ledger
                  ? l.pinYkPolicyFooter
                  : null),
          children: [
            if (keys[i].errorCode != null)
              YkNotice(l.pinYkKeyError, kind: PinNoticeKind.error)
            else
              PinGroup(children: [
                for (final f in keys[i].values.keys) _valueRow(l, keys[i], f),
              ]),
          ],
        ),
      _csvBlock(l),
    ];
  }

  String _originLabel(AppLocalizations l, YkOrigin? origin) => switch (origin) {
        YkOrigin.ledger => l.pinYkOriginLedger,
        YkOrigin.derived => l.pinYkOriginDerived,
        YkOrigin.random => l.pinYkOriginRandom,
        YkOrigin.serial => l.pinYkOriginSerial,
        null => '',
      };

  String _valueProblem(AppLocalizations l, YkValueProblem p) =>
      switch (p.kind) {
        YkValueProblemKind.length => p.field.min == p.field.max
            ? l.pinYkProblemLengthExact(p.length, p.field.min)
            : l.pinYkProblemLength(p.length, p.field.min, p.field.max),
        YkValueProblemKind.alphabet => l.pinYkProblemAlphabet,
      };

  String _ledgerProblem(AppLocalizations l, YkLedgerProblem p) {
    final limit = ykHardwareLimits[p.field]!;
    return switch (p.kind) {
      YkLedgerProblemKind.length =>
        l.pinYkLedgerProblemLength(p.byteLength, limit.min, limit.max),
      YkLedgerProblemKind.notPrintableAscii =>
        p.field == '00' || p.field == '14'
            ? l.pinYkLedgerProblemAscii8
            : l.pinYkLedgerProblemAscii,
      YkLedgerProblemKind.csvUnsafe => l.pinYkLedgerProblemCsv,
    };
  }

  /// The row's warnings. "The PIV PIN is part of field …" comes once per
  /// other field (usually 23, 24 and 34 at once), so those are merged into
  /// one warning that lists the fields.
  List<String> _warnings(AppLocalizations l, List<YkLedgerWarning> all) {
    final pivIn = [
      for (final w in all)
        if (w.kind == YkLedgerWarningKind.pivPinPartOfOtherSecret &&
            w.otherField != null)
          w.otherField!,
    ];
    return [
      if (pivIn.isNotEmpty)
        l.pinYkWarnPivInFields(
          pivIn.length,
          ltrIsolate([
            for (final f in pivIn) '$f (${ykFields[f]?.name ?? ''})',
          ].join(', ')),
        ),
      for (final w in all)
        if (w.kind != YkLedgerWarningKind.pivPinPartOfOtherSecret)
          switch (w.kind) {
            YkLedgerWarningKind.adminSharesPinsEntry => l.pinYkWarnAdminShares,
            YkLedgerWarningKind.pivPinPartOfOtherSecret => '', // merged above
          },
    ];
  }

  Widget _valueRow(AppLocalizations l, YkKeyResult k, String field) {
    final key = '${k.serial}/$field';
    final value = k.values[field]!;
    final problems = [
      for (final p in k.valueProblems[field] ?? const <YkValueProblem>[])
        _valueProblem(l, p),
      for (final p in k.ledgerProblems[field] ?? const <YkLedgerProblem>[])
        _ledgerProblem(l, p),
    ];
    return YkValueRow(
      id: '${k.serial}_$field',
      name: _fieldName(l, field),
      fieldId: '$field ${ykFields[field]!.name}',
      origin: _originLabel(l, k.origins[field]),
      value: value,
      shown: _revealed == key,
      sha: k.sha256Prefix[field],
      problems: problems,
      warnings: _warnings(l, k.warnings[field] ?? const <YkLedgerWarning>[]),
      copied: _copied == key,
      onToggle: () => _toggleReveal(key),
      // A value with a blocking problem must not reach a card or a
      // password manager.
      onCopy: problems.isEmpty ? () => _copyValue(key, value) : null,
    );
  }

  /// "Copy all as CSV…" (asks first, with the count), why it was refused,
  /// or that the copy clears in 60 s.
  Widget _csvBlock(AppLocalizations l) => PinBlock(
        identifier: 'yk_csv',
        footer: l.pinYkCsvFooter,
        children: [
          PinGroup(children: [
            YkActionRow(
              label: l.pinYkCopyAllCsv,
              identifier: 'yk_copy_csv',
              onTap: _copyCsv,
            ),
          ]),
          if (_csvRefusal != null)
            Semantics(
              identifier: 'yk_csv_refused',
              liveRegion: true,
              container: true,
              child: YkNotice(_csvRefusal!, kind: PinNoticeKind.error),
            ),
          if (_copied == _csvKey)
            YkNotice(l.pinCopiedClears, kind: PinNoticeKind.ok),
        ],
      );
}
