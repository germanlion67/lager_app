import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../screens/app_lock_screen.dart';

/// Places the lock above the whole Navigator while retaining its route stack.
class AppLockGate extends StatelessWidget {
  const AppLockGate({
    required this.locked,
    required this.child,
    required this.onUnlocked,
    this.lockGeneration = 0,
    this.onRecover,
    this.authentication,
    super.key,
  });

  final bool locked;
  final Widget child;
  final VoidCallback onUnlocked;

  /// Changes whenever a new lock cycle invalidates outstanding attempts.
  final int lockGeneration;
  final Future<bool> Function(String password)? onRecover;
  final LocalAuthentication? authentication;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: locked,
          child: ExcludeSemantics(
            excluding: locked,
            child: IgnorePointer(
              ignoring: locked,
              child: child,
            ),
          ),
        ),
        if (locked)
          HeroControllerScope.none(
            child: Navigator(
              key: ValueKey(lockGeneration),
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => AppLockScreen(
                  onUnlocked: onUnlocked,
                  onRecover: onRecover,
                  authentication: authentication,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
