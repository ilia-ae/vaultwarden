import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/app_localizations.dart';
import '../providers/service_providers.dart';
import '../services/client_cert_service.dart';
import '../theme/ds.dart';
import '../theme/ds_setup.dart';
import '../ui/kit/controls.dart';
import '../ui/kit/overlays.dart';
import '../ui/kit/signal.dart';
import '../ui/kit/surface.dart';
import '../ui/setup/setup_frame.dart';
import '../ui/setup/setup_rows.dart';
import '../utils/error_formatter.dart';
import '../utils/external_picker.dart';

/// A certificate file chosen by the user.
class PickedCertificateFile {
  const PickedCertificateFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Opens the system file picker for a .p12/.pfx; null when cancelled.
typedef CertificateFilePicker = Future<PickedCertificateFile?> Function();

/// PKCS#12 bundles are a few kilobytes; anything bigger is not one.
const kMaxCertificateFileBytes = 1024 * 1024;

/// The picker used by [ClientCertificateSection] (tests override it).
final certificateFilePickerProvider =
    Provider<CertificateFilePicker>((_) => pickCertificateFile);

/// Default [CertificateFilePicker]: file_selector with PKCS#12 filters.
///
/// Wrapped in [runExternalPicker] so the auto-lock does not fire while the
/// system picker (a separate activity on Android) is on screen.
Future<PickedCertificateFile?> pickCertificateFile() async {
  const group = XTypeGroup(
    label: 'PKCS#12',
    extensions: ['p12', 'pfx'],
    // Android: files from chats/downloads often come as octet-stream.
    mimeTypes: [
      'application/x-pkcs12',
      'application/pkcs12',
      'application/octet-stream',
    ],
    // iOS: com.rsa.pkcs-12 covers both .p12 and .pfx.
    uniformTypeIdentifiers: ['com.rsa.pkcs-12'],
  );
  final file = await runExternalPicker(
    () => openFile(acceptedTypeGroups: const [group]),
  );
  if (file == null) return null;
  return readCertificateFile(file);
}

/// Reads a picked certificate into a buffer this app owns.
///
/// file_selector on Android hands back the platform channel's unmodifiable
/// view, which cannot be zeroed after the import; copying it here lets
/// [ClientCertificateSection] wipe the PKCS#12 bytes it holds.
Future<PickedCertificateFile> readCertificateFile(XFile file) async {
  if (await file.length() > kMaxCertificateFileBytes) {
    throw const ClientCertUnsupportedFormatException('file too large');
  }
  final raw = await file.readAsBytes();
  if (raw.length > kMaxCertificateFileBytes) {
    throw const ClientCertUnsupportedFormatException('file too large');
  }
  return PickedCertificateFile(name: file.name, bytes: Uint8List.fromList(raw));
}

/// Zeroes [bytes] when the buffer allows it (a picker may still hand over an
/// unmodifiable view; wiping must never break the import).
void wipeCertificateBytes(Uint8List bytes) {
  try {
    bytes.fillRange(0, bytes.length, 0);
  } on UnsupportedError {
    // Unmodifiable view: nothing this app can overwrite.
  }
}

/// Formats a certificate date (local, e.g. "Sep 27, 2026").
String formatCertificateDate(BuildContext context, DateTime date) {
  final local = date.toLocal();
  try {
    return DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
        .format(local);
  } catch (_) {
    return MaterialLocalizations.of(context).formatCompactDate(local);
  }
}

/// `CN=ilia.ae mTLS CA, O=ilia.ae` → `ilia.ae mTLS CA`.
String certificateDisplayName(String dn) {
  for (final part in dn.split(RegExp(r',\s*'))) {
    final trimmed = part.trim();
    if (trimmed.toUpperCase().startsWith('CN=')) return trimmed.substring(3);
  }
  return dn;
}

/// What the certificate of one server looks like now (RD-61b).
enum ClientCertState {
  loading,

  /// No (valid) server URL yet: nothing to attach a certificate to.
  needsUrl,
  none,

  /// None stored, and the server just asked for one.
  required,
  valid,

  /// Fewer than 30 days left (caution).
  expiringSoon,

  /// Past its end date (danger).
  expired,
}

/// The client certificate (mTLS) of one server (F1, A14), in two looks:
///
/// * with [onOpen] — the Setup server step's row (B18): `doc.badge`, the
///   certificate's name, its state on a second line (caution chip "Expires
///   in 9 days", danger chip "Expired" / "Server asks for a certificate"),
///   chevron; a tap opens the certificate page;
/// * without — the certificate page (B19, and Settings › Account & server):
///   a status row (tile + state word + date), "Issued to" / "Issued by", then
///   "Import / Replace certificate…" and "Remove certificate" (asks first),
///   the result of the last action and a footer.
///
/// Certificates are stored per origin (`scheme://host:port`) of
/// [serverUrl]. Importing picks a .p12/.pfx and asks for its password in a
/// sheet (`input_cert_password`); a wrong password or a bad file stays in
/// the sheet with an inline error.
class ClientCertificateSection extends ConsumerStatefulWidget {
  const ClientCertificateSection({
    super.key,
    required this.serverUrl,
    this.enabled = true,
    this.highlight = false,
    this.margin,
    this.onChanged,
    this.onOpen,
    this.fixedInfo,
  });

  /// Server URL as entered/stored; null or invalid = "enter the URL first".
  final String? serverUrl;
  final bool enabled;

  /// The server just demanded a certificate (shown when none is stored).
  final bool highlight;
  final EdgeInsetsGeometry? margin;

  /// Called after a successful import or removal.
  final VoidCallback? onChanged;

  /// Shows the compact row (B18) that calls this when tapped.
  final VoidCallback? onOpen;

  /// Shows this certificate without reading or writing the keychain (demo
  /// builds and store screenshots); every action is off.
  final ClientCertificateInfo? fixedInfo;

  @override
  ConsumerState<ClientCertificateSection> createState() =>
      _ClientCertificateSectionState();
}

class _ClientCertificateSectionState
    extends ConsumerState<ClientCertificateSection> {
  late final ClientCertService _service = ref.read(clientCertServiceProvider);
  StreamSubscription<String>? _changes;
  String? _origin;
  ClientCertificateInfo? _info;
  bool _loading = false;
  bool _busy = false;
  int _generation = 0;

  /// Result of the last action, shown with the certificate: in Settings the
  /// page may sit in a sheet, which would cover a SnackBar.
  String? _status;
  bool _statusIsError = false;

  bool get _fixed => widget.fixedInfo != null;

  static String? _originOf(String? url) {
    if (url == null) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed == 'https://' || trimmed == 'http://') {
      return null;
    }
    try {
      return ClientCertService.originOf(trimmed);
    } on FormatException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (_fixed) {
      _info = widget.fixedInfo;
      _origin = _originOf(widget.serverUrl) ?? '';
      return;
    }
    _changes = _service.changes.listen((origin) {
      if (origin == _origin && mounted) setState(() => unawaited(_reload()));
    });
    _origin = _originOf(widget.serverUrl);
    unawaited(_reload());
  }

  @override
  void didUpdateWidget(covariant ClientCertificateSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_fixed) {
      _info = widget.fixedInfo;
      return;
    }
    final origin = _originOf(widget.serverUrl);
    if (origin != _origin) {
      _origin = origin;
      _status = null;
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  /// Re-reads the certificate of [_origin]. Only assigns fields before the
  /// first await (callers are initState/didUpdateWidget, which build next,
  /// or the changes stream, which rebuilds when the read completes).
  Future<void> _reload() async {
    final generation = ++_generation;
    final origin = _origin;
    if (origin == null) {
      _info = null;
      _loading = false;
      return;
    }
    _loading = true;
    ClientCertificateInfo? info;
    try {
      info = await _service.info(origin);
    } catch (_) {
      info = null; // unreadable keychain entry: treat as none
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _info = info;
      _loading = false;
    });
  }

  void _report(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusIsError = error;
    });
  }

  /// The half of the unfolded Duo that holds this section (R8).
  Offset? _anchor() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Future<void> _import() async {
    final origin = _origin;
    if (origin == null || _busy || _fixed) return;
    final l = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final PickedCertificateFile? file;
      try {
        file = await ref.read(certificateFilePickerProvider)();
      } on ClientCertException catch (e) {
        _report(formatError(e, l), error: true);
        return;
      } catch (_) {
        _report(l.clientCertPickFailed, error: true);
        return;
      }
      if (file == null) return;
      final bytes = file.bytes;
      final fileName = file.name;
      if (!mounted) {
        wipeCertificateBytes(bytes);
        return;
      }
      if (bytes.isEmpty || bytes.length > kMaxCertificateFileBytes) {
        wipeCertificateBytes(bytes);
        _report(
          formatError(const ClientCertUnsupportedFormatException('size'), l),
          error: true,
        );
        return;
      }
      // The sheet shows its own progress; the page stays calm behind it.
      setState(() => _busy = false);
      ClientCertificateInfo? imported;
      await showCertificatePasswordSheet(
        context,
        fileName: file.name,
        anchorPoint: _anchor(),
        onSubmit: (password) async {
          try {
            imported = await _service.importCertificateFile(
              serverUrl: origin,
              pkcs12: bytes,
              password: password,
              fileName: fileName,
            );
            return null;
          } on ClientCertException catch (e) {
            return formatError(e, l);
          } catch (e) {
            return formatError(e, l);
          }
        },
      );
      wipeCertificateBytes(bytes);
      // Closing the sheet hands focus back to the URL field; don't let that
      // pop the keyboard up.
      FocusManager.instance.primaryFocus?.unfocus();
      final info = imported;
      if (info == null || !mounted) return;
      setState(() => _info = info);
      _report(l.clientCertImported);
      widget.onChanged?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final origin = _origin;
    if (origin == null || _busy || _fixed) return;
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDsAlert(
      context,
      title: l.clientCertRemoveTitle,
      message: l.clientCertRemoveMessage(origin),
      cancelLabel: l.cancel,
      actionLabel: l.clientCertRemove,
      destructive: true,
      cancelIdentifier: 'btn_cert_remove_cancel',
      actionIdentifier: 'btn_cert_remove_confirm',
      anchorPoint: _anchor(),
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await _service.remove(origin);
      if (!mounted) return;
      setState(() => _info = null);
      _report(l.clientCertRemoved);
      widget.onChanged?.call();
    } catch (e) {
      _report(formatError(e, l), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  ClientCertState get _state {
    final info = _info;
    if (_loading) return ClientCertState.loading;
    if (_origin == null) return ClientCertState.needsUrl;
    if (info == null) {
      return widget.highlight ? ClientCertState.required : ClientCertState.none;
    }
    if (info.isExpired()) return ClientCertState.expired;
    if (info.isExpiringSoon()) return ClientCertState.expiringSoon;
    return ClientCertState.valid;
  }

  String _name(AppLocalizations l, ClientCertificateInfo info) =>
      info.commonName ??
      (info.subject == null
          ? l.clientCertUnnamed
          : certificateDisplayName(info.subject!));

  /// The state word (headline) and its date line.
  (String word, String? detail) _words(
      AppLocalizations l, ClientCertState state) {
    final info = _info;
    final end = info?.notAfter;
    final date = end == null ? null : formatCertificateDate(context, end);
    return switch (state) {
      ClientCertState.loading => (l.setClientCert, null),
      ClientCertState.needsUrl => (l.clientCertNeedsUrl, null),
      ClientCertState.none => (l.setupUiCertNone, l.setupUiCertNoneHint),
      ClientCertState.required => (
          l.setupUiCertRequired,
          l.setupUiCertRequiredHint
        ),
      ClientCertState.valid => (
          l.setCertValid,
          date == null ? null : l.clientCertValidUntil(date)
        ),
      ClientCertState.expiringSoon => (
          l.setupUiCertExpiresIn(_daysLeft(info!)),
          date == null ? null : l.clientCertValidUntil(date)
        ),
      ClientCertState.expired => (
          l.setupUiCertExpired,
          date == null ? null : l.clientCertExpired(date)
        ),
    };
  }

  static int _daysLeft(ClientCertificateInfo info) {
    final days = info.timeLeft()?.inDays ?? 0;
    return days < 0 ? 0 : days;
  }

  @override
  Widget build(BuildContext context) {
    final body = widget.onOpen != null ? _row(context) : _page(context);
    final margin = widget.margin;
    return margin == null ? body : Padding(padding: margin, child: body);
  }

  // ── B18: the row on the server step ──

  Widget _row(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final state = _state;
    final info = _info;
    final (word, _) = _words(l, state);
    // The file it came from ("client.p12", B18), else whom it is issued to.
    final title = info == null
        ? (state == ClientCertState.needsUrl || state == ClientCertState.loading
            ? l.setClientCert
            : l.setupUiCertNone)
        : info.fileName ?? _name(l, info);
    final Widget? second = switch (state) {
      ClientCertState.loading => null,
      ClientCertState.needsUrl => Text(l.clientCertNeedsUrl,
          style: ds.text.footnote.copyWith(color: c.label2)),
      ClientCertState.none => null,
      ClientCertState.required => DsChip(ChipKind.deniedBefore, word),
      ClientCertState.expired => DsChip(ChipKind.deniedBefore, word),
      ClientCertState.expiringSoon => DsChip(ChipKind.newIp, word),
      ClientCertState.valid => Text(_words(l, state).$2 ?? word,
          style: ds.text.footnote.copyWith(color: c.label2)),
    };
    final canOpen = _origin != null && widget.enabled;
    return SetupGroup(children: [
      SetupRow(
        identifier: 'btn_cert_open',
        minHeight: DsSetupSize.certRow,
        dimWhenInactive: false,
        onTap: canOpen ? widget.onOpen : null,
        semanticLabel: [
          l.setClientCert,
          title,
          if (second != null && state != ClientCertState.needsUrl) word,
          if (state == ClientCertState.needsUrl) l.clientCertNeedsUrl,
        ].join(', '),
        leading: Glyph(AppGlyph.docBadge, size: 20, color: c.label2),
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ds.text.body.copyWith(color: c.label)),
        subtitle: second == null
            ? null
            : Padding(
                // 56 either way (B18): a chip (22) sits right under the
                // name, a footnote line (18) 4 below it.
                padding: EdgeInsets.only(top: second is DsChip ? 0 : DsSize.s4),
                child: Semantics(identifier: 'text_cert_expiry', child: second),
              ),
        trailing: state == ClientCertState.loading
            ? const DsSpinner(size: 17)
            : canOpen
                ? const SetupChevron()
                : null,
      ),
    ]);
  }

  // ── B19: the certificate page ──

  Widget _page(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final state = _state;
    final info = _info;
    final (word, detail) = _words(l, state);
    final canAct =
        widget.enabled && _origin != null && !_busy && !_loading && !_fixed;

    final (SignalKind kind, AppGlyph glyph, Color wordColor) = switch (state) {
      ClientCertState.loading ||
      ClientCertState.needsUrl ||
      ClientCertState.none =>
        (SignalKind.neutral, AppGlyph.docBadge, c.label),
      ClientCertState.valid => (
          SignalKind.neutral,
          AppGlyph.shieldCheck,
          c.label
        ),
      ClientCertState.expiringSoon => (
          SignalKind.caution,
          AppGlyph.triangleExclamation,
          c.caution
        ),
      ClientCertState.required || ClientCertState.expired => (
          SignalKind.danger,
          AppGlyph.octagonX,
          c.danger
        ),
    };

    final statusRow = Semantics(
      container: true,
      liveRegion: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSetupSize.certStatusRow),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: setupInset(context), vertical: DsSize.s8),
          child: Row(children: [
            if (state == ClientCertState.loading)
              const SizedBox.square(
                dimension: DsSetupSize.factTile,
                child: Center(child: DsSpinner(size: 20)),
              )
            else
              ExcludeSemantics(
                child:
                    SignalTile(kind, size: DsSetupSize.factTile, glyph: glyph),
              ),
            const SizedBox(width: DsSize.s12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(word,
                      style: ds.text.headline.copyWith(color: wordColor)),
                  if (detail != null)
                    Semantics(
                      identifier: 'text_cert_expiry',
                      child: Text(detail,
                          style: ds.text.footnote.copyWith(color: c.label2)),
                    ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );

    final issuer = info?.issuer;
    final first = <Widget>[
      statusRow,
      if (info != null) _ValueLine(l.setupUiCertIssuedTo, _name(l, info)),
      if (info != null && issuer != null && issuer.isNotEmpty)
        _ValueLine(l.setupUiCertIssuedBy, certificateDisplayName(issuer)),
      // Older imports kept no file name: no row then.
      if (info?.fileName case final fileName?)
        _ValueLine(l.setupUiCertFile, fileName,
            data: true, identifier: 'text_cert_file'),
    ];

    final actions = <Widget>[
      SetupRow(
        identifier: 'btn_cert_import',
        onTap: canAct ? _import : null,
        dimWhenInactive: !_fixed,
        title: Text(
          info == null ? l.setupUiCertImport : l.setupUiCertReplace,
          style: ds.text.body.copyWith(color: c.tint),
        ),
        trailing: _busy ? const DsSpinner(size: 17) : null,
      ),
      if (info != null)
        SetupRow(
          identifier: 'btn_cert_remove',
          onTap: canAct ? _remove : null,
          dimWhenInactive: !_fixed,
          title: Text(l.setupUiCertRemove,
              style: ds.text.body.copyWith(color: c.danger)),
        ),
    ];

    final status = _status;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SetupGroup(children: first),
        const SizedBox(height: DsSize.s24),
        SetupGroup(children: actions),
        if (status != null && _origin != null)
          Padding(
            padding: EdgeInsetsDirectional.only(
                start: setupInset(context),
                end: setupInset(context),
                top: DsSize.s8),
            child: _statusIsError
                ? SetupLine.error(context, status,
                    identifier: 'text_cert_status')
                : SetupLine(
                    text: status,
                    glyph: AppGlyph.circleCheck,
                    color: c.success,
                    textColor: c.label,
                    live: true,
                    identifier: 'text_cert_status',
                  ),
          ),
        SetupFooter(l.setupUiCertKeychain),
      ],
    );
  }
}

/// "Issued to · alex@example.com": `body` label, `body` `label2` value; a
/// [data] value (a file name) in `monoData`, left to right in every
/// language.
class _ValueLine extends StatelessWidget {
  const _ValueLine(this.label, this.value,
      {this.data = false, this.identifier});

  final String label;
  final String value;
  final bool data;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      container: true,
      identifier: identifier,
      label: '$label, $value',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: setupInset(context), vertical: 10),
          child: Row(children: [
            Text(label, style: ds.text.body.copyWith(color: c.label)),
            const SizedBox(width: DsSize.s16),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                textDirection: data ? TextDirection.ltr : null,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: (data ? ds.text.monoData : ds.text.body)
                    .copyWith(color: c.label2),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Asks for the .p12/.pfx password in a medium sheet (§5.19) and imports
/// inside it: a wrong password or an unusable file shows an inline error
/// and the sheet stays. [onSubmit] returns null on success (the sheet
/// closes) or the error text. Not dismissible while it may be importing.
Future<void> showCertificatePasswordSheet(
  BuildContext context, {
  required String fileName,
  required Future<String?> Function(String password) onSubmit,
  Offset? anchorPoint,
}) =>
    showDsSheet<void>(
      context,
      isDismissible: false,
      anchorPoint: anchorPoint,
      builder: (context) =>
          CertificatePasswordSheet(fileName: fileName, onSubmit: onSubmit),
    );

/// See [showCertificatePasswordSheet].
class CertificatePasswordSheet extends StatefulWidget {
  const CertificatePasswordSheet({
    super.key,
    required this.fileName,
    required this.onSubmit,
  });

  final String fileName;
  final Future<String?> Function(String password) onSubmit;

  @override
  State<CertificatePasswordSheet> createState() =>
      _CertificatePasswordSheetState();
}

class _CertificatePasswordSheetState extends State<CertificatePasswordSheet> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit(_controller.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          namesRoute: true,
          child: Text(l.clientCertPasswordTitle,
              style: ds.text.title3.copyWith(color: c.label)),
        ),
        const SizedBox(height: DsSize.s8),
        Text(l.clientCertPasswordPrompt(widget.fileName),
            style: ds.text.footnote.copyWith(color: c.label2)),
        const SizedBox(height: DsSize.s20),
        SectionHeader(l.clientCertPasswordLabel, inset: 0),
        DsSecureField(
          controller: _controller,
          onPage: true,
          autofocus: true,
          enabled: !_busy,
          error: _error,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          showLabel: l.setupUiShowPassword,
          hideLabel: l.setupUiHidePassword,
          semanticLabel: l.clientCertPasswordLabel,
          semanticsIdentifier: 'input_cert_password',
        ),
        const SizedBox(height: DsSize.s24),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: DsButton.primaryMaxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DsButton.primary(
                  label: l.clientCertImportAction,
                  busy: _busy,
                  onPressed: _submit,
                  semanticsIdentifier: 'btn_cert_password_import',
                ),
                const SizedBox(height: DsSize.s12),
                DsButton.neutral(
                  label: l.cancel,
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  semanticsIdentifier: 'btn_cert_password_cancel',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
