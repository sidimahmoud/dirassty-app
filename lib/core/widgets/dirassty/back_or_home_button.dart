import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/dirassty_theme.dart';

/// Back arrow that always works: goes back when there's a screen behind,
/// else to the home of the space (a screen opened straight from a
/// notification has nothing behind it).
class BackOrHomeButton extends StatelessWidget {
  const BackOrHomeButton({this.home = '/home', super.key});

  final String home;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(home);
        }
      },
      icon: const BackButtonIcon(),
      color: DirasstyColors.ink,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    );
  }
}
