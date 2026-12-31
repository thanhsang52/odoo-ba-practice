import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../theme.dart';

class LoginPage extends StatefulWidget {
  const LoginPage(this.state, {super.key});
  final AppState state;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final _server = TextEditingController(text: widget.state.server);
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await widget.state.signIn(_server.text, _login.text, _password.text);
      if (navigator.canPop()) navigator.pop();
    } on FormatException catch (error) {
      _error = error.message;
    } on Object catch (error) {
      _error = '$error';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: Navigator.of(context).canPop() ? AppBar() : null,
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          const AccentPanel(
            color: Color(0xFF3D4FD1),
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 72, 24, 26),
              child: Text('Tải bài về,\nhọc ở bất cứ đâu',
                  style: TextStyle(color: Colors.white, fontSize: 29, height: 1.25, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 24),
          TextField(
            key: const Key('server'),
            controller: _server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Địa chỉ website', hintText: 'vi-du.vn'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('login'),
            controller: _login,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Email hoặc tên đăng nhập'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('password'),
            controller: _password,
            obscureText: true,
            onSubmitted: (_) => _busy ? null : _submit(),
            decoration: const InputDecoration(labelText: 'Mật khẩu'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Đang đăng nhập...' : 'Đăng nhập')),
        ])),
      );
}
