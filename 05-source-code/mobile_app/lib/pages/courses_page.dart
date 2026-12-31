import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'course_page.dart';
import 'login_page.dart';
import 'open_lesson.dart';

String redoMessage(List<String> names) =>
    'Website không nhận kết quả của: ${names.join(', ')}. Bài có thể đã thay đổi. Hãy tải lại và làm lại.';

Future<void> runSync(BuildContext context, AppState state) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final report = await state.sync();
    if (report == null) return;
    messenger.showSnackBar(SnackBar(
        content: Text(report.toRedo.isNotEmpty
            ? redoMessage(report.toRedo)
            : report.sent > 0
                ? 'Đã gửi ${report.sent} kết quả lên website.'
                : 'Đã cập nhật.')));
  } on Object catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('$error')));
  }
}

class CoursesPage extends StatelessWidget {
  const CoursesPage(this.state, {super.key});
  final AppState state;

  Future<void> _leave(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Đăng xuất hoặc đổi website?'),
        content: Text(state.pending > 0
            ? 'Còn ${state.pending} kết quả chưa gửi lên website. Kết quả vẫn nằm trên máy và chỉ được gửi '
                'khi bạn đăng nhập lại đúng tài khoản này. Nên đồng bộ trước.'
            : 'Bài đã tải vẫn được giữ trên máy cho lần đăng nhập sau.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Ở lại')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Đăng xuất')),
        ],
      ),
    );
    if (confirmed == true) await state.signOut();
  }

  String _when() {
    final last = state.lastContact;
    if (last == null) return 'Chưa đồng bộ lần nào';
    final now = DateTime.now();
    final day = last.year == now.year && last.month == now.month && last.day == now.day
        ? 'hôm nay'
        : 'ngày ${last.day}/${last.month}';
    return 'Kết nối gần nhất ${last.hour}:${last.minute.toString().padLeft(2, '0')} $day';
  }

  Widget _syncBar(BuildContext context) {
    final waiting = state.pending > 0;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: state.syncing ? null : () => runSync(context, state),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Icon(waiting ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                color: waiting ? danger : success),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(waiting ? '${state.pending} kết quả chưa gửi' : 'Đã gửi hết kết quả',
                    style: Theme.of(context).textTheme.titleMedium),
                Text(_when(), style: Theme.of(context).textTheme.bodyMedium),
              ]),
            ),
            if (state.syncing)
              const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            else
              const Icon(Icons.sync, semanticLabel: 'Đồng bộ', color: muted),
          ]),
        ),
      ),
    );
  }

  Widget _resume(BuildContext context, Course course, Lesson lesson) {
    final color = accentOf(course.id);
    return AccentPanel(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(course.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Text(lesson.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 25, height: 1.25, fontWeight: FontWeight.w700)),
          const SizedBox(height: 22),
          Row(children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: color),
              onPressed: () => openLesson(context, state, lesson),
              icon: const Icon(Icons.play_arrow_rounded, size: 26),
              label: const Text('Học tiếp'),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(lesson.isDownloaded ? 'Đã có trên máy' : 'Cần internet để tải',
                  style: const TextStyle(color: Colors.white, fontSize: 14)),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _course(BuildContext context, Course course) {
    final color = accentOf(course.id);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CoursePage(state, course.id))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Ring(course.completion / 100,
                  color: color,
                  child: Text('${course.completion}%',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(course.name, style: text.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                      '${course.done}/${course.total} bài đã học'
                      '${course.downloaded > 0 ? ', ${course.downloaded} bài trên máy' : ''}',
                      style: text.bodyMedium),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          final resume = state.resume;
          final course = state.courses.where((course) => course.id == resume?.courseId).firstOrNull;
          return Scaffold(
            body: SafeArea(
              child: RefreshIndicator(
                onRefresh: () => runSync(context, state),
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
                  Row(children: [
                    Expanded(child: Text('Chào ${state.userName}', style: text.headlineMedium)),
                    IconButton(
                        tooltip: 'Đăng xuất hoặc đổi website',
                        onPressed: state.syncing ? null : () => _leave(context),
                        icon: const Icon(Icons.logout)),
                  ]),
                  const SizedBox(height: 16),
                  if (state.needsLogin) ...[
                    FilledButton(
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LoginPage(state))),
                      child: const Text('Phiên đã hết hạn, đăng nhập lại'),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (resume != null && course != null) ...[_resume(context, course, resume), const SizedBox(height: 16)],
                  _syncBar(context),
                  const SizedBox(height: 28),
                  Text('Khóa học của tôi', style: text.titleLarge),
                  const SizedBox(height: 12),
                  if (state.courses.isEmpty && !state.syncing)
                    Text('Chưa có khóa học nào. Hãy ghi danh trên website rồi đồng bộ.', style: text.bodyLarge),
                  for (final course in state.courses) _course(context, course),
                  const SizedBox(height: 12),
                  Text(state.server, textAlign: TextAlign.center, style: text.bodyMedium),
                ]),
              ),
            ),
          );
        },
      );
}
