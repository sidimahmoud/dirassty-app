/// "Questions aux profs" (docs/teacher-questions.md) — what the website's
/// /api/help routes return.
library;

enum HelpSource {
  lesson,
  qcm,
  exercise,
  general;

  String get api => name;
}

class HelpStatus {
  const HelpStatus({
    required this.enabled,
    required this.canAskTeacher,
    required this.teacherQuestionsLeft,
    required this.dailyLimit,
    required this.responseHours,
    required this.unreadAnswers,
  });

  factory HelpStatus.fromJson(Map<String, dynamic> j) => HelpStatus(
        enabled: j['enabled'] as bool? ?? false,
        canAskTeacher: j['can_ask_teacher'] as bool? ?? false,
        teacherQuestionsLeft:
            (j['teacher_questions_left'] as num?)?.toInt() ?? 0,
        dailyLimit: (j['daily_limit'] as num?)?.toInt() ?? 0,
        responseHours: (j['response_hours'] as num?)?.toInt() ?? 24,
        unreadAnswers: (j['unread_answers'] as num?)?.toInt() ?? 0,
      );

  final bool enabled;

  /// Subscribed (or not required): may use "Besoin d'aide ?" at all.
  final bool canAskTeacher;
  final int teacherQuestionsLeft;
  final int dailyLimit;
  final int responseHours;
  final int unreadAnswers;
}

class HelpQuestionSummary {
  const HelpQuestionSummary({
    required this.id,
    required this.status,
    required this.title,
    required this.subject,
    required this.excerpt,
    required this.kind,
    required this.createdAt,
    required this.unread,
  });

  factory HelpQuestionSummary.fromJson(Map<String, dynamic> j) =>
      HelpQuestionSummary(
        id: j['id'] as String,
        status: j['status'] as String? ?? '',
        title: j['title'] as String? ?? '',
        subject: j['subject'] as String?,
        excerpt: j['excerpt'] as String? ?? '',
        kind: j['kind'] as String? ?? 'text',
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
        unread: j['unread'] as bool? ?? false,
      );

  final String id;

  /// rafiq · resolved_by_rafiq · with_teacher · answered · closed
  final String status;
  final String title;
  final String? subject;
  final String excerpt;

  /// voice · photo · text
  final String kind;
  final DateTime createdAt;
  final bool unread;
}

class HelpMessage {
  const HelpMessage({
    required this.id,
    required this.author,
    required this.teacherName,
    required this.body,
    required this.audioUrl,
    required this.audioSeconds,
    required this.transcript,
    required this.imageUrls,
    required this.createdAt,
  });

  factory HelpMessage.fromJson(Map<String, dynamic> j) => HelpMessage(
        id: j['id'] as String,
        author: j['author'] as String? ?? 'student',
        teacherName: j['teacher_name'] as String?,
        body: j['body'] as String?,
        audioUrl: j['audio_url'] as String?,
        audioSeconds: (j['audio_seconds'] as num?)?.toInt(),
        transcript: j['transcript'] as String?,
        imageUrls: [
          for (final Object? u in (j['image_urls'] as List? ?? const []))
            if (u is String && u.isNotEmpty) u,
        ],
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );

  final String id;

  /// student · rafiq · teacher
  final String author;
  final String? teacherName;
  final String? body;
  final String? audioUrl;
  final int? audioSeconds;
  final String? transcript;
  final List<String> imageUrls;
  final DateTime createdAt;
}

class HelpQuestionDetail {
  const HelpQuestionDetail({
    required this.id,
    required this.status,
    required this.title,
    required this.subject,
    required this.helpful,
    required this.canFollowUp,
    required this.canAskTeacher,
    required this.teacherQuestionsLeft,
    required this.responseHours,
    required this.messages,
  });

  factory HelpQuestionDetail.fromJson(Map<String, dynamic> j) =>
      HelpQuestionDetail(
        id: j['id'] as String,
        status: j['status'] as String? ?? '',
        title: j['title'] as String? ?? '',
        subject: j['subject'] as String?,
        helpful: j['helpful'] as bool?,
        canFollowUp: j['can_follow_up'] as bool? ?? false,
        canAskTeacher: j['can_ask_teacher'] as bool? ?? false,
        teacherQuestionsLeft:
            (j['teacher_questions_left'] as num?)?.toInt() ?? 0,
        responseHours: (j['response_hours'] as num?)?.toInt() ?? 24,
        messages: [
          for (final Object? m in (j['messages'] as List? ?? const []))
            HelpMessage.fromJson(m! as Map<String, dynamic>),
        ],
      );

  final String id;
  final String status;
  final String title;
  final String? subject;
  final bool? helpful;
  final bool canFollowUp;
  final bool canAskTeacher;
  final int teacherQuestionsLeft;
  final int responseHours;
  final List<HelpMessage> messages;
}

/// What "Envoyer" returns: Rafiq's answer, or the question went to a
/// teacher (with why).
class HelpAskResult {
  const HelpAskResult({
    required this.id,
    required this.withTeacher,
    required this.handoffReason,
    required this.rafiqText,
    required this.teacherQuestionsLeft,
  });

  factory HelpAskResult.fromJson(Map<String, dynamic> j) {
    final Map<String, dynamic>? rafiq = j['rafiq'] as Map<String, dynamic>?;
    return HelpAskResult(
      id: j['id'] as String,
      withTeacher: j['status'] == 'with_teacher',
      handoffReason: j['handoff_reason'] as String?,
      rafiqText: rafiq?['text'] as String?,
      teacherQuestionsLeft: (j['teacher_questions_left'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final bool withTeacher;
  final String? handoffReason;
  final String? rafiqText;
  final int teacherQuestionsLeft;
}

class LessonFaq {
  const LessonFaq({required this.question, required this.answer});

  factory LessonFaq.fromJson(Map<String, dynamic> j) => LessonFaq(
        question: j['question'] as String? ?? '',
        answer: j['answer'] as String? ?? '',
      );

  final String question;
  final String answer;
}

/// A recorded voice note or a picked photo, ready to upload.
typedef HelpFile = ({List<int> bytes, String filename});
