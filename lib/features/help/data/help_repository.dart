import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/api_client.dart';
import 'help_models.dart';

/// "Questions aux profs" — every write goes through the website's
/// /api/help routes (they check the student, store media privately and call
/// Rafiq); the lesson FAQ and the subject list are read from Supabase.
class HelpRepository {
  HelpRepository(this._api, this._client);

  final ApiClient _api;
  final SupabaseClient _client;

  Future<HelpStatus> status() async =>
      HelpStatus.fromJson(await _api.getJson('/api/help/status'));

  Future<List<HelpQuestionSummary>> myQuestions() async {
    final Map<String, dynamic> json = await _api.getJson('/api/help');
    return [
      for (final Object? row in (json['items'] as List? ?? const []))
        HelpQuestionSummary.fromJson(row! as Map<String, dynamic>),
    ];
  }

  Future<HelpQuestionDetail> question(String id) async =>
      HelpQuestionDetail.fromJson(await _api.getJson('/api/help/$id'));

  Future<HelpAskResult> ask({
    required HelpSource source,
    required String lang,
    String? lessonId,
    String? subjectId,
    String? contentId,
    int? chosen,
    String text = '',
    HelpFile? audio,
    int? audioSeconds,
    List<HelpFile> images = const [],
    bool toTeacher = false,
  }) async {
    final Map<String, dynamic> json = await _api.postMultipart(
      '/api/help/ask',
      fields: {
        'source': source.api,
        'lang': lang,
        if (lessonId != null) 'lesson_id': lessonId,
        if (subjectId != null) 'subject_id': subjectId,
        if (contentId != null) 'content_id': contentId,
        if (chosen != null) 'chosen': '$chosen',
        if (text.trim().isNotEmpty) 'text': text.trim(),
        if (audioSeconds != null) 'audio_seconds': '$audioSeconds',
        if (toTeacher) 'to_teacher': '1',
      },
      files: [
        for (final HelpFile f in images)
          (bytes: Uint8List.fromList(f.bytes), filename: f.filename),
      ],
      audio: audio == null
          ? null
          : (bytes: Uint8List.fromList(audio.bytes), filename: audio.filename),
    );
    return HelpAskResult.fromJson(json);
  }

  Future<void> escalate(String id) =>
      _api.postJson('/api/help/$id/escalate', const {});

  Future<void> resolve(String id) =>
      _api.postJson('/api/help/$id/resolve', const {});

  Future<void> helpful(String id, {required bool helpful}) =>
      _api.postJson('/api/help/$id/helpful', {'helpful': helpful});

  Future<void> followUp(
    String id, {
    String text = '',
    HelpFile? audio,
    int? audioSeconds,
  }) =>
      _api.postMultipart(
        '/api/help/$id/followup',
        fields: {
          if (text.trim().isNotEmpty) 'text': text.trim(),
          if (audioSeconds != null) 'audio_seconds': '$audioSeconds',
        },
        files: const [],
        audio: audio == null
            ? null
            : (
                bytes: Uint8List.fromList(audio.bytes),
                filename: audio.filename
              ),
      );

  /// Teacher answers worth sharing for this lesson (migration 090).
  Future<List<LessonFaq>> lessonFaqs(String lessonId) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('lesson_faqs')
        .select('question, answer')
        .eq('lesson_id', lessonId)
        .eq('is_visible', true)
        .order('helped_count', ascending: false)
        .limit(8);
    return rows.map(LessonFaq.fromJson).toList();
  }

  /// The student's class subjects, for a general question.
  Future<List<({String id, String label})>> subjects(int grade) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('subjects')
        .select('id, label')
        .eq('grade', grade)
        .eq('is_active', true)
        .order('label');
    return [
      for (final Map<String, dynamic> r in rows)
        (id: r['id'] as String, label: r['label'] as String),
    ];
  }
}
