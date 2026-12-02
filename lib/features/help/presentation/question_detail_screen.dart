import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/dirassty_theme.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../application/help_providers.dart';
import '../data/help_models.dart';
import 'widgets/help_message_bubble.dart';
import 'widgets/help_voice_recorder.dart';

/// One question: the thread (student → Rafiq → teacher), and what the
/// student can still do — "J'ai compris" / "Demander au prof" after Rafiq,
/// "Ça m'a aidé" and one follow-up question after the teacher's answer.
class QuestionDetailScreen extends ConsumerStatefulWidget {
  const QuestionDetailScreen({required this.questionId, super.key});

  static const String path = '/questions/:questionId';
  static const String name = 'questionDetail';
  static String pathFor(String id) => '/questions/$id';

  final String questionId;

  @override
  ConsumerState<QuestionDetailScreen> createState() =>
      _QuestionDetailScreenState();
}

class _QuestionDetailScreenState extends ConsumerState<QuestionDetailScreen> {
  final TextEditingController _followUp = TextEditingController();
  HelpVoiceNote? _voice;
  bool _busy = false;
  bool _thanked = false;
  String? _error;

  @override
  void dispose() {
    _followUp.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(helpQuestionProvider(widget.questionId));
      ref.invalidate(helpStatusProvider);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).helpSendError);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final AsyncValue<HelpQuestionDetail> q =
        ref.watch(helpQuestionProvider(widget.questionId));

    return Scaffold(
      backgroundColor: DirasstyColors.background,
      appBar: AppBar(
        backgroundColor: DirasstyColors.background,
        leading: const BackOrHomeButton(),
        title: Text(q.valueOrNull?.title ?? l10n.myQuestionsTitle),
      ),
      body: q.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: ErrorState(
            onRetry: () =>
                ref.invalidate(helpQuestionProvider(widget.questionId)),
          ),
        ),
        data: (d) {
          final repo = ref.read(helpRepositoryProvider);
          return ListView(
            padding: const EdgeInsets.all(DirasstySpace.screen),
            children: [
              for (final HelpMessage m in d.messages) ...[
                HelpMessageBubble(message: m),
                const SizedBox(height: DirasstySpace.md),
              ],
              if (d.status == 'with_teacher')
                Text(
                  l10n.helpWaitingTeacher(d.responseHours),
                  textAlign: TextAlign.center,
                  style: type.bodySmall,
                ),
              if (d.status == 'rafiq') ...[
                Text(
                  l10n.helpDidItHelp,
                  textAlign: TextAlign.center,
                  style: type.subheading,
                ),
                const SizedBox(height: DirasstySpace.sm),
                DirasstyButton(
                  label: l10n.helpUnderstood,
                  icon: Icons.check_rounded,
                  variant: DirasstyButtonVariant.secondary,
                  onPressed:
                      _busy ? null : () => _run(() => repo.resolve(d.id)),
                ),
                const SizedBox(height: DirasstySpace.sm),
                DirasstyButton(
                  label: l10n.helpAskTeacherLeft(d.teacherQuestionsLeft),
                  icon: Icons.school_rounded,
                  loading: _busy,
                  onPressed: d.canAskTeacher && d.teacherQuestionsLeft > 0
                      ? () => _run(() => repo.escalate(d.id))
                      : null,
                ),
              ],
              if (d.status == 'answered') ...[
                if (d.helpful != true && !_thanked)
                  DirasstyButton(
                    label: l10n.helpHelpful,
                    icon: Icons.thumb_up_alt_rounded,
                    variant: DirasstyButtonVariant.secondary,
                    onPressed: () async {
                      setState(() => _thanked = true);
                      try {
                        await repo.helpful(d.id, helpful: true);
                      } catch (_) {}
                    },
                  )
                else
                  Text(
                    l10n.helpThanks,
                    textAlign: TextAlign.center,
                    style: type.bodySmall,
                  ),
                if (d.canFollowUp) ...[
                  const SizedBox(height: DirasstySpace.lg),
                  Text(l10n.helpFollowUp, style: type.subheading),
                  const SizedBox(height: DirasstySpace.xs),
                  TextField(
                    controller: _followUp,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 1500,
                    decoration: InputDecoration(
                      hintText: l10n.helpFollowUpHint,
                      border: const OutlineInputBorder(
                        borderRadius: DirasstyRadius.cardR,
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: HelpVoiceRecorder(
                      onChanged: (v) => setState(() => _voice = v),
                    ),
                  ),
                  const SizedBox(height: DirasstySpace.sm),
                  DirasstyButton(
                    label: l10n.helpSend,
                    icon: Icons.send_rounded,
                    loading: _busy,
                    onPressed: () {
                      if (_followUp.text.trim().isEmpty && _voice == null) {
                        setState(() => _error = l10n.helpEmpty);
                        return;
                      }
                      _run(
                        () => repo.followUp(
                          d.id,
                          text: _followUp.text,
                          audio: _voice?.file,
                          audioSeconds: _voice?.seconds,
                        ),
                      );
                    },
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: DirasstySpace.sm),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: type.bodySmall.copyWith(color: DirasstyColors.error),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
