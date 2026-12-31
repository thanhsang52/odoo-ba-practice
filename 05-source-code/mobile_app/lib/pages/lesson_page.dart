import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'open_lesson.dart';
import 'quiz_page.dart';

class LessonPage extends StatefulWidget {
  const LessonPage(this.state, this.lessonId, this.courseId, {super.key});
  final AppState state;
  final int lessonId;
  final int courseId;
  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  Lesson? _lesson;
  Lesson? _next;
  late final WebViewController _web;
  late final _color = accentOf(widget.courseId);

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (request) {
        if (request.url.startsWith('file:') || !request.isMainFrame) return NavigationDecision.navigate;
        final uri = Uri.parse(request.url);
        if (uri.queryParameters['quiz'] == '1' && (_lesson?.questions.isNotEmpty ?? false)) {
          _openQuiz();
        } else if (['http', 'https'].contains(uri.scheme)) {
          launchUrl(uri, mode: LaunchMode.externalApplication);
        }
        return NavigationDecision.prevent;
      }));
    widget.state.preparePage(widget.lessonId, hexOf(_color)).then((file) => _web.loadFile(file.path));
    _load();
  }

  Future<void> _load() async {
    final lesson = await widget.state.lesson(widget.lessonId);
    final next = await widget.state.nextLesson(widget.courseId, after: widget.lessonId);
    if (mounted) {
      setState(() {
        _lesson = lesson;
        _next = next;
      });
    }
  }

  Future<void> _openQuiz() async {
    final goOn = await Navigator.push(
        context, MaterialPageRoute<bool>(builder: (_) => QuizPage(widget.state, _lesson!, hasNext: _next != null)));
    await _load();
    if (goOn == true && mounted) await _openNext();
  }

  Future<void> _openNext() async {
    final next = _next;
    if (next != null) await openLesson(context, widget.state, next, replace: true);
  }

  Future<void> _complete() async {
    await widget.state.complete(_lesson!);
    await _load();
  }

  Widget _actions(BuildContext context, Lesson lesson) {
    final hasQuiz = lesson.questions.isNotEmpty;
    if (!lesson.completed) {
      return hasQuiz
          ? FilledButton.icon(
              onPressed: _openQuiz,
              icon: const Icon(Icons.bolt_rounded),
              label: Text('Làm trắc nghiệm (${lesson.questions.length} câu)'))
          : FilledButton.icon(
              onPressed: _complete, icon: const Icon(Icons.check_rounded), label: const Text('Đánh dấu đã học'));
    }
    return Row(children: [
      if (hasQuiz)
        Expanded(
          child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 54)),
              onPressed: _openQuiz,
              child: const Text('Luyện lại trắc nghiệm', textAlign: TextAlign.center)),
        )
      else
        const Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.check_circle, color: success),
            SizedBox(width: 8),
            Text('Đã học', style: TextStyle(color: success, fontSize: 16, fontWeight: FontWeight.w600)),
          ]),
        ),
      if (_next != null) ...[
        const SizedBox(width: 12),
        Expanded(child: FilledButton(onPressed: _openNext, child: const Text('Bài tiếp theo'))),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: buildTheme(_color),
        child: Builder(
          builder: (context) => Scaffold(
            backgroundColor: Colors.white,
            appBar: AppBar(backgroundColor: Colors.white, title: Text(_lesson?.name ?? '')),
            body: WebViewWidget(controller: _web),
            bottomNavigationBar: _lesson == null
                ? null
                : DecoratedBox(
                    decoration: const BoxDecoration(
                        color: Colors.white, border: Border(top: BorderSide(color: track))),
                    child: SafeArea(
                        child: Padding(padding: const EdgeInsets.all(12), child: _actions(context, _lesson!))),
                  ),
          ),
        ),
      );
}
