import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../models.dart';
import 'lesson_page.dart';

/// Opens a lesson from anywhere, downloading it first when needed.
Future<void> openLesson(BuildContext context, AppState state, Lesson lesson, {bool replace = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  void say(Object message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$message')));
  if (!lesson.offline) {
    await launchUrl(Uri.parse(state.server).resolve(lesson.websiteUrl), mode: LaunchMode.externalApplication);
    return;
  }
  try {
    if (!lesson.isDownloaded) {
      if (state.downloading.contains(lesson.id)) return;
      say('Đang tải ${lesson.name}');
      await state.download(lesson.id);
      messenger.hideCurrentSnackBar();
    }
    state.checkNotExpired();
  } on Object catch (error) {
    say(error);
    return;
  }
  await state.rememberCourse(lesson.courseId);
  final route = MaterialPageRoute<void>(builder: (_) => LessonPage(state, lesson.id, lesson.courseId));
  if (!navigator.mounted) return;
  if (replace) {
    await navigator.pushReplacement(route);
  } else {
    await navigator.push(route);
  }
}
