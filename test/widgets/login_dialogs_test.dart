import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/widgets/login_dialogs.dart';

import '../screens/pin/pin_harness.dart' show byId, fieldById;

final _l = lookupAppLocalizations(const Locale('en'));

void main() {
  group('TwoFactorProvider.choices (F12, A6)', () {
    test('drops "remember", appends the recovery code, supported first', () {
      expect(TwoFactorProvider.choices([7, 5, 0, 1]), [0, 1, 7, 8]);
      expect(TwoFactorProvider.choices([0]), [0, 8]);
      expect(TwoFactorProvider.choices([8, 3, 3]), [3, 8]);
    });

    test('only one usable method is chosen automatically', () {
      expect(TwoFactorProvider.automaticChoice([0, 8]), 0);
      expect(TwoFactorProvider.automaticChoice([3, 7, 8]), 3);
      expect(TwoFactorProvider.automaticChoice([0, 1, 8]), isNull);
      expect(TwoFactorProvider.automaticChoice([7, 2, 8]), isNull);
    });

    test('supported methods', () {
      expect(
        [0, 1, 2, 3, 4, 5, 6, 7, 8].where(TwoFactorProvider.isSupported),
        [0, 1, 3, 8],
      );
    });
  });

  group('VerificationCodeKind', () {
    test('recovery codes are compared without spaces, lowercase', () {
      expect(
        VerificationCodeKind.recoveryCode.normalize(' ABCD efgh 1234 \n'),
        'abcdefgh1234',
      );
      expect(VerificationCodeKind.totp.normalize(' 123456 '), '123456');
    });

    test('lengths', () {
      expect(VerificationCodeKind.totp.maxLength, 6);
      expect(VerificationCodeKind.yubiKey.minLength, 44);
      expect(VerificationCodeKind.newDeviceOtp.maxLength, 8);
      expect(VerificationCodeKind.totp.autoSubmit, isTrue);
      expect(VerificationCodeKind.email.autoSubmit, isFalse);
    });
  });

  testWidgets('a rejected code keeps the step open; accepted closes it',
      (tester) async {
    final submitted = <String>[];
    VerificationDialogResult? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showVerificationCodeDialog(
              context,
              kind: VerificationCodeKind.yubiKey,
              title: 'YubiKey',
              message: 'Touch it',
              onSubmit: (code, remember) async {
                submitted.add(code);
                return code.startsWith('x')
                    ? const CodeRejected('Bad OTP')
                    : const CodeAccepted();
              },
            );
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Too short: local validation, nothing submitted.
    await tester.enterText(find.byType(TextField), 'cccc');
    await tester.tap(find.text(_l.verify));
    await tester.pumpAndSettle();
    expect(find.text(_l.codeIncomplete), findsOneWidget);
    expect(submitted, isEmpty);

    // A YubiKey types all 44 characters: auto-submitted.
    await tester.enterText(find.byType(TextField), 'x' * 44);
    await tester.pumpAndSettle();
    expect(submitted, ['x' * 44]);
    expect(find.text('Bad OTP'), findsOneWidget);
    expect(find.text('YubiKey'), findsOneWidget, reason: 'still open');
    // A YubiKey code has no "remember" unless asked for, and no Resend.
    expect(find.text(_l.twoFactorRemember), findsNothing);
    expect(find.text(_l.resendCode), findsNothing);

    await tester.enterText(find.byType(TextField), 'c' * 44);
    await tester.pumpAndSettle();
    expect(submitted.last, 'c' * 44);
    expect(find.text('YubiKey'), findsNothing);
    expect(result?.outcome, VerificationDialogOutcome.accepted);
  });

  Widget host(Future<void> Function(BuildContext) open) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      );

  testWidgets('method step: usable methods move on, the others are inactive, '
      'Back answers null', (tester) async {
    int? picked = -1;
    await tester.pumpWidget(host((context) async {
      picked = await showTwoFactorProviderPicker(
        context,
        choices: TwoFactorProvider.choices([0, 1, 7]),
        obscuredEmail: 'a***@example.com',
      );
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(_l.twoFactorTitle), findsOneWidget);
    expect(find.text(_l.setupUi2faTotpHint), findsOneWidget);
    expect(find.text(_l.twoFactorNotSupported), findsOneWidget);
    // Not the "nothing usable" warning: two methods work.
    expect(find.text(_l.twoFactorNoSupportedMethod), findsNothing);

    await tester.tap(byId('twofactor_provider_7'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(_l.twoFactorTitle), findsOneWidget, reason: 'inactive');

    await tester.tap(byId('twofactor_provider_1'));
    await tester.pumpAndSettle();
    expect(picked, 1);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(byId('btn_back'));
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });

  testWidgets('authenticator code: six boxes submit on the sixth digit; '
      'remember is on by default and can be turned off', (tester) async {
    final submitted = <(String, bool)>[];
    VerificationDialogResult? result;
    await tester.pumpWidget(host((context) async {
      result = await showVerificationCodeDialog(
        context,
        kind: VerificationCodeKind.totp,
        title: _l.setupUiCodeTitle,
        message: _l.setupUiCodeFromApp,
        showRemember: true,
        offerAnotherMethod: true,
        onSubmit: (code, remember) async {
          submitted.add((code, remember));
          return code == '000000'
              ? CodeRejected(_l.errorInvalidTwoFactorCode)
              : const CodeAccepted();
        },
      );
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(byId('chk_remember_device'));
    await tester.pump();
    await tester.enterText(fieldById('input_totp'), '000000');
    await tester.pumpAndSettle();
    expect(submitted, [('000000', false)]);
    expect(find.text(_l.errorInvalidTwoFactorCode), findsOneWidget);
    // The boxes were cleared for the next try.
    expect(tester.widget<EditableText>(fieldById('input_totp')).controller.text,
        isEmpty);

    await tester.enterText(fieldById('input_totp'), '123456');
    await tester.pumpAndSettle();
    expect(submitted.last, ('123456', false));
    expect(result?.outcome, VerificationDialogOutcome.accepted);
  });

  testWidgets('another method and Back end the step with their outcome',
      (tester) async {
    final outcomes = <VerificationDialogOutcome>[];
    await tester.pumpWidget(host((context) async {
      final r = await showVerificationCodeDialog(
        context,
        kind: VerificationCodeKind.email,
        title: 'Email',
        message: 'Check your e-mail',
        offerAnotherMethod: true,
        onResend: () async => null,
        onSubmit: (_, __) async => const CodeAccepted(),
      );
      outcomes.add(r.outcome);
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(byId('btn_resend_code'));
    await tester.pumpAndSettle();
    expect(find.text(_l.codeSent), findsOneWidget);
    await tester.tap(byId('btn_another_method'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(byId('btn_back'));
    await tester.pumpAndSettle();
    expect(outcomes, [
      VerificationDialogOutcome.anotherMethod,
      VerificationDialogOutcome.cancelled,
    ]);
  });
}
