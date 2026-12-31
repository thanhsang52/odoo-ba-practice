// Whole flow against a real Odoo server. Changes the progress of the learner: use a trial database.
//   flutter test tool/live_test.dart --dart-define=SERVER=http://127.0.0.1:8099 --dart-define=LOGIN=... --dart-define=PASSWORD=...
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_learning/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test/support.dart';

void main() {
  sqfliteFfiInit();
  test('download, learn, sync', () async {
    HttpOverrides.global = null;
    final app = AppState(MemoryVault(), await Directory.systemTemp.createTemp('live'), dbFactory: databaseFactoryFfi);
    await app.signIn(const String.fromEnvironment('SERVER'), const String.fromEnvironment('LOGIN'),
        const String.fromEnvironment('PASSWORD'));
    for (final course in app.courses) {
      final open = (await app.lessons(course.id)).where((l) => l.offline && !l.completed).toList();
      final targets = [
        ...open.where((l) => l.questionCount > 0).take(1),
        ...open.where((l) => l.questionCount == 0).take(1),
      ];
      for (final target in targets) {
        await app.download(target.id);
        final page = await app.lessonFile(target.id).readAsString();
        expect(page, isNot(contains('src="/')));
        final lesson = (await app.lesson(target.id))!;
        if (lesson.questions.isEmpty) {
          await app.complete(lesson);
        } else {
          await app.submitQuiz(lesson, {for (final q in lesson.questions) q.id: q.answers.firstWhere((a) => !a.isCorrect).id});
          await app.submitQuiz(lesson, {for (final q in lesson.questions) q.id: q.answers.firstWhere((a) => a.isCorrect).id});
        }
      }
      final report = await app.sync();
      final after = app.courses.firstWhere((c) => c.id == course.id);
      // ignore: avoid_print
      print('course ${course.id}: ${course.completion}% -> ${after.completion}%, sent ${report!.sent}');
      expect(report.toRedo, isEmpty);
      expect(app.pending, 0);
      for (final target in targets) {
        expect((await app.lesson(target.id))!.completed, isTrue);
      }
    }
  });
}
