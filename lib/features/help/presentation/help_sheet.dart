import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/dirassty_theme.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../core/widgets/math_text.dart';
import '../../../l10n/app_localizations.dart';
import '../application/help_providers.dart';
import '../data/help_models.dart';
import 'my_questions_screen.dart';
import 'widgets/help_voice_recorder.dart';

/// "Besoin d'aide ?" (docs/teacher-questions.md): the lesson's FAQ, then
/// the student asks once — text, voice note, photos. Rafiq answers right
/// away ("J'ai compris" / "Demander au prof"); when Rafiq can't, the
/// question goes to the teacher on its own. [lessonId] / [contentId] /
/// [chosen] attach the context; [source] general asks for a subject.
Future<void> showHelpSheet(
  BuildContext context, {
  required HelpSource source,
  String? lessonId,
  String? contentId,
  int? chosen,
}) {
  return showDirasstyBottomSheet<void>(
    context,
    builder: (_) => _HelpSheet(
      source: source,
      lessonId: lessonId,
      contentId: contentId,
      chosen: chosen,
    ),
  );
}

enum _Phase { compose, sending, rafiq, teacher }

class _HelpSheet extends ConsumerStatefulWidget {
  const _HelpSheet({
    required this.source,
    this.lessonId,
    this.contentId,
    this.chosen,
  });

  final HelpSource source;
  final String? lessonId;
  final String? contentId;
  final int? chosen;

  @override
  ConsumerState<_HelpSheet> createState() => _HelpSheetState();
}

class _HelpSheetState extends ConsumerState<_HelpSheet> {
  final TextEditingController _text = TextEditingController();
  HelpVoiceNote? _voice;
  final List<HelpFile> _photos = [];
  String? _subjectId;
  _Phase _phase = _Phase.compose;
  HelpAskResult? _result;
  String? _error;
  bool _escalating = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_photos.length >= 3) return;
    final XFile? f = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (f == null || !mounted) return;
    final List<int> bytes = await f.readAsBytes();
    setState(() => _photos.add((bytes: bytes, filename: f.name)));
  }

  Future<void> _send({bool toTeacher = false}) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_text.text.trim().isEmpty && _voice == null && _photos.isEmpty) {
      setState(() => _error = l10n.helpEmpty);
      return;
    }
    if (widget.source == HelpSource.general && _subjectId == null) {
      setState(() => _error = l10n.helpChooseSubject);
      return;
    }
    setState(() {
      _error = null;
      _phase = _Phase.sending;
    });
    try {
      final HelpAskResult r = await ref.read(helpRepositoryProvider).ask(
            source: widget.source,
            lang: context.isArabicLocale ? 'ar' : 'fr',
            lessonId: widget.contentId == null ? widget.lessonId : null,
            subjectId: _subjectId,
            contentId: widget.contentId,
            chosen: widget.chosen,
            text: _text.text,
            audio: _voice?.file,
            audioSeconds: _voice?.seconds,
            images: _photos,
            toTeacher: toTeacher,
          );
      ref.invalidate(helpStatusProvider);
      if (!mounted) return;
      setState(() {
        _result = r;
        _phase = r.withTeacher ? _Phase.teacher : _Phase.rafiq;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _phase = _Phase.compose;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = l10n.helpSendError;
          _phase = _Phase.compose;
        });
      }
    }
  }

  Future<void> _understood() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final NavigatorState nav = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(helpRepositoryProvider).resolve(_result!.id);
    } catch (_) {}
    nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(l10n.helpGreat)));
  }

  Future<void> _escalate() async {
    setState(() => _escalating = true);
    try {
      await ref.read(helpRepositoryProvider).escalate(_result!.id);
      ref.invalidate(helpStatusProvider);
      if (mounted) setState(() => _phase = _Phase.teacher);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).helpSendError);
      }
    }
    if (mounted) setState(() => _escalating = false);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final HelpStatus? status = ref.watch(helpStatusProvider).valueOrNull;

    final Widget body;
    if (status == null || !status.enabled) {
      body = Text(l10n.helpUnavailable, style: type.body);
    } else if (!status.canAskTeacher) {
      body = Text(l10n.helpSubscribersOnly, style: type.body);
    } else {
      body = switch (_phase) {
        _Phase.compose => _compose(l10n, type, status),
        _Phase.sending => Padding(
            padding: const EdgeInsets.symmetric(vertical: DirasstySpace.xl),
            child: Column(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: DirasstySpace.md),
                Text(l10n.helpThinking, style: type.body),
              ],
            ),
          ),
        _Phase.rafiq => _rafiqAnswer(l10n, type),
        _Phase.teacher => _sentToTeacher(l10n, type, status),
      };
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.helpTitle, style: type.heading),
            const SizedBox(height: DirasstySpace.xs),
            Text(l10n.helpSubtitleLesson, style: type.bodySmall),
            const SizedBox(height: DirasstySpace.lg),
            body,
          ],
        ),
      ),
    );
  }

  Widget _compose(AppLocalizations l10n, DirasstyType type, HelpStatus status) {
    final List<LessonFaq> faqs = widget.lessonId == null
        ? const []
        : ref.watch(lessonFaqsProvider(widget.lessonId!)).valueOrNull ??
            const [];
    final List<({String id, String label})> subjects =
        widget.source == HelpSource.general
            ? ref.watch(helpSubjectsProvider).valueOrNull ?? const []
            : const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (faqs.isNotEmpty) ...[
          Text(l10n.helpFaqTitle, style: type.subheading),
          const SizedBox(height: DirasstySpace.xs),
          for (final LessonFaq f in faqs)
            ContentLanguage.of(
              f.question,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.check_circle_rounded,
                  color: DirasstyColors.teal,
                ),
                title: Text(f.question, style: type.body),
                childrenPadding: const EdgeInsetsDirectional.only(
                  bottom: DirasstySpace.md,
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MathText(f.answer, style: type.bodySmall),
                ],
              ),
            ),
          const SizedBox(height: DirasstySpace.md),
        ],
        if (widget.source == HelpSource.general) ...[
          Text(l10n.helpChooseSubject, style: type.subheading),
          const SizedBox(height: DirasstySpace.xs),
          Wrap(
            spacing: DirasstySpace.xs,
            runSpacing: DirasstySpace.xs,
            children: [
              for (final s in subjects)
                DirasstyChip(
                  label: s.label,
                  variant: _subjectId == s.id
                      ? DirasstyChipVariant.selected
                      : DirasstyChipVariant.neutral,
                  onTap: () => setState(() => _subjectId = s.id),
                ),
            ],
          ),
          const SizedBox(height: DirasstySpace.md),
        ],
        Text(l10n.helpAskLabel, style: type.subheading),
        const SizedBox(height: DirasstySpace.xs),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 6,
          maxLength: 1500,
          decoration: InputDecoration(
            hintText: l10n.helpAskHint,
            border: const OutlineInputBorder(
              borderRadius: DirasstyRadius.cardR,
            ),
          ),
        ),
        Wrap(
          spacing: DirasstySpace.sm,
          runSpacing: DirasstySpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            HelpVoiceRecorder(onChanged: (v) => setState(() => _voice = v)),
            DirasstyChip(
              label: _photos.isEmpty
                  ? l10n.helpPhoto
                  : '${l10n.helpPhoto} (${_photos.length})',
              icon: Icons.photo_camera_rounded,
              onTap: _photos.length >= 3 ? null : _pickPhoto,
            ),
            if (_photos.isNotEmpty)
              IconButton(
                onPressed: () => setState(_photos.clear),
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: DirasstySpace.sm),
          Text(
            _error!,
            style: type.bodySmall.copyWith(color: DirasstyColors.error),
          ),
        ],
        const SizedBox(height: DirasstySpace.lg),
        DirasstyButton(
          label: l10n.helpSend,
          icon: Icons.send_rounded,
          onPressed: () => _send(),
        ),
        if (status.teacherQuestionsLeft > 0) ...[
          const SizedBox(height: DirasstySpace.xs),
          DirasstyButton(
            label: l10n.helpSendToTeacher,
            variant: DirasstyButtonVariant.quiet,
            onPressed: () => _send(toTeacher: true),
          ),
        ],
        const SizedBox(height: DirasstySpace.xs),
        Text(
          l10n.helpQuotaLine(status.teacherQuestionsLeft),
          textAlign: TextAlign.center,
          style: type.label,
        ),
      ],
    );
  }

  Widget _rafiqAnswer(AppLocalizations l10n, DirasstyType type) {
    final HelpStatus? status = ref.watch(helpStatusProvider).valueOrNull;
    final int left =
        status?.teacherQuestionsLeft ?? _result!.teacherQuestionsLeft;
    final String text = _result?.rafiqText ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(DirasstySpace.md),
          decoration: const BoxDecoration(
            color: DirasstyColors.tealTint,
            borderRadius: DirasstyRadius.cardR,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: DirasstyColors.teal,
                  ),
                  const SizedBox(width: DirasstySpace.xs),
                  Text(l10n.helpRafiq, style: type.subheading),
                ],
              ),
              const SizedBox(height: DirasstySpace.xs),
              ContentLanguage.of(
                text,
                child: Builder(
                  builder: (context) => MathText(
                    text,
                    style: context.dirasstyType.body.copyWith(height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DirasstySpace.lg),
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
          onPressed: _understood,
        ),
        const SizedBox(height: DirasstySpace.sm),
        DirasstyButton(
          label: l10n.helpAskTeacherLeft(left),
          icon: Icons.school_rounded,
          loading: _escalating,
          onPressed: left > 0 ? _escalate : null,
        ),
        if (_error != null) ...[
          const SizedBox(height: DirasstySpace.sm),
          Text(
            _error!,
            style: type.bodySmall.copyWith(color: DirasstyColors.error),
          ),
        ],
      ],
    );
  }

  Widget _sentToTeacher(
    AppLocalizations l10n,
    DirasstyType type,
    HelpStatus status,
  ) {
    final bool rafiqFailed = _result?.handoffReason != null &&
        _result!.handoffReason != 'student_asked';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const IconBadge(icon: Icons.school_rounded),
        const SizedBox(height: DirasstySpace.md),
        Text(
          l10n.helpSentTitle,
          textAlign: TextAlign.center,
          style: type.heading,
        ),
        const SizedBox(height: DirasstySpace.xs),
        if (rafiqFailed)
          Text(
            l10n.helpRafiqCouldNot,
            textAlign: TextAlign.center,
            style: type.bodySmall,
          ),
        Text(
          l10n.helpSentBody(status.responseHours),
          textAlign: TextAlign.center,
          style: type.body,
        ),
        const SizedBox(height: DirasstySpace.lg),
        DirasstyButton(
          label: l10n.helpSeeMyQuestions,
          variant: DirasstyButtonVariant.secondary,
          onPressed: () {
            final GoRouter router = GoRouter.of(context);
            Navigator.of(context).pop();
            router.push(MyQuestionsScreen.path);
          },
        ),
      ],
    );
  }
}
