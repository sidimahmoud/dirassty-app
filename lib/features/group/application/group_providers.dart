import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_providers.dart';
import '../data/group_repository.dart';

final Provider<GroupRepository> groupRepositoryProvider = Provider(
  (ref) => GroupRepository(ref.watch(supabaseClientProvider)),
);

final AutoDisposeFutureProvider<List<GroupAnnouncement>> groupFeedProvider =
    FutureProvider.autoDispose(
  (ref) => ref.watch(groupRepositoryProvider).feed(),
);

/// Unread messages for the Home card; 0 when it can't be loaded (feature
/// not deployed yet, offline) — never an error on Home.
final FutureProvider<int> groupUnreadProvider = FutureProvider((ref) async {
  ref.watch(appAuthStateProvider);
  try {
    return await ref.watch(groupRepositoryProvider).unreadCount();
  } catch (_) {
    return 0;
  }
});
