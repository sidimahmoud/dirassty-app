import 'package:flutter/material.dart';

import '../../../../core/theme/dirassty_theme.dart';
import '../../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../../core/widgets/math_text.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/help_models.dart';
import 'help_audio_player.dart';

/// One message of a question thread: the student (neutral), Rafiq (teal
/// tint) or the teacher (gold tint, with their name). Text in its own
/// language, voice note player + transcript, photos.
class HelpMessageBubble extends StatelessWidget {
  const HelpMessageBubble({required this.message, super.key});

  final HelpMessage message;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final bool student = message.author == 'student';
    final bool rafiq = message.author == 'rafiq';
    final Color bg = student
        ? DirasstyColors.surface
        : rafiq
            ? DirasstyColors.tealTint
            : DirasstyColors.goldTint;
    final String who = student
        ? l10n.helpYou
        : rafiq
            ? l10n.helpRafiq
            : message.teacherName != null
                ? l10n.helpTeacherName(message.teacherName!)
                : l10n.helpTeacherDefault;
    final IconData icon = student
        ? Icons.person_rounded
        : rafiq
            ? Icons.auto_awesome_rounded
            : Icons.school_rounded;
    final String text = message.body ?? '';
    return Container(
      margin: EdgeInsetsDirectional.only(
        start: student ? DirasstySpace.xxl : 0,
        end: student ? 0 : DirasstySpace.xl,
      ),
      padding: const EdgeInsets.all(DirasstySpace.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DirasstyRadius.cardR,
        border: student ? Border.all(color: DirasstyColors.line) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: DirasstyColors.textMuted),
              const SizedBox(width: DirasstySpace.xs),
              Expanded(
                child: Text(
                  who,
                  style: type.label.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (text.isNotEmpty) ...[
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
          if (message.audioUrl != null) ...[
            const SizedBox(height: DirasstySpace.xs),
            HelpAudioPlayer(
              url: message.audioUrl!,
              seconds: message.audioSeconds,
            ),
            if ((message.transcript ?? '').isNotEmpty)
              ContentLanguage.of(
                message.transcript!,
                child: Builder(
                  builder: (context) => Text(
                    l10n.helpTranscript(message.transcript!),
                    style: context.dirasstyType.bodySmall
                        .copyWith(fontStyle: FontStyle.italic),
                  ),
                ),
              ),
          ],
          if (message.imageUrls.isNotEmpty) ...[
            const SizedBox(height: DirasstySpace.sm),
            Wrap(
              spacing: DirasstySpace.sm,
              runSpacing: DirasstySpace.sm,
              children: [
                for (final String url in message.imageUrls)
                  GestureDetector(
                    onTap: () => _openImage(context, url),
                    child: ClipRRect(
                      borderRadius: DirasstyRadius.cardR,
                      child: Image.network(
                        url,
                        width: 110,
                        height: 110,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.square(
                          dimension: 110,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _openImage(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => GestureDetector(
        onTap: () => Navigator.of(dialogContext).pop(),
        child: InteractiveViewer(child: Image.network(url)),
      ),
    );
  }
}
