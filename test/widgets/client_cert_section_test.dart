// The client certificate (mTLS) of one server (F1, A14; DESIGN.md B18, B19;
// RD-61b): the server step's row and the certificate page — states none /
// needs the URL first / the server asks for one / valid / expiring soon
// (caution) / expired (danger), import through the file picker and the
// password sheet (`input_cert_password`), replace, remove after an alert,
// pick failures shown with the certificate.
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/services/client_cert_service.dart';
import 'package:vault_approver/theme/ds.dart' show Ds, SignalKind;
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../screens/pin/pin_harness.dart' show byId, fieldById;
import '../screens/screen_harness.dart';

const _server = 'https://vault-test.example.org:2053';
const _origin = 'https://vault-test.example.org:2053';

final _goodFile = PickedCertificateFile(
  name: 'ilia-android.p12',
  bytes: Uint8List.fromList(List.generate(64, (i) => i)),
);
final _badFile = PickedCertificateFile(
  name: 'notes.pfx',
  bytes: FakeClientCertService.badFile,
);

/// [FakeClientCertService] that also keeps the picked file's name, as the
/// real service's `importCertificateFile` does ("File", B19).
class FileNameCertService extends FakeClientCertService {
  FileNameCertService({super.issuedInfo});

  final fileNames = <String?>[];

  @override
  Future<ClientCertificateInfo> importCertificateFile({
    required String serverUrl,
    required Uint8List pkcs12,
    required String password,
    String? fileName,
  }) async {
    final imported = await importCertificate(
        serverUrl: serverUrl, pkcs12: pkcs12, password: password);
    fileNames.add(fileName);
    final info = imported.withFileName(fileName);
    stored[ClientCertService.originOf(serverUrl)] = info;
    return info;
  }
}

Future<(FakeClientCertService, FakePicker, ProviderContainer)> _pump(
  WidgetTester tester, {
  String? serverUrl = _server,
  FakeClientCertService? certs,
  PickedCertificateFile? file,
  VoidCallback? onOpen,
  bool highlight = false,
}) async {
  final service = certs ?? FileNameCertService();
  final picker = FakePicker(file);
  final container = ProviderContainer(overrides: [
    clientCertServiceProvider.overrideWithValue(service),
    certificateFilePickerProvider.overrideWithValue(picker.call),
  ]);
  await tester.pumpWidget(testApp(
    container,
    Scaffold(
      body: SingleChildScrollView(
        child: ClientCertificateSection(
          serverUrl: serverUrl,
          onOpen: onOpen,
          highlight: highlight,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return (service, picker, container);
}

Future<void> _enterPassword(WidgetTester tester, String password) async {
  await tester.enterText(fieldById('input_cert_password'), password);
  await tester.tap(byId('btn_cert_password_import'));
  await tester.pumpAndSettle();
}

void main() {
  final l = en();

  testWidgets('without a server URL the import is off', (tester) async {
    final (_, picker, c) = await _pump(tester, serverUrl: 'https://');
    expect(find.text(l.clientCertNeedsUrl), findsOneWidget);
    await tester.tap(find.text(l.setupUiCertImport), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(picker.calls, 0);
    c.dispose();
  });

  testWidgets('not a PKCS#12 file: inline error, nothing stored (F1)',
      (tester) async {
    final (certs, picker, c) = await _pump(tester, file: _badFile);
    expect(find.text(l.setupUiCertNone), findsOneWidget);

    await tester.tap(find.text(l.setupUiCertImport));
    await tester.pumpAndSettle();
    expect(picker.calls, 1);
    expect(find.text(l.clientCertPasswordTitle), findsOneWidget);
    expect(find.text(l.clientCertPasswordPrompt('notes.pfx')), findsOneWidget);

    await _enterPassword(tester, 'whatever');
    expect(find.text(l.errorClientCertUnsupported), findsOneWidget);
    expect(find.text(l.clientCertPasswordTitle), findsOneWidget,
        reason: 'the sheet stays open');
    expect(certs.stored, isEmpty);

    await tester.tap(byId('btn_cert_password_cancel'));
    await tester.pumpAndSettle();
    expect(find.text(l.setupUiCertNone), findsOneWidget);
    c.dispose();
  });

  testWidgets('wrong password: inline error, retry with the right one',
      (tester) async {
    final (certs, _, c) = await _pump(tester, file: _goodFile);
    await tester.tap(find.text(l.setupUiCertImport));
    await tester.pumpAndSettle();

    await _enterPassword(tester, 'wrong');
    expect(find.text(l.errorClientCertBadPassword), findsOneWidget);
    expect(certs.stored, isEmpty);

    await _enterPassword(tester, FakeClientCertService.goodPassword);
    expect(find.text(l.clientCertPasswordTitle), findsNothing);
    expect(certs.stored.keys, [_origin]);
    // Subject, issuer and expiry of the leaf are shown (A14).
    expect(find.text('ilia-android'), findsOneWidget);
    expect(find.text(l.setupUiCertIssuedBy), findsOneWidget);
    expect(find.text('ilia.ae mTLS CA'), findsOneWidget);
    expect(find.text(l.setCertValid), findsOneWidget);
    expect(find.textContaining('Valid until'), findsOneWidget);
    expect(find.text(l.setupUiCertReplace), findsOneWidget);
    expect(find.text(l.clientCertImported), findsOneWidget);
    // The file it came from is kept and shown (B19 "File").
    expect((certs as FileNameCertService).fileNames, ['ilia-android.p12']);
    expect(find.text(l.setupUiCertFile), findsOneWidget);
    expect(find.text('ilia-android.p12'), findsOneWidget);
    c.dispose();
  });

  testWidgets('the page shows the file name in data type, left to right (B19)',
      (tester) async {
    final certs = FileNameCertService();
    certs.stored[_origin] = ClientCertificateInfo(
      commonName: 'alex@example.com',
      issuer: 'CN=Example CA',
      notAfter: DateTime.now().toUtc().add(const Duration(days: 9, hours: 2)),
      fileName: 'client.p12',
    );
    final (_, _, c) = await _pump(tester, certs: certs);
    // Status, Issued to, Issued by, then File.
    final rows = [
      l.setupUiCertIssuedTo,
      l.setupUiCertIssuedBy,
      l.setupUiCertFile,
    ].map((t) => tester.getTopLeft(find.text(t)).dy).toList();
    expect(rows, orderedEquals([...rows]..sort()));
    final value = tester.widget<Text>(find.text('client.p12'));
    expect(value.textDirection, TextDirection.ltr);
    expect(
        value.style?.fontFamily,
        Ds.of(tester.element(find.text('client.p12')))
            .text
            .monoData
            .fontFamily);
    expect(byId('text_cert_file'), findsOneWidget);
    c.dispose();
  });

  testWidgets('an older entry without a file name shows no File row',
      (tester) async {
    final certs = FileNameCertService();
    certs.stored[_origin] = ClientCertificateInfo(
      commonName: 'alex@example.com',
      issuer: 'CN=Example CA',
      notAfter: DateTime.now().toUtc().add(const Duration(days: 90)),
    );
    final (_, _, c) = await _pump(tester, certs: certs);
    expect(find.text(l.setupUiCertIssuedTo), findsOneWidget);
    expect(find.text(l.setupUiCertFile), findsNothing);
    expect(byId('text_cert_file'), findsNothing);
    c.dispose();
  });

  testWidgets(
      'a picker that hands over an unmodifiable buffer still imports (B1)',
      (tester) async {
    // file_selector on Android returns the platform channel's unmodifiable
    // view; zeroing it used to throw after the dialog closed, so the success
    // message and onChanged never ran.
    final file = PickedCertificateFile(
      name: 'ilia-android.p12',
      bytes: _goodFile.bytes.asUnmodifiableView(),
    );
    final (certs, _, c) = await _pump(tester, file: file);
    await tester.tap(find.text(l.setupUiCertImport));
    await tester.pumpAndSettle();

    await _enterPassword(tester, FakeClientCertService.goodPassword);
    expect(tester.takeException(), isNull);
    expect(certs.stored.keys, [_origin]);
    expect(find.text(l.clientCertImported), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.context?.widget,
        isNot(isA<EditableText>()));
    c.dispose();
  });

  test('readCertificateFile copies the picked bytes into a wipeable buffer',
      () async {
    final source = Uint8List.fromList(List.generate(32, (i) => i + 1));
    final picked = await readCertificateFile(
      XFile.fromData(source.asUnmodifiableView(), name: 'a.p12', path: 'a.p12'),
    );
    expect(picked.name, 'a.p12');
    expect(picked.bytes, source);
    wipeCertificateBytes(picked.bytes);
    expect(picked.bytes.every((b) => b == 0), isTrue);
    // The caller's buffer is untouched.
    expect(source.first, 1);
  });

  test('wipeCertificateBytes tolerates an unmodifiable view', () {
    final view = Uint8List.fromList([1, 2, 3]).asUnmodifiableView();
    expect(() => wipeCertificateBytes(view), returnsNormally);
  });

  test('readCertificateFile refuses files over the size limit', () async {
    final big = Uint8List(kMaxCertificateFileBytes + 1);
    await expectLater(
      readCertificateFile(XFile.fromData(big, name: 'big.p12')),
      throwsA(isA<ClientCertUnsupportedFormatException>()),
    );
  });

  testWidgets('a certificate expiring within 30 days is flagged (A14)',
      (tester) async {
    final certs = FakeClientCertService();
    certs.stored[_origin] = ClientCertificateInfo(
      commonName: 'ilia-ios',
      notAfter: DateTime.now().toUtc().add(const Duration(days: 10, hours: 1)),
    );
    final (_, _, c) = await _pump(tester, certs: certs);
    expect(find.text('ilia-ios'), findsOneWidget);
    expect(find.textContaining('Expires in 10 days'), findsOneWidget);
    // Caution: triangle tile, never colour alone (R4).
    expect(tester.widget<SignalTile>(find.byType(SignalTile)).kind,
        SignalKind.caution);
    c.dispose();
  });

  testWidgets('an expired certificate is flagged (danger)', (tester) async {
    final certs = FakeClientCertService();
    certs.stored[_origin] = ClientCertificateInfo(
      commonName: 'old',
      notAfter: DateTime.now().toUtc().subtract(const Duration(days: 2)),
    );
    final (_, _, c) = await _pump(tester, certs: certs);
    expect(find.text(l.setupUiCertExpired), findsOneWidget);
    expect(find.textContaining('Expired on'), findsOneWidget);
    expect(tester.widget<SignalTile>(find.byType(SignalTile)).kind,
        SignalKind.danger);
    c.dispose();
  });

  testWidgets('re-import replaces, remove asks first (no default) (A14)',
      (tester) async {
    final certs = FileNameCertService();
    certs.stored[_origin] = const ClientCertificateInfo(commonName: 'old');
    final (_, picker, c) = await _pump(tester, certs: certs, file: _goodFile);
    expect(find.text('old'), findsOneWidget);

    await tester.tap(find.text(l.setupUiCertReplace));
    await tester.pumpAndSettle();
    await _enterPassword(tester, FakeClientCertService.goodPassword);
    expect(picker.calls, 1);
    expect(find.text('ilia-android'), findsOneWidget);

    await tester.tap(find.text(l.setupUiCertRemove));
    await tester.pumpAndSettle();
    expect(find.text(l.clientCertRemoveTitle), findsOneWidget);
    await tester.tap(byId('btn_cert_remove_cancel'));
    await tester.pumpAndSettle();
    expect(certs.removals, isEmpty);

    await tester.tap(find.text(l.setupUiCertRemove));
    await tester.pumpAndSettle();
    await tester.tap(byId('btn_cert_remove_confirm'));
    await tester.pumpAndSettle();
    expect(certs.removals, [_origin]);
    expect(find.text(l.setupUiCertNone), findsOneWidget);
    expect(find.text(l.clientCertRemoved), findsOneWidget);
    c.dispose();
  });

  testWidgets('the server asked for one: danger state until one is imported',
      (tester) async {
    final (_, _, c) = await _pump(tester, highlight: true, file: _goodFile);
    expect(find.text(l.setupUiCertRequired), findsOneWidget);
    expect(tester.widget<SignalTile>(find.byType(SignalTile)).kind,
        SignalKind.danger);
    await tester.tap(find.text(l.setupUiCertImport));
    await tester.pumpAndSettle();
    await _enterPassword(tester, FakeClientCertService.goodPassword);
    expect(find.text(l.setupUiCertRequired), findsNothing);
    c.dispose();
  });

  group('the server step row (B18)', () {
    testWidgets('names the file when it is known ("client.p12")',
        (tester) async {
      final certs = FileNameCertService();
      certs.stored[_origin] = ClientCertificateInfo(
        commonName: 'alex@example.com',
        notAfter: DateTime.now().toUtc().add(const Duration(days: 9, hours: 2)),
        fileName: 'client.p12',
      );
      final (_, _, c) = await _pump(tester, certs: certs, onOpen: () {});
      expect(find.text('client.p12'), findsOneWidget);
      expect(find.text('alex@example.com'), findsNothing);
      expect(find.text(l.setupUiCertExpiresIn(9)), findsOneWidget);
      c.dispose();
    });

    testWidgets('opens the page; shows the name and an expiry chip',
        (tester) async {
      final certs = FakeClientCertService();
      certs.stored[_origin] = ClientCertificateInfo(
        commonName: 'alex@example.com',
        notAfter: DateTime.now().toUtc().add(const Duration(days: 9, hours: 2)),
      );
      var opened = 0;
      final (_, picker, c) =
          await _pump(tester, certs: certs, onOpen: () => opened++);
      expect(find.text('alex@example.com'), findsOneWidget);
      expect(find.text(l.setupUiCertExpiresIn(9)), findsOneWidget);
      expect(find.byType(DsChip), findsOneWidget);
      await tester.tap(byId('btn_cert_open'));
      await tester.pump();
      expect(opened, 1);
      expect(picker.calls, 0, reason: 'the row only opens the page');
      c.dispose();
    });

    testWidgets('without a URL: says so and does not open', (tester) async {
      var opened = 0;
      final (_, _, c) =
          await _pump(tester, serverUrl: null, onOpen: () => opened++);
      expect(find.text(l.clientCertNeedsUrl), findsOneWidget);
      await tester.tap(byId('btn_cert_open'), warnIfMissed: false);
      await tester.pump();
      expect(opened, 0);
      c.dispose();
    });

    testWidgets('the server asked for one: a danger chip says so',
        (tester) async {
      final (_, _, c) = await _pump(tester, highlight: true, onOpen: () {});
      expect(find.text(l.setupUiCertRequired), findsOneWidget);
      c.dispose();
    });
  });

  testWidgets('inside a Settings sheet, errors are visible with the page',
      (tester) async {
    final container = ProviderContainer(overrides: [
      clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
      certificateFilePickerProvider
          .overrideWithValue(() async => throw Exception('no provider')),
    ]);
    await tester.pumpWidget(testApp(
      container,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const SizedBox(
                  height: 500,
                  child: SingleChildScrollView(
                    child: ClientCertificateSection(serverUrl: _server),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.setupUiCertImport));
    await tester.pumpAndSettle();

    final message = find.text(l.clientCertPickFailed);
    expect(message, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    final hit = tester.hitTestOnBinding(tester.getCenter(message));
    expect(
        hit.path.any((e) => identical(e.target, tester.renderObject(message))),
        isTrue);
    container.dispose();
  });

  testWidgets('the status row follows the text direction (RTL)',
      (tester) async {
    final container = ProviderContainer(overrides: [
      clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
    ]);
    await tester.pumpWidget(testApp(
      container,
      const Scaffold(
        body: SingleChildScrollView(
          child: ClientCertificateSection(serverUrl: _server),
        ),
      ),
      locale: const Locale('ar'),
    ));
    await tester.pumpAndSettle();
    final word = tester.getRect(
        find.text(lookupAppLocalizations(const Locale('ar')).setupUiCertNone));
    final tile = tester.getRect(find.byType(SignalTile));
    final section = tester.getRect(find.byType(ClientCertificateSection));
    // RTL: the tile sits at the start (right) edge, 16 in like in LTR.
    expect(tile.left, greaterThan(word.right));
    expect(section.right - tile.right, moreOrLessEquals(16, epsilon: 0.5));
    container.dispose();
  });

  test('certificateDisplayName', () {
    expect(certificateDisplayName('CN=ilia.ae mTLS CA, O=ilia.ae'),
        'ilia.ae mTLS CA');
    expect(certificateDisplayName('O=x, CN=y'), 'y');
    expect(certificateDisplayName('O=x'), 'O=x');
  });
}
