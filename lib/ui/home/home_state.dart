// Navigation state of the signed-in app (DESIGN.md §1.7, §8): three tabs,
// each with its own stack of pages. The state lives above the layout switch,
// so fold, unfold and rotation only change how the same stack is drawn
// ("the right page wins", §8.2).
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart' show isLockedProvider;
import '../../demo_runtime.dart';
import '../../providers/session_provider.dart';

/// The three tabs (Requests · PIN · Settings).
enum HomeTab { requests, pin, settings }

/// A page in a tab's stack.
@immutable
sealed class HomePage {
  const HomePage();

  /// Pages that are a list (left page on the spread, bottom on Stand);
  /// others are details (right page / top half).
  bool get isList;

  /// The tab bar / strip tabs stay on list pages and list pushes (§4.2).
  bool get showsTabs => isList;
}

/// Requests root: status header, banners, waiting and answered.
class RequestsRoot extends HomePage {
  const RequestsRoot();
  @override
  bool get isList => true;
  @override
  bool operator ==(Object other) => other is RequestsRoot;
  @override
  int get hashCode => 1;
}

/// Verify of one request.
class VerifyPage extends HomePage {
  const VerifyPage(this.requestId);
  final String requestId;
  @override
  bool get isList => false;
  @override
  bool operator ==(Object other) => other is VerifyPage && other.requestId == requestId;
  @override
  int get hashCode => Object.hash(2, requestId);
}

/// History list (pushed from Requests).
class HistoryPage extends HomePage {
  const HistoryPage();
  @override
  bool get isList => true;
  @override
  bool operator ==(Object other) => other is HistoryPage;
  @override
  int get hashCode => 3;
}

/// History detail of one entry.
class HistoryDetailPage extends HomePage {
  const HistoryDetailPage(this.requestId);
  final String requestId;
  @override
  bool get isList => false;
  @override
  bool operator ==(Object other) => other is HistoryDetailPage && other.requestId == requestId;
  @override
  int get hashCode => Object.hash(4, requestId);
}

/// PIN tool list (tab root).
class PinRoot extends HomePage {
  const PinRoot();
  @override
  bool get isList => true;
  @override
  bool operator ==(Object other) => other is PinRoot;
  @override
  int get hashCode => 5;
}

/// One PIN tool (a task view: tabs hidden).
class PinToolPage extends HomePage {
  const PinToolPage(this.tool);

  /// `PinTool.name` of lib/screens/pin/pin_session.dart.
  final String tool;
  @override
  bool get isList => false;
  @override
  bool get showsTabs => false;
  @override
  bool operator ==(Object other) => other is PinToolPage && other.tool == tool;
  @override
  int get hashCode => Object.hash(6, tool);
}

/// Settings root (categories on the spread).
class SettingsRoot extends HomePage {
  const SettingsRoot();
  @override
  bool get isList => true;
  @override
  bool operator ==(Object other) => other is SettingsRoot;
  @override
  int get hashCode => 7;
}

/// A Settings sub-page (category or picker).
class SettingsSubPage extends HomePage {
  const SettingsSubPage(this.id);

  /// e.g. 'security', 'autoLock', 'theme', 'language', 'account', 'sync'.
  final String id;
  @override
  bool get isList => false;
  @override
  bool get showsTabs => true;
  @override
  bool operator ==(Object other) => other is SettingsSubPage && other.id == id;
  @override
  int get hashCode => Object.hash(8, id);
}

/// The whole navigation state.
@immutable
class HomeNav {
  const HomeNav({
    this.tab = HomeTab.requests,
    this.requests = const [RequestsRoot()],
    this.pin = const [PinRoot()],
    this.settings = const [SettingsRoot()],
  });

  final HomeTab tab;
  final List<HomePage> requests;
  final List<HomePage> pin;
  final List<HomePage> settings;

  List<HomePage> stackOf(HomeTab t) => switch (t) {
        HomeTab.requests => requests,
        HomeTab.pin => pin,
        HomeTab.settings => settings,
      };

  List<HomePage> get stack => stackOf(tab);
  HomePage get top => stack.last;
  bool get canPop => stack.length > 1;

  HomeNav copyWithStack(HomeTab t, List<HomePage> s) => HomeNav(
        tab: tab,
        requests: t == HomeTab.requests ? s : requests,
        pin: t == HomeTab.pin ? s : pin,
        settings: t == HomeTab.settings ? s : settings,
      );

  HomeNav withTab(HomeTab t) =>
      HomeNav(tab: t, requests: requests, pin: pin, settings: settings);
}

class HomeNavNotifier extends StateNotifier<HomeNav> {
  HomeNavNotifier([HomeNav? initial]) : super(initial ?? const HomeNav());

  void selectTab(HomeTab t) {
    if (state.tab != t) state = state.withTab(t);
  }

  /// Pushes [page] on the current tab (no-op if it is already on top).
  void push(HomePage page) {
    if (state.top == page) return;
    state = state.copyWithStack(state.tab, [...state.stack, page]);
  }

  /// Replaces the top page (e.g. picking another request on the spread).
  void replaceTop(HomePage page) {
    final s = state.stack;
    if (s.length == 1) return push(page);
    state = state.copyWithStack(state.tab, [...s.sublist(0, s.length - 1), page]);
  }

  /// Shows [detail] next to its list: replaces a detail on top, else pushes.
  void showDetail(HomePage detail) {
    if (!state.top.isList) {
      replaceTop(detail);
    } else {
      push(detail);
    }
  }

  /// Back to the start (a lock closes the views).
  void reset() => state = const HomeNav();

  bool pop() {
    if (!state.canPop) return false;
    final s = state.stack;
    state = state.copyWithStack(state.tab, s.sublist(0, s.length - 1));
    return true;
  }

  /// Back to the tab's root.
  void popToRoot([HomeTab? tab]) {
    final t = tab ?? state.tab;
    final s = state.stackOf(t);
    if (s.length > 1) state = state.copyWithStack(t, [s.first]);
  }

  /// Opens Requests and Verify of [requestId] (open events only, RD-49).
  void openVerify(String requestId) {
    state = HomeNav(
      tab: HomeTab.requests,
      requests: [const RequestsRoot(), VerifyPage(requestId)],
      pin: state.pin,
      settings: state.settings,
    );
  }
}

/// Starts over on every lock and every account change: a lock closes the
/// views (the next unlock opens Requests).
final homeNavProvider = StateNotifierProvider<HomeNavNotifier, HomeNav>((ref) {
  ref.watch(isLockedProvider);
  ref.watch(sessionProvider.select((s) => s.valueOrNull?.email));
  return HomeNavNotifier();
}, dependencies: [isLockedProvider, sessionProvider]);

/// Where the app opens in a demo build (`DEMO_TAB`, see [demoStartTab]);
/// taken once: the shell clears it when it got there.
final demoStartTabProvider =
    StateProvider<DemoStartTab?>((ref) => demoStartTab);

/// `DEMO_VERIFY=typed` (see [demoVerifyTyped]); a provider so tests can
/// set it.
final demoVerifyTypedProvider = Provider<bool>((ref) => demoVerifyTyped);

/// Marks a [HomeShell] that the lock put on screen (lib/widgets/unlock_shell
/// .dart): its mount is an open event of DESIGN.md §8.1 — a cold start, an
/// unlock or a resume — so with exactly one request waiting it opens that
/// request's Verify. A shell mounted any other way (tests, previews) is not
/// an open event. Arrival never navigates (RD-49).
class HomeOpenEvent extends InheritedWidget {
  const HomeOpenEvent({super.key, required super.child});

  /// Whether [context] sits under the lock's open event.
  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeOpenEvent>() != null;

  @override
  bool updateShouldNotify(HomeOpenEvent oldWidget) => false;
}

/// When the requests the signed-in shell last saw run out (local clock,
/// [requestClockProvider]), one entry per waiting request — no request
/// data. The lock counts the ones still in their window (RD-60a) without
/// building the requests notifier: nothing is fetched, polled or connected
/// while locked (GAP-T7-1). Empty until the shell has seen a list; reset on
/// every account change.
final lastPendingExpiriesProvider = StateProvider<List<DateTime>>((ref) {
  ref.watch(sessionProvider.select((s) => s.valueOrNull?.email));
  return const [];
}, dependencies: [sessionProvider]);

/// The device owner's check (Touch ID or passcode) is on screen for turning
/// a protection off (Settings, §8.3): the shell shows the Touch ID cue
/// (§5.24) meanwhile.
final ownerCheckPendingProvider = StateProvider<bool>((_) => false);
