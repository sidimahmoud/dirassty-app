import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/dirassty_theme.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../application/help_providers.dart';
import '../data/help_models.dart';
import 'help_sheet.dart';
import 'question_detail_screen.dart';

/// Status label + chip colour of a question.
(String, DirasstyChipVariant) helpStatusChip(AppLocalizations l10n, String s) =>
    switch (s) {
      'rafiq' => (l10n.helpStatusRafiq, DirasstyChipVariant.teal),
      'resolved_by_rafiq' => (
          l10n.helpStatusResolved,
          DirasstyChipVariant.teal
        ),
      'with_teacher' => (l10n.helpStatusWithTeacher, DirasstyChipVariant.gold),
      'answered' => (l10n.helpStatusAnswered, DirasstyChipVariant.selected),
      _ => (l10n.helpStatusClosed, DirasstyChipVariant.neutral),
    };

/// "Mes questions": the student's questions to Rafiq and the teachers,
/// newest first, with their status; "Nouvelle question" asks a general
/// question (subject picked in the sheet).
class MyQuestionsScreen extends ConsumerWidget {
  const MyQuestionsScreen({super.key});

  static const String path = '/questions';
  static const String name = 'myQuestions';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final AsyncValue<List<HelpQuestionSummary>> items =
        ref.watch(myQuestionsProvider);

    Future<void> refresh() async {
      ref.invalidate(helpStatusProvider);
      ref.invalidate(myQuestionsProvider);
      await ref.read(myQuestionsProvider.future);
    }

    Future<void> ask() async {
      await showHelpSheet(context, source: HelpSource.general);
      ref.invalidate(myQuestionsProvider);
    }

    return Scaffold(
      backgroundColor: DirasstyColors.background,
      appBar: AppBar(
        backgroundColor: DirasstyColors.background,
        leading: const BackOrHomeButton(),
        title: Text(l10n.myQuestionsTitle),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: ask,
        backgroundColor: DirasstyColors.teal,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.newQuestion),
      ),
      body: items.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: ErrorState(onRetry: () => ref.invalidate(myQuestionsProvider)),
        ),
        data: (list) => list.isEmpty
            ? Center(
                child: EmptyState(
                  icon: Icons.forum_outlined,
                  title: l10n.myQuestionsEmptyTitle,
                  message: l10n.myQuestionsEmptyBody,
                  actionLabel: l10n.newQuestion,
                  onAction: ask,
                ),
              )
            : RefreshIndicator(
                onRefresh: refresh,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    DirasstySpace.screen,
                    DirasstySpace.sm,
                    DirasstySpace.screen,
                    96,
                  ),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: DirasstySpace.sm),
                  itemBuilder: (context, i) {
                    final HelpQuestionSummary q = list[i];
                    final (String label, DirasstyChipVariant variant) =
                        helpStatusChip(l10n, q.status);
                    final IconData kind = switch (q.kind) {
                      'voice' => Icons.mic_rounded,
                      'photo' => Icons.photo_camera_rounded,
                      _ => Icons.edit_rounded,
                    };
                    return DirasstyCard(
                      onTap: () async {
                        await context.push(QuestionDetailScreen.pathFor(q.id));
                        ref.invalidate(myQuestionsProvider);
                        ref.invalidate(helpStatusProvider);
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              if (q.unread)
                                Container(
                                  width: 8,
                                  height: 8,
                                  margin: const EdgeInsetsDirectional.only(
                                    end: DirasstySpace.xs,
                                  ),
                                  decoration: const BoxDecoration(
                                    color: DirasstyColors.error,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  q.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.subheading,
                                ),
                              ),
                              DirasstyChip(
                                label: label,
                                variant: variant,
                                dense: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: DirasstySpace.xs),
                          Row(
                            children: [
                              Icon(
                                kind,
                                size: 16,
                                color: DirasstyColors.textMuted,
                              ),
                              const SizedBox(width: DirasstySpace.xs),
                              Expanded(
                                child: Text(
                                  q.excerpt.isNotEmpty
                                      ? q.excerpt
                                      : q.kind == 'voice'
                                          ? l10n.helpVoiceMessage
                                          : l10n.helpPhotoMessage,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

/// Home card / Profil entry to "Mes questions", with the number of new
/// teacher answers. Hidden while the feature is off.
class MyQuestionsEntryCard extends ConsumerWidget {
  const MyQuestionsEntryCard({this.padding = EdgeInsets.zero, super.key});

  /// Space around the card — only when it's shown.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HelpStatus? status = ref.watch(helpStatusProvider).valueOrNull;
    if (status == null || !status.enabled) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final int unread = status.unreadAnswers;
    return Padding(
      padding: padding,
      child: _card(context, l10n, type, unread),
    );
  }

  Widget _card(
    BuildContext context,
    AppLocalizations l10n,
    DirasstyType type,
    int unread,
  ) {
    return DirasstyCard(
      onTap: () => context.push(MyQuestionsScreen.path),
      child: Row(
        children: [
          const IconBadge(icon: Icons.forum_rounded, size: 44),
          const SizedBox(width: DirasstySpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.myQuestionsTitle, style: type.subheading),
                const SizedBox(height: 2),
                Text(
                  unread > 0
                      ? l10n.myQuestionsNewAnswers(unread)
                      : l10n.myQuestionsCardSub,
                  style: type.label.copyWith(
                    color: unread > 0 ? DirasstyColors.error : null,
                    fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          if (unread > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: const BoxDecoration(
                color: DirasstyColors.error,
                borderRadius: DirasstyRadius.pillR,
              ),
              child: Text(
                '$unread',
                style: type.label.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          else
            const Icon(
              Icons.chevron_right_rounded,
              color: DirasstyColors.textMuted,
            ),
        ],
      ),
    );
  }
}
