import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'open_lesson.dart';

class CoursePage extends StatefulWidget {
  const CoursePage(this.state, this.courseId, {super.key});
  final AppState state;
  final int courseId;
  @override
  State<CoursePage> createState() => _CoursePageState();
}

class _CoursePageState extends State<CoursePage> {
  List<Lesson>? _lessons;

  /// Section opened by the learner; the one of the next lesson until they choose.
  String? _openSection;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.state.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.state.signedIn) return;
    final lessons = await widget.state.lessons(widget.courseId);
    if (!mounted) return;
    setState(() {
      _lessons = lessons;
      _openSection ??= (_next ?? lessons.firstOrNull)?.section;
    });
  }

  Lesson? get _next => _lessons?.where((lesson) => lesson.offline && !lesson.completed).firstOrNull;

  Future<void> _download(Lesson lesson) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.state.download(lesson.id);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _remove(Lesson lesson) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa bài khỏi máy?'),
        content: Text('Muốn học lại "${lesson.name}" thì cần internet để tải về. Tiến độ không bị mất.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Giữ lại')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed == true) await widget.state.removeDownload(lesson.id);
  }

  Widget _action(Lesson lesson, Color color) {
    if (!lesson.offline) {
      return const SizedBox.square(
          dimension: 48, child: Icon(Icons.open_in_new, size: 20, color: muted, semanticLabel: 'Mở trên website'));
    }
    if (widget.state.downloading.contains(lesson.id)) {
      return SizedBox.square(
          dimension: 48,
          child: Padding(
              padding: const EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2.5, color: color)));
    }
    if (lesson.isDownloaded && !lesson.isOutdated) {
      return IconButton(
          tooltip: 'Đã tải, bấm để xóa khỏi máy',
          icon: Icon(Icons.offline_pin, color: color),
          onPressed: () => _remove(lesson));
    }
    return IconButton(
        tooltip: lesson.isOutdated ? 'Bài đã đổi, tải lại' : 'Tải về',
        icon: Icon(lesson.isOutdated ? Icons.update : Icons.download_outlined, color: muted),
        onPressed: () => _download(lesson));
  }

  String _details(Lesson lesson) => [
        if (!lesson.offline) 'Làm trên website',
        if (lesson.offline && lesson.isOutdated) 'Có bản mới',
        if (lesson.questionCount > 0) '${lesson.questionCount} câu trắc nghiệm',
      ].join(', ');

  Widget _lesson(Lesson lesson, int number, Color color) {
    final isNext = lesson.id == _next?.id;
    final details = _details(lesson);
    return InkWell(
      onTap: () => openLesson(context, widget.state, lesson),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: lesson.completed ? color : (isNext ? Colors.white : ground),
              border: isNext ? Border.all(color: color, width: 2.5) : null,
            ),
            child: lesson.completed
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 22, semanticLabel: 'Đã học')
                : Text('$number',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: isNext ? color : muted)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(lesson.name,
                  style: TextStyle(
                      fontSize: 15.5, height: 1.4, color: ink, fontWeight: isNext ? FontWeight.w700 : FontWeight.w500)),
              if (details.isNotEmpty) Text(details, style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
          _action(lesson, color),
        ]),
      ),
    );
  }

  Widget _section(String name, List<Lesson> lessons, Color color) {
    final done = lessons.where((lesson) => lesson.completed).length;
    final open = name.isEmpty || _openSection == name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          if (name.isNotEmpty)
            Semantics(
              expanded: open,
              child: InkWell(
                onTap: () => setState(() => _openSection = open ? '' : name),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium)),
                    const SizedBox(width: 12),
                    Text('$done/${lessons.length}',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600, color: done == lessons.length ? success : muted)),
                    const SizedBox(width: 6),
                    Icon(open ? Icons.expand_less : Icons.expand_more, color: muted),
                  ]),
                ),
              ),
            ),
          if (open) ...[
            for (final (index, lesson) in lessons.indexed) _lesson(lesson, index + 1, color),
            const SizedBox(height: 8),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = accentOf(widget.courseId);
    final course = widget.state.courses.where((course) => course.id == widget.courseId).firstOrNull;
    final lessons = _lessons;
    final sections = <String, List<Lesson>>{};
    for (final lesson in lessons ?? <Lesson>[]) {
      sections.putIfAbsent(lesson.section, () => []).add(lesson);
    }
    final next = _next;
    return Theme(
      data: buildTheme(color),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(),
          body: lessons == null || course == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
                  AccentPanel(
                    color: color,
                    motif: false,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(course.name,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 22, height: 1.3, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Text('${course.done}/${course.total} bài đã học',
                                style: const TextStyle(color: Colors.white, fontSize: 14)),
                          ]),
                        ),
                        const SizedBox(width: 16),
                        Ring(course.completion / 100,
                            size: 76,
                            color: Colors.white,
                            back: Colors.white.withValues(alpha: 0.28),
                            child: Text('${course.completion}%',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  for (final entry in sections.entries) _section(entry.key, entry.value, color),
                ]),
          bottomNavigationBar: next == null
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: FilledButton.icon(
                      onPressed: () => openLesson(context, widget.state, next),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text('Học tiếp: ${next.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
