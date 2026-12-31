import 'dart:convert';

class Course {
  Course(this.id, this.name, this.completion, this.websiteUrl,
      {required this.total, required this.done, required this.downloaded});
  final int id;
  final String name;
  final int completion;
  final int total;
  final int done;
  final int downloaded;
  final String websiteUrl;
}

class Answer {
  Answer(this.id, this.text, this.isCorrect, this.comment);
  final int id;
  final String text;
  final bool isCorrect;
  final String comment;
}

class Question {
  Question(this.id, this.text, this.answers);
  final int id;
  final String text;
  final List<Answer> answers;

  static List<Question> decode(String source) => [
        for (final q in jsonDecode(source) as List)
          Question(q['id'] as int, q['question'] as String, [
            for (final a in q['answers'] as List)
              Answer(a['id'] as int, a['text'] as String, a['is_correct'] == true, a['comment'] as String? ?? ''),
          ]),
      ];
}

class Lesson {
  Lesson({
    required this.id,
    required this.courseId,
    required this.name,
    required this.section,
    required this.category,
    required this.offline,
    required this.completed,
    required this.questionCount,
    required this.revision,
    required this.downloadedRevision,
    required this.websiteUrl,
    required this.questions,
  });

  factory Lesson.fromRow(Map<String, Object?> row) => Lesson(
        id: row['id'] as int,
        courseId: row['course_id'] as int,
        name: row['name'] as String,
        section: row['section'] as String,
        category: row['category'] as String,
        offline: row['offline'] == 1,
        completed: row['completed'] == 1 || row['local_completed'] == 1,
        questionCount: row['question_count'] as int,
        revision: row['revision'] as String,
        downloadedRevision: row['downloaded_revision'] as String?,
        websiteUrl: row['website_url'] as String,
        questions: Question.decode(row['questions'] as String? ?? '[]'),
      );

  final int id;
  final int courseId;
  final String name;
  final String section;
  final String category;
  final bool offline;
  final bool completed;
  final int questionCount;
  final String revision;
  final String? downloadedRevision;
  final String websiteUrl;
  final List<Question> questions;

  bool get isDownloaded => downloadedRevision != null;
  bool get isOutdated => isDownloaded && downloadedRevision != revision;
}

/// What happened during a sync, in words for the learner.
class SyncReport {
  SyncReport(this.sent, this.toRedo);
  final int sent;

  /// Names of the lessons whose offline result the website refused.
  final List<String> toRedo;
}
