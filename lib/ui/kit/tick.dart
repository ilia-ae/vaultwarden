// A once-a-second rebuild for what shows time passing (countdowns, "12 s
// ago"). Owned by the widget tree: the timer stops when the widget leaves it,
// so nothing ticks behind a lock or after a test.
import 'dart:async';

import 'package:flutter/widgets.dart';

/// Rebuilds [builder] every second while mounted and [active].
class SecondTick extends StatefulWidget {
  const SecondTick({super.key, required this.builder, this.active = true});

  final WidgetBuilder builder;

  /// False stops the timer (nothing on screen changes with time).
  final bool active;

  @override
  State<SecondTick> createState() => _SecondTickState();
}

class _SecondTickState extends State<SecondTick> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SecondTick old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.active) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
