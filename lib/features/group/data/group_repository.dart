import 'package:supabase_flutter/supabase_flutter.dart';

/// One message of the class's "Groupe" feed (migration 092).
class GroupAnnouncement {
  const GroupAnnouncement({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.lessonIds,
    required this.pinned,
    required this.date,
    this.audioPath,
    this.audioSeconds,
    this.audioUrl,
  });

  factory GroupAnnouncement.fromJson(Map<String, dynamic> j) {
    final DateTime created = DateTime.parse(j['created_at'] as String);
    final DateTime updated =
        DateTime.tryParse(j['updated_at'] as String? ?? '') ?? created;
    return GroupAnnouncement(
      id: j['id'] as String,
      kind: j['kind'] as String? ?? 'manual',
      title: j['title'] as String? ?? '',
      body: j['body'] as String? ?? '',
      lessonIds: [
        for (final Object? id in (j['lesson_ids'] as List? ?? const []))
          if (id is String) id,
      ],
      pinned: j['pinned'] as bool? ?? false,
      date: (updated.isAfter(created) ? updated : created).toLocal(),
      audioPath: j['audio_path'] as String?,
      audioSeconds: (j['audio_seconds'] as num?)?.toInt(),
    );
  }

  GroupAnnouncement withAudioUrl(String? url) => GroupAnnouncement(
        id: id,
        kind: kind,
        title: title,
        body: body,
        lessonIds: lessonIds,
        pinned: pinned,
        date: date,
        audioPath: audioPath,
        audioSeconds: audioSeconds,
        audioUrl: url,
      );

  final String id;

  /// manual (written by the team) · lessons_published (automatic)
  final String kind;
  final String title;
  final String body;
  final List<String> lessonIds;
  final bool pinned;

  /// When it was posted — or last updated (more lessons added).
  final DateTime date;

  /// Optional voice note from the team (bucket `group-media`) and its
  /// signed URL (1 h), set by [GroupRepository.feed].
  final String? audioPath;
  final int? audioSeconds;
  final String? audioUrl;

  bool get isLessons => kind == 'lessons_published';
}

/// The class feed is read straight from Supabase: RLS only returns the
/// signed-in student's class.
class GroupRepository {
  GroupRepository(this._client);

  final SupabaseClient _client;

  Future<List<GroupAnnouncement>> feed() async {
    final List<Map<String, dynamic>> rows = await _client
        .from('group_announcements')
        .select(
          'id, kind, title, body, lesson_ids, pinned, audio_path, audio_seconds, created_at, updated_at',
        )
        .order('pinned', ascending: false)
        .order('created_at', ascending: false)
        .limit(50);
    final List<GroupAnnouncement> items =
        rows.map(GroupAnnouncement.fromJson).toList();
    final List<String> paths = {
      for (final GroupAnnouncement a in items)
        if (a.audioPath != null) a.audioPath!,
    }.toList();
    if (paths.isEmpty) return items;
    final Map<String, String> urls = {};
    try {
      final List<SignedUrlResult> signed = await _client.storage
          .from('group-media')
          .createSignedUrlsResult(paths, 3600);
      for (final SignedUrlResult r in signed) {
        if (r is SignedUrlSuccess) urls[r.path] = r.signedUrl;
      }
    } catch (_) {}
    return [
      for (final GroupAnnouncement a in items)
        a.audioPath == null ? a : a.withAudioUrl(urls[a.audioPath]),
    ];
  }

  /// Messages newer than the last time the student opened the group.
  Future<int> unreadCount() async {
    final String? uid = _client.auth.currentUser?.id;
    if (uid == null) return 0;
    final Map<String, dynamic>? me = await _client
        .from('students')
        .select('group_seen_at')
        .eq('auth_user_id', uid)
        .maybeSingle();
    final String? seen = me?['group_seen_at'] as String?;
    var query = _client.from('group_announcements').select('id');
    if (seen != null) query = query.gt('updated_at', seen);
    final List<Map<String, dynamic>> rows = await query.limit(99);
    return rows.length;
  }

  Future<void> markSeen() => _client.rpc<void>('mark_group_seen');
}
