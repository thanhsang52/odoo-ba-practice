import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

/// The quiz, one question at a time. The whole set of answers is one attempt, as on the website.
/// Pops with true when the learner wants the next lesson.
class QuizPage extends StatefulWidget {
  const QuizPage(this.state, this.lesson, {super.key, this.hasNext = false});
  final AppState state;
  final Lesson lesson;
  final bool hasNext;
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  final _chosen = <int, int>{};

  /// Questions of this round: all of them, then only the wrong ones.
  late List<Question> _round = widget.lesson.questions;
  int _index = 0;
  bool _checked = false;
  bool _finished = false;
  bool _saving = false;

  Question get _question => _round[_index];

  bool _isRight(Question question) =>
      question.answers.any((answer) => answer.isCorrect && answer.id == _chosen[question.id]);

  List<Question> get _wrong => widget.lesson.questions.where((question) => !_isRight(question)).toList();

  void _check() {
    if (_isRight(_question)) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.heavyImpact();
    }
    setState(() => _checked = true);
  }

  Future<void> _continue() async {
    if (_index < _round.length - 1) {
      setState(() {
        _index++;
        _checked = false;
      });
      return;
    }
    setState(() => _saving = true);
    // a lesson already done is practice only: nothing more to send
    if (!widget.lesson.completed) await widget.state.submitQuiz(widget.lesson, _chosen);
    if (mounted) {
      setState(() {
        _saving = false;
        _finished = true;
      });
    }
  }

  void _retry() => setState(() {
        _round = _wrong;
        for (final question in _round) {
          _chosen.remove(question.id);
        }
        _index = 0;
        _checked = false;
        _finished = false;
      });

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dừng làm bài?'),
        content: const Text('Các câu vừa trả lời sẽ không được lưu.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Làm tiếp')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Dừng')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  Widget _answer(BuildContext context, int position, Answer answer) {
    final accent = Theme.of(context).colorScheme.primary;
    final chosen = _chosen[_question.id] == answer.id;
    final color = !chosen
        ? track
        : _checked
            ? (answer.isCorrect ? success : danger)
            : accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: chosen,
        child: Material(
          color: chosen ? Color.alphaBlend(color.withValues(alpha: 0.09), Colors.white) : Colors.white,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18), side: BorderSide(color: color, width: chosen ? 2.5 : 1.5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _checked
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    setState(() => _chosen[_question.id] = answer.id);
                  },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: chosen ? color : ground, borderRadius: BorderRadius.circular(10)),
                  child: _checked && chosen
                      ? Icon(answer.isCorrect ? Icons.check_rounded : Icons.close_rounded,
                          size: 22, color: Colors.white)
                      : ExcludeSemantics(
                          child: Text(String.fromCharCode(65 + position),
                              style: TextStyle(
                                  fontWeight: FontWeight.w700, color: chosen ? Colors.white : muted))),
                ),
                const SizedBox(width: 14),
                Expanded(child: Text(answer.text, style: Theme.of(context).textTheme.bodyLarge)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _feedback(BuildContext context) {
    final right = _isRight(_question);
    final color = right ? success : danger;
    final comment = _question.answers.firstWhere((answer) => answer.id == _chosen[_question.id]).comment;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(right ? 'Chính xác!' : 'Chưa đúng',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: color)),
          if (comment.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.25),
              child: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(comment, style: Theme.of(context).textTheme.bodyLarge)),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _asking(BuildContext context) {
    final right = _checked && _isRight(_question);
    final last = _index == _round.length - 1;
    final done = _index + (_checked ? 1 : 0);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: done / _round.length),
                  duration:
                      MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 350),
                  builder: (context, value, _) =>
                      LinearProgressIndicator(value: value, minHeight: 12, backgroundColor: track),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Text('${_index + 1}/${_round.length}'),
          ]),
        ),
      ),
      body: ListView(
        key: ValueKey(_question.id),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        children: [
          Text(_question.text, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 24),
          for (final (position, answer) in _question.answers.indexed) _answer(context, position, answer),
        ],
      ),
      bottomNavigationBar: ColoredBox(
        color: !_checked
            ? ground
            : Color.alphaBlend((right ? success : danger).withValues(alpha: 0.12), Colors.white),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_checked) _feedback(context),
              _checked
                  ? FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: right ? success : danger),
                      onPressed: _saving ? null : _continue,
                      child: Text(last ? 'Xem kết quả' : 'Câu tiếp theo'))
                  : FilledButton(
                      onPressed: _chosen.containsKey(_question.id) ? _check : null, child: const Text('Kiểm tra')),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _result(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final total = widget.lesson.questions.length;
    final right = total - _wrong.length;
    final passed = right == total;
    final color = passed ? success : Theme.of(context).colorScheme.primary;
    final message = widget.lesson.completed
        ? 'Bài này đã học từ trước nên không gửi thêm kết quả.'
        : passed
            ? 'Bài đã học xong. Kết quả đã lưu trên máy và sẽ gửi lên website khi có internet.'
            : 'Còn ${total - right} câu chưa đúng. Cần đúng hết để hoàn thành bài.';
    return Scaffold(
      body: Stack(children: [
        if (passed && !MediaQuery.disableAnimationsOf(context)) const Positioned.fill(child: _Confetti()),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(children: [
                Ring(right / total,
                    size: 176,
                    color: color,
                    child: Text('$right/$total',
                        style: TextStyle(fontSize: 42, fontWeight: FontWeight.w700, color: color))),
                const SizedBox(height: 32),
                Text(passed ? 'Đúng hết rồi!' : right * 3 >= total * 2 ? 'Gần xong rồi' : 'Cố thêm chút nữa', style: text.headlineMedium),
                const SizedBox(height: 10),
                Text(message, textAlign: TextAlign.center, style: text.bodyLarge),
              ]),
            ),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!passed)
              FilledButton(onPressed: _retry, child: const Text('Làm lại câu sai'))
            else if (widget.hasNext)
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Bài tiếp theo')),
            const SizedBox(height: 4),
            TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Quay lại bài học')),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: buildTheme(accentOf(widget.lesson.courseId)),
        child: PopScope(
          canPop: _finished || _chosen.isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: Builder(builder: (context) => _finished ? _result(context) : _asking(context)),
        ),
      );
}

class _Confetti extends StatefulWidget {
  const _Confetti();
  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: CustomPaint(painter: _ConfettiPainter(_controller)));
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.time) : super(repaint: time);
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    if (time.isCompleted) return;
    final random = Random(7);
    for (var i = 0; i < 70; i++) {
      final x = random.nextDouble() * size.width + sin(time.value * 6 + i) * 14;
      final speed = 0.8 + random.nextDouble() * 0.7;
      final y = (time.value * speed * 1.3 - random.nextDouble() * 0.35) * size.height;
      final paint = Paint()
        ..color = accentOf(i).withValues(alpha: (1 - time.value).clamp(0, 1).toDouble());
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(time.value * 9 + i)
        ..drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -3, 11, 6), const Radius.circular(2)), paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
