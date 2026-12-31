import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Local database. There is one per website and learner, so data never mixes.
class Store {
  Store._(this._db);
  final Database _db;

  static Future<Store> open(String path, {DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(path,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
          await db.execute('CREATE TABLE course(id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
              'completion INTEGER NOT NULL, website_url TEXT NOT NULL)');
          await db.execute('CREATE TABLE lesson(id INTEGER PRIMARY KEY, course_id INTEGER NOT NULL, '
              'position INTEGER NOT NULL, name TEXT NOT NULL, section TEXT NOT NULL, category TEXT NOT NULL, '
              'offline INTEGER NOT NULL, completed INTEGER NOT NULL, local_completed INTEGER NOT NULL DEFAULT 0, '
              'question_count INTEGER NOT NULL, revision TEXT NOT NULL, website_url TEXT NOT NULL, '
              'downloaded_revision TEXT, questions TEXT)');
          // events waiting to be sent; deleted once the website has answered
          await db.execute('CREATE TABLE event(seq INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE, '
              'lesson_id INTEGER NOT NULL, type TEXT NOT NULL, answer_ids TEXT NOT NULL)');
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        }));
    return Store._(db);
  }

  Future<void> close() => _db.close();

  Future<String?> meta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) =>
      _db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Percentage from the lessons known here (offline results included), else the one of the website.
  Future<List<Course>> courses() async {
    final rows = await _db.rawQuery('SELECT c.*, COUNT(l.id) AS total, '
        'SUM(CASE WHEN l.completed = 1 OR l.local_completed = 1 THEN 1 ELSE 0 END) AS done, '
        'COUNT(l.downloaded_revision) AS downloaded, '
        'SUM(CASE WHEN l.local_completed = 1 AND l.completed = 0 THEN 1 ELSE 0 END) AS waiting '
        'FROM course c LEFT JOIN lesson l ON l.course_id = c.id GROUP BY c.id ORDER BY c.name');
    return [
      for (final row in rows)
        Course(
          row['id'] as int,
          row['name'] as String,
          (row['waiting'] as int? ?? 0) > 0
              ? ((row['done'] as int) * 100 / (row['total'] as int)).round()
              : row['completion'] as int,
          row['website_url'] as String,
          total: row['total'] as int,
          done: row['done'] as int? ?? 0,
          downloaded: row['downloaded'] as int,
        ),
    ];
  }

  /// Replaces the courses; returns the ids of the lessons of the courses that are gone.
  Future<List<int>> saveCourses(List courses) => _db.transaction((txn) async {
        final ids = [for (final c in courses) c['id'] as int];
        final marks = ids.isEmpty ? 'NULL' : ids.join(',');
        final gone = await txn.rawQuery('SELECT id FROM lesson WHERE course_id NOT IN ($marks)'
            '${ids.isEmpty ? ' OR 1 = 1' : ''}');
        await txn.delete('course');
        if (gone.isNotEmpty) {
          await txn.delete('lesson', where: 'id IN (${gone.map((r) => r['id']).join(',')})');
        }
        for (final c in courses) {
          await txn.insert('course', {
            'id': c['id'],
            'name': c['name'],
            'completion': (c['completion'] as num).round(),
            'website_url': c['website_url'],
          });
        }
        return [for (final row in gone) row['id'] as int];
      });

  /// Replaces the outline of a course, keeping what is downloaded; returns the removed lessons.
  Future<List<int>> saveLessons(int courseId, List lessons) => _db.transaction((txn) async {
        final old = await txn.query('lesson', columns: ['id'], where: 'course_id = ?', whereArgs: [courseId]);
        final kept = {for (final l in lessons) l['id'] as int};
        final gone = [for (final row in old) row['id'] as int].where((id) => !kept.contains(id)).toList();
        if (gone.isNotEmpty) await txn.delete('lesson', where: 'id IN (${gone.join(',')})');
        for (final (index, l) in lessons.indexed) {
          final values = {
            'course_id': courseId,
            'position': index,
            'name': l['name'],
            'section': l['section'],
            'category': l['category'],
            'offline': l['offline'] == true ? 1 : 0,
            'completed': l['completed'] == true ? 1 : 0,
            'question_count': l['question_count'],
            'revision': l['revision'],
            'website_url': l['website_url'],
          };
          final updated = await txn.update('lesson', values, where: 'id = ?', whereArgs: [l['id']]);
          if (updated == 0) await txn.insert('lesson', {'id': l['id'], ...values});
        }
        return gone;
      });

  Future<List<Lesson>> lessons(int courseId) async => [
        for (final row in await _db.query('lesson', where: 'course_id = ?', whereArgs: [courseId], orderBy: 'position'))
          Lesson.fromRow(row),
      ];

  /// First lesson not done yet that the app can show, looking after [after] first.
  Future<Lesson?> nextLesson(int courseId, {int? after}) async {
    final todo = (await lessons(courseId)).where((lesson) => lesson.offline);
    final rest = after == null ? todo : todo.skipWhile((lesson) => lesson.id != after).skip(1);
    return rest.where((lesson) => !lesson.completed).firstOrNull ??
        todo.where((lesson) => !lesson.completed && lesson.id != after).firstOrNull;
  }

  Future<Lesson?> lesson(int id) async {
    final rows = await _db.query('lesson', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Lesson.fromRow(rows.first);
  }

  Future<void> setDownloaded(int id, String? revision, String? questions) => _db.update(
      'lesson', {'downloaded_revision': revision, 'questions': questions, 'revision': ?revision},
      where: 'id = ?', whereArgs: [id]);

  Future<void> addEvent(String uuid, int lessonId, String type, List<int> answerIds, {required bool completes}) =>
      _db.transaction((txn) async {
        await txn.insert('event', {
          'uuid': uuid,
          'lesson_id': lessonId,
          'type': type,
          'answer_ids': answerIds.join(','),
        });
        if (completes) {
          await txn.update('lesson', {'local_completed': 1}, where: 'id = ?', whereArgs: [lessonId]);
        }
      });

  Future<int> pendingCount() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM event')) ?? 0;

  Future<List<Map<String, dynamic>>> pendingEvents(int limit) async => [
        for (final row in await _db.query('event', orderBy: 'seq', limit: limit))
          {
            'uuid': row['uuid'],
            'lesson_id': row['lesson_id'],
            'type': row['type'],
            'answer_ids': [
              for (final id in (row['answer_ids'] as String).split(','))
                if (id.isNotEmpty) int.parse(id),
            ],
          },
      ];

  /// Stores the answers of the website, and returns the lessons whose result was refused.
  Future<List<String>> applyResults(List results) => _db.transaction((txn) async {
        final refused = <String>[];
        for (final result in results) {
          final events = await txn.query('event', where: 'uuid = ?', whereArgs: [result['uuid']]);
          if (events.isEmpty) continue;
          final lessonId = events.first['lesson_id'];
          await txn.delete('event', where: 'uuid = ?', whereArgs: [result['uuid']]);
          final left = await txn.query('event', where: 'lesson_id = ?', whereArgs: [lessonId], limit: 1);
          final lessons = await txn.query('lesson', where: 'id = ?', whereArgs: [lessonId]);
          if (lessons.isEmpty) continue;
          final wasDone = lessons.first['local_completed'] == 1;
          if (result['status'] == 'rejected' && !refused.contains(lessons.first['name'])) {
            refused.add(lessons.first['name'] as String);
          }
          if (left.isEmpty) {
            // from now on the website decides; its state is read again right after
            await txn.update(
                'lesson', {'local_completed': 0, if (wasDone && result['status'] != 'rejected') 'completed': 1},
                where: 'id = ?', whereArgs: [lessonId]);
          }
        }
        return refused;
      });
}
