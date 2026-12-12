// Plan DUO-56/57: "the phone was closed" is UIHinge.status reaching
// `closed` from an open posture; `unknown` and `partiallyOpen` alone never
// fire, and neither does a start with the phone already closed.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/services/duo_geometry.dart';

DuoState _report(HingeStatus hinge, {bool hasHinge = true, int seq = 0}) =>
    DuoState(hasHinge: hasHinge, hinge: hinge, seq: seq);

List<bool> _feed(List<DuoState?> reports) {
  final detector = PhoneClosedDetector();
  return [for (final r in reports) detector.feed(r)];
}

void main() {
  const open = HingeStatus.flat;
  const half = HingeStatus.halfOpen;
  const closed = HingeStatus.closed;
  const unknown = HingeStatus.unknown;

  test('fully or partially open, then closed: fires once', () {
    expect(_feed([_report(open), _report(closed)]), [false, true]);
    expect(_feed([_report(half), _report(closed)]), [false, true]);
    // Further closed reports (bounds, traits) do not fire again.
    expect(
      _feed([_report(open), _report(closed), _report(closed)]),
      [false, true, false],
    );
  });

  test('partiallyOpen and unknown never fire by themselves', () {
    expect(
      _feed([_report(open), _report(half), _report(unknown), _report(open)]),
      [false, false, false, false],
    );
  });

  test('unknown in between keeps the last known posture', () {
    expect(_feed([_report(open), _report(unknown), _report(closed)]),
        [false, false, true]);
  });

  test('a start with the phone already closed does not fire', () {
    expect(_feed([_report(closed)]), [false]);
    expect(_feed([_report(unknown), _report(closed)]), [false, false]);
    expect(_feed([null, _report(closed)]), [false, false]);
  });

  test('no hinge or no bridge: nothing fires', () {
    expect(
      _feed([
        _report(open, hasHinge: false),
        _report(closed, hasHinge: false),
      ]),
      [false, false],
    );
    expect(_feed([_report(open), null, _report(closed)]), [false, false, true]);
  });

  test('closing again after reopening fires again', () {
    expect(
      _feed([_report(open), _report(closed), _report(half), _report(closed)]),
      [false, true, false, true],
    );
  });

  test('listenForPhoneClosed follows a listenable and stops', () {
    final state = ValueNotifier<DuoState?>(_report(open));
    var closes = 0;
    final stop = listenForPhoneClosed(state, () => closes++);
    state.value = _report(closed, seq: 1);
    expect(closes, 1);
    state.value = _report(open, seq: 2);
    stop();
    state.value = _report(closed, seq: 3);
    expect(closes, 1);
    // Stopping after the notifier is gone is harmless.
    final gone = ValueNotifier<DuoState?>(null);
    final stopGone = listenForPhoneClosed(gone, () {});
    gone.dispose();
    stopGone();
  });
}
