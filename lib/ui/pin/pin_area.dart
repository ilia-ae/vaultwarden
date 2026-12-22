// The PIN tab in every frame (DESIGN.md §9 B11–B15, B36, B44, B53, §8.3).
// The shell gives it the tab's whole content region; it draws its own title
// rows / nav row and Wipe action. The shell keeps only the tab bar (phone,
// on the root), the Duo strip (tabs on the root; Back plus [stripActions]
// on a tool page) and the Stand top-bar tabs (passed in as [standTabs]).
//
//   phone   nav row: "PIN tools" (root) · Back, title ⌄, Wipe (tool)
//   cover   title3 row (⌄ on a tool); Back and Wipe in the strip
//   spread  left page: title ⌄ + Wipe, intro, inputs; right page: result,
//           Learn (root: the list | "Choose a tool on the left")
//   Stand   top bar: "PIN tools" + tabs (root) · Back 40, title ⌄, Wipe 40
//           (tool); page half: plate + fields; ground half: the rest
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/pin/legacy_mask_view.dart';
import '../../screens/pin/pin24_view.dart';
import '../../screens/pin/pin_section.dart';
import '../../screens/pin/pin_session.dart';
import '../../screens/pin/pin_shift_view.dart';
import '../../screens/pin/yubikey_view.dart';
import '../../services/privacy_service.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../widgets/keyboard_dismiss.dart';
import '../frame.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/overlays.dart';
import '../kit/rows.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
import 'pin_kit.dart';

/// An action a page puts into the cover strip's top lane, after Back.
@immutable
class StripAction {
  const StripAction({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.identifier,
  });

  final AppGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final String? identifier;
}

/// The cover strip's page actions (e.g. Wipe on a PIN tool page).
final stripActionsProvider = StateProvider<List<StripAction>>((_) => const []);

/// Tools whose view is a [PinToolLayout] (draws the frame's header itself).
/// Others are shown under the header in one scroll (interim).
const Set<PinTool> _ported = {};

/// One key per tool: a tool keeps its values when the frame changes
/// (fold, unfold, rotate — DESIGN.md §8.2).
final Map<PinTool, GlobalKey> _toolKeys = {
  for (final t in PinTool.values) t: GlobalKey(debugLabel: 'pin_tool_${t.id}'),
};

/// The glyph of a tool (§3.9).
AppGlyph pinToolGlyph(PinTool tool) => switch (tool) {
      PinTool.pinShift => AppGlyph.arrowsSwap,
      PinTool.pin24 => AppGlyph.listNumber,
      PinTool.yubikey => AppGlyph.usbkey,
      PinTool.legacyMask => AppGlyph.grid,
    };

/// The name of a tool.
String pinToolTitle(AppLocalizations l, PinTool tool) => switch (tool) {
      PinTool.pinShift => l.pinToolShift,
      PinTool.pin24 => l.pinToolPin24,
      PinTool.yubikey => l.pinToolYubikey,
      PinTool.legacyMask => l.pinToolLegacy,
    };

String _toolSubtitle(AppLocalizations l, PinTool tool) => switch (tool) {
      PinTool.pinShift => l.pinToolShiftSubtitle,
      PinTool.pin24 => l.pinToolPin24Subtitle,
      PinTool.yubikey => l.pinToolYubikeySubtitle,
      PinTool.legacyMask => l.pinToolLegacySubtitle,
    };

class PinArea extends ConsumerWidget {
  const PinArea({
    super.key,
    required this.frame,
    required this.geometry,
    required this.tool,
    required this.onOpenTool,
    required this.onBack,
    this.standTabs,
    this.wipeOnFold,
  });

  final UiFrame frame;
  final FrameGeometry geometry;

  /// `PinTool.name` of the open tool page; null = the tool list (root).
  final String? tool;
  final void Function(String tool) onOpenTool;
  final VoidCallback onBack;

  /// Stand / Desk root: the top-bar tab capsule to put in the PIN top bar.
  final Widget? standTabs;

  /// Reads "Wipe PIN tools when closed" when the phone closes (DUO-56);
  /// null = off. PIN code never imports the app's settings.
  final bool Function()? wipeOnFold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PinHost(
      wipeOnFold: wipeOnFold,
      builder: (context, host) => _PinFrame(area: this, host: host),
    );
  }
}

class _PinFrame extends ConsumerStatefulWidget {
  const _PinFrame({required this.area, required this.host});

  final PinArea area;
  final PinHostData host;

  @override
  ConsumerState<_PinFrame> createState() => _PinFrameState();
}

class _PinFrameState extends ConsumerState<_PinFrame> {
  /// The strip actions this page put up (cleared only if still ours).
  List<StripAction>? _stripActions;

  PinArea get _area => widget.area;
  PinSession get _session => widget.host.session;

  /// The open tool, or null for the list (a hidden Legacy tool is the list).
  PinTool? get _tool {
    final t = pinToolNamed(_area.tool);
    if (t == PinTool.legacyMask && !widget.host.showLegacy) return null;
    return t;
  }

  List<PinTool> get _tools => [
        PinTool.pinShift,
        PinTool.pin24,
        PinTool.yubikey,
        if (widget.host.showLegacy) PinTool.legacyMask,
      ];

  /// Read in [dispose], where the context may no longer be used.
  ProviderContainer? _container;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
    _syncStrip();
  }

  @override
  void didUpdateWidget(_PinFrame old) {
    super.didUpdateWidget(old);
    _syncStrip();
  }

  @override
  void dispose() {
    final mine = _stripActions;
    final container = _container;
    if (mine != null && container != null) {
      // After this frame: the provider may not change while the tree builds.
      scheduleMicrotask(() {
        // The whole tree (and its container) may be gone by now.
        try {
          final notifier = container.read(stripActionsProvider.notifier);
          if (identical(notifier.state, mine)) notifier.state = const [];
        } on StateError {
          // Disposed with the app: nothing left to clear.
        }
      });
    }
    super.dispose();
  }

  /// Cover tool pages put Wipe into the strip's top lane, after Back.
  void _syncStrip() {
    final want = _area.frame == UiFrame.cover && _tool != null;
    if (want == (_stripActions != null)) return;
    final l = AppLocalizations.of(context)!;
    final actions = want
        ? [
            StripAction(
              glyph: AppGlyph.eraser,
              label: l.stripWipe,
              identifier: 'pin_wipe',
              onTap: _wipe,
            ),
          ]
        : null;
    final previous = _stripActions;
    _stripActions = actions;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(stripActionsProvider.notifier);
      if (actions != null) {
        notifier.state = actions;
      } else if (identical(notifier.state, previous)) {
        notifier.state = const [];
      }
    });
  }

  // ── Actions ──

  /// Wipe: every value and result of the PIN tools. Values that exist
  /// nowhere else (YubiKey random values) are asked about first.
  Future<void> _wipe() async {
    _session.touch();
    if (_session.hasUnsavedValues) {
      final l = AppLocalizations.of(context)!;
      final ok = await showPinAlert(
        context: context,
        session: _session,
        title: l.pinYkRandomLoseTitle,
        body: l.pinYkRandomLoseBody,
        confirmLabel: l.pinWipeAction,
        confirmId: 'pin_wipe_confirm',
        cancelId: 'pin_wipe_cancel',
      );
      if (!ok || !mounted) return;
    }
    unawaited(HapticFeedback.mediumImpact());
    FocusManager.instance.primaryFocus?.unfocus();
    _session.wipe(reason: PinWipeReason.user);
  }

  /// Opens [target]; with values in the open tool, asks first (§8.3).
  Future<void> _openTool(PinTool target, {bool confirm = true}) async {
    _session.touch();
    final current = _tool;
    if (target == current) return;
    if (current != null &&
        ((confirm && _session.toolsHaveContent) || _session.hasUnsavedValues)) {
      final l = AppLocalizations.of(context)!;
      final ok = await showPinAlert(
        context: context,
        session: _session,
        title: l.pinSwitchToolTitle(pinToolTitle(l, target)),
        body: l.pinSwitchToolBody(pinToolTitle(l, current)),
        confirmLabel: l.pinSwitchToolConfirm,
        confirmId: 'pin_tool_switch_confirm',
        cancelId: 'pin_tool_switch_cancel',
      );
      if (!ok || !mounted) return;
    }
    if (confirm) _session.returnTo = null;
    unawaited(HapticFeedback.selectionClick());
    _area.onOpenTool(target.name);
  }

  Future<void> _toolMenu(BuildContext anchor) async {
    final l = AppLocalizations.of(context)!;
    final current = _tool;
    final chosen = await showDsMenu<PinTool>(
      anchor,
      anchor: dsAnchorRect(anchor),
      items: [
        for (final t in _tools)
          DsMenuItem(
            pinToolTitle(l, t),
            t,
            glyph: pinToolGlyph(t),
            checked: t == current,
            semanticsIdentifier: 'pin_menu_${t.id}',
          ),
      ],
    );
    if (chosen != null && mounted) await _openTool(chosen);
  }

  // ── Headers ──

  Widget _titleMenu(String title, TextStyle style, {double chevron = 13}) {
    final l = AppLocalizations.of(context)!;
    final c = Ds.of(context).colors;
    return Builder(
      builder: (anchor) => Semantics(
        identifier: 'pin_tool_menu',
        header: true,
        child: Pressable(
          onTap: () => _toolMenu(anchor),
          semanticLabel: '$title, ${l.pinSwitchTool}',
          excludeChildSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: DsSize.s4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
              const SizedBox(width: DsSize.s4),
              Glyph(AppGlyph.chevronDown, size: chevron, color: c.label2),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _back({double size = DsSize.glassCircle}) {
    final l = AppLocalizations.of(context)!;
    return GlassCircle(
      glyph: AppGlyph.chevronBackward,
      semanticLabel: l.stripBack,
      semanticsIdentifier: 'btn_back',
      size: size,
      onPressed: _area.onBack,
    );
  }

  Widget _wipeCircle({double size = DsSize.glassCircle}) {
    final l = AppLocalizations.of(context)!;
    return GlassCircle(
      glyph: AppGlyph.eraser,
      semanticLabel: l.stripWipe,
      semanticsIdentifier: 'pin_wipe',
      size: size,
      onPressed: _wipe,
    );
  }

  Widget _header(PinTool? tool) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final title = tool == null ? l.pinToolsTitle : pinToolTitle(l, tool);
    Widget plain(TextStyle style) => Semantics(
          header: true,
          child: Text(title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        );
    switch (_area.frame) {
      case UiFrame.phone:
        return SizedBox(
          height: DsPinSize.navRow,
          child: tool == null
              ? Center(child: plain(ds.text.headline))
              : NavigationToolbar(
                  leading: Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: DsSize.marginCompact),
                    child: _back(),
                  ),
                  middle: _titleMenu(title, ds.text.headline),
                  trailing: Padding(
                    padding: const EdgeInsetsDirectional.only(
                        end: DsSize.marginCompact),
                    child: _wipeCircle(),
                  ),
                ),
        );
      case UiFrame.cover:
        return SizedBox(
          height: DsPinSize.coverHeader,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DsSize.marginCompact),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: tool == null
                  ? plain(ds.text.title3)
                  : _titleMenu(title, ds.text.title3, chevron: 12),
            ),
          ),
        );
      case UiFrame.spread:
        return SizedBox(
          height: DsPinSize.spreadHeader + 2,
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: DsSize.glassCircle,
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: tool == null
                          ? plain(ds.text.title3)
                          : _titleMenu(title, ds.text.title3, chevron: 12),
                    ),
                  ),
                  if (tool != null) _wipeCircle(),
                ]),
              ),
            ),
          ),
        );
      case UiFrame.stand:
      case UiFrame.desk:
        return SizedBox(
          height: DsPinSize.standBar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DsSize.marginStand),
            child: Row(children: [
              if (tool != null) ...[
                _back(size: DsSize.glassCircleStand),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: tool == null
                      ? plain(ds.text.title3)
                      : _titleMenu(title, ds.text.title3, chevron: 12),
                ),
              ),
              if (tool != null)
                _wipeCircle(size: DsSize.glassCircleStand)
              else if (_area.standTabs != null)
                _area.standTabs!,
            ]),
          ),
        );
    }
  }

  // ── Notices ──

  Widget _messageBanner(PinMessage m) {
    final l = AppLocalizations.of(context)!;
    final c = Ds.of(context).colors;
    final Widget trailing = m.actionLabel != null && m.onAction != null
        ? DsButton.inline(
            label: m.actionLabel!,
            onBanner: true,
            semanticsIdentifier: m.actionId,
            onPressed: () {
              ref.read(pinMessagesProvider.notifier).clear();
              m.onAction!();
            },
          )
        : Semantics(
            identifier: 'pin_message_dismiss',
            child: Pressable(
              onTap: () => ref.read(pinMessagesProvider.notifier).clear(),
              semanticLabel: l.pinDismiss,
              excludeChildSemantics: true,
              child: SizedBox.square(
                dimension: DsSize.hit,
                child: Center(
                  child: Glyph(AppGlyph.xmark, size: 17, color: c.label2),
                ),
              ),
            ),
          );
    return Semantics(
      identifier: m.identifier,
      liveRegion: true,
      container: true,
      child: DsBanner(
        kind: switch (m.kind) {
          PinMessageKind.info => BannerKind.info,
          PinMessageKind.caution => BannerKind.caution,
          PinMessageKind.danger => BannerKind.danger,
        },
        text: m.text,
        trailing: trailing,
      ),
    );
  }

  List<Widget> _notices(PinTool? tool) {
    final l = AppLocalizations.of(context)!;
    final message = ref.watch(pinMessagesProvider);
    final session = _session;
    return [
      if (message != null) _messageBanner(message),
      if (session.clipboardHoldsPaste.value)
        Semantics(
          identifier: 'pin_clipboard_reminder',
          container: true,
          child: DsBanner(
            kind: BannerKind.caution,
            text: l.pinPastedStillOnClipboard,
            trailing: DsButton.inline(
              label: l.pinClearClipboard,
              onBanner: true,
              semanticsIdentifier: 'pin_clear_clipboard',
              onPressed: _clearClipboard,
            ),
          ),
        ),
      // PIN 24 shows the seed it holds itself.
      if (session.seed.hasSeed && tool != PinTool.pin24)
        Semantics(
          identifier: 'pin_seed_in_memory',
          container: true,
          child: DsBanner(
            kind: BannerKind.info,
            text: l.pinSeedInMemory(session.seed.wordCount),
            trailing: DsButton.inline(
              label: l.pin24WipeSeed,
              onBanner: true,
              semanticsIdentifier: 'pin_wipe_cached_seed',
              onPressed: () => session.wipe(
                scope: PinWipeScope.seed,
                reason: PinWipeReason.user,
              ),
            ),
          ),
        ),
      if (widget.host.screenshotsAllowedBuild)
        Semantics(
          identifier: 'pin_screenshots_allowed',
          container: true,
          child: DsBanner(
            kind: BannerKind.caution,
            text: l.pinScreenshotsAllowedBuild,
          ),
        ),
    ];
  }

  Future<void> _clearClipboard() async {
    _session.touch();
    final privacy = ref.read(privacyServiceProvider);
    await privacy.clearClipboard();
    if (!mounted) return;
    _session.clipboardHoldsPaste.value = false;
    ref
        .read(pinMessagesProvider.notifier)
        .show(PinMessage(AppLocalizations.of(context)!.pinClipboardCleared));
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return ListenableBuilder(
      listenable: Listenable.merge([session.clipboardHoldsPaste, session.seed]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final tool = _tool;
    final frame = _area.frame;
    final g = _area.geometry;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final below = frame == UiFrame.phone ? 0.0 : g.padding.bottom;
    final keyboard = insets > below ? insets - below : 0.0;
    final place = PinPlace(
      frame: frame,
      geometry: g,
      header: _header(tool),
      veil: widget.host.veil,
      keyboard: keyboard > 0,
      notices: _notices(tool),
      intro: frame == UiFrame.spread ? _intro(inset: false) : null,
      openTool: (t, {bool confirm = true}) => _openTool(t, confirm: confirm),
      child: tool == null
          ? _PinRoot(
              tools: _tools,
              intro: _intro(inset: frame != UiFrame.spread),
              standTabs: _area.standTabs,
              onOpen: (t) => _openTool(t),
            )
          : _toolView(tool),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: KeyboardDismissRegion(child: place),
      ),
    );
  }

  Widget _intro({required bool inset}) {
    final ds = Ds.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(horizontal: inset ? 16 : 0),
      child: Text(
        AppLocalizations.of(context)!.pinIntro,
        style: ds.text.footnote.copyWith(color: ds.colors.label2),
      ),
    );
  }

  Widget _toolView(PinTool tool) {
    final view = KeyedSubtree(
      key: _toolKeys[tool],
      child: switch (tool) {
        PinTool.pinShift => const PinShiftView(),
        PinTool.pin24 => const Pin24View(),
        PinTool.yubikey => const YubikeyView(),
        PinTool.legacyMask => const LegacyMaskView(),
      },
    );
    return _ported.contains(tool) ? view : _InterimToolFrame(child: view);
  }
}

/// A tool view that does not lay itself out yet: the header over one
/// scroll of the view (interim, until every tool is a [PinToolLayout]).
class _InterimToolFrame extends StatelessWidget {
  const _InterimToolFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final place = PinPlace.of(context);
    final pad = place.frame.margin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
              horizontal: place.frame == UiFrame.spread ? pad : 0),
          child: place.header,
        ),
        Expanded(
          child: PinVeiled(
            veil: place.veil,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...pinSpaced(place.notices, DsPinSize.blockGapTight),
                  if (place.notices.isNotEmpty)
                    const SizedBox(height: DsPinSize.blockGapTight),
                  child,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The tool list (B11)
// ─────────────────────────────────────────────────────────────────────────────

class _PinRoot extends StatelessWidget {
  const _PinRoot({
    required this.tools,
    required this.intro,
    required this.standTabs,
    required this.onOpen,
  });

  final List<PinTool> tools;
  final Widget intro;
  final Widget? standTabs;
  final void Function(PinTool tool) onOpen;

  Widget _list() => PinGroup(
        dividerIndent: DsPinSize.toolRowIndent,
        children: [for (final t in tools) _ToolRow(tool: t, onTap: () => onOpen(t))],
      );

  @override
  Widget build(BuildContext context) {
    final place = PinPlace.of(context);
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    Widget scroll(EdgeInsets padding, List<Widget> children) =>
        SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        );
    final notices = place.notices;
    final head = [
      ...pinSpaced(notices, DsPinSize.blockGapTight),
      if (notices.isNotEmpty) const SizedBox(height: DsPinSize.blockGapTight),
    ];
    switch (place.frame) {
      case UiFrame.phone:
      case UiFrame.cover:
        final phone = place.frame == UiFrame.phone;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            place.header,
            Expanded(
              child: PinVeiled(
                veil: place.veil,
                child: scroll(
                  EdgeInsets.fromLTRB(
                      DsSize.marginCompact,
                      phone ? DsPinSize.phoneTop : 0,
                      DsSize.marginCompact,
                      phone ? DsPinSize.phoneTabBarRoom : DsSize.s16),
                  [...head, intro, const SizedBox(height: DsSize.s16), _list()],
                ),
              ),
            ),
          ],
        );
      case UiFrame.spread:
        final g = place.geometry;
        final originX = g.content.left;
        final foldL = g.fold!.left - originX;
        final foldX = g.left!.right - originX;
        final foldR = g.fold!.right - originX;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: foldX,
            right: 0,
            top: 0,
            bottom: -g.padding.bottom,
            child: ColoredBox(color: ds.colors.page),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: foldL,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: DsSize.marginSpreadLeft),
                  child: place.header,
                ),
                Expanded(
                  child: PinVeiled(
                    veil: place.veil,
                    child: scroll(
                      const EdgeInsets.fromLTRB(DsSize.marginSpreadLeft, 0,
                          DsSize.marginSpreadLeft, DsPinSize.pageEnd),
                      [
                        place.intro ?? intro,
                        const SizedBox(height: DsSize.s16),
                        ...head,
                        _list(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: foldR + DsSize.s16,
            right: DsSize.s16,
            top: 96,
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: StatusFace(
                tile: const GlyphTile(AppGlyph.keyHorizontal, size: 48),
                title: l.pinChooseToolLeft,
              ),
            ),
          ),
        ]);
      case UiFrame.stand:
      case UiFrame.desk:
        final g = place.geometry;
        final foldTop = g.fold!.top - g.padding.top;
        final foldBottom = g.fold!.bottom - g.padding.top;
        return LayoutBuilder(builder: (context, box) {
          final h = box.maxHeight;
          final topH = foldTop.clamp(0.0, h);
          final bottomTop = foldBottom.clamp(0.0, h);
          return Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: topH,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  place.header,
                  Expanded(
                    child: PinVeiled(
                      veil: place.veil,
                      child: scroll(
                        const EdgeInsets.fromLTRB(DsSize.marginStand,
                            DsPinSize.standTop, DsSize.marginStand, DsSize.s16),
                        [intro, const SizedBox(height: DsSize.s16), _list()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (notices.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: bottomTop,
                height: h - bottomTop,
                child: PinVeiled(
                  veil: place.veil,
                  face: false,
                  child: scroll(
                    const EdgeInsets.fromLTRB(DsSize.marginStand,
                        DsPinSize.standBottomTop, DsSize.marginStand, DsPinSize.pageEnd),
                    pinSpaced(notices, DsPinSize.blockGapTight),
                  ),
                ),
              ),
          ]);
        });
    }
  }
}

/// A row of the tool list (B11): glyph tile 36 · title · subtitle · chevron.
class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.tool, required this.onTap});

  final PinTool tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final title = pinToolTitle(l, tool);
    final subtitle = _toolSubtitle(l, tool);
    return Semantics(
      identifier: 'pin_tool_${tool.id}',
      container: true,
      child: Pressable(
        onTap: onTap,
        color: Colors.transparent,
        pressedColor: c.controlPressed,
        semanticLabel: '$title, $subtitle',
        excludeChildSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsPinSize.toolRow),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 16, 10),
            child: Row(children: [
              GlyphTile(pinToolGlyph(tool), size: DsPinSize.toolTile),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ds.text.headline),
                    Text(subtitle,
                        style: ds.text.subhead.copyWith(color: c.label2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const RowChevron(),
            ]),
          ),
        ),
      ),
    );
  }
}
