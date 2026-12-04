import 'package:flutter_test/flutter_test.dart';

import 'package:bluetooth_messaging/main.dart';

void main() {
  testWidgets('dashboard lists every option', (WidgetTester tester) async {
    await tester.pumpWidget(const MeshApp());
    await tester.pumpAndSettle();

    expect(find.text('One-to-One Message'), findsOneWidget);
    expect(find.text('One-to-Many'), findsOneWidget);
    expect(find.text('Group Message'), findsOneWidget);
    expect(find.text('Mesh Network'), findsOneWidget);
    expect(find.textContaining('Under construction'), findsNWidgets(3));
  });

  testWidgets('only one-to-one opens', (WidgetTester tester) async {
    await tester.pumpWidget(const MeshApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Group Message'));
    await tester.pumpAndSettle();
    expect(find.text('Group Message is under construction'), findsOneWidget);

    await tester.tap(find.text('One-to-One Message'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your name: User-'), findsOneWidget);
  });

  testWidgets('connect button opens the nearby devices popup',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MeshApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-to-One Message'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect (0)'));
    await tester.pumpAndSettle();

    expect(find.text('Nearby devices (0)'), findsOneWidget);
  });
}
