import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app_state.dart';
import 'pages/courses_page.dart';
import 'pages/login_page.dart';
import 'theme.dart';

class SecureVault implements Vault {
  final _storage = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String? value) => _storage.write(key: key, value: value);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(SecureVault(), await getApplicationSupportDirectory());
  runApp(LearningApp(state));
}

class LearningApp extends StatefulWidget {
  const LearningApp(this.state, {super.key, this.watchNetwork = true});
  final AppState state;
  final bool watchNetwork;
  @override
  State<LearningApp> createState() => _LearningAppState();
}

class _LearningAppState extends State<LearningApp> with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? _network;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.onResultWaiting = _syncQuietly;
    // network events can come before the session is read, so sync once it is
    widget.state.start().then((_) => _syncQuietly());
    if (widget.watchNetwork) {
      _network = Connectivity().onConnectivityChanged.listen((result) {
        if (!result.contains(ConnectivityResult.none)) _syncQuietly();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncQuietly();
  }

  Future<void> _syncQuietly() async {
    try {
      final report = await widget.state.sync();
      if (report != null && report.toRedo.isNotEmpty) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(redoMessage(report.toRedo))));
      }
    } on Object {
      // the courses page shows what still waits; the next connection tries again
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.onResultWaiting = null;
    _network?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Học offline',
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) {
            if (!widget.state.ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
            return widget.state.signedIn ? CoursesPage(widget.state) : LoginPage(widget.state);
          },
        ),
      );
}
