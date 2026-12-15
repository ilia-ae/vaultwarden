// InverseResult (finish list FIN-S4, FIN-S8): only Daylight sets a PIN
// result on an inverse card — the style's other brightness — and the
// wrapper neither rebuilds a ThemeData on every build nor remounts the
// result when the style changes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/app_theme.dart';
import 'package:vault_approver/theme/app_tokens.dart';
import 'package:vault_approver/widgets/inverse_result.dart';

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  ThemeData? seen;

  @override
  Widget build(BuildContext context) {
    seen = Theme.of(context);
    return const SizedBox();
  }
}

Future<_ProbeState> _pump(
    WidgetTester tester, AppStyle style, Brightness brightness) async {
  await tester.pumpWidget(Theme(
    data: appTheme(brightness, style: style),
    child: const InverseResult(child: _Probe()),
  ));
  return tester.state<_ProbeState>(find.byType(_Probe));
}

void main() {
  for (final style in AppStyle.values) {
    for (final brightness in Brightness.values) {
      testWidgets('${style.name} ${brightness.name}', (tester) async {
        final probe = await _pump(tester, style, brightness);
        final inverse = style == AppStyle.daylight;
        final other =
            brightness == Brightness.dark ? Brightness.light : Brightness.dark;
        expect(probe.seen!.brightness, inverse ? other : brightness);
        expect(AppTokens.of(probe.context).style, style);
      });
    }
  }

  testWidgets('the inverse theme is built once, not per build', (tester) async {
    ThemeData inner() => tester
        .widget<Theme>(find.descendant(
            of: find.byType(InverseResult), matching: find.byType(Theme)))
        .data;
    await _pump(tester, AppStyle.daylight, Brightness.light);
    final first = inner();
    await _pump(tester, AppStyle.daylight, Brightness.light);
    expect(inner(), same(first));
    expect(
      inverseThemeFor(tokensFor(AppStyle.daylight, Brightness.light)),
      same(first),
    );
  });

  testWidgets('a style switch keeps the result mounted', (tester) async {
    final before = await _pump(tester, AppStyle.nightGlass, Brightness.dark);
    final daylight = await _pump(tester, AppStyle.daylight, Brightness.dark);
    expect(daylight, same(before), reason: 'into the inverse theme');
    expect(daylight.seen!.brightness, Brightness.light);
    final console = await _pump(tester, AppStyle.console, Brightness.dark);
    expect(console, same(before), reason: 'and out of it');
    expect(console.seen!.brightness, Brightness.dark);
  });
}
