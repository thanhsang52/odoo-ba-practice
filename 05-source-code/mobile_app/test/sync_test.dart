import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:odoo_learning/api.dart';
import 'package:odoo_learning/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

/// Website in memory: lesson 1 is an article, lesson 2 has a one-question quiz (10 is right).
class FakeSite {
  bool online = true;
  bool loseNextSyncAnswer = false;
  bool tokenValid = true;
  bool enrolled = true;
  String quizRevision = 'r1';
  final done = <int>{};
  final seen = <String, Map<String, dynamic>>{};
  int applied = 0;
  Future<void> Function()? beforeCourses;

  http.Client get client => MockClient((request) async {
        if (!online) throw const SocketException('offline');
        final path = request.url.path;
        if (path == '/web/version') return _json({'version_info': [20, 0]});
        if (path.startsWith('/web/content/')) {
          return http.Response.bytes([1, 2, 3], 200, headers: {'content-type': 'image/png'});
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (path.endsWith('/login')) {
          if (body['password'] != 'ok') return _json({'message': 'Access Denied'}, 403);
          return _json({'token': 't', 'user': {'id': body['login'] == 'b' ? 8 : 7, 'name': 'Learner'}});
        }
        if (!tokenValid || request.headers['Authorization'] != 'Bearer t') return _json({'message': 'no'}, 401);
        if (path.endsWith('/logout')) return _json({'ok': true});
        if (path.endsWith('/courses')) {
          await beforeCourses?.call();
          return _json({'courses': _courses});
        }
        if (path.endsWith('/courses/5')) return _json({..._courses.first, 'lessons': [_lesson(1, 0), _lesson(2, 1)]});
        if (path.endsWith('/lessons/2')) {
          return _json({
            'id': 2, 'revision': quizRevision, 'file_url': false,
            'html': '<img src="/web/image/9?a=1&amp;b=2"><a href="/slides/x?quiz=1">Quiz</a>',
            'assets': [{'src': '/web/image/9?a=1&b=2', 'url': '/web/content/9?access_token=z'}],
            'questions': [{'id': 4, 'question': 'Q?', 'answers': [
              {'id': 10, 'text': 'yes', 'is_correct': true, 'comment': ''},
              {'id': 11, 'text': 'no', 'is_correct': false, 'comment': 'why'},
            ]}],
          });
        }
        if (path.endsWith('/sync')) {
          final results = [
            for (final event in body['events'] as List)
              seen.putIfAbsent(event['uuid'] as String, () => _apply(event as Map<String, dynamic>)),
          ];
          if (loseNextSyncAnswer) {
            loseNextSyncAnswer = false;
            throw const SocketException('lost');
          }
          return _json({'results': results});
        }
        return http.Response('', 404);
      });

  Map<String, dynamic> _apply(Map<String, dynamic> event) {
    applied++;
    var status = 'applied';
    if (event['type'] == 'completed' || (event['answer_ids'] as List).contains(10)) {
      if (quizRevision == 'changed') {
        status = 'rejected';
      } else {
        done.add(event['lesson_id'] as int);
      }
    }
    return {'uuid': event['uuid'], 'status': status, 'reason': false};
  }

  List<Map<String, dynamic>> get _courses =>
      enrolled ? [{'id': 5, 'name': 'Course', 'completion': done.length * 50, 'website_url': '/slides/5'}] : [];
  Map<String, dynamic> _lesson(int id, int questions) => {
        'id': id, 'name': 'Lesson $id', 'section': '', 'category': 'article', 'offline': true,
        'completed': done.contains(id), 'question_count': questions, 'revision': quizRevision,
        'website_url': '/slides/slide/$id',
      };
  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}

void main() {
  sqfliteFfiInit();
  late Directory root;
  late FakeSite site;
  late MemoryVault vault;
  late DateTime now;

  AppState newApp() => AppState(vault, root, dbFactory: databaseFactoryFfi, client: site.client, clock: () => now);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('odoo_learning');
    site = FakeSite();
    vault = MemoryVault();
    now = DateTime(2027);
  });

  Future<AppState> signedIn() async {
    final app = newApp();
    await app.signIn('shop.vn', 'a', 'ok');
    return app;
  }

  test('server address', () {
    expect(normalizeServer(' shop.vn/slides '), 'https://shop.vn');
    expect(normalizeServer('http://localhost:8070/'), 'http://localhost:8070');
    expect(() => normalizeServer('ftp://shop.vn'), throwsFormatException);
    for (final address in ['http://shop.vn', 'HTTP://shop.vn:8070', 'http://localhost.shop.vn', 'http://localhost@shop.vn']) {
      expect(() => normalizeServer(address), throwsFormatException, reason: address);
    }
    expect(() => normalizeServer(' '), throwsFormatException);
  });

  test('wrong password keeps the learner out', () async {
    final app = newApp();
    await expectLater(app.signIn('shop.vn', 'a', 'bad'), throwsA(isA<ApiException>()));
    expect(app.signedIn, isFalse);
  });

  test('download makes the page self-contained', () async {
    final app = await signedIn();
    await app.download(2);
    final page = await app.lessonFile(2).readAsString();
    expect(page, contains('src="file0.png"'));
    expect(page, contains('href="https://shop.vn/slides/x?quiz=1"'));
    expect(File('${app.lessonFile(2).parent.path}/file0.png').existsSync(), isTrue);
  });

  test('learn offline, restart the app, then sync', () async {
    var app = await signedIn();
    await app.download(2);
    site.online = false;
    await app.complete((await app.lesson(1))!);
    final quiz = (await app.lesson(2))!;
    expect(await app.submitQuiz(quiz, {4: 11}), isFalse);
    expect((await app.lesson(2))!.completed, isFalse);
    expect(await app.submitQuiz(quiz, {4: 10}), isTrue);
    expect(app.courses.single.completion, 100);
    await expectLater(app.sync(), throwsA(isA<OfflineException>()));

    app = newApp();
    await app.start();
    expect(app.pending, 3);
    site.online = true;
    final report = await app.sync();
    expect((report!.sent, report.toRedo.length, app.pending), (3, 0, 0));
    expect(site.done, {1, 2});
    expect(app.courses.single.completion, 100);
  });

  test('an answer lost on the way is not counted twice', () async {
    final app = await signedIn();
    await app.complete((await app.lesson(1))!);
    site.loseNextSyncAnswer = true;
    await expectLater(app.sync(), throwsA(isA<OfflineException>()));
    expect(app.pending, 1);
    await app.sync();
    expect((app.pending, site.applied), (0, 1));
  });

  test('a refused result is reported and the lesson is open again', () async {
    final app = await signedIn();
    await app.download(2);
    await app.submitQuiz((await app.lesson(2))!, {4: 10});
    site.quizRevision = 'changed';
    final report = await app.sync();
    expect(report!.toRedo, ['Lesson 2']);
    final lesson = (await app.lesson(2))!;
    expect((lesson.completed, lesson.isOutdated), (false, true));
  });

  test('an expired session keeps the results', () async {
    final app = await signedIn();
    await app.complete((await app.lesson(1))!);
    site.tokenValid = false;
    await expectLater(app.sync(), throwsA(isA<ApiException>()));
    expect((app.needsLogin, app.pending), (true, 1));
    site.tokenValid = true;
    await app.signIn('shop.vn', 'a', 'ok');
    expect((app.needsLogin, app.pending, site.done.contains(1)), (false, 0, true));
  });

  test('learners and websites do not share data', () async {
    final app = await signedIn();
    site.online = false;
    await app.complete((await app.lesson(1))!);
    await app.signOut();
    site.online = true;
    await app.signIn('shop.vn', 'b', 'ok');
    expect((app.pending, site.applied), (0, 0));
    await app.signOut();
    await app.signIn('other.vn', 'a', 'ok');
    expect((app.pending, site.applied), (0, 0));
    await app.signOut();
    await app.signIn('shop.vn', 'a', 'ok');
    expect(site.applied, 1);
  });

  test('leaving a course removes its files', () async {
    final app = await signedIn();
    await app.download(2);
    site.enrolled = false;
    await app.sync();
    expect(app.courses, isEmpty);
    expect(app.lessonFile(2).existsSync(), isFalse);
  });

  test('the next lesson follows the progress, and old pages get the new style', () async {
    final app = await signedIn();
    expect(app.resume!.id, 1);
    await app.complete((await app.lesson(1))!);
    expect(app.resume!.id, 2);
    expect(await app.nextLesson(5, after: 2), isNull);
    await app.download(2);
    expect((app.courses.single.done, app.courses.single.total, app.courses.single.downloaded), (1, 2, 1));
    await app.lessonFile(2).writeAsString('<html><head><style>old</style></head><body><p>text</p></body></html>');
    final page = await (await app.preparePage(2, '#123456')).readAsString();
    expect(page, allOf(contains('--a:#123456'), contains('<body><p>text</p></body></html>'), isNot(contains('old'))));
  });

  test('a result is sent at once online, and waits offline without retrying in a loop', () async {
    final app = await signedIn();
    Future<Object?>? last;
    var calls = 0;
    app.onResultWaiting = () {
      calls++;
      last = app.sync().then<Object?>((report) => report, onError: (Object error) => error);
    };
    await app.complete((await app.lesson(1))!);
    await last;
    expect((site.done.single, app.pending, calls), (1, 0, 1));

    await app.download(2);
    site.online = false;
    await app.submitQuiz((await app.lesson(2))!, {4: 10});
    expect(await last, isA<OfflineException>());
    expect((app.pending, calls), (1, 2));
  });

  test('a result saved during a sync is sent right after it', () async {
    final app = await signedIn();
    await app.download(2);
    final lesson = (await app.lesson(2))!;
    Future<Object?>? last;
    app.onResultWaiting = () {
      if (!app.syncing) last = app.sync();
    };
    // the first answer after the sending step is the course list
    site.beforeCourses = () async {
      site.beforeCourses = null;
      await app.submitQuiz(lesson, {4: 10});
    };
    await app.sync();
    await last;
    expect((site.done.single, site.applied, app.pending), (2, 1, 0));
  });

  test('lessons close after 30 days without the website', () async {
    final app = await signedIn();
    now = now.add(const Duration(days: 29));
    app.checkNotExpired();
    now = now.add(const Duration(days: 1));
    expect(app.checkNotExpired, throwsA(isA<LessonExpired>()));
    await app.sync();
    app.checkNotExpired();
  });
}
