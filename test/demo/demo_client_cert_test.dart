import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/services/client_cert_service.dart';

/// DESIGN.md §7: the demo account has the client certificate `client.p12`
/// (Example CA, 9 days left), so Settings says "Certificate valid" (B16,
/// B37, B45). It lives in memory for that demo only: the demo never reads
/// or writes the device keychain (F7) and has no TLS context (it never
/// reaches a server, rule 9).
void main() {
  test('runtime demo: the §7 certificate, in memory, for the demo server only',
      () async {
    final root = ProviderContainer();
    addTearDown(root.dispose);
    final demo =
        ProviderContainer(parent: root, overrides: runtimeDemoOverrides());
    addTearDown(demo.dispose);

    final service = demo.read(clientCertServiceProvider);
    expect(service, isA<DemoClientCertService>());
    expect(service, isNot(same(root.read(clientCertServiceProvider))));

    final server = demoSession().serverUrl;
    final info = await service.info(server);
    expect(info, isNotNull);
    expect(info!.fileName, 'client.p12');
    expect(info.issuer, contains('Example CA'));
    expect(info.isExpired(), isFalse);
    expect(info.timeLeft()!.inDays, 9);
    expect(await service.info('https://other.example.org'), isNull);
    expect(await service.securityContextFor(server), isNull);

    // Removing it changes only this demo's memory, and says so.
    final changed = service.changes.first;
    await service.remove(server);
    expect(await changed, ClientCertService.originOf(server));
    expect(await service.info(server), isNull);

    // The next demo starts with the certificate again.
    final next =
        ProviderContainer(parent: root, overrides: runtimeDemoOverrides());
    addTearDown(next.dispose);
    expect(await next.read(clientCertServiceProvider).info(server), isNotNull);
  });

  test('the Setup preview shows the same certificate', () {
    final a = demoClientCertificate();
    expect(a.fileName, 'client.p12');
    expect(a.commonName, 'alex@example.com');
  });
}
