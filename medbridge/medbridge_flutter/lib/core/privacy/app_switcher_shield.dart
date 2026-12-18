import 'package:material_ui/material_ui.dart';

/// Covers the app whenever it leaves the foreground, so the app-switcher
/// snapshot shows a plain screen instead of medicines and results (A11).
class AppSwitcherShield extends StatefulWidget {
  const AppSwitcherShield({required this.child, super.key});
  final Widget child;

  @override
  State<AppSwitcherShield> createState() => _AppSwitcherShieldState();
}

class _AppSwitcherShieldState extends State<AppSwitcherShield> {
  late final AppLifecycleListener _listener;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onStateChange: _onState);
  }

  void _onState(AppLifecycleState s) {
    final cover = s != AppLifecycleState.resumed;
    if (cover != _covered) setState(() => _covered = cover);
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (_covered)
        Positioned.fill(
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: Center(
              child: Icon(
                Icons.medication,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
    ],
  );
}
