import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tap_runner/driver.dart';
import 'package:tap_runner/flows_page.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync());
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const CupertinoApp(home: Text('Liste')));
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          CupertinoPageRoute<void>(
            builder: (_) => FlowEditor(Driver(''), documents: dir.path, file: null, text: '- scroll'),
          ),
        );
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(CupertinoNavigationBarBackButton));
    await tester.pumpAndSettle();
  }

  testWidgets('goes back without a question when nothing changed', (tester) async {
    await open(tester);
    await back(tester);
    expect(find.text('Liste'), findsOneWidget);
  });

  testWidgets('asks before it drops changes, and keeps a draft while the app is hidden', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(CupertinoTextField).last, '- back');
    await tester.pump();
    await back(tester);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(FlowEditor), findsOneWidget);

    final draft = File('${dir.path}/Entwurf.yaml');
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(draft.readAsStringSync(), '- back');
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }

    await back(tester);
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.text('Liste'), findsOneWidget);
    expect(draft.existsSync(), isFalse);
  });
}
