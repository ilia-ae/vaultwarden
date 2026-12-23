// PIN Shift on "Cover & Signal" (DESIGN.md §5.26, §9 B12, B36, B44, B53,
// §13 A2): the result plate, "1 · Base PIN", "2 · Shift vector" with
// "Saved vectors" under it, "3 · Options" and LEARN, placed per frame by
// [PinToolLayout]. The sheets (saved vectors, the add / edit form) live in
// pin_shift_sheets.dart, the Learn pages in pin_shift_learn.dart.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../demo_runtime.dart';
import '../../l10n/app_localizations.dart';
import '../../pin_tools/pin_shift.dart';
import '../../services/shift_vectors.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/kit/controls.dart';
import '../../ui/kit/faces.dart' show pinGroups;
import '../../ui/kit/rows.dart' hide ltrIsolate;
import '../../ui/kit/signal.dart';
import '../../ui/kit/surface.dart';
import '../../ui/pin/pin_kit.dart';
import 'pin_prefs.dart';
import 'pin_session.dart';
import 'pin_widgets.dart';

part 'pin_shift_learn.dart';
part 'pin_shift_sheets.dart';

/// PIN Shift: per-position modulo-10 shift of a PIN by a secret vector
/// (port of `crypto_tools/pin_shift_ui.py`, core in
/// `lib/pin_tools/pin_shift.dart`).
///
/// Mnemonic obfuscation, not a cipher. The PIN and a typed vector live only
/// in this widget's text controllers; they are cleared by every section wipe
/// (Wipe, background, 2 min idle, screenshot, leaving the tab) and when the
/// widget goes away. The result is hidden until "Show" and there is
/// deliberately no Copy (R11): the derived PIN is meant to be recomputed,
/// never written down. Errors report positions only, never the characters
/// typed. Weak-vector notices only appear while "Show base PIN and vector"
/// is on, and screen readers are given no hidden digits. The length is
/// remembered ([PinPrefs.pinShiftLength], this device only).
///
/// Vectors can be saved on this device under a name ([ShiftVectorStore]:
/// the keychain, encrypted with the Bitwarden account key; never the
/// preferences or the cloud) and chosen in the "Saved vectors" sheet; the
/// last choice is remembered by its random id. A saved vector is used
/// automatically and is never shown again — no eye, a masked line, a masked
/// breakdown column, no weak-vector notices, no digits in any semantics
/// label; to change it, the user enters a new one (Edit). It fixes the
/// length while chosen. The in-memory digits are dropped by every wipe and
/// read again on the next use; the saved vectors themselves survive wipes.
/// Experimental and off by default (Settings → PIN tools), vectors can also
/// be read from the Bitwarden vault ([ShiftVectorSource], memory only).
class PinShiftView extends ConsumerStatefulWidget {
  const PinShiftView({super.key});

  @override
  ConsumerState<PinShiftView> createState() => _PinShiftViewState();
}

/// One input after [normalizeInputDigits], checked against [length].
class _FieldCheck {
  _FieldCheck(String raw, this.length) : value = normalizeInputDigits(raw) {
    nonDigits = nonDigitPositions(value);
    runeLength = value.runes.length;
  }

  final int length;

  /// ASCII-normalized, stripped text (what goes to [shiftPin]).
  final String value;

  /// 1-based positions of characters that are not `0`–`9`.
  late final List<int> nonDigits;
  late final int runeLength;

  bool get isEmpty => value.isEmpty;
  bool get hasError => nonDigits.isNotEmpty;
  bool get tooLong => !isEmpty && !hasError && runeLength > length;
  bool get tooShort => !isEmpty && !hasError && runeLength < length;
  bool get ok => !isEmpty && !hasError && runeLength == length;
}

/// How far the saved vectors are known.
enum _Load {
  /// Being read (the tool just opened, or Retry).
  loading,

  /// Read (possibly none saved), or no store wired.
  ready,

  /// The keychain could not be read right now (Retry).
  error,

  /// Saved with another account's key, or damaged: can only be deleted.
  foreign,
}

/// The experimental vault reader.
enum _VaultLoad { off, loading, ready, error }

/// A vector the chooser offers: saved in the app or read from the vault.
class _Choice {
  _Choice(
    this.id,
    this.name,
    this.length, {
    required this.fromVault,
    this.digits,
  });

  final String id;
  final String name;
  final int length;
  final bool fromVault;

  /// The digits while in memory: dropped by every wipe and dispose, read
  /// again on the next use. Never rendered.
  String? digits;
}

/// The add / edit form of a saved vector (a sheet).
class _Form {
  const _Form({this.editId, this.editName, this.fromTyped = false});

  /// The saved vector being edited; null for a new one.
  final String? editId;

  /// Its name when the form opened (the sheet's title).
  final String? editName;

  /// Opened with the vector typed by hand: saving it clears that field.
  final bool fromTyped;

  bool get isNew => editId == null;
}

/// What the plate shows.
enum _Plate {
  /// Nothing typed: "Enter a base PIN and a vector".
  empty,

  /// Typed, not complete: "•••• ••••", updates as you type.
  typing,

  /// A field reports an error: "Fix the marked fields".
  errors,

  /// The derived PIN (hidden until Show) and the round trip.
  ready,
}

/// The plate's state and, when [ready], the computation.
class _Outcome {
  const _Outcome(this.state,
      {this.input, this.vector, this.output, this.roundTrip = false});

  final _Plate state;
  final String? input;
  final String? vector;
  final String? output;
  final bool roundTrip;

  bool get ready => state == _Plate.ready;
}

/// Rebuilds the open sheets of the view with it.
class _Revision extends ChangeNotifier {
  void bump() => notifyListeners();
}

class _PinShiftViewState extends ConsumerState<PinShiftView> {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final PinSession _session;
  VoidCallback? _unregisterProbe;

  final _pinCtrl = TextEditingController();
  final _vecCtrl = TextEditingController();
  final _pinFocus = FocusNode(debugLabel: 'pin_shift_pin');
  final _vecFocus = FocusNode(debugLabel: 'pin_shift_vector');

  /// Where the chosen length is kept (loaded by the PIN host before any
  /// tool is built).
  PinPrefs? _prefs;

  /// Where saved vectors live; `null` = saving is not offered.
  ShiftVectorStore? _store;

  /// The experimental vault reader; `null` = not offered.
  ShiftVectorSource? _source;

  bool _decode = false;
  int _length = kPinShiftDefaultLength;

  // Reveal toggles: off on every visit and after every wipe. "Show base PIN
  // and vector" is both eyes at once.
  bool _showPin = false;
  bool _showVector = false;
  bool _showResult = false;

  /// Bumped by every wipe: the fields are rebuilt with an empty undo
  /// history.
  int _fieldGen = 0;

  // ── Saved vectors ──

  _Load _load = _Load.ready;

  /// Why the saved set cannot be opened ([_Load.foreign]).
  ShiftVectorFailure? _foreign;

  /// Saved in the app, in saved order.
  List<_Choice> _local = const [];

  /// Read from the vault (experimental), sorted by name.
  List<_Choice> _vault = const [];
  bool _vaultOn = false;
  _VaultLoad _vaultLoad = _VaultLoad.off;

  /// The chosen vector's id; null = typed by hand.
  String? _selectedId;

  /// The user chose something on this visit: a late load does not change it.
  bool _picked = false;

  // ── The add / edit form (a sheet) ──

  _Form? _form;
  final _nameCtrl = TextEditingController();
  final _formVecCtrl = TextEditingController();

  /// The form's own length (Generate, and what its vector must match).
  int _formLength = kPinShiftDefaultLength;
  bool _showFormVector = false;

  /// The form shows its length list instead of the fields.
  bool _formPicking = false;

  /// The form's vector was generated here (shown once, until saved).
  bool _generated = false;

  /// The last save from the form failed (said in the form).
  bool _formFailed = false;

  /// A save or delete is running.
  bool _busy = false;
  bool _reloading = false;

  /// Bumped by every keychain / vault call: a late answer of an older one
  /// is ignored.
  int _loadGen = 0;
  int _vaultGen = 0;

  /// Bumped by every wipe: digits read before one are not kept.
  int _wipeCount = 0;

  /// The open sheets rebuild with the view.
  final _sheets = _Revision();

  /// The control a sheet was opened from (its half on the unfolded Duo):
  /// follow-up sheets and alerts open there too.
  BuildContext? _anchor;

  @override
  void initState() {
    super.initState();
    _sessionSub = ref.listenManual(pinSessionProvider, (_, __) {});
    _session = _sessionSub.read();
    _session.wipes.addListener(_onWipe);
    _unregisterProbe = _session.registerContentProbe(_hasContent);
    for (final f in [_pinFocus, _vecFocus]) {
      f.addListener(_onFocus);
    }
    _prefs = ref.read(pinPrefsProvider).valueOrNull;
    _length = _prefs?.pinShiftLength ?? kPinShiftDefaultLength;
    _store = ref.read(shiftVectorStoreProvider);
    _source = ref.read(shiftVectorSourceProvider);
    _vaultOn = _wantVault;
    if (_store != null) {
      _load = _Load.loading;
      unawaited(_loadSaved());
    }
    if (_vaultOn) {
      _vaultLoad = _VaultLoad.loading;
      unawaited(_fetchVault());
    }
    if (ref.read(pinDemoFillProvider)) _fillDemo();
    _session.touch();
  }

  /// Screenshot builds (`DEMO_PIN=fill`): the demo PIN and vector, typed by
  /// hand at their own length, and the result already shown, as on B12 /
  /// B36 / B44 (§7 "revealed result 4819 0273"); the inputs stay masked.
  /// Not saved anywhere (not even the length); a wipe clears them and hides
  /// the result as usual (R11 holds again from then on).
  void _fillDemo() {
    _length = clampPinShiftLength(kDemoShiftPin.length);
    _decode = false;
    // Typing by hand even if a saved vector shows up later.
    _picked = true;
    _selectedId = null;
    _pinCtrl.text = kDemoShiftPin;
    _vecCtrl.text = kDemoShiftVector;
    _showResult = true;
  }

  @override
  void dispose() {
    _session.wipes.removeListener(_onWipe);
    _unregisterProbe?.call();
    _sessionSub.close();
    for (final c in [..._local, ..._vault]) {
      c.digits = null;
    }
    // The page's own fields are gone by now; a sheet's (the form) may still
    // listen to its controllers, so those are not changed here.
    _pinCtrl.clear();
    _vecCtrl.clear();
    for (final c in [_pinCtrl, _vecCtrl, _nameCtrl, _formVecCtrl]) {
      c.dispose();
    }
    for (final f in [_pinFocus, _vecFocus]) {
      f.removeListener(_onFocus);
      f.dispose();
    }
    _sheets.dispose();
    // Never let iOS/Android offer to save what was typed as a password.
    TextInput.finishAutofillContext(shouldSave: false);
    super.dispose();
  }

  /// Every change also rebuilds the open sheets (they show this state).
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sheets.bump();
  }

  void _onFocus() {
    // A short value is reported once its field loses focus.
    if (mounted) setState(() {});
  }

  List<_Choice> get _choices => [..._local, ..._vault];

  /// The chosen saved or vault vector; null when typing by hand (or while
  /// the chosen one is not known yet).
  _Choice? get _selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final c in _choices) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Whether a chosen vector (rather than the field) feeds the result.
  bool get _usingSaved => _selected != null;

  /// A chosen vector fixes the length.
  bool get _lengthLocked => _usingSaved;

  /// Whether saving is possible now (the saved set is open).
  bool get _canSave => _store != null && _load == _Load.ready;

  bool get _full => _local.length >= kMaxShiftVectors;

  /// "Show base PIN and vector": both fields shown ("Show base PIN" with a
  /// saved vector, which is never shown).
  bool get _reveal => _showPin && (_usingSaved || _showVector);

  /// The vault is offered and switched on (Settings → PIN tools).
  bool get _wantVault =>
      _source != null &&
      _store != null &&
      (_prefs?.pinShiftVaultRead ?? false);

  /// Where follow-up sheets and alerts open.
  BuildContext get _at {
    final a = _anchor;
    return a != null && a.mounted ? a : context;
  }

  bool _hasContent() =>
      _pinCtrl.text.isNotEmpty ||
      _vecCtrl.text.isNotEmpty ||
      _nameCtrl.text.isNotEmpty ||
      _formVecCtrl.text.isNotEmpty;

  void _onWipe() {
    final event = _session.wipes.value;
    if (event == null || !mounted) return;
    // A seed-only wipe (PIN 24) has nothing to clear here.
    if (event.scope == PinWipeScope.seed) return;
    _clearInputs();
    // The vault setting may have changed while the tab was away.
    _syncVault();
  }

  void _clearInputs() {
    for (final c in [_pinCtrl, _vecCtrl, _nameCtrl, _formVecCtrl]) {
      c.clear();
    }
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _fieldGen++;
      _showPin = false;
      _showVector = false;
      _showResult = false;
      _showFormVector = false;
      // The saved vectors stay stored; their digits leave memory and are
      // read again on the next use. An open form is dropped (its sheet is
      // closed by the wipe).
      _wipeCount++;
      for (final c in _choices) {
        c.digits = null;
      }
      _form = null;
      _formPicking = false;
      _generated = false;
      _formFailed = false;
    });
    final chosen = _selected;
    if (chosen != null) _useLength(chosen.length);
  }

  void _edited(String _) {
    _session.touch();
    setState(() {});
  }

  void _pinEdited(String value) {
    _edited(value);
    _reloadIfDropped();
  }

  void _setDecode(bool decode) {
    _session.touch();
    setState(() => _decode = decode);
  }

  void _setLength(int length) {
    _session.touch();
    if (_lengthLocked) return;
    _useLength(length);
  }

  /// Shows [length] and remembers it on this device.
  void _useLength(int length) {
    final clamped = clampPinShiftLength(length);
    if (clamped != _length) setState(() => _length = clamped);
    final prefs = _prefs;
    if (prefs != null && prefs.pinShiftLength != clamped) {
      unawaited(prefs.setPinShiftLength(clamped));
    }
  }

  void _setReveal(bool on) {
    _session.touch();
    setState(() {
      _showPin = on;
      // With a saved vector the switch is "Show base PIN" only: a vector
      // typed by hand later is not shown by it.
      if (!_usingSaved) _showVector = on;
    });
  }

  /// "Show base PIN and vector" (with a saved vector: "Show base PIN").
  String _revealLabel(AppLocalizations l) =>
      switch ((_decode, _usingSaved)) {
        (false, false) => l.pinShiftShowBoth,
        (true, false) => l.pinShiftShowBothDecode,
        (false, true) => l.pinShiftShowPinOnly,
        (true, true) => l.pinShiftShowPinOnlyDecode,
      };

  void _toggleResult() {
    _session.touch();
    setState(() => _showResult = !_showResult);
  }

  void _message(String text, {PinMessageKind kind = PinMessageKind.info}) =>
      ref.read(pinMessagesProvider.notifier).show(
          PinMessage(text, kind: kind, identifier: 'pin_shift_message'));

  // ── Saved vectors: keychain and vault ──

  /// Reads the saved vectors. A keychain that cannot be read (locked device,
  /// keystore failure) is an error with Retry, never "nothing saved".
  Future<void> _loadSaved() async {
    final store = _store;
    if (store == null) return;
    final gen = ++_loadGen;
    final wipes = _wipeCount;
    List<ShiftVector>? vectors;
    ShiftVectorFailure? failure;
    try {
      vectors = await store.load();
    } on ShiftVectorException catch (e) {
      failure = e.failure;
    } catch (_) {
      failure = ShiftVectorFailure.unavailable;
    }
    if (!mounted || gen != _loadGen) return;
    setState(() {
      if (vectors != null) {
        _load = _Load.ready;
        _foreign = null;
        _local = [
          for (final v in vectors)
            _Choice(v.id, v.name, v.length,
                fromVault: false,
                // A wipe while the keychain answered: keep the list, not the
                // digits.
                digits: wipes == _wipeCount ? v.vector : null),
        ];
      } else if (failure == ShiftVectorFailure.otherAccount ||
          failure == ShiftVectorFailure.corrupt) {
        _load = _Load.foreign;
        _foreign = failure;
        _local = const [];
      } else {
        _load = _Load.error;
      }
    });
    _restoreSelection();
  }

  /// Reads the vault's vectors (experimental). The caller sets
  /// [_vaultLoad] to loading.
  Future<void> _fetchVault() async {
    final source = _source;
    if (source == null || !_vaultOn) return;
    final gen = ++_vaultGen;
    final wipes = _wipeCount;
    List<ShiftVector>? vectors;
    try {
      vectors = await source.fetch();
    } catch (_) {
      // Network, server or a locked vault: never shown as text.
    }
    if (!mounted || gen != _vaultGen || !_vaultOn) return;
    setState(() {
      if (vectors == null) {
        _vaultLoad = _VaultLoad.error;
      } else {
        _vaultLoad = _VaultLoad.ready;
        _vault = [
          for (final v in vectors)
            _Choice(v.id, v.name, v.length,
                fromVault: true, digits: wipes == _wipeCount ? v.vector : null),
        ];
      }
    });
    _restoreSelection();
  }

  /// Follows the vault setting (read on open and after every wipe: it is
  /// changed in Settings → PIN tools, away from this tab).
  void _syncVault() {
    final want = _wantVault;
    if (want == _vaultOn) return;
    setState(() {
      _vaultOn = want;
      _vaultGen++;
      if (want) {
        _vaultLoad = _VaultLoad.loading;
      } else {
        _vaultLoad = _VaultLoad.off;
        _vault = const [];
        if (_selectedId?.startsWith('vault:') ?? false) {
          _selectedId = _local.isEmpty ? null : _local.first.id;
        }
      }
    });
    if (want) unawaited(_fetchVault());
    final chosen = _selected;
    if (chosen != null) _useLength(chosen.length);
  }

  /// The first use after a wipe reads the chosen vector again.
  void _reloadIfDropped() {
    final chosen = _selected;
    if (chosen == null || chosen.digits != null || _reloading) return;
    _reloading = true;
    final Future<void> reload;
    if (chosen.fromVault) {
      setState(() => _vaultLoad = _VaultLoad.loading);
      reload = _fetchVault();
    } else {
      reload = _loadSaved();
    }
    unawaited(reload.whenComplete(() => _reloading = false));
  }

  void _retryLoad() {
    _session.touch();
    setState(() => _load = _Load.loading);
    unawaited(_loadSaved());
  }

  void _retryVault() {
    _session.touch();
    setState(() => _vaultLoad = _VaultLoad.loading);
    unawaited(_fetchVault());
  }

  /// Once the vectors are known: the remembered choice (by id), else the
  /// first saved vector, else typing by hand — unless the user already
  /// chose on this visit.
  void _restoreSelection() {
    if (_picked || !mounted) return;
    final remembered = _prefs?.pinShiftSelected;
    String? id;
    if (remembered == PinPrefs.shiftManual) {
      id = null;
    } else if (remembered != null && _choices.any((c) => c.id == remembered)) {
      id = remembered;
    } else if (remembered != null &&
        remembered.startsWith('vault:') &&
        _vaultLoad == _VaultLoad.loading) {
      return; // wait for the vault
    } else {
      id = _local.isEmpty ? null : _local.first.id;
    }
    _applySelection(id);
  }

  void _applySelection(String? id) {
    if (_selectedId != id) setState(() => _selectedId = id);
    final chosen = _selected;
    if (chosen != null) _useLength(chosen.length);
  }

  /// The user chose a vector (or "Type by hand").
  void _pick(String? id) {
    _session.touch();
    _picked = true;
    _applySelection(id);
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setPinShiftSelected(id ?? PinPrefs.shiftManual));
    }
    _reloadIfDropped();
  }

  // ── Form: add / edit (a sheet) ──

  /// Opens the form: a new vector ([vector] carries one typed by hand) or
  /// [editId]'s name and a new vector (empty keeps the saved one).
  Future<void> _openForm({String? editId, String vector = ''}) async {
    if (!_canSave || _form != null || _busy) return;
    _session.touch();
    _Choice? editing;
    for (final c in _local) {
      if (c.id == editId) editing = c;
    }
    if (editId != null && editing == null) return;
    _nameCtrl.text = editing?.name ?? '';
    _formVecCtrl.text = vector;
    final form = _Form(
        editId: editing?.id,
        editName: editing?.name,
        fromTyped: vector.isNotEmpty);
    setState(() {
      _form = form;
      _formLength = editing?.length ?? _length;
      _showFormVector = false;
      _formPicking = false;
      _generated = false;
      _formFailed = false;
    });
    await showPinSheet<void>(
      context: _at,
      session: _session,
      // The name field takes the keyboard at once: on Stand / Desk the
      // form opens in the top half, clear of it.
      anchorPoint: pinInputAnchorPoint(_at),
      builder: (_) => _FormSheet(view: this, form: form),
    );
    // Cancelled or swiped away (a wipe has already dropped it, a save has
    // closed it).
    if (mounted && identical(_form, form)) _closeForm();
  }

  void _closeForm() {
    _nameCtrl.clear();
    _formVecCtrl.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _form = null;
      _showFormVector = false;
      _formPicking = false;
      _generated = false;
      _formFailed = false;
    });
  }

  void _formEdited(String _) {
    _session.touch();
    setState(() {});
  }

  /// Names are capped ([kMaxShiftVectorNameLength]), pasted ones too.
  void _nameEdited(String value) {
    final chars = value.characters;
    if (chars.length > kMaxShiftVectorNameLength) {
      final capped = chars.take(kMaxShiftVectorNameLength).toString();
      _nameCtrl.value = TextEditingValue(
        text: capped,
        selection: TextSelection.collapsed(offset: capped.length),
      );
    }
    _formEdited(value);
  }

  void _formVectorEdited(String value) {
    if (_generated) _generated = false;
    _formEdited(value);
  }

  void _toggleFormVector() {
    _session.touch();
    setState(() => _showFormVector = !_showFormVector);
  }

  void _setFormPicking(bool picking) {
    _session.touch();
    if (picking) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _formPicking = picking);
  }

  void _setFormLength(int length) {
    _session.touch();
    setState(() {
      _formLength = clampPinShiftLength(length);
      _formPicking = false;
    });
  }

  /// Why the form's name cannot be saved; null when it can (an empty name
  /// only disables Save).
  String? _nameProblem(AppLocalizations l) {
    final name = normalizeShiftVectorName(_nameCtrl.text);
    if (name.isEmpty) return null;
    final editId = _form?.editId;
    final taken =
        _local.any((c) => c.id != editId && sameShiftVectorName(c.name, name));
    return taken ? l.pinShiftNameTaken : null;
  }

  /// The form's vector error: positions only; a wrong length once typed
  /// ([typing]: its field has focus).
  String? _formVectorError(AppLocalizations l, {required bool typing}) {
    final form = _form;
    if (form == null || (!form.isNew && _formVecCtrl.text.isEmpty)) {
      return null;
    }
    return _fieldError(_FieldCheck(_formVecCtrl.text, _formLength),
        typing: typing,
        nonDigit: l.pinShiftVectorNonDigit,
        wrongLength: l.pinShiftVectorLengthWarning);
  }

  bool _formReady(AppLocalizations l) {
    final form = _form;
    if (form == null || _busy) return false;
    final name = normalizeShiftVectorName(_nameCtrl.text);
    if (name.isEmpty || _nameProblem(l) != null) return false;
    if (!form.isNew && _formVecCtrl.text.isEmpty) return true;
    return _FieldCheck(_formVecCtrl.text, _formLength).ok;
  }

  void _generate() {
    _session.touch();
    final r = Random.secure();
    _formVecCtrl.text = List.generate(_formLength, (_) => r.nextInt(10)).join();
    setState(() {
      _showFormVector = true;
      _generated = true;
    });
  }

  Future<void> _saveForm(BuildContext sheet) async {
    final store = _store;
    final form = _form;
    final l = AppLocalizations.of(context)!;
    if (store == null || form == null || !_formReady(l)) return;
    _session.touch();
    FocusManager.instance.primaryFocus?.unfocus();
    final name = normalizeShiftVectorName(_nameCtrl.text);
    final keep = !form.isNew && _formVecCtrl.text.isEmpty;
    final vector =
        keep ? null : _FieldCheck(_formVecCtrl.text, _formLength).value;
    _loadGen++; // an older read must not undo this
    setState(() {
      _busy = true;
      _formFailed = false;
    });
    final String id;
    try {
      // Always from the stored set: the digits in memory may be dropped.
      final current = await store.load();
      if (form.isNew) {
        if (current.length >= kMaxShiftVectors) throw StateError('full');
        id = newShiftVectorId();
        await store.save(
            [...current, ShiftVector(id: id, name: name, vector: vector!)]);
      } else {
        id = form.editId!;
        await store.save([
          for (final v in current)
            v.id == id ? v.copyWith(name: name, vector: vector) : v,
        ]);
      }
    } catch (_) {
      // The form stays open and says so.
      if (mounted) {
        setState(() {
          _busy = false;
          _formFailed = identical(_form, form);
        });
      }
      return;
    }
    if (!mounted) return;
    _nameCtrl.clear();
    _formVecCtrl.clear();
    // The typed vector now lives in the store only.
    if (form.fromTyped) _vecCtrl.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _busy = false;
      if (identical(_form, form)) {
        _form = null;
        _showFormVector = false;
        _formPicking = false;
        _generated = false;
      }
      _picked = true;
      _selectedId = id;
    });
    if (sheet.mounted) Navigator.of(sheet).pop();
    final prefs = _prefs;
    if (prefs != null) unawaited(prefs.setPinShiftSelected(id));
    await _loadSaved();
    if (!mounted) return;
    // The page takes the saved vector's length (the form had its own).
    _applySelection(_selectedId);
    unawaited(HapticFeedback.mediumImpact());
    _message(
        form.isNew ? l.pinShiftVectorSavedSnack : l.pinShiftVectorUpdatedSnack);
  }

  // ── Delete, discard, keep a vault vector ──

  Future<void> _deleteChosen() async {
    final store = _store;
    final chosen = _selected;
    if (store == null || chosen == null || chosen.fromVault || _busy) return;
    _session.touch();
    final l = AppLocalizations.of(context)!;
    final confirmed = await showPinAlert(
      context: _at,
      session: _session,
      title: l.pinShiftVectorDeleteNamedTitle(chosen.name),
      body: l.pinShiftVectorDeleteBody,
      confirmLabel: l.pinShiftVectorDelete,
      confirmId: 'pin_shift_vector_delete_confirm',
      cancelId: 'pin_shift_vector_delete_cancel',
    );
    if (!confirmed || !mounted) return;
    _session.touch();
    _loadGen++;
    setState(() => _busy = true);
    try {
      final current = await store.load();
      await store.save([
        for (final v in current)
          if (v.id != chosen.id) v,
      ]);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      _message(l.pinShiftVectorDeleteError, kind: PinMessageKind.danger);
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _local = [
        for (final c in _local)
          if (c.id != chosen.id) c,
      ];
      _picked = true;
      _selectedId = _local.isEmpty ? null : _local.first.id;
    });
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setPinShiftSelected(_selectedId ?? PinPrefs.shiftManual));
    }
    final next = _selected;
    if (next != null) _useLength(next.length);
    unawaited(HapticFeedback.mediumImpact());
    _message(l.pinShiftVectorDeletedSnack);
  }

  /// Deletes a set that cannot be opened (another account, damaged).
  Future<void> _discardForeign() async {
    final store = _store;
    if (store == null || _load != _Load.foreign || _busy) return;
    _session.touch();
    final l = AppLocalizations.of(context)!;
    final confirmed = await showPinAlert(
      context: _at,
      session: _session,
      title: l.pinShiftVectorsDiscardTitle,
      body: l.pinShiftVectorsDiscardBody,
      confirmLabel: l.pinShiftVectorDelete,
      confirmId: 'pin_shift_vectors_discard_confirm',
      cancelId: 'pin_shift_vectors_discard_cancel',
    );
    if (!confirmed || !mounted) return;
    _loadGen++;
    setState(() => _busy = true);
    try {
      await store.discard();
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      _message(l.pinShiftVectorDeleteError, kind: PinMessageKind.danger);
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _load = _Load.ready;
      _foreign = null;
      _local = const [];
    });
    _message(l.pinShiftVectorDeletedSnack);
  }

  /// Saves the chosen vault vector in the app under its name.
  Future<void> _keepVaultVector() async {
    final store = _store;
    final chosen = _selected;
    final digits = chosen?.digits;
    if (store == null || chosen == null || !chosen.fromVault) return;
    if (digits == null || _busy || !_canSave || _full) return;
    _session.touch();
    final l = AppLocalizations.of(context)!;
    _loadGen++;
    setState(() => _busy = true);
    final String id;
    try {
      final current = await store.load();
      if (current.length >= kMaxShiftVectors) throw StateError('full');
      id = newShiftVectorId();
      await store.save([
        ...current,
        ShiftVector(
          id: id,
          name: uniqueShiftVectorName(chosen.name, current),
          vector: digits,
        ),
      ]);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      _message(l.pinShiftVectorSaveError, kind: PinMessageKind.danger);
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _picked = true;
      _selectedId = id;
    });
    final prefs = _prefs;
    if (prefs != null) unawaited(prefs.setPinShiftSelected(id));
    await _loadSaved();
    if (!mounted) return;
    _applySelection(_selectedId);
    unawaited(HapticFeedback.mediumImpact());
    _message(l.pinShiftVectorSavedSnack);
  }

  // ── Sheets and pickers ──

  Future<void> _openSaved(BuildContext at) {
    _session.touch();
    _anchor = at;
    return showPinSheet<void>(
      context: at,
      session: _session,
      builder: (_) => _SavedSheet(view: this),
    );
  }

  /// Closes the "Saved vectors" sheet, then runs [then] (one sheet or alert
  /// at a time, §3.7).
  void _fromSaved(BuildContext sheet, VoidCallback then) {
    if (sheet.mounted) Navigator.of(sheet).pop();
    then();
  }

  Future<void> _pickLength(BuildContext at) async {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    final length = await showPinPicker<int>(
      context: at,
      session: _session,
      title: l.pinShiftSectionLength,
      choices: [
        for (var n = kShiftMinLength; n <= kShiftMaxLength; n++)
          PinChoice(n, l.pinShiftDigitsCount(n),
              identifier: 'pin_shift_len_$n'),
      ],
      selected: _length,
      footer: l.pinShiftLengthMustMatch,
    );
    if (length == null || !mounted) return;
    _setLength(length);
  }

  // ── Build ──

  /// The error under a field: non-digit positions (never the characters),
  /// or a wrong length — a short value only once its field has lost focus
  /// (it is still being typed, B53).
  static String? _fieldError(
    _FieldCheck check, {
    required bool typing,
    required String Function(String positions) nonDigit,
    required String Function(int actual, int expected) wrongLength,
  }) {
    if (check.hasError) return nonDigit(ltrIsolate(check.nonDigits.join(', ')));
    if (check.tooLong || (check.tooShort && !typing)) {
      return wrongLength(check.runeLength, check.length);
    }
    return null;
  }

  _Outcome _outcome(_FieldCheck pin, _FieldCheck? vec, {required bool errors}) {
    if (errors) return const _Outcome(_Plate.errors);
    if (pin.ok && vec != null && vec.ok) {
      try {
        final output = shiftPin(pin.value, vec.value, decode: _decode);
        final back = shiftPin(output, vec.value, decode: !_decode);
        return _Outcome(_Plate.ready,
            input: pin.value,
            vector: vec.value,
            output: output,
            roundTrip: back == pin.value);
      } on PinShiftException {
        // Unreachable after the checks above; never show the core's text.
        return const _Outcome(_Plate.errors);
      }
    }
    final nothing = pin.isEmpty && (_usingSaved || vec == null || vec.isEmpty);
    return _Outcome(nothing ? _Plate.empty : _Plate.typing);
  }

  /// The plate's empty line for the direction and the vector in use.
  String _emptyText(AppLocalizations l) => switch ((_decode, _usingSaved)) {
        (false, false) => l.pinShiftEmptyBase,
        (true, false) => l.pinShiftEmptyDerived,
        (false, true) => l.pinShiftEmptyBaseSaved,
        (true, true) => l.pinShiftEmptyDerivedSaved,
      };

  /// The fields' errors and the computation (the page, the breakdown).
  ({String? pinError, String? vecError, _Outcome outcome}) _state(
      AppLocalizations l) {
    final saved = _selected;
    final pin = _FieldCheck(_pinCtrl.text, _length);
    final _FieldCheck? vec;
    if (saved != null) {
      final digits = saved.digits;
      vec = digits == null ? null : _FieldCheck(digits, _length);
    } else {
      vec = _load == _Load.loading ? null : _FieldCheck(_vecCtrl.text, _length);
    }
    final pinError = _fieldError(pin,
        typing: _pinFocus.hasFocus,
        nonDigit: l.pinShiftPinNonDigit,
        wrongLength: l.pinShiftPinLengthWarning);
    // A saved vector is checked when saved; it has no field to mark.
    final vecError = saved != null || vec == null
        ? null
        : _fieldError(vec,
            typing: _vecFocus.hasFocus,
            nonDigit: l.pinShiftVectorNonDigit,
            wrongLength: l.pinShiftVectorLengthWarning);
    return (
      pinError: pinError,
      vecError: vecError,
      outcome: _outcome(pin, vec, errors: pinError != null || vecError != null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final chosen = _selected;
    final pinName = _decode ? l.pinShiftFieldDerived : l.pinShiftFieldBase;
    final (:pinError, :vecError, :outcome) = _state(l);
    return PinToolLayout(
      identifier: 'pin_shift_view',
      plate: _plate(l, outcome, chosen),
      fields: [
        PinBlock(
          title: '1 · $pinName',
          children: [_pinField(l, pinName, pinError)],
        ),
        PinBlock(
          title: '2 · ${l.pinShiftSectionVector}',
          children: [
            _vectorInput(l, chosen, vecError),
            ..._weakNotices(l, outcome),
          ],
        ),
      ],
      fieldsTail: [if (_store != null) _savedRow(l)],
      rest: [_options(l)],
      learn: [
        _learnRow(l.pinShiftBreakdownTitle, 'pin_shift_breakdown',
            _openBreakdown),
        _learnRow(l.pinShiftPaperTitle, 'pin_shift_paper', _openPaper),
        _learnRow(l.pinShiftThreatLearn, 'pin_shift_threat', _openThreat),
      ],
    );
  }

  // ── Plate (§5.26) ──

  Widget _plate(AppLocalizations l, _Outcome r, _Choice? chosen) {
    // The result always says which saved vector made it.
    final caption = chosen == null
        ? l.pinShiftSectionResult
        : l.pinShiftSectionResultFor(chosen.name);
    final direction = Directionality.of(context);
    final hidden = !_showResult;
    final digits = l.pinShiftDigitsCount(_length);
    Widget? status;
    final Widget value;
    final String semantics;
    var identifier = 'pin_shift_output';
    var actions = const <Widget>[];
    switch (r.state) {
      case _Plate.ready:
        status = _roundTrip(l, r.roundTrip);
        value = _PlateValue.digits(r.output!, hidden: hidden);
        // Screen readers get the digits only while they are shown.
        semantics = hidden
            ? l.pinShiftResultHiddenSemantics(digits)
            : '$caption: ${r.output!.split('').join(' ')}';
        actions = [_showButton(l)];
      case _Plate.typing:
        status = hidden ? PinPlate.hiddenStatus(context) : null;
        value = _PlateValue.digits('•' * _length, hidden: true);
        semantics = l.pinShiftResultPendingSemantics;
        actions = [_showButton(l)];
      case _Plate.empty:
        status = hidden ? PinPlate.hiddenStatus(context) : null;
        value = _PlateValue.text(_emptyText(l), direction: direction);
        semantics = _emptyText(l);
      case _Plate.errors:
        value = _PlateValue.text(l.pinShiftFixFields, direction: direction);
        semantics = l.pinShiftFixFields;
        identifier = 'pin_shift_fix_errors';
    }
    return PinPlate(
      caption: caption,
      status: status,
      value: value,
      actions: actions,
      meta: hidden
          ? l.pinUpdatesAsYouType
          : (_decode
              ? l.pinShiftMetaDecode(digits)
              : l.pinShiftMetaEncode(digits)),
      semanticLabel: semantics,
      identifier: identifier,
    );
  }

  /// "Round-trip OK" (success, §1.5: an outcome) or the caution mismatch;
  /// VoiceOver reads the full sentence.
  Widget _roundTrip(AppLocalizations l, bool ok) {
    final chip = DsChip(ok ? ChipKind.success : ChipKind.newIp,
        ok ? l.pinShiftRoundTripChip : l.pinShiftRoundTripMismatchChip);
    return Semantics(
      identifier: 'pin_shift_roundtrip',
      container: true,
      label: ok
          ? (_decode ? l.pinShiftRoundTripOkDecode : l.pinShiftRoundTripOk)
          : l.pinShiftRoundTripMismatch,
      excludeSemantics: true,
      child: chip,
    );
  }

  /// Show / Hide: the result's own reveal (no Copy on PIN Shift, R11).
  Widget _showButton(AppLocalizations l) => DsButton.inline(
        label: _showResult ? l.pinHide : l.pinShow,
        glyph: _showResult ? AppGlyph.eyeSlash : AppGlyph.eye,
        semanticLabel: _showResult
            ? l.pinHideField(l.pinShiftSectionResult)
            : l.pinShowField(l.pinShiftSectionResult),
        semanticsIdentifier: 'pin_result_show',
        onPressed: _toggleResult,
      );

  // ── Fields ──

  Widget _pinField(AppLocalizations l, String name, String? error) =>
      PinSecretField(
        controller: _pinCtrl,
        focusNode: _pinFocus,
        identifier: 'pin_shift_pin',
        wipeGeneration: _fieldGen,
        obscure: !_showPin,
        pasteOnlyMenu: true,
        monospace: true,
        textDirection: TextDirection.ltr,
        keyboardType: TextInputType.number,
        labelText: name,
        hintText: l.pinShiftDigitsCount(_length),
        errorText: error,
        onChanged: _pinEdited,
        suffixIcon: PinEyeToggle(
          identifier: 'pin_shift_pin_eye',
          shown: _showPin,
          showLabel: l.pinShowField(name),
          hideLabel: l.pinHideField(name),
          onPressed: () {
            _session.touch();
            setState(() => _showPin = !_showPin);
          },
        ),
      );

  /// The vector typed by hand, or the chosen saved / vault vector as a
  /// masked line (never its digits, no eye), or the keychain being read.
  Widget _vectorInput(AppLocalizations l, _Choice? chosen, String? error) {
    if (_load == _Load.loading) return const _LoadingLine();
    if (chosen != null) {
      final digits = l.pinShiftDigitsCount(chosen.length);
      return _ChosenLine(
        text: chosen.fromVault
            ? l.pinShiftVaultLine(chosen.name, digits)
            : l.pinShiftSavedLine(chosen.name, digits),
        semanticLabel: chosen.fromVault
            ? '${l.pinShiftVaultChipSemantics(chosen.name)}. '
                '${l.pinShiftVectorSavedSemantics(chosen.length)}'
            : l.pinShiftVectorNamedSemantics(chosen.name, chosen.length),
        identifier:
            chosen.fromVault ? 'pin_shift_vector_vault' : 'pin_shift_vector_saved',
        onTap: _store == null ? null : _openSaved,
      );
    }
    final label = l.pinShiftFieldVector;
    return PinSecretField(
      controller: _vecCtrl,
      focusNode: _vecFocus,
      identifier: 'pin_shift_vector',
      wipeGeneration: _fieldGen,
      obscure: !_showVector,
      pasteOnlyMenu: true,
      monospace: true,
      textDirection: TextDirection.ltr,
      keyboardType: TextInputType.number,
      labelText: label,
      hintText: l.pinShiftDigitsCount(_length),
      errorText: error,
      onChanged: _edited,
      suffixIcon: PinEyeToggle(
        identifier: 'pin_shift_vector_eye',
        shown: _showVector,
        showLabel: l.pinShowField(label),
        hideLabel: l.pinHideField(label),
        onPressed: () {
          _session.touch();
          setState(() => _showVector = !_showVector);
        },
      ),
    );
  }

  /// Weak vectors (spec threat model / README "what not to do"), under the
  /// vector. Only while "Show base PIN and vector" is on: with the inputs
  /// hidden, "the vector is all fives" plus a shown result would give the
  /// base PIN away. Never for a saved vector: each would describe its
  /// digits.
  List<Widget> _weakNotices(AppLocalizations l, _Outcome r) {
    if (!r.ready || !_reveal || _usingSaved) return const [];
    final vector = r.vector!;
    final base = _decode ? r.output! : r.input!;
    Widget notice(String id, String text) => Semantics(
          identifier: id,
          container: true,
          child: PinNotice(text, kind: PinNoticeKind.warning),
        );
    return [
      if (vector.runes.every((c) => c == 0x30))
        notice('pin_shift_weak_zero', l.pinShiftWeakZero),
      if (vector == base) notice('pin_shift_weak_equal', l.pinShiftWeakEqualsBase),
      if (vector.runes.every((c) => c == 0x35))
        notice('pin_shift_weak_fives', l.pinShiftWeakFives),
    ];
  }

  /// "Saved vectors · 2 ›" under the vector (hidden without a store).
  Widget _savedRow(AppLocalizations l) {
    final problem = _load == _Load.error || _load == _Load.foreign;
    final count = _local.length + _vault.length;
    final value = problem
        ? l.pinShiftSavedUnavailable
        : (_load == _Load.loading
            ? ''
            : (count == 0 ? l.pinShiftSavedNone : '$count'));
    return PinGroup(children: [
      Builder(
        builder: (context) => ValueRow(
          label: l.pinShiftSavedVectors,
          value: value,
          weakened: problem,
          identifier: 'pin_shift_saved',
          padding: PinGroup.rowPadding(context),
          onTap: () => _openSaved(context),
        ),
      ),
    ]);
  }

  // ── Options ──

  Widget _options(AppLocalizations l) {
    final locked = _lengthLocked;
    return PinBlock(
      title: '3 · ${l.pinSectionOptions}',
      children: [
        PinGroup(children: [
          _directionRow(l),
          Builder(builder: (context) {
            final row = ValueRow(
              label: l.pinShiftSectionLength,
              value: l.pinShiftDigitsCount(_length),
              identifier: 'pin_shift_len',
              padding: PinGroup.rowPadding(context),
              onTap: locked ? null : () => _pickLength(context),
            );
            // A saved vector fixes the length: the row stays, disabled.
            return locked
                ? Opacity(opacity: Ds.disabledOpacity, child: row)
                : row;
          }),
          Builder(
            builder: (context) => SwitchRow(
              label: _revealLabel(l),
              value: _reveal,
              identifier: 'pin_shift_reveal',
              padding: PinGroup.rowPadding(context),
              onChanged: _setReveal,
            ),
          ),
        ]),
        if (locked)
          _Footnote(l.pinShiftLengthLocked, identifier: 'pin_shift_len_locked'),
      ],
    );
  }

  /// Row 52: "Direction" + the 168 segmented Encode · Decode (B12); the
  /// control goes under the label when the text is large, or when the
  /// labels do not fit 168 on one line (Russian "Кодировать / Декодировать").
  Widget _directionRow(AppLocalizations l) => Builder(builder: (context) {
        final ds = Ds.of(context);
        final pad = PinGroup.rowPadding(context);
        final segmented = DsSegmented<bool>(
          segments: [
            DsSegment(false, l.pinShiftEncode,
                semanticsIdentifier: 'pin_shift_encode'),
            DsSegment(true, l.pinShiftDecode,
                semanticsIdentifier: 'pin_shift_decode'),
          ],
          selected: _decode,
          onChanged: _setDecode,
          semanticLabel: l.pinShiftSectionDirection,
        );
        final label = ExcludeSemantics(
          child: Text(l.pinShiftSectionDirection,
              style: ds.text.body.copyWith(color: ds.colors.label)),
        );
        final large = MediaQuery.textScalerOf(context).scale(1) >
                DsPinShift.stackedTextScale ||
            DsSegmented.widthFor(
                    context, [l.pinShiftEncode, l.pinShiftDecode]) >
                DsPinShift.directionSegmented;
        if (large) {
          return Padding(
            padding: pad.add(const EdgeInsets.symmetric(vertical: DsSize.s8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, const SizedBox(height: DsSize.s4), segmented],
            ),
          );
        }
        return ConstrainedBox(
          constraints:
              const BoxConstraints(minHeight: DsPinShift.directionRow),
          child: Padding(
            padding: pad,
            child: Row(children: [
              Expanded(child: label),
              const SizedBox(width: DsSize.s8),
              SizedBox(width: DsPinShift.directionSegmented, child: segmented),
            ]),
          ),
        );
      });

  // ── Learn ──

  Widget _learnRow(
          String label, String id, Future<void> Function(BuildContext) open) =>
      Builder(
        builder: (context) => PinLearnRow(
          label: label,
          identifier: id,
          onTap: () => open(context),
        ),
      );

  Future<void> _openBreakdown(BuildContext at) {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    return showPinLearn(
      context: at,
      session: _session,
      title: l.pinShiftBreakdownTitle,
      identifier: 'pin_shift_breakdown_page',
      children: (_) => [_BreakdownPage(view: this)],
    );
  }

  Future<void> _openPaper(BuildContext at) {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    return showPinLearn(
      context: at,
      session: _session,
      title: l.pinShiftPaperTitle,
      identifier: 'pin_shift_paper_page',
      children: (_) => _paperPage(l, length: _length, decode: _decode),
    );
  }

  Future<void> _openThreat(BuildContext at) {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    return showPinLearn(
      context: at,
      session: _session,
      title: l.pinShiftThreatLearn,
      identifier: 'pin_shift_threat_page',
      children: (_) => _threatPage(l,
          length: _length, keyspace: _keyspaceText(l.localeName)),
    );
  }

  Future<void> _openSaving() {
    _session.touch();
    final l = AppLocalizations.of(context)!;
    return showPinLearn(
      context: _at,
      session: _session,
      title: l.pinShiftVectorSaveInfo,
      identifier: 'pin_shift_vector_save_help',
      children: (_) => [
        PinLearnText(l.pinShiftVectorSaveHelp),
        PinLearnText(l.pinShiftVectorSavedHelp),
      ],
    );
  }

  /// `10^L = N` with locale thousands separators (ASCII digits, so it reads
  /// the same way in every locale; en matches the source page byte for
  /// byte), in a left-to-right isolate so Arabic does not turn `10^4` into
  /// `4^10`.
  String _keyspaceText(String localeName) {
    final count = shiftKeyspace(_length).toInt();
    NumberFormat format;
    try {
      format = NumberFormat.decimalPattern(
          localeName.startsWith('ar') ? 'en' : localeName);
    } catch (_) {
      format = NumberFormat.decimalPattern('en');
    }
    return ltrIsolate('10^$_length = ${format.format(count)}');
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pieces of the page
// ─────────────────────────────────────────────────────────────────────────────

/// Row 2 of the plate: the digits in groups of four (`monoPin`, LTR; dots
/// in `label2` while hidden), or a line of text (empty, errors). One height
/// for all, so the plate does not jump while typing.
class _PlateValue extends StatelessWidget {
  const _PlateValue.digits(String this.digits, {required this.hidden})
      : text = null,
        direction = null;

  const _PlateValue.text(String this.text, {required TextDirection this.direction})
      : digits = null,
        hidden = false;

  final String? digits;
  final String? text;
  final bool hidden;

  /// The page's direction (the plate lays its value out left-to-right).
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final style =
        PinSurface.onPageOf(context) ? ds.text.monoPinSpread : ds.text.monoPin;
    final line = style.fontSize! * (style.height ?? 1);
    final Widget child;
    if (digits != null) {
      child = Wrap(spacing: DsSize.s12, children: [
        for (final g in pinGroups(digits!, hidden: hidden))
          Text(g,
              maxLines: 1,
              softWrap: false,
              style: style.copyWith(color: hidden ? c.label2 : c.label)),
      ]);
    } else {
      child = Directionality(
        textDirection: direction!,
        child: Text(text!, style: ds.text.body.copyWith(color: c.label2)),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: max(DsSize.hit, line)),
      child: Align(
          widthFactor: 1,
          alignment: AlignmentDirectional.centerStart,
          child: child),
    );
  }
}

/// The chosen saved (or vault) vector in place of the vector field: its
/// name and length, never the digits; no eye. A tap opens "Saved vectors".
class _ChosenLine extends StatelessWidget {
  const _ChosenLine({
    required this.text,
    required this.semanticLabel,
    required this.identifier,
    required this.onTap,
  });

  final String text;
  final String semanticLabel;
  final String identifier;
  final void Function(BuildContext context)? onTap;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final tap = onTap;
    return Semantics(
      identifier: identifier,
      container: true,
      child: Pressable(
        onTap: tap == null ? null : () => tap(context),
        color: PinSurface.onPageOf(context) ? c.control : c.field,
        pressedColor: c.controlPressed,
        borderRadius: DsRadius.wellAll,
        semanticLabel: semanticLabel,
        excludeChildSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSize.field),
          child: Padding(
            padding:
                const EdgeInsetsDirectional.only(start: DsSize.s16, end: 2),
            child: Row(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: DsSize.s8),
                  child: Text(text,
                      style: ds.text.body.copyWith(color: c.label)),
                ),
              ),
              SizedBox.square(
                dimension: DsSize.hit,
                child: Center(
                  child: Glyph(AppGlyph.lock, size: 17, color: c.label2),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The vector block while the saved vectors are being read (a saved one
/// may take the field's place).
class _LoadingLine extends StatelessWidget {
  const _LoadingLine();

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'pin_shift_vector_loading',
        container: true,
        child: const SizedBox(
          height: DsSize.field,
          child: Center(child: DsSpinner()),
        ),
      );
}

/// A footer line under a group (`footnote` `label2`, inset 16, §5.14),
/// as a block part (the block puts it 8 under the group).
class _Footnote extends StatelessWidget {
  const _Footnote(this.text, {this.identifier});

  final String text;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Semantics(
      identifier: identifier,
      container: identifier != null,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
        child: Text(text,
            style: ds.text.footnote.copyWith(color: ds.colors.label2)),
      ),
    );
  }
}
