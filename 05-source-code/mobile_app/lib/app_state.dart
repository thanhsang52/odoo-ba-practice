import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'api.dart';
import 'models.dart';
import 'store.dart';

/// Small secret storage, replaced by a map in tests.
abstract class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class LessonExpired implements Exception {
  @override
  String toString() =>
      'Đã hơn ${AppState.offlineDays} ngày ứng dụng chưa kết nối với website. Hãy bật internet rồi đồng bộ để học tiếp.';
}

class AppState extends ChangeNotifier {
  AppState(this.vault, this.root, {this.dbFactory, http.Client? client, DateTime Function()? clock})
      : _client = client,
        _now = clock ?? DateTime.now;

  static const offlineDays = 30;
  static const _batch = 100;

  final Vault vault;

  /// Private folder of the app: databases and downloaded lessons.
  final Directory root;
  final DatabaseFactory? dbFactory;
  final http.Client? _client;
  final DateTime Function() _now;

  String server = '';
  String userName = '';
  bool ready = false;
  bool syncing = false;
  bool needsLogin = false;
  int pending = 0;
  DateTime? lastContact;
  List<Course> courses = [];

  /// Lesson offered on the first page, from the course opened last.
  Lesson? resume;
  final downloading = <int>{};

  /// Called when a result waits to be sent; the app sends it at once if it can.
  void Function()? onResultWaiting;
  Api? _api;
  Store? _store;
  late Directory _files;

  bool get signedIn => _store != null;

  Future<void> start() async {
    server = await vault.read('server') ?? '';
    final token = await vault.read('token');
    final userId = await vault.read('user_id');
    userName = await vault.read('user_name') ?? '';
    if (server.isNotEmpty && token != null && userId != null) {
      await _open(token, userId);
    }
    ready = true;
    notifyListeners();
  }

  Future<void> _open(String token, String userId) async {
    final key = sha256.convert(utf8.encode('$server|$userId')).toString().substring(0, 16);
    final folder = Directory(p.join(root.path, key));
    await folder.create(recursive: true);
    _files = Directory(p.join(folder.path, 'lessons'));
    _store = await Store.open(p.join(folder.path, 'data.db'), factory: dbFactory);
    _api = Api(server, token: token, client: _client);
    final contact = await _store!.meta('last_contact');
    lastContact = contact == null ? null : DateTime.parse(contact);
    await _reload();
  }

  Future<void> _reload() async {
    pending = await _store!.pendingCount();
    courses = await _store!.courses();
    final last = int.tryParse(await _store!.meta('last_course') ?? '');
    final order = [...courses.where((course) => course.id == last), ...courses.where((course) => course.id != last)];
    resume = null;
    for (final course in order) {
      resume = await _store!.nextLesson(course.id);
      if (resume != null) break;
    }
    notifyListeners();
  }

  Future<void> _touch() async {
    lastContact = _now();
    await _store!.setMeta('last_contact', lastContact!.toIso8601String());
  }

  Future<String> _deviceId() async {
    var id = await vault.read('device_id');
    if (id == null) {
      id = _newId();
      await vault.write('device_id', id);
    }
    return id;
  }

  static String _newId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  // SESSION

  Future<void> signIn(String address, String login, String password) async {
    final newServer = normalizeServer(address);
    final api = Api(newServer, client: _client);
    await api.checkServer();
    final Map<String, dynamic> result;
    try {
      result = await api.post(
          '/login', {'login': login.trim(), 'password': password, 'device_id': await _deviceId()});
    } on ApiException catch (error) {
      if (error.status == 403) throw ApiException(403, 'Sai tên đăng nhập hoặc mật khẩu.');
      rethrow;
    }
    final user = result['user'] as Map<String, dynamic>;
    server = newServer;
    userName = user['name'] as String;
    await vault.write('server', server);
    await vault.write('token', result['token'] as String);
    await vault.write('user_id', '${user['id']}');
    await vault.write('user_name', userName);
    needsLogin = false;
    await _store?.close();
    await _open(result['token'] as String, '${user['id']}');
    await _touch();
    await sync();
  }

  /// Downloaded lessons and results not sent yet stay on the phone for the next sign-in.
  Future<void> signOut() async {
    try {
      await _api?.post('/logout', {'device_id': await _deviceId()});
    } on Object {
      // offline or token already expired: the token dies on its own on the website
    }
    await vault.write('token', null);
    await _store?.close();
    _store = null;
    _api = null;
    courses = [];
    resume = null;
    pending = 0;
    lastContact = null;
    needsLogin = false;
    notifyListeners();
  }

  Future<T> _online<T>(Future<T> Function(Api api) call) async {
    try {
      final result = await call(_api!);
      await _touch();
      return result;
    } on ApiException catch (error) {
      if (error.status == 401) {
        needsLogin = true;
        notifyListeners();
        throw ApiException(401, 'Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại; kết quả chưa gửi vẫn được giữ.');
      }
      rethrow;
    }
  }

  // SYNC

  /// Sends the results kept on the phone, then reads the courses again.
  Future<SyncReport?> sync() async {
    if (syncing || !signedIn) return null;
    syncing = true;
    notifyListeners();
    var finished = false;
    try {
      var sent = 0;
      final refused = <String>{};
      while (true) {
        final events = await _store!.pendingEvents(_batch);
        if (events.isEmpty) break;
        final answer = await _online((api) => api.post('/sync', {'events': events}));
        final results = answer['results'] as List;
        if (results.length != events.length) throw ApiException(0, 'Website trả lời thiếu kết quả đồng bộ.');
        refused.addAll(await _store!.applyResults(results));
        sent += events.length;
      }
      final answer = await _online((api) => api.post('/courses'));
      await _deleteFiles(await _store!.saveCourses(answer['courses'] as List));
      for (final course in await _store!.courses()) {
        await _refreshCourse(course.id);
      }
      finished = true;
      return SyncReport(sent, refused.toList());
    } finally {
      syncing = false;
      if (signedIn) await _reload();
      // saved while this sync was already past the sending; not after a failure, which would loop
      if (finished && pending > 0) onResultWaiting?.call();
    }
  }

  Future<void> _refreshCourse(int courseId) async {
    final outline = await _online((api) => api.post('/courses/$courseId'));
    await _deleteFiles(await _store!.saveLessons(courseId, outline['lessons'] as List));
  }

  // LESSONS

  Future<List<Lesson>> lessons(int courseId) => _store!.lessons(courseId);
  Future<Lesson?> lesson(int id) => _store!.lesson(id);
  Future<Lesson?> nextLesson(int courseId, {int? after}) => _store!.nextLesson(courseId, after: after);

  Future<void> rememberCourse(int courseId) async {
    await _store!.setMeta('last_course', '$courseId');
    await _reload();
  }

  /// Gives the page the current style: lessons downloaded by an older version get it too.
  Future<File> preparePage(int id, String accent) async {
    final file = lessonFile(id);
    final page = await file.readAsString();
    final styled = pageHead(accent) + page.substring(page.indexOf('</head>') + '</head>'.length);
    if (styled != page) await file.writeAsString(styled, flush: true);
    return file;
  }

  Directory _lessonFolder(int id) => Directory(p.join(_files.path, '$id'));
  File lessonFile(int id) => File(p.join(_lessonFolder(id).path, 'index.html'));

  Future<void> _deleteFiles(List<int> lessonIds) async {
    for (final id in lessonIds) {
      final folder = _lessonFolder(id);
      if (await folder.exists()) await folder.delete(recursive: true);
    }
  }

  Future<void> removeDownload(int id) async {
    await _store!.setDownloaded(id, null, null);
    await _deleteFiles([id]);
    await _reload();
  }

  /// Downloads in a side folder first: a lost connection never breaks the copy already there.
  Future<void> download(int id) async {
    if (!downloading.add(id)) return;
    notifyListeners();
    try {
      await _download(id);
    } finally {
      downloading.remove(id);
      await _reload();
    }
  }

  Future<void> _download(int id) async {
    final data = await _online((api) => api.post('/lessons/$id'));
    final temporary = Directory('${_lessonFolder(id).path}.new');
    if (await temporary.exists()) await temporary.delete(recursive: true);
    await temporary.create(recursive: true);
    final local = <String, String>{};
    for (final (index, asset) in (data['assets'] as List).indexed) {
      final name = await _saveFile(temporary, 'file$index', asset['url'] as String);
      local[asset['src'] as String] = name;
    }
    var body = data['html'] as String;
    if (data['file_url'] is String) {
      final name = await _saveFile(temporary, 'main', data['file_url'] as String);
      body = '<img src="$name"/>$body';
    }
    await File(p.join(temporary.path, 'index.html')).writeAsString(buildPage(body, local, server), flush: true);
    await _deleteFiles([id]);
    await temporary.rename(_lessonFolder(id).path);
    await _store!.setDownloaded(id, data['revision'] as String, jsonEncode(data['questions']));
  }

  Future<String> _saveFile(Directory folder, String name, String url) async {
    final response = await _api!.download(url);
    final type = (response.headers['content-type'] ?? '').split(';').first.trim();
    final fullName = '$name${_extensions[type] ?? ''}';
    await File(p.join(folder.path, fullName)).writeAsBytes(response.bodyBytes, flush: true);
    return fullName;
  }

  static const _extensions = {
    'audio/mpeg': '.mp3', 'audio/mp3': '.mp3', 'audio/ogg': '.ogg', 'audio/wav': '.wav', 'audio/x-wav': '.wav',
    'audio/mp4': '.m4a', 'video/mp4': '.mp4', 'video/webm': '.webm', 'image/jpeg': '.jpg', 'image/png': '.png',
    'image/webp': '.webp', 'image/gif': '.gif', 'image/svg+xml': '.svg',
  };

  void checkNotExpired() {
    if (lastContact == null || _now().difference(lastContact!).inDays >= offlineDays) throw LessonExpired();
  }

  // LEARNING

  Future<void> complete(Lesson lesson) async {
    await _store!.addEvent(_newId(), lesson.id, 'completed', [], completes: true);
    await _reload();
    onResultWaiting?.call();
  }

  /// Marks the quiz on the phone and queues it; true when every answer is right.
  Future<bool> submitQuiz(Lesson lesson, Map<int, int> chosen) async {
    final passed = lesson.questions.every(
        (question) => question.answers.any((answer) => answer.isCorrect && answer.id == chosen[question.id]));
    await _store!.addEvent(
        _newId(), lesson.id, 'quiz', [for (final question in lesson.questions) chosen[question.id]!],
        completes: passed);
    await _reload();
    onResultWaiting?.call();
    return passed;
  }
}

/// Page shown for a lesson: local files for the media, full addresses for the links.
String buildPage(String body, Map<String, String> localFiles, String server) {
  localFiles.forEach((src, name) {
    final escaped = src.replaceAll('&', '&amp;');
    for (final value in {src, escaped}) {
      body = body.replaceAll('src="$value"', 'src="$name"');
    }
  });
  body = body.replaceAll(RegExp(r'href="/(?!/)'), 'href="$server/');
  return '${pageHead('#3d4fd1')}<body>$body</body></html>';
}

String pageHead(String accent) => '''<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
:root{--a:$accent}
body{font-family:sans-serif;font-size:17px;line-height:1.65;margin:0;padding:8px 20px 28px;color:#17233c;overflow-wrap:break-word}
h1,h2,h3,h4{line-height:1.3;margin:1.5em 0 .5em}
h1,body>*:first-child h2,body>h2:first-child{font-size:1.55em}
h1:first-child,h2:first-child{margin-top:.2em}section{padding:0!important}
h2{font-size:1.35em}
h3,h4{font-size:1.12em;color:var(--a)}
img,video{max-width:100%;height:auto;border-radius:14px}
figure{margin:20px 0}figcaption{font-size:.88em;color:#56617a;text-align:center;margin-top:8px}
audio{width:100%;margin:4px 0}
table{display:block;overflow-x:auto;border-collapse:separate;border-spacing:0;width:auto!important;margin:18px 0;font-size:.94em}
td,th{border:0!important;border-bottom:1px solid #e1e6f0!important;padding:10px 12px;vertical-align:top;text-align:left}
tr:first-child th,thead td,thead th{background:#f3f5fa}
th{font-weight:700}
blockquote,.alert{margin:18px 0;padding:14px 16px;background:#f3f5fa;border:0;border-radius:14px}
ul,ol{padding-left:1.3em}li{margin:.35em 0}li::marker{color:var(--a)}
hr{border:0;border-top:1px solid #e1e6f0;margin:28px 0}
a{color:var(--a)}
.row{display:block}
.btn{display:inline-block;padding:13px 20px;border-radius:14px;background:var(--a)!important;border:0!important;color:#fff!important;font-weight:600;text-decoration:none}
</style></head>''';
