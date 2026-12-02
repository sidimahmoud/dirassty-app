import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../auth/application/auth_providers.dart';
import '../../student/application/student_providers.dart';
import '../data/help_models.dart';
import '../data/help_repository.dart';

final Provider<HelpRepository> helpRepositoryProvider = Provider(
  (ref) => HelpRepository(
    ref.watch(apiClientProvider),
    ref.watch(supabaseClientProvider),
  ),
);

/// Open or not, questions left today, unread answers. Kept for the session
/// (one small call); refreshed after asking and when "Mes questions" opens.
/// null when it can't be loaded (feature hidden, never an error screen).
final FutureProvider<HelpStatus?> helpStatusProvider =
    FutureProvider((ref) async {
  ref.watch(appAuthStateProvider);
  try {
    return await ref.watch(helpRepositoryProvider).status();
  } catch (_) {
    return null;
  }
});

final AutoDisposeFutureProvider<List<HelpQuestionSummary>> myQuestionsProvider =
    FutureProvider.autoDispose(
  (ref) => ref.watch(helpRepositoryProvider).myQuestions(),
);

final AutoDisposeFutureProviderFamily<HelpQuestionDetail, String>
    helpQuestionProvider = FutureProvider.autoDispose.family(
  (ref, String id) => ref.watch(helpRepositoryProvider).question(id),
);

final AutoDisposeFutureProviderFamily<List<LessonFaq>, String>
    lessonFaqsProvider =
    FutureProvider.autoDispose.family((ref, String id) async {
  try {
    return await ref.watch(helpRepositoryProvider).lessonFaqs(id);
  } catch (_) {
    return const [];
  }
});

final AutoDisposeFutureProvider<List<({String id, String label})>>
    helpSubjectsProvider = FutureProvider.autoDispose((ref) async {
  final student = await ref.watch(currentStudentProvider.future);
  return ref.watch(helpRepositoryProvider).subjects(student.grade);
});
