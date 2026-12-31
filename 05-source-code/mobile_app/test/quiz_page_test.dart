import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odoo_learning/app_state.dart';
import 'package:odoo_learning/models.dart';
import 'package:odoo_learning/pages/quiz_page.dart';

import 'support.dart';

class _State extends AppState {
  _State() : super(MemoryVault(), Directory.systemTemp);
  int saved = 0;
  @override
  Future<bool> submitQuiz(Lesson lesson, Map<int, int> chosen) async {
    saved++;
    return lesson.questions.every((q) => q.answers.any((a) => a.isCorrect && a.id == chosen[q.id]));
  }
}

Lesson _lesson({required bool completed}) => Lesson(
      id: 1, courseId: 1, name: 'Unit', section: '', category: 'article', offline: true, completed: completed,
      questionCount: 7, revision: 'r', downloadedRevision: 'r', websiteUrl: '/',
      questions: [
        for (var i = 1; i <= 7; i++)
          Question(i, 'Question $i', [Answer(i * 10, 'right $i', true, ''), Answer(i * 10 + 1, 'wrong $i', false, '')]),
      ],
    );

void main() {
  Future<void> play(WidgetTester tester, List<String> answers) async {
    for (final (index, answer) in answers.indexed) {
      await tester.tap(find.text(answer));
      await tester.pump();
      await tester.tap(find.text('Kiểm tra'));
      await tester.pump();
      expect(find.text(answer.startsWith('right') ? 'Chính xác!' : 'Chưa đúng').hitTestable(), findsOneWidget);
      await tester.tap(find.text(index == answers.length - 1 ? 'Xem kết quả' : 'Câu tiếp theo'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('wrong answers are asked again, and each round is one attempt', (tester) async {
    final state = _State();
    await tester.pumpWidget(MaterialApp(home: QuizPage(state, _lesson(completed: false))));
    await play(tester, ['right 1', 'wrong 2', for (var i = 3; i <= 7; i++) 'right $i']);
    expect(find.text('6/7').hitTestable(), findsOneWidget);
    expect(find.textContaining('Còn 1 câu chưa đúng').hitTestable(), findsOneWidget);
    expect(state.saved, 1);

    await tester.tap(find.text('Làm lại câu sai'));
    await tester.pumpAndSettle();
    expect(find.text('Question 2'), findsOneWidget);
    await play(tester, ['right 2']);
    expect(find.text('Đúng hết rồi!').hitTestable(), findsOneWidget);
    expect(find.text('7/7').hitTestable(), findsOneWidget);
    expect(state.saved, 2);
  });

  testWidgets('a lesson already done is practice only, and says so', (tester) async {
    final state = _State();
    await tester.pumpWidget(MaterialApp(home: QuizPage(state, _lesson(completed: true))));
    await play(tester, [for (var i = 1; i <= 7; i++) 'right $i']);
    expect(find.textContaining('đã học từ trước').hitTestable(), findsOneWidget);
    expect(state.saved, 0);
  });

  testWidgets('leaving in the middle asks first', (tester) async {
    await tester.pumpWidget(MaterialApp(home: QuizPage(_State(), _lesson(completed: false))));
    await tester.tap(find.text('right 1'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Dừng làm bài?'), findsOneWidget);
  });
}
