import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_learning/app_state.dart';
import 'package:odoo_learning/main.dart';
import 'package:odoo_learning/models.dart';

import 'support.dart';

class _State extends AppState {
  _State() : super(MemoryVault(), Directory.systemTemp);
  final calls = <String>[];
  @override
  Future<void> start() async {
    await super.start();
    calls.add('started');
  }

  @override
  Future<SyncReport?> sync() async {
    calls.add('sync');
    return null;
  }
}

void main() {
  testWidgets('opening the app syncs once the session is read', (tester) async {
    final state = _State();
    await tester.pumpWidget(LearningApp(state, watchNetwork: false));
    await tester.pumpAndSettle();
    expect(state.calls, ['started', 'sync']);
    expect(find.text('Địa chỉ website'), findsOneWidget);
  });
}
