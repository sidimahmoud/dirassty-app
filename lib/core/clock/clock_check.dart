import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../config/supabase_config.dart';
import '../theme/dirassty_theme.dart';
import '../widgets/dirassty/dirassty_widgets.dart';

/// How far the phone's clock is from the server's (phone − server), from
/// the `Date` header of a tiny Supabase request. null when it can't be
/// told (offline…): never blocks anyone by mistake.
///
/// Why: the login library decides "this session has expired" with the
/// phone's clock. A phone set ahead (date changed by hand) sees every new
/// session as already expired, refreshes it in a loop until the server
/// refuses, and drops it — the student lands on "تعذّر تحميل ملفك الشخصي"
/// and back on Welcome, on that phone only.
Future<Duration?> measureClockSkew() async {
  try {
    final DateTime sent = DateTime.now();
    final http.Response res = await http.get(
      Uri.parse('${SupabaseConfig.url}/auth/v1/health'),
      headers: {'apikey': SupabaseConfig.anonKey},
    ).timeout(const Duration(seconds: 8));
    final String? date = res.headers['date'];
    if (date == null) return null;
    final DateTime server = HttpDate.parse(date);
    // Middle of the round trip ≈ when the server stamped the date.
    final DateTime received = DateTime.now();
    final DateTime phoneAtServer = sent.add(received.difference(sent) ~/ 2);
    return phoneAtServer.toUtc().difference(server);
  } catch (_) {
    return null;
  }
}

/// Above this the full-screen "fix your date" message shows. Logins are
/// corrected automatically for any gap ([SessionClockFix]); this is for
/// phones so far off that dates in the app (subscription end, exams…)
/// would be wrong too.
const Duration kMaxClockSkew = Duration(hours: 12);

/// Keeps logins alive on a phone whose clock is off, without the student
/// changing anything: the login library compares the session's expiry
/// with the *phone's* clock, so each session (at sign-in, at every
/// refresh, at launch) gets its expiry shifted by the measured gap —
/// expiry as the phone's clock reads it. A phone 2 h ahead then refreshes
/// normally instead of seeing every new session as already expired.
class SessionClockFix {
  SessionClockFix(this._auth);

  final GoTrueClient _auth;
  Duration _skew = Duration.zero;
  StreamSubscription<AuthState>? _sub;

  /// Gaps below this are ignored (normal network delay).
  static const Duration _tolerance = Duration(seconds: 30);

  void start() {
    _sub = _auth.onAuthStateChange.listen(
      (state) => _apply(state.session),
      onError: (Object _) {},
    );
  }

  void dispose() => _sub?.cancel();

  void setSkew(Duration? skew) {
    if (skew == null) return;
    _skew = skew;
    _apply(_auth.currentSession);
  }

  void _apply(Session? session) {
    if (session == null || _skew.abs() < _tolerance) return;
    final int? exp = _jwtExpiry(session.accessToken);
    if (exp == null) return;
    session.expiresAt = exp + _skew.inSeconds;
  }

  /// The `exp` claim (server time, seconds) of a JWT, or null.
  static int? _jwtExpiry(String token) {
    try {
      final List<String> parts = token.split('.');
      if (parts.length != 3) return null;
      final Map<String, dynamic> payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      return (payload['exp'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }
}

/// Re-measured at launch and when the app comes back (see DirasstyApp).
final FutureProvider<Duration?> clockSkewProvider =
    FutureProvider((ref) => measureClockSkew());

/// Above every screen (MaterialApp.builder): when the phone's date / time
/// is very wrong (> [kMaxClockSkew]), a full-screen explanation with how to
/// fix it. Smaller gaps are handled silently by [SessionClockFix]. Debug
/// builds are never blocked.
class ClockSkewGuard extends ConsumerWidget {
  const ClockSkewGuard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Duration? skew = ref.watch(clockSkewProvider).valueOrNull;
    final bool wrong =
        !kDebugMode && skew != null && skew.abs() > kMaxClockSkew;
    if (!wrong) return child;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final bool ios = defaultTargetPlatform == TargetPlatform.iOS;
    return Stack(
      children: [
        child,
        // Material: this sits above the Navigator (no Scaffold), and Text /
        // buttons need it (same as UpdateGate).
        Positioned.fill(
          child: Material(
            color: DirasstyColors.background,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(DirasstySpace.xl),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(
                      child: IconBadge(
                        icon: Icons.schedule_rounded,
                        size: 72,
                        background: DirasstyColors.goldTint,
                        foreground: DirasstyColors.goldStroke,
                      ),
                    ),
                    const SizedBox(height: DirasstySpace.lg),
                    Text(
                      l10n.clockWrongTitle,
                      textAlign: TextAlign.center,
                      style: type.titleSmall,
                    ),
                    const SizedBox(height: DirasstySpace.sm),
                    Text(
                      l10n.clockWrongBody,
                      textAlign: TextAlign.center,
                      style: type.body,
                    ),
                    const SizedBox(height: DirasstySpace.md),
                    Container(
                      padding: const EdgeInsets.all(DirasstySpace.md),
                      decoration: const BoxDecoration(
                        color: DirasstyColors.tealTint,
                        borderRadius: DirasstyRadius.cardR,
                      ),
                      child: Text(
                        ios
                            ? l10n.clockWrongStepsIos
                            : l10n.clockWrongStepsAndroid,
                        textAlign: TextAlign.center,
                        style: type.subheading.copyWith(
                          color: DirasstyColors.tealDark,
                        ),
                      ),
                    ),
                    const SizedBox(height: DirasstySpace.xl),
                    DirasstyButton(
                      label: l10n.clockWrongRetry,
                      icon: Icons.refresh_rounded,
                      onPressed: () => ref.invalidate(clockSkewProvider),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
