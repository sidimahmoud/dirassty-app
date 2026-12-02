import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/app_localizations.dart';
import 'dirassty/dirassty_widgets.dart';

/// "Version 1.2.2 (12)" — centred, small, at the bottom of Profil, so
/// support can ask a user which version they run.
class AppVersionLabel extends StatelessWidget {
  const AppVersionLabel({super.key});

  static final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, snap) {
        final PackageInfo? info = snap.data;
        if (info == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            AppLocalizations.of(context)
                .appVersionLabel('${info.version} (${info.buildNumber})'),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: context.dirasstyType.label,
          ),
        );
      },
    );
  }
}
