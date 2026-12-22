// The PIN area as a whole (DESIGN.md §8.3 "PIN", §9 B11): the tool list,
// opening and switching tools ("Switch to …? Values in … will be wiped."),
// Wipe, the area's banners (seed in memory, screenshot, wiped while away),
// the privacy cover, the system-picker exception and the cover strip.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_section.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/kit/signal.dart' show GlyphTile;
import 'package:vault_approver/ui/pin/pin_area.dart';
import 'package:vault_approver/ui/pin/pin_settings.dart';
import 'package:vault_approver/utils/external_picker.dart';

import 'pin_harness.dart';

const _rows = ['pin_tool_shift', 'pin_tool_pin24', 'pin_tool_yubikey'];

double _top(WidgetTester tester, String id) => tester.getRect(byId(id)).top;

void main() {
  setUp(setPinPrefs);

  testWidgets(
      'B11: the list offers PIN Shift, PIN 24, YubiKey in order; each opens '
      'its page; Back returns', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester);
    final l = l10n(tester);

    expect(find.text(l.pinToolsTitle), findsOneWidget);
    expect(find.text(l.pinIntro), findsOneWidget);
    final ys = [for (final id in _rows) _top(tester, id)];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(byId('pin_tool_legacy'), findsNothing);
    expect(byId('btn_back'), findsNothing, reason: 'the tab root');
    expect(
        tester.getSemantics(byId('pin_tool_shift')),
        matchesSemantics(
          label: '${l.pinToolShift}, ${l.pinToolShiftSubtitle}',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
        ));

    for (final (row, view) in [
      ('pin_tool_shift', 'pin_shift_view'),
      ('pin_tool_pin24', 'pin24_view'),
      ('pin_tool_yubikey', 'yk_view'),
    ]) {
      await tester.tap(byId(row));
      await tester.pumpAndSettle();
      expect(byId(view), findsOneWidget, reason: view);
      expect(byId('pin_wipe'), findsOneWidget);
      expect(byId('pin_tool_menu'), findsOneWidget);
      await pinBack(tester);
      expect(byId(row), findsOneWidget);
    }
  });

  testWidgets(
      'Legacy mask only with "Show legacy tools" (Settings → PIN tools), '
      'last; hiding it while open shows the list', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(
      tester,
      child: const Column(children: [
        PinToolsSettings(),
        Expanded(child: PinTestArea()),
      ]),
    );
    expect(byId('pin_tool_legacy'), findsNothing);

    await tester.tap(byId('pin_show_legacy'));
    await tester.pump();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PinPrefs.kShowLegacy), isTrue);
    expect(byId('pin_tool_legacy'), findsOneWidget);
    expect(_top(tester, 'pin_tool_legacy'),
        greaterThan(_top(tester, 'pin_tool_yubikey')));

    await tester.tap(byId('pin_tool_legacy'));
    await tester.pumpAndSettle();
    expect(byId('legacy_mask_view'), findsOneWidget);

    await tester.tap(byId('pin_show_legacy'));
    await tester.pump();
    expect(prefs.getBool(PinPrefs.kShowLegacy), isFalse);
    expect(byId('legacy_mask_view'), findsNothing);
    expect(byId('pin_tool_shift'), findsOneWidget);
  });

  testWidgets('Settings → PIN tools: the vault switch only where it is wired',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, child: const PinToolsSettings());
    expect(byId('pin_show_legacy'), findsOneWidget);
    expect(byId('pin_shift_vault_read'), findsNothing);
    expect(find.text(l10n(tester).pinSettingsLegacyFooter), findsOneWidget);
  });

  testWidgets('a stored "show legacy" lists Legacy mask last', (tester) async {
    setPinPrefs({PinPrefs.kShowLegacy: true});
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester);
    final ys = [
      for (final id in [..._rows, 'pin_tool_legacy']) _top(tester, id)
    ];
    expect(ys, orderedEquals([...ys]..sort()));
  });

  for (final locale in ['en', 'ru', 'ar']) {
    testWidgets(
        'the list at text scale 2.0 on 320 pt ($locale): nothing clipped, '
        'mirrored in Arabic', (tester) async {
      setPinPrefs({PinPrefs.kShowLegacy: true});
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      mockPrivacyChannel(tester);
      await pumpPin(
        tester,
        locale: Locale(locale),
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: const PinTestArea(),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final id in [..._rows, 'pin_tool_legacy']) {
        final row = tester.getRect(byId(id));
        for (final e in find
            .descendant(of: byId(id), matching: find.byType(Text))
            .evaluate()) {
          final paragraph = e.findRenderObject()! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse, reason: id);
          final painted = tester.getRect(find.byWidget(e.widget));
          expect(painted.left, greaterThanOrEqualTo(row.left - 0.01));
          expect(painted.right, lessThanOrEqualTo(row.right + 0.01));
        }
      }
      // The glyph tile leads: left in LTR, right in Arabic.
      final tile = tester.getRect(find.descendant(
          of: byId('pin_tool_shift'), matching: find.byType(GlyphTile)));
      final title = tester.getRect(find.descendant(
          of: byId('pin_tool_shift'), matching: find.byType(Text)).first);
      expect(tile.right <= title.left, locale != 'ar');
      expect(tile.left >= title.right, locale == 'ar');
    });
  }

  testWidgets(
      'the title menu switches tools; with values it asks first '
      '("Switch to PIN 24? Values in PIN Shift will be wiped.")',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.pinShift);
    final l = l10n(tester);

    // Nothing typed: no question.
    await tester.tap(byId('pin_tool_menu'));
    await tester.pumpAndSettle();
    expect(byId('pin_menu_legacy'), findsNothing);
    await tester.tap(byId('pin_menu_yubikey'));
    await tester.pumpAndSettle();
    expect(byId('pin_tool_switch_confirm'), findsNothing);
    expect(byId('yk_view'), findsOneWidget);

    await openPinTool(tester, PinTool.pinShift);
    await tester.enterText(fieldById('pin_shift_pin'), '1234');
    await tester.pump();
    await tester.tap(byId('pin_tool_menu'));
    await tester.pumpAndSettle();
    await tester.tap(byId('pin_menu_pin24'));
    await tester.pumpAndSettle();
    expect(find.text(l.pinSwitchToolTitle(l.pinToolPin24)), findsOneWidget);
    expect(find.text(l.pinSwitchToolBody(l.pinToolShift)), findsOneWidget);
    expect(find.text(l.pinSwitchToolConfirm), findsOneWidget);
    // No default: Cancel keeps the tool and its value.
    await tester.tap(byId('pin_tool_switch_cancel'));
    await tester.pumpAndSettle();
    expect(byId('pin_shift_view'), findsOneWidget);
    expect(fieldText(tester, 'pin_shift_pin'), '1234');

    await tester.tap(byId('pin_tool_menu'));
    await tester.pumpAndSettle();
    await tester.tap(byId('pin_menu_pin24'));
    await tester.pumpAndSettle();
    await tester.tap(byId('pin_tool_switch_confirm'));
    await tester.pumpAndSettle();
    expect(byId('pin24_view'), findsOneWidget);
    expect(byId('pin_shift_view'), findsNothing);
  });

  testWidgets('Wipe clears every value and the cached seed, and says so',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);
    await enterPin24(tester, seed: abandon12, nickname: 'visa');
    expect(container.read(pinSeedProvider).hasSeed, isTrue);

    await tester.tap(byId('pin_wipe'));
    await tester.pump();
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    expect(fieldText(tester, 'pin24_nickname'), isEmpty);
    expect(container.read(pinSeedProvider).hasSeed, isFalse);
    // Typing the seed counted as a paste: the clipboard went too.
    expect(find.text(l.pinWipedClipboardToo(l.pinWipedAll)), findsOneWidget);
    // The message goes with the next touch.
    await tester.tap(byId('pin_wiped_message'), warnIfMissed: false);
    await tester.pump();
    expect(find.textContaining(l.pinWipedAll), findsNothing);
  });

  testWidgets('the seed cached by PIN 24 is shown and wipeable elsewhere',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);

    await enterPin24(tester, seed: abandon12, nickname: 'visa');
    final cache = container.read(pinSeedProvider);
    expect(cache.hasSeed, isTrue);
    expect(cache.wordCount, 12);
    expect(byId('pin_seed_in_memory'), findsNothing, reason: 'PIN 24 says it');

    await openPinTool(tester, PinTool.yubikey);
    expect(byId('yk_view'), findsOneWidget);
    expect(find.text(l.pinSeedInMemory(12)), findsOneWidget);
    await tester.tap(byId('pin_wipe_cached_seed'));
    await tester.pump();
    expect(cache.hasSeed, isFalse);
    expect(find.text(l.pinSeedInMemory(12)), findsNothing);
  });

  testWidgets('screen capture covers the tab; a screenshot offers Wipe now',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);

    await enterPin24(tester, seed: abandon12, nickname: 'visa');
    await sendPrivacyEvent(tester, true);
    expect(find.text(l.pinHiddenCaptured), findsOneWidget);
    expect(byId('pin24_output'), findsNothing);
    // The header stays (no values in it): the user can still leave.
    expect(byId('btn_back'), findsOneWidget);
    await sendPrivacyEvent(tester, false);
    expect(find.text(l.pinHiddenCaptured), findsNothing);
    expect(await revealedPin(tester), '0853');

    await sendPrivacyEvent(tester, 'screenshot');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l.pinScreenshotTaken), findsOneWidget);
    // Sticky: a touch elsewhere does not drop it.
    await tester.tap(byId('pin24_nickname'));
    await tester.pump();
    expect(find.text(l.pinScreenshotTaken), findsOneWidget);
    await tester.tap(byId('pin_screenshot_wipe'));
    await tester.pump();
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    expect(container.read(pinSeedProvider).hasSeed, isFalse);
    expect(find.text(l.pinScreenshotTaken), findsNothing);
    expect(find.textContaining(l.pinWipedAll), findsOneWidget);
  });

  testWidgets('inactive: the privacy cover, nothing wiped', (tester) async {
    useTallSurface(tester);
    resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);
    await enterPin24(tester, seed: abandon12, nickname: 'visa');

    setLifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(byId('pin_privacy_cover'), findsOneWidget);
    expect(find.text(l.pinHiddenNotFront), findsOneWidget);
    expect(byId('pin24_output'), findsNothing);
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(byId('pin_privacy_cover'), findsNothing);
    expect(fieldText(tester, 'pin24_seed'), abandon12);
  });

  testWidgets('leaving the tab wipes; the next visit says so', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    pinTabVisible.value = true;
    addTearDown(() => pinTabVisible.value = false);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);
    await enterPin24(tester, seed: abandon12, nickname: 'visa');

    pinTabVisible.value = false;
    await tester.pump();
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    expect(container.read(pinSeedProvider).hasSeed, isFalse);
    expect(container.read(pinMessagesProvider)?.text, l.pinWipedLeft);

    // Leaving and coming back without values: nothing to report.
    container.read(pinMessagesProvider.notifier).clear();
    pinTabVisible.value = true;
    await tester.pump();
    pinTabVisible.value = false;
    await tester.pump();
    expect(container.read(pinMessagesProvider), isNull);
  });

  testWidgets('a wipe while away is reported on the next visit',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);
    await enterPin24(tester, seed: abandon12, nickname: 'visa');
    container.read(pinSessionProvider).wipe(reason: PinWipeReason.inactivity);
    await tester.pump();
    expect(find.text(l.pinWipedInactivity), findsOneWidget);
    expect(byId('pin_wiped_message'), findsOneWidget);
  });

  testWidgets('"Check engine" replays the official vectors', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.pin24);
    final l = l10n(tester);

    await tester.tap(byId('pin24_selftest'));
    await tester.pump();
    await tester.pump();
    expect(find.text(l.pin24SelfTestOk(10, 10)), findsOneWidget);
  });

  // Trace C0.5: a system file picker backgrounds the app on Android; the
  // PIN tab must not wipe what the user is working on while it is open.
  testWidgets('a system picker suppresses the background wipe, only while open',
      (tester) async {
    useTallSurface(tester);
    resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.pin24);
    await enterPin24(tester, seed: abandon12, nickname: 'visa');

    final picked = Completer<String?>();
    final picking = runExternalPicker(() => picked.future);
    expect(externalPickerActive, isTrue);
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(fieldText(tester, 'pin24_seed'), abandon12);
    expect(container.read(pinSeedProvider).hasSeed, isTrue);
    expect(await revealedPin(tester), '0853');

    picked.complete(null);
    await picking;
    expect(externalPickerActive, isFalse);
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    expect(container.read(pinSeedProvider).hasSeed, isFalse);
  });

  testWidgets('cover: Wipe sits in the strip on a tool page only',
      (tester) async {
    tester.view.physicalSize = const Size(466, 678);
    tester.view.devicePixelRatio = 1;
    tester.view.padding =
        const FakeViewPadding(right: 91, bottom: 21);
    addTearDown(tester.view.reset);
    mockPrivacyChannel(tester);
    String? tool = 'pinShift';
    late StateSetter setTool;
    final container = await pumpPin(
      tester,
      child: StatefulBuilder(builder: (context, set) {
        setTool = set;
        final layout = computeLayout(
          MediaQuery.sizeOf(context),
          MediaQuery.paddingOf(context),
          const DuoGeometry(
              verticalBarEdge: VerticalBarEdge.trailing,
              hinge: HingeStatus.closed),
        );
        final g = FrameGeometry.of(layout);
        expect(g.frame, UiFrame.cover);
        return PinArea(
          frame: g.frame,
          geometry: g,
          tool: tool,
          onOpenTool: (t) => set(() => tool = t),
          onBack: () => set(() => tool = null),
        );
      }),
    );
    await tester.pump();
    final actions = container.read(stripActionsProvider);
    expect(actions.map((a) => a.identifier), ['pin_wipe']);
    expect(byId('pin_wipe'), findsNothing, reason: 'no circle on the cover');

    setTool(() => tool = null);
    await tester.pump();
    await tester.pump();
    expect(container.read(stripActionsProvider), isEmpty);
  });

  test('PinSession: wipe zeroes the seed and reports content', () {
    final session = PinSession();
    addTearDown(session.dispose);
    var content = false;
    session.registerContentProbe(() => content);
    final events = <PinWipeEvent?>[];
    session.wipes.addListener(() => events.add(session.wipes.value));

    session.wipe(reason: PinWipeReason.user);
    expect(events.single!.hadContent, isFalse);

    content = true;
    expect(session.toolsHaveContent, isTrue);
    session.wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
    expect(events.last!.hadContent, isTrue);
    expect(events.last!.scope, PinWipeScope.seed);
    expect(events.last!.serial, 2);
  });

  test('PinMessages: a touch drops a plain message, not a sticky one', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final messages = container.read(pinMessagesProvider.notifier);
    messages.show(const PinMessage('a'));
    messages.touched();
    expect(container.read(pinMessagesProvider), isNull);
    messages.show(const PinMessage('b', sticky: true));
    messages.touched();
    expect(container.read(pinMessagesProvider)?.text, 'b');
    messages.clear();
    expect(container.read(pinMessagesProvider), isNull);
  });
}
