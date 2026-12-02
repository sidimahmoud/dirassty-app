import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/text/dirassty_dates.dart';
import '../../../core/theme/dirassty_theme.dart';
import '../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../../help/presentation/widgets/help_audio_player.dart';
import '../application/group_providers.dart';
import '../data/group_repository.dart';

/// "Groupe": the class's announcements, shown like a WhatsApp group the
/// students already know — green header with the group avatar, beige
/// chat background, white bubbles (sender in colour, time at the bottom),
/// day separators, newest at the bottom, the pinned message in a bar on
/// top, and "only the team can write" where the input would be. Opening it
/// marks everything read.
class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key});

  static const String path = '/groupe';
  static const String name = 'group';

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

/// Chat palette, in the app's own colours: ivory background, teal header.
const Color _chatBackground = DirasstyColors.ivory;
const Color _headerColor = DirasstyColors.teal;

class _GroupScreenState extends ConsumerState<GroupScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>(() async {
      try {
        await ref.read(groupRepositoryProvider).markSeen();
      } catch (_) {}
      ref.invalidate(groupUnreadProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<List<GroupAnnouncement>> feed =
        ref.watch(groupFeedProvider);
    final List<GroupAnnouncement> items = feed.valueOrNull ?? const [];
    final GroupAnnouncement? pinned =
        items.where((a) => a.pinned).fold<GroupAnnouncement?>(
              null,
              (best, a) => best == null || a.date.isAfter(best.date) ? a : best,
            );
    // Oldest → newest; the list is reversed so it opens at the newest.
    final List<GroupAnnouncement> chat = [...items]
      ..sort((a, b) => a.date.compareTo(b.date));

    return Scaffold(
      backgroundColor: _chatBackground,
      appBar: AppBar(
        backgroundColor: _headerColor,
        foregroundColor: Colors.white,
        leading: const _WhiteBack(),
        titleSpacing: 0,
        title: Row(
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white24,
              child: Icon(Icons.groups_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: DirasstySpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.groupTitle,
                    style: context.dirasstyType.subheading
                        .copyWith(color: Colors.white),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    l10n.groupHeaderSub,
                    style: context.dirasstyType.label
                        .copyWith(color: Colors.white70),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (pinned != null) _PinnedBar(item: pinned),
          Expanded(
            child: feed.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Center(
                child: ErrorState(
                  onRetry: () => ref.invalidate(groupFeedProvider),
                ),
              ),
              data: (_) => chat.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.campaign_outlined,
                        title: l10n.groupEmptyTitle,
                        message: l10n.groupEmptyBody,
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () async {
                        ref.invalidate(groupFeedProvider);
                        await ref.read(groupFeedProvider.future);
                      },
                      child: ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(
                          DirasstySpace.md,
                          DirasstySpace.md,
                          DirasstySpace.md,
                          DirasstySpace.md,
                        ),
                        itemCount: chat.length,
                        itemBuilder: (context, i) {
                          // reversed: index 0 is the newest.
                          final int idx = chat.length - 1 - i;
                          final GroupAnnouncement item = chat[idx];
                          final bool newDay = idx == 0 ||
                              !_sameDay(chat[idx - 1].date, item.date);
                          return Column(
                            children: [
                              if (newDay) _DayChip(date: item.date),
                              _Bubble(item: item),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ),
          // Where WhatsApp puts the keyboard in an announcement group.
          Container(
            width: double.infinity,
            color: DirasstyColors.surface,
            padding: EdgeInsets.fromLTRB(
              DirasstySpace.lg,
              DirasstySpace.md,
              DirasstySpace.lg,
              DirasstySpace.md + MediaQuery.paddingOf(context).bottom,
            ),
            child: Text(
              l10n.groupOnlyTeam,
              textAlign: TextAlign.center,
              style: context.dirasstyType.label,
            ),
          ),
        ],
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class _WhiteBack extends StatelessWidget {
  const _WhiteBack();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
      icon: const BackButtonIcon(),
      color: Colors.white,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    );
  }
}

/// "Aujourd'hui" / "Hier" / "12 nov. 2026" — centred pill between days.
class _DayChip extends StatelessWidget {
  const _DayChip({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String locale = context.isArabicLocale ? 'ar' : 'fr';
    final DateTime now = DateTime.now();
    final String label = _sameDay(date, now)
        ? l10n.groupToday
        : _sameDay(date, now.subtract(const Duration(days: 1)))
            ? l10n.groupYesterday
            : DirasstyDates.dayMonthYear(date, locale);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DirasstySpace.sm),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: DirasstyColors.surface,
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 1,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            label,
            style: context.dirasstyType.label.copyWith(
              color: DirasstyColors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// The latest pinned message, in a bar under the header (tap = scroll is
/// unnecessary: it's short, shown whole when tapped).
class _PinnedBar extends StatelessWidget {
  const _PinnedBar({required this.item});

  final GroupAnnouncement item;

  @override
  Widget build(BuildContext context) {
    final DirasstyType type = context.dirasstyType;
    return Material(
      color: DirasstyColors.goldTint,
      child: InkWell(
        onTap: () => showDirasstyBottomSheet<void>(
          context,
          builder: (_) => _Bubble(item: item, inSheet: true),
        ),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(
            DirasstySpace.lg,
            DirasstySpace.sm,
            DirasstySpace.lg,
            DirasstySpace.sm,
          ),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: DirasstyColors.line)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.push_pin_rounded,
                size: 18,
                color: DirasstyColors.goldStroke,
              ),
              const SizedBox(width: DirasstySpace.sm),
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodySmall.copyWith(color: DirasstyColors.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One message: white bubble with a tail on the start side, the sender in
/// colour (team = teal, new lessons = gold), title in bold, text, voice
/// note, "Voir la leçon", and the time at the bottom end.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.item, this.inSheet = false});

  final GroupAnnouncement item;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final String locale = context.isArabicLocale ? 'ar' : 'fr';
    DirasstyDates.ensureWesternDigits();
    final String time = DateFormat.Hm(locale).format(item.date);
    final bool lessons = item.isLessons;
    // Team messages: white bubble, teal sender. New lessons: soft teal
    // bubble, gold sender — told apart at a glance, both in app colours.
    final Color bubbleColor =
        lessons ? DirasstyColors.tealTint : DirasstyColors.surface;
    final Color senderColor =
        lessons ? DirasstyColors.goldStroke : DirasstyColors.teal;

    final Widget bubble = Container(
      constraints: BoxConstraints(
        maxWidth:
            inSheet ? double.infinity : MediaQuery.sizeOf(context).width * 0.8,
      ),
      margin: const EdgeInsets.only(bottom: DirasstySpace.md),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: bubbleColor,
        borderRadius: const BorderRadiusDirectional.only(
          topStart: Radius.circular(4),
          topEnd: Radius.circular(18),
          bottomStart: Radius.circular(18),
          bottomEnd: Radius.circular(18),
        ),
        border: Border.all(
          color: item.pinned ? DirasstyColors.gold : DirasstyColors.line,
        ),
        boxShadow: DirasstyShadow.level1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Sender: small avatar + name (+ pin).
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor:
                    lessons ? DirasstyColors.goldTint : DirasstyColors.tealTint,
                child: Icon(
                  lessons ? Icons.menu_book_rounded : Icons.school_rounded,
                  size: 13,
                  color: senderColor,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                lessons ? l10n.groupNewLessons : l10n.groupTeam,
                style: type.label.copyWith(
                  color: senderColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (item.pinned) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.push_pin_rounded,
                  size: 12,
                  color: DirasstyColors.goldStroke,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          ContentLanguage.of(
            '${item.title} ${item.body}',
            child: Builder(
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    style: context.dirasstyType.subheading.copyWith(
                      color: DirasstyColors.ink,
                    ),
                  ),
                  if (item.body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.body,
                      style: context.dirasstyType.body.copyWith(
                        height: 1.45,
                        color: DirasstyColors.text,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (item.audioUrl != null) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: 240,
              child: HelpAudioPlayer(
                url: item.audioUrl!,
                seconds: item.audioSeconds,
              ),
            ),
          ],
          if (lessons && item.lessonIds.isNotEmpty) ...[
            const SizedBox(height: DirasstySpace.sm),
            Material(
              color: DirasstyColors.teal,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push('/lesson/${item.lessonIds.first}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.groupOpenLesson,
                        style: type.label.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: Text(
              time,
              textDirection: TextDirection.ltr,
              style: type.label.copyWith(
                fontSize: 11,
                color: DirasstyColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
    if (inSheet) return bubble;
    return Align(alignment: AlignmentDirectional.centerStart, child: bubble);
  }
}

/// Home card: "Groupe de ta classe" with the number of new messages.
class GroupHomeCard extends ConsumerWidget {
  const GroupHomeCard({this.padding = EdgeInsets.zero, super.key});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    final int unread = ref.watch(groupUnreadProvider).valueOrNull ?? 0;
    return Padding(
      padding: padding,
      child: DirasstyCard(
        onTap: () => context.push(GroupScreen.path),
        child: Row(
          children: [
            const IconBadge(icon: Icons.groups_rounded, size: 44),
            const SizedBox(width: DirasstySpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.groupTitle, style: type.subheading),
                  const SizedBox(height: 2),
                  Text(
                    unread > 0 ? l10n.groupUnread(unread) : l10n.groupCardSub,
                    style: type.label.copyWith(
                      color: unread > 0 ? DirasstyColors.error : null,
                      fontWeight:
                          unread > 0 ? FontWeight.w700 : FontWeight.w400,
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
      ),
    );
  }
}
