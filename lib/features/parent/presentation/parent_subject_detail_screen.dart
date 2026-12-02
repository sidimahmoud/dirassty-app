import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/chapter.dart';
import '../../../core/models/lesson.dart';
import '../../../core/models/lesson_progress_summary.dart';
import '../../../core/models/student.dart';
import '../../../core/theme/dirassty_theme.dart';
import '../../../core/theme/subject_colors.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../../courses/application/courses_providers.dart';
import '../../progress/application/progress_providers.dart';
import '../application/parent_providers.dart';

/// A single child's lesson-by-lesson breakdown for one subject — opened
/// from the mastery list / "Détail leçon par leçon" on
/// [ChildProgressScreen]. Two separate facts per lesson (finished the
/// lesson vs. actually did its exercises), which one blended mastery %
/// would hide. No handoff mock of its own; built from the Dirassty
/// components (DirasstyCard, DirasstyProgressBar, chapter rows as on
/// SubjectDetail.dc.html).
class ParentSubjectDetailScreen extends ConsumerWidget {
  const ParentSubjectDetailScreen({
    required this.studentId,
    required this.subjectKey,
    super.key,
  });

  static const String path = '/parent/child/:studentId/subject/:subjectKey';
  static const String name = 'parentSubjectDetail';

  final String studentId;
  final String subjectKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<List<Student>> students =
        ref.watch(studentsByParentProvider);
    final Student? child =
        students.valueOrNull?.where((s) => s.id == studentId).firstOrNull;
    final String? dbLabel = child == null
        ? null
        : ref
            .watch(
              subjectsWithMasteryForStudentProvider(
                (
                  studentId: child.id,
                  country: child.country,
                  grade: child.grade,
                ),
              ),
            )
            .valueOrNull
            ?.where((s) => s.key == subjectKey)
            .firstOrNull
            ?.label;

    return Scaffold(
      backgroundColor: DirasstyColors.background,
      appBar: AppBar(
        title: Text(
          subjectDisplayName(
            subjectKey,
            isArabic: context.isArabicLocale,
            dbLabel: dbLabel,
          ),
        ),
      ),
      body: students.when(
        loading: () => const _Skeleton(),
        error: (_, __) => ErrorState(
          title: l10n.errGeneric,
          onRetry: () => ref.invalidate(studentsByParentProvider),
        ),
        data: (list) {
          final Student? student =
              list.where((s) => s.id == studentId).firstOrNull;
          if (student == null) {
            return EmptyState(
              icon: Icons.person_off_outlined,
              title: l10n.childNotFound,
            );
          }
          return _Body(student: student, subjectKey: subjectKey);
        },
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.student, required this.subjectKey});

  final Student student;
  final String subjectKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ({String country, int grade, String subjectKey}) chaptersArgs = (
      country: student.country,
      grade: student.grade,
      subjectKey: subjectKey,
    );
    final AsyncValue<List<Chapter>> chapters =
        ref.watch(chaptersForProvider(chaptersArgs));
    final AsyncValue<Map<String, LessonProgressSummary>> summary = ref.watch(
      lessonProgressSummaryProvider(
        (
          studentId: student.id,
          subjectKey: subjectKey,
          grade: student.grade,
        ),
      ),
    );

    return chapters.when(
      loading: () => const _Skeleton(),
      error: (_, __) => ErrorState(
        title: l10n.errGeneric,
        onRetry: () => ref.invalidate(chaptersForProvider(chaptersArgs)),
      ),
      data: (chapterList) {
        final List<CurriculumLesson> allLessons =
            chapterList.expand((c) => c.lessons).toList();
        if (allLessons.isEmpty) {
          return EmptyState(
            icon: Icons.menu_book_outlined,
            title: l10n.noContentYet,
          );
        }
        final Map<String, LessonProgressSummary> byLesson =
            summary.valueOrNull ?? const {};
        LessonProgressSummary of(CurriculumLesson l) =>
            byLesson[l.id] ?? LessonProgressSummary.none;
        // A chapter is finished when every lesson in it has been opened.
        bool done(Chapter c) =>
            c.lessons.isNotEmpty && c.lessons.every((l) => of(l).viewed);
        final List<Chapter> withLessons =
            chapterList.where((c) => c.lessons.isNotEmpty).toList();
        final int finished = withLessons.where(done).length;

        return ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(
            DirasstySpace.screen,
            DirasstySpace.sm,
            DirasstySpace.screen,
            DirasstySpace.xxl,
          ),
          children: [
            DirasstyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.chaptersFinished(finished, withLessons.length),
                    style: context.dirasstyType.subheading,
                  ),
                  const SizedBox(height: DirasstySpace.sm),
                  DirasstyProgressBar(
                    value:
                        withLessons.isEmpty ? 0 : finished / withLessons.length,
                    color: DirasstyColors.teal,
                  ),
                ],
              ),
            ),
            const SizedBox(height: DirasstySpace.lg),
            DirasstyCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (int i, Chapter chapter)
                      in withLessons.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    _ChapterRow(
                      chapter: chapter,
                      done: done(chapter),
                      lessonsDone:
                          chapter.lessons.where((l) => of(l).viewed).length,
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One chapter: ✓ "Terminé" when every lesson was opened, else an empty
/// circle and "2/5 leçons". No lesson-by-lesson detail for parents.
class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.done,
    required this.lessonsDone,
  });

  final Chapter chapter;
  final bool done;
  final int lessonsDone;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: DirasstySpace.lg,
        vertical: DirasstySpace.md,
      ),
      child: Row(
        children: [
          Icon(
            done
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 24,
            color: done ? DirasstyColors.teal : DirasstyColors.idle,
          ),
          const SizedBox(width: DirasstySpace.md),
          Expanded(
            child: Text(
              l10n.chapterTitle(chapter.num, chapter.title),
              style: type.subheading.copyWith(
                fontSize: 14,
                color: done ? DirasstyColors.ink : DirasstyColors.text,
              ),
            ),
          ),
          const SizedBox(width: DirasstySpace.sm),
          Text(
            done
                ? l10n.chapterDone
                : l10n.chapterLessonsProgress(
                    lessonsDone,
                    chapter.lessons.length,
                  ),
            style: type.label.copyWith(
              color: done ? DirasstyColors.teal : DirasstyColors.textMuted,
              fontWeight: done ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsetsDirectional.all(DirasstySpace.screen),
      children: const [
        Skeleton(height: 130, radius: DirasstyRadius.card),
        SizedBox(height: DirasstySpace.xl),
        Skeleton(height: 56, radius: DirasstyRadius.card),
        SizedBox(height: DirasstySpace.md),
        Skeleton(height: 56, radius: DirasstyRadius.card),
      ],
    );
  }
}
