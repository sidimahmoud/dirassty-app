import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/explanation_body.dart';
import '../../../core/models/lesson.dart';
import '../../../core/models/lesson_progress_summary.dart';
import '../../../core/models/student.dart';
import '../../../core/models/summary_body.dart';
import '../../../core/models/video_body.dart';
import '../../../core/offline/offline_videos_controller.dart';
import '../../../core/theme/dirassty_theme.dart';
import '../../../core/widgets/course_video_player.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../../courses/application/courses_providers.dart';
import '../../help/application/help_providers.dart';
import '../../help/data/help_models.dart';
import '../../help/presentation/help_sheet.dart';
import '../../home/presentation/student_home_screen.dart';
import '../../progress/application/progress_providers.dart';
import '../../student/application/student_providers.dart';
import '../../tutor/presentation/tutor_sheet.dart';
import '../application/lesson_providers.dart';
import '../data/lesson_repository.dart';
import 'widgets/concept_step_view.dart';
import 'widgets/lesson_blocks.dart';
import 'widgets/lesson_pdf.dart';

sealed class _LessonStep {
  const _LessonStep();
}

/// The lesson's explanation video(s) — always first when there's at
/// least one.
final class _VideoStep extends _LessonStep {
  const _VideoStep(this.videos);
  final List<VideoBody> videos;
}

/// The lesson's PDF, read inside the app — first step of a lesson that
/// has a PDF but no video.
final class _PdfStep extends _LessonStep {
  const _PdfStep();
}

/// A lesson with no structured concept sections (no authored content
/// yet, or the legacy flat-text format) — its only details step.
final class _DetailsStep extends _LessonStep {
  const _DetailsStep(this.body);
  final ExplanationBody? body;
}

final class _ConceptStep extends _LessonStep {
  const _ConceptStep(this.section, this.index, this.total);
  final ConceptSection section;
  final int index;
  final int total;
}

final class _WorkedExampleStep extends _LessonStep {
  const _WorkedExampleStep(this.text);
  final String text;
}

/// The lesson's revision card, when it has one — last before the QCM.
final class _RevisionStep extends _LessonStep {
  const _RevisionStep(this.summary);
  final SummaryBody summary;
}

/// Video (or, without a video, the PDF) → Concept 1..n → Worked example →
/// Revision sheet (then the QCM
/// or the exercises), DESIGN_SPEC §4 "Lesson flow". Only what the lesson
/// actually has: no written lesson → straight from the video to the
/// practice. With nothing at all, a single "coming soon" step.
List<_LessonStep> _buildSteps(
  ExplanationBody? body,
  List<VideoBody> videos,
  SummaryBody? summary, {
  required bool hasPdf,
}) {
  final List<_LessonStep> steps = [
    if (videos.isNotEmpty) _VideoStep(videos) else if (hasPdf) const _PdfStep(),
  ];
  if (body == null || !body.hasContent) {
    // Nothing to read: skipped.
  } else if (!body.hasStructuredSections) {
    steps.add(_DetailsStep(body));
  } else {
    for (final (int i, ConceptSection section) in body.sections.indexed) {
      steps.add(_ConceptStep(section, i, body.sections.length));
    }
    if (body.workedExample != null) {
      steps.add(_WorkedExampleStep(body.workedExample!));
    }
  }
  if (summary != null && summary.points.isNotEmpty) {
    steps.add(_RevisionStep(summary));
  }
  if (steps.isEmpty) steps.add(const _DetailsStep(null));
  return steps;
}

/// Where the lesson flow goes after its last step: the QCM when the lesson
/// has one, else the open exercises, else nowhere (null).
String? _practiceRoute(String lessonId, LessonPractice practice) {
  if (practice.hasQcm) return '/exercise/$lessonId';
  if (practice.hasOpenExercises) return '/open-practice/$lessonId';
  return null;
}

/// The lesson player: a dedicated video step (when the lesson has one),
/// then the written lesson one concept at a time — each gated by its
/// mini-quiz — the worked example and the revision sheet, handing off to
/// the QCM. A lesson already read opens on a resume screen instead
/// (redo / QCM / guided exercises). No lesson is ever locked.
///
/// design_handoff LessonVideo / LessonConcept / WorkedExample /
/// RevisionSheet · DESIGN_SPEC §4 "Lesson flow".
class LessonViewerScreen extends ConsumerStatefulWidget {
  const LessonViewerScreen({required this.lessonId, super.key});

  static const String path = '/lesson/:lessonId';
  static const String name = 'lessonViewer';

  final String lessonId;

  @override
  ConsumerState<LessonViewerScreen> createState() => _LessonViewerScreenState();
}

class _LessonViewerScreenState extends ConsumerState<LessonViewerScreen> {
  int _stepIndex = 0;
  final DateTime _viewStartedAt = DateTime.now();

  /// True once the student picks "Revoir le cours" on the resume screen —
  /// from then on this visit shows the normal flow.
  bool _resuming = false;

  /// How far time-on-task has already been flushed (null until the first
  /// flush), so the next flush only counts the time since.
  DateTime? _loggedUpTo;

  /// Captured up front because [_flushTimeSpent] also runs from
  /// [dispose], where `ref` already throws — and that throw would abort
  /// Riverpod's unmount before it closes this screen's subscriptions.
  late final ProviderContainer _container;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  /// Logs time-on-task not logged yet — when the student moves on to the
  /// QCM (a push, so [dispose] may not come for a long time) and again
  /// from [dispose].
  void _flushTimeSpent() {
    final String? studentId =
        _container.read(currentStudentProvider).valueOrNull?.id;
    if (studentId == null) return;
    final DateTime from = _loggedUpTo ?? _viewStartedAt;
    _loggedUpTo = DateTime.now();
    _container
        .read(progressRepositoryProvider)
        .logStudySession(studentId: studentId, startedAt: from);
    // studentStatsProvider is a one-shot fetch — refresh it so study time
    // on home / child progress reflects this session.
    _container.invalidate(studentStatsProvider);
  }

  /// Reaching the end marks the lesson viewed (mastery floor, subject
  /// progress), a no-op on repeat views.
  Future<void> _markViewed() async {
    final String? studentId = ref.read(currentStudentProvider).valueOrNull?.id;
    if (studentId == null) return;
    await ref
        .read(progressRepositoryProvider)
        .markLessonViewed(studentId: studentId, lessonId: widget.lessonId);
    if (!mounted) return;
    ref.invalidate(viewedLessonIdsProvider);
    ref.invalidate(subjectMasteryProvider);
    ref.invalidate(lessonMasteryMapProvider);
    ref.invalidate(subjectsWithMasteryProvider);
    ref.invalidate(subjectsWithMasteryForStudentProvider);
  }

  /// End of the lesson flow: marks it read, then opens the QCM, else the
  /// exercises, else goes back to the lesson list. Re-reads what the
  /// lesson has if it wasn't loaded yet; offline, keeps the old default
  /// (the QCM).
  Future<void> _finishLesson() async {
    String? route = '/exercise/${widget.lessonId}';
    try {
      route = _practiceRoute(
        widget.lessonId,
        await ref.read(lessonPracticeProvider(widget.lessonId).future),
      );
    } catch (_) {}
    // The student may have left while that was loading.
    if (!mounted) return;
    await _markViewed();
    _flushTimeSpent();
    if (!mounted) return;
    if (route != null) {
      unawaited(context.push(route));
    } else if (context.canPop()) {
      context.pop();
    } else {
      // Opened directly (link, context.go): nothing to go back to.
      context.go(StudentHomeScreen.path);
    }
  }

  /// A lesson with only a video (nothing to read, no QCM, no exercises)
  /// has no "continue" button — marked read as soon as it's opened, so it
  /// still counts in progress. Once per visit.
  bool _markedVideoOnly = false;

  void _markVideoOnlyLessonRead() {
    if (_markedVideoOnly) return;
    _markedVideoOnly = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_markViewed());
    });
  }

  @override
  void dispose() {
    _flushTimeSpent();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<CurriculumLesson> lesson =
        ref.watch(lessonByIdProvider(widget.lessonId));
    final AsyncValue<ExplanationBody?> explanation =
        ref.watch(explanationProvider(widget.lessonId));
    final AsyncValue<List<VideoBody>> videosAsync =
        ref.watch(lessonVideosProvider(widget.lessonId));
    final List<VideoBody> videos = videosAsync.valueOrNull ?? const [];
    // Optional last step — never blocks the lesson while loading.
    final SummaryBody? summary =
        ref.watch(lessonSummaryProvider(widget.lessonId)).valueOrNull;
    final AsyncValue<LessonPractice> practiceAsync =
        ref.watch(lessonPracticeProvider(widget.lessonId));
    final LessonPractice? practice = practiceAsync.valueOrNull;
    final AsyncValue<LessonPdf?> pdfAsync =
        ref.watch(lessonPdfProvider(widget.lessonId));
    final bool hasPdf = pdfAsync.valueOrNull != null;
    final String? studentId = ref.watch(currentStudentProvider).valueOrNull?.id;
    final bool alreadyViewed = studentId != null &&
        (ref.watch(viewedLessonIdsProvider(studentId)).valueOrNull ?? const {})
            .contains(widget.lessonId);

    return Scaffold(
      backgroundColor: DirasstyColors.background,
      body: SafeArea(
        child: lesson.when(
          loading: () => const _LoadingBody(),
          error: (_, __) => _MessageBody(
            child: ErrorState(
              title: l10n.lessonNotFound,
              onRetry: () =>
                  ref.invalidate(lessonByIdProvider(widget.lessonId)),
            ),
          ),
          data: (lessonData) => explanation.when(
            loading: () => const _LoadingBody(),
            error: (_, __) => _MessageBody(
              child: ErrorState(
                title: l10n.lessonLoadError,
                onRetry: () =>
                    ref.invalidate(explanationProvider(widget.lessonId)),
              ),
            ),
            data: (body) {
              if (alreadyViewed && !_resuming) {
                return _LessonChrome(
                  lesson: lessonData,
                  journeyIndex: null,
                  hasVideo: videos.isNotEmpty,
                  hasPdfStep: videos.isEmpty && hasPdf,
                  journeySteps: const [],
                  child: _LessonResumeView(
                    lesson: lessonData,
                    onRedo: () => setState(() => _resuming = true),
                    // Hidden when the lesson has none (shown while unknown).
                    onQcm: practice?.hasQcm == false
                        ? null
                        : () => context.push('/exercise/${widget.lessonId}'),
                    onExercises: practice?.hasOpenExercises == false
                        ? null
                        : () =>
                            context.push('/open-practice/${widget.lessonId}'),
                  ),
                );
              }
              // Nothing to read yet and the videos still loading: wait,
              // rather than flash the "coming soon" step (and a button
              // that would skip the video).
              if (videosAsync.isLoading &&
                  !videosAsync.hasValue &&
                  !(body?.hasContent ?? false)) {
                return const _LoadingBody();
              }
              // Same for the PDF of a lesson without a video: it becomes
              // the first step, so don't start before knowing.
              if (videos.isEmpty && pdfAsync.isLoading && !pdfAsync.hasValue) {
                return const _LoadingBody();
              }
              final bool pdfStep = videos.isEmpty && hasPdf;
              final List<_LessonStep> steps =
                  _buildSteps(body, videos, summary, hasPdf: hasPdf);
              final int index = _stepIndex.clamp(0, steps.length - 1);
              final _LessonStep step = steps[index];
              final bool isLast = index == steps.length - 1;
              final String? nextRoute = practice == null
                  ? null
                  : _practiceRoute(widget.lessonId, practice);
              // Nothing to show after the video (or for an empty lesson):
              // no button, the student stays here.
              final bool nothingNext = isLast &&
                  (step is _VideoStep ||
                      step is _PdfStep ||
                      (step is _DetailsStep && step.body == null)) &&
                  (practice == null
                      ? !practiceAsync.hasError
                      : nextRoute == null);
              if ((step is _VideoStep || step is _PdfStep) &&
                  nothingNext &&
                  practice != null) {
                _markVideoOnlyLessonRead();
              }
              final VoidCallback? goNext = nothingNext
                  ? null
                  : isLast
                      ? _finishLesson
                      : () => setState(() => _stepIndex = index + 1);
              final String? lastLabel = !isLast
                  ? null
                  : practice == null
                      ? l10n.continueAction
                      : nextRoute == null
                          ? l10n.finishLesson
                          : practice.hasQcm
                              ? l10n.startQcm
                              : l10n.goToExercises;

              // The top bar lists only what this lesson really has: Vidéo,
              // Leçon (PDF or written lesson), QCM, Exercices.
              final bool hasLessonPart = hasPdf || (body?.hasContent ?? false);
              final List<String> journey = [
                if (videos.isNotEmpty) l10n.journeyVideo,
                if (hasLessonPart) l10n.journeyLesson,
                if (practice?.hasQcm ?? false) l10n.journeyQcm,
                if (practice?.hasOpenExercises ?? false) l10n.journeyExercises,
              ];
              final int journeyAt = step is _VideoStep
                  ? 0
                  : journey
                      .indexOf(l10n.journeyLesson)
                      .clamp(0, journey.length);

              return _LessonChrome(
                lesson: lessonData,
                journeyIndex: journey.length >= 2 ? journeyAt : null,
                journeySteps: journey,
                hasVideo: videos.isNotEmpty,
                hasPdfStep: pdfStep,
                child: AnimatedSwitcher(
                  duration: context.reduceMotion
                      ? Duration.zero
                      : DirasstyMotion.fast,
                  child: switch (step) {
                    _VideoStep(videos: final vs) => _VideoStepView(
                        key: const ValueKey('video'),
                        lesson: lessonData,
                        videos: vs,
                        continueLabel: lastLabel ?? l10n.continueToLesson,
                        onContinue: goNext,
                      ),
                    _PdfStep() => _PdfStepView(
                        key: const ValueKey('pdf'),
                        lessonId: lessonData.id,
                        continueLabel: lastLabel ?? l10n.continueToLesson,
                        onContinue: goNext,
                      ),
                    _DetailsStep(body: final b) => _DetailsStepView(
                        key: const ValueKey('details'),
                        lesson: lessonData,
                        body: b,
                        continueLabel: lastLabel ?? l10n.continueAction,
                        onContinue: goNext,
                      ),
                    _ConceptStep(
                      section: final s,
                      index: final i,
                      total: final n
                    ) =>
                      ConceptStepView(
                        key: ValueKey('concept-$i-${s.title}'),
                        section: s,
                        index: i,
                        total: n,
                        continueLabel: lastLabel,
                        onContinue: goNext!,
                      ),
                    _WorkedExampleStep(text: final t) => _WorkedExampleStepView(
                        key: const ValueKey('example'),
                        text: t,
                        continueLabel: lastLabel ??
                            (summary != null
                                ? l10n.revisionSheet
                                : l10n.continueAction),
                        onReviewVideo: videos.isEmpty && !pdfStep
                            ? null
                            : () => setState(() => _stepIndex = 0),
                        onContinue: goNext!,
                      ),
                    _RevisionStep(summary: final sm) => _RevisionStepView(
                        key: const ValueKey('revision'),
                        lesson: lessonData,
                        summary: sm,
                        continueLabel: lastLabel ?? l10n.continueAction,
                        onContinue: goNext!,
                      ),
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Top of every lesson step: back button + "Chapter · Leçon n", then the
/// Vidéo → Leçon → QCM → Exercices journey bar, only the steps the lesson
/// has ([journeyIndex] null hides it).
class _LessonChrome extends StatelessWidget {
  const _LessonChrome({
    required this.lesson,
    required this.journeyIndex,
    required this.hasVideo,
    required this.child,
    this.hasPdfStep = false,
    this.journeySteps = const [],
  });

  /// The steps shown in the top bar (only what the lesson has); hidden
  /// with fewer than 2.
  final List<String> journeySteps;

  final CurriculumLesson lesson;
  final int? journeyIndex;
  final bool hasVideo;

  /// No video, but the PDF is the first step ("Cours PDF" in the bar).
  final bool hasPdfStep;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            DirasstySpace.sm,
            DirasstySpace.xs,
            DirasstySpace.screen,
            0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
                color: DirasstyColors.ink,
                tooltip: AppLocalizations.of(context).close,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.lessonLabel(lesson.chapterTitle, lesson.lessonNum),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dirasstyType.label,
                      ),
                      Text(
                        lesson.lessonTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.dirasstyType.subheading,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Lesson tools, all the same pill style: Rafiq, a teacher, the PDF.
        _LessonTools(lesson: lesson),
        if (journeyIndex != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              DirasstySpace.screen,
              DirasstySpace.xs,
              DirasstySpace.screen,
              DirasstySpace.sm,
            ),
            child: JourneyBar(
              steps: journeySteps,
              currentIndex: journeyIndex!,
              activeIcon: journeyIndex == 0 && hasVideo
                  ? Icons.play_arrow_rounded
                  : (hasPdfStep ? Icons.picture_as_pdf_rounded : null),
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}

/// Step 1 of the lesson flow: player, video title + "Vidéo n sur N ·
/// x min", download (outlined, with the Wi-Fi tip), "Dans cette leçon"
/// when there are several videos, and — pinned — a square "previous
/// video" button next to "Continuer vers la leçon".
///
/// Deviations from LessonVideo.dc.html: no teacher name or file size in
/// the meta/download label (content rows don't carry them yet —
/// TODO(api)), and the stage keeps its taller 3:2 minimum (asked for
/// earlier) instead of the mock's 16:9.
///
/// design_handoff LessonVideo.dc.html · DESIGN_SPEC §4 "Lesson flow".
class _VideoStepView extends ConsumerStatefulWidget {
  const _VideoStepView({
    required this.lesson,
    required this.videos,
    required this.continueLabel,
    required this.onContinue,
    super.key,
  });

  final CurriculumLesson lesson;
  final List<VideoBody> videos;
  final String continueLabel;

  /// Null when nothing follows the video: no button.
  final VoidCallback? onContinue;

  @override
  ConsumerState<_VideoStepView> createState() => _VideoStepViewState();
}

class _VideoStepViewState extends ConsumerState<_VideoStepView> {
  int _current = 0;

  /// Only a video the student picked starts on its own; the first one
  /// waits for a tap on the poster.
  bool _autoPlay = false;

  String _titleOf(int i) {
    final String? t = widget.videos[i].title;
    if (t != null && t.trim().isNotEmpty) return t;
    return widget.videos.length == 1
        ? widget.lesson.lessonTitle
        : '${widget.lesson.lessonTitle} · ${i + 1}';
  }

  void _select(int i) => setState(() {
        _current = i;
        _autoPlay = true;
      });

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final bool rtl = Directionality.of(context) == TextDirection.rtl;
    final VideoBody video = widget.videos[_current];
    final int total = widget.videos.length;
    final int minutes = (video.durationSec / 60).round();
    final String? meta = total > 1
        ? l10n.videoOfMeta(_current + 1, total, minutes)
        : (video.durationSec > 0 ? l10n.videoMinutes(minutes) : null);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              CourseVideoPlayer(
                key: ValueKey(video.url),
                video: video,
                color: DirasstyColors.teal,
                isArabic: context.isArabicLocale,
                borderRadius: BorderRadius.zero,
                downloadTitle: _titleOf(_current),
                showDownloadControl: false,
                autoPlay: _autoPlay,
                lessonId: widget.lesson.id,
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  DirasstySpace.screen,
                  DirasstySpace.screen,
                  DirasstySpace.screen,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _titleOf(_current),
                      style:
                          type.titleSmall.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (meta != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        meta,
                        style: type.bodySmall
                            .copyWith(color: DirasstyColors.textMuted),
                      ),
                    ],
                    // The course PDF, highlighted so it's easy to find
                    // next to the video.
                    if (ref
                            .watch(lessonPdfProvider(widget.lesson.id))
                            .valueOrNull !=
                        null) ...[
                      const SizedBox(height: DirasstySpace.lg),
                      LessonPdfCard(lessonId: widget.lesson.id),
                    ],
                    _DownloadBlock(
                      video: video,
                      title: _titleOf(_current),
                      lessonId: widget.lesson.id,
                    ),
                    if (total > 1) ...[
                      const SizedBox(height: DirasstySpace.section),
                      Text(l10n.inThisLesson, style: type.subheading),
                      const SizedBox(height: 10),
                      for (int i = 0; i < total; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        PlaylistItem(
                          index: i,
                          label: _titleOf(i),
                          video: widget.videos[i],
                          active: i == _current,
                          color: DirasstyColors.teal,
                          isArabic: context.isArabicLocale,
                          onTap: () => _select(i),
                        ),
                      ],
                    ],
                    const SizedBox(height: DirasstySpace.xl),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            DirasstySpace.screen,
            DirasstySpace.sm,
            DirasstySpace.screen,
            DirasstySpace.lg,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: DirasstySize.button,
                child: Material(
                  color: DirasstyColors.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: DirasstyRadius.cardR,
                    side: BorderSide(color: DirasstyColors.line, width: 1.5),
                  ),
                  child: InkWell(
                    borderRadius: DirasstyRadius.cardR,
                    onTap: _current == 0 ? null : () => _select(_current - 1),
                    child: Tooltip(
                      message: l10n.previousVideo,
                      child: Icon(
                        rtl
                            ? Icons.chevron_right_rounded
                            : Icons.chevron_left_rounded,
                        color: _current == 0
                            ? DirasstyColors.idle
                            : DirasstyColors.ink,
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onContinue != null) ...[
                const SizedBox(width: DirasstySpace.md),
                Expanded(
                  child: DirasstyButton(
                    label: widget.continueLabel,
                    onPressed: widget.onContinue,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// First step of a lesson with a PDF but no video: the PDF pages right in
/// the lesson (scroll, pinch to zoom), "Plein écran", and "Continuer".
class _PdfStepView extends StatelessWidget {
  const _PdfStepView({
    required this.lessonId,
    required this.continueLabel,
    required this.onContinue,
    super.key,
  });

  final String lessonId;
  final String continueLabel;

  /// Null when nothing follows the PDF: no button.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: DirasstySpace.screen,
            ),
            child: ClipRRect(
              borderRadius: DirasstyRadius.cardR,
              child: LessonPdfViewer(lessonId: lessonId),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            DirasstySpace.screen,
            DirasstySpace.sm,
            DirasstySpace.screen,
            DirasstySpace.lg,
          ),
          child: Row(
            children: [
              Expanded(
                child: DirasstyButton(
                  label: l10n.fullScreen,
                  icon: Icons.fullscreen_rounded,
                  variant: DirasstyButtonVariant.secondary,
                  onPressed: () => openLessonPdfInApp(context, lessonId),
                ),
              ),
              if (onContinue != null) ...[
                const SizedBox(width: DirasstySpace.md),
                Expanded(
                  child: DirasstyButton(
                    label: continueLabel,
                    onPressed: onContinue,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// "Télécharger" (outlined, full width) + the Wi-Fi tip, the progress
/// while downloading, or an "offline" chip once saved. Only for students
/// allowed to download (paid plan, see OfflineVideosState.canDownload).
class _DownloadBlock extends ConsumerWidget {
  const _DownloadBlock({
    required this.video,
    required this.title,
    required this.lessonId,
  });

  final VideoBody video;
  final String title;
  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final OfflineVideosState offline =
        ref.watch(offlineVideosControllerProvider);
    final OfflineVideosController controller =
        ref.read(offlineVideosControllerProvider.notifier);
    final bool downloaded = offline.isDownloaded(video.url);
    final bool downloading = offline.isDownloading(video.url);
    if (!downloaded && !downloading && !offline.canDownload) {
      return const SizedBox.shrink();
    }
    if (downloaded) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(top: DirasstySpace.section),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: DirasstyChip(
            label: l10n.statusDownloaded,
            variant: DirasstyChipVariant.teal,
            icon: Icons.offline_pin_rounded,
          ),
        ),
      );
    }
    final double? progress = offline.progress[video.url];

    return Padding(
      padding: const EdgeInsetsDirectional.only(top: DirasstySpace.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Material(
              color: DirasstyColors.surface,
              shape: const RoundedRectangleBorder(
                borderRadius: DirasstyRadius.cardR,
                side: BorderSide(color: DirasstyColors.line, width: 1.5),
              ),
              child: InkWell(
                borderRadius: DirasstyRadius.cardR,
                onTap: downloading
                    ? () => controller.cancel(video.url)
                    : () async {
                        try {
                          await controller.download(
                            video,
                            title,
                            lessonId: lessonId,
                          );
                        } catch (_) {
                          if (context.mounted) {
                            showDirasstySnackBar(
                              context,
                              l10n.downloadFailed,
                              offline: true,
                            );
                          }
                        }
                      },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      downloading
                          ? Icons.close_rounded
                          : Icons.download_rounded,
                      size: 18,
                      color: DirasstyColors.ink,
                    ),
                    const SizedBox(width: DirasstySpace.sm),
                    Text(
                      downloading
                          ? '${((progress ?? 0) * 100).round()} %'
                          : l10n.downloadNoSize,
                      style: type.subheading.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: DirasstySpace.lg),
          Container(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: DirasstySpace.md,
            ),
            decoration: const BoxDecoration(
              color: DirasstyColors.ivory,
              borderRadius: DirasstyRadius.cardR,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: DirasstyColors.teal,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.downloadWifiHint,
                    style: type.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF3E4A47),
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailsStepView extends StatelessWidget {
  const _DetailsStepView({
    required this.lesson,
    required this.body,
    required this.continueLabel,
    required this.onContinue,
    super.key,
  });

  final CurriculumLesson lesson;
  final ExplanationBody? body;
  final String continueLabel;

  /// Null when nothing follows: no button.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? text = body?.text;
    return _StepList(
      bottom: [
        if (onContinue != null)
          DirasstyButton(label: continueLabel, onPressed: onContinue),
      ],
      children: [
        Text(
          lesson.lessonTitle,
          style: context.dirasstyType.titleSmall.copyWith(fontSize: 22),
        ),
        if (text == null)
          EmptyState(
            icon: Icons.hourglass_empty_rounded,
            title: l10n.comingSoon,
            message: l10n.lessonComingSoon,
          )
        else
          DirasstyCard(child: LessonText(text)),
      ],
    );
  }
}

/// The lesson's worked example: statement card with the solution revealed
/// on demand, "Revoir la vidéo" + continue.
///
/// Deviation from WorkedExample.dc.html (content gap): the example is
/// authored as one text, so it's shown as a whole instead of numbered
/// steps, and there's no "Erreur fréquente" callout. TODO(content):
/// structured steps + common-mistake field, then use NumberedStep /
/// GoldCallout.
class _WorkedExampleStepView extends StatefulWidget {
  const _WorkedExampleStepView({
    required this.text,
    required this.continueLabel,
    required this.onContinue,
    super.key,
    this.onReviewVideo,
  });

  final String text;
  final String continueLabel;
  final VoidCallback onContinue;
  final VoidCallback? onReviewVideo;

  @override
  State<_WorkedExampleStepView> createState() => _WorkedExampleStepViewState();
}

class _WorkedExampleStepViewState extends State<_WorkedExampleStepView> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    return _StepList(
      bottom: [
        Row(
          children: [
            if (widget.onReviewVideo != null) ...[
              Expanded(
                child: DirasstyButton(
                  label: l10n.reviewVideo,
                  variant: DirasstyButtonVariant.quiet,
                  onPressed: widget.onReviewVideo,
                ),
              ),
              const SizedBox(width: DirasstySpace.md),
            ],
            Expanded(
              child: DirasstyButton(
                label: widget.continueLabel,
                onPressed: widget.onContinue,
              ),
            ),
          ],
        ),
      ],
      children: [
        Text(l10n.workedExample, style: type.titleSmall.copyWith(fontSize: 22)),
        DirasstyCard(
          variant: DirasstyCardVariant.shadow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.statement.toUpperCase(), style: type.label),
              const SizedBox(height: DirasstySpace.md),
              if (_revealed)
                LessonText(widget.text)
              else
                DirasstyButton(
                  label: l10n.showSolution,
                  icon: Icons.visibility_outlined,
                  variant: DirasstyButtonVariant.secondary,
                  compact: true,
                  onPressed: () => setState(() => _revealed = true),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Quick-revision card before the exercises.
///
/// Deviation from RevisionSheet.dc.html (content gap): summaries are one
/// list of key points, not separate formulas / definitions / facts, and
/// they aren't cached for offline yet — so a single "À savoir" section
/// and no "Disponible hors ligne" chip. TODO(content/api).
class _RevisionStepView extends StatelessWidget {
  const _RevisionStepView({
    required this.lesson,
    required this.summary,
    required this.continueLabel,
    required this.onContinue,
    super.key,
  });

  final CurriculumLesson lesson;
  final SummaryBody summary;
  final String continueLabel;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    return _StepList(
      bottom: [
        DirasstyButton(label: continueLabel, onPressed: onContinue),
      ],
      children: [
        Text(l10n.revisionSheet.toUpperCase(), style: type.label),
        Text(lesson.lessonTitle, style: type.title),
        LessonCard(
          label: l10n.keyFacts,
          children: [
            for (final (int i, String point) in summary.points.indexed) ...[
              if (i > 0) const SizedBox(height: DirasstySpace.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const IconBadge(icon: Icons.check_rounded, size: 24),
                  const SizedBox(width: DirasstySpace.md),
                  Expanded(child: LessonText(point)),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A lesson already read: pick what to do instead of redoing the whole
/// walkthrough.
class _LessonResumeView extends ConsumerWidget {
  const _LessonResumeView({
    required this.lesson,
    required this.onRedo,
    required this.onQcm,
    required this.onExercises,
  });

  final CurriculumLesson lesson;
  final VoidCallback onRedo;

  /// Null when the lesson has no QCM / no exercises: option hidden.
  final VoidCallback? onQcm;
  final VoidCallback? onExercises;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final Student? student = ref.watch(currentStudentProvider).valueOrNull;

    bool qcmDone = false;
    bool exercisesDone = false;
    if (student != null) {
      final Map<String, LessonProgressSummary>? summary = ref
          .watch(
            lessonProgressSummaryProvider(
              (
                studentId: student.id,
                subjectKey: lesson.subjectKey,
                grade: student.grade,
              ),
            ),
          )
          .valueOrNull;
      qcmDone = summary?[lesson.id]?.exercisesDone ?? false;
      exercisesDone = (ref
                  .watch(openPracticeViewedLessonIdsProvider(student.id))
                  .valueOrNull ??
              const {})
          .contains(lesson.id);
    }

    return _StepList(
      bottom: const [],
      children: [
        Text(lesson.lessonTitle, style: type.titleSmall.copyWith(fontSize: 22)),
        Text(l10n.alreadyReadBody, style: type.bodySmall),
        _ResumeOption(
          icon: Icons.play_circle_rounded,
          title: l10n.redoLesson,
          subtitle: l10n.redoLessonSub,
          onTap: onRedo,
        ),
        if (onQcm != null)
          _ResumeOption(
            icon: Icons.bolt_rounded,
            title: l10n.qcmTitle,
            subtitle: l10n.qcmSub,
            done: qcmDone,
            onTap: onQcm!,
          ),
        if (onExercises != null)
          _ResumeOption(
            icon: Icons.edit_note_rounded,
            title: l10n.guidedExercises,
            subtitle: l10n.guidedExercisesSub,
            done: exercisesDone,
            onTap: onExercises!,
          ),
        LessonPdfCard(lessonId: lesson.id),
      ],
    );
  }
}

class _ResumeOption extends StatelessWidget {
  const _ResumeOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.done = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    return DirasstyCard(
      onTap: onTap,
      child: Row(
        children: [
          IconBadge(icon: icon, size: 44),
          const SizedBox(width: DirasstySpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: DirasstySpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(title, style: type.subheading),
                    if (done)
                      DirasstyChip(
                        label: l10n.alreadyDone,
                        variant: DirasstyChipVariant.teal,
                        icon: Icons.check_rounded,
                        dense: true,
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: type.label.copyWith(fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: DirasstyColors.textMuted,
          ),
        ],
      ),
    );
  }
}

/// Scrolling step body (20 px padding, 18 gap) with actions under the
/// content.
class _StepList extends StatelessWidget {
  const _StepList({required this.children, required this.bottom});

  final List<Widget> children;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(
        DirasstySpace.screen,
        DirasstySpace.md,
        DirasstySpace.screen,
        DirasstySpace.xxl,
      ),
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 18),
          children[i],
        ],
        if (bottom.isNotEmpty) const SizedBox(height: DirasstySpace.xl),
        for (int i = 0; i < bottom.length; i++) ...[
          if (i > 0) const SizedBox(height: DirasstySpace.sm),
          bottom[i],
        ],
      ],
    );
  }
}

class _LoadingBody extends StatelessWidget {
  const _LoadingBody();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsetsDirectional.all(DirasstySpace.screen),
      children: const [
        Skeleton(height: 20, width: 180),
        SizedBox(height: DirasstySpace.lg),
        Skeleton(height: 30),
        SizedBox(height: DirasstySpace.xl),
        Skeleton(height: 200, radius: 0),
        SizedBox(height: DirasstySpace.xl),
        Skeleton(height: 24),
        SizedBox(height: DirasstySpace.md),
        Skeleton(height: 90, radius: DirasstyRadius.card),
      ],
    );
  }
}

class _MessageBody extends StatelessWidget {
  const _MessageBody({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const BackButtonIcon(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            color: DirasstyColors.ink,
          ),
        ),
        Expanded(child: Center(child: child)),
      ],
    );
  }
}

/// Under the lesson title: "✨ Rafiq" (AI explainer on this lesson),
/// "Besoin d'aide ?" (Rafiq then a teacher — when open) and "PDF" (when
/// the lesson has one), as equal pills in one scrollable row, so the title
/// keeps the whole width.
class _LessonTools extends ConsumerWidget {
  const _LessonTools({required this.lesson});

  final CurriculumLesson lesson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final HelpStatus? help = ref.watch(helpStatusProvider).valueOrNull;
    final bool hasPdf =
        ref.watch(lessonPdfProvider(lesson.id)).valueOrNull != null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(
        DirasstySpace.screen,
        DirasstySpace.xs,
        DirasstySpace.screen,
        DirasstySpace.xs,
      ),
      child: Row(
        children: [
          _ToolPill(
            icon: Icons.auto_awesome_rounded,
            label: l10n.askDirassty,
            filled: true,
            onTap: () => showTutorSheet(
              context,
              lessonId: lesson.id,
              lang: context.isArabicLocale ? 'ar' : 'fr',
            ),
          ),
          if (help != null && help.enabled) ...[
            const SizedBox(width: DirasstySpace.sm),
            _ToolPill(
              icon: Icons.support_agent_rounded,
              label: l10n.helpTitle,
              onTap: () => showHelpSheet(
                context,
                source: HelpSource.lesson,
                lessonId: lesson.id,
              ),
            ),
          ],
          if (hasPdf) ...[
            const SizedBox(width: DirasstySpace.sm),
            _ToolPill(
              icon: Icons.picture_as_pdf_rounded,
              label: l10n.lessonPdfShort,
              onTap: () => openLessonPdfInApp(context, lesson.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _ToolPill extends StatelessWidget {
  const _ToolPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Teal fill for the main tool (Rafiq); the others are outlined.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final Color fg = filled ? Colors.white : DirasstyColors.teal;
    return Material(
      color: filled ? DirasstyColors.teal : DirasstyColors.tealTint,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: DirasstySpace.md,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: DirasstySpace.xs),
                Text(
                  label,
                  style: context.dirasstyType.label.copyWith(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
