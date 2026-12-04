import 'package:flutter_test/flutter_test.dart';

import 'package:bluetooth_messaging/main.dart';

void main() {
  testWidgets('shows the chat screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MeshApp());

    expect(find.text('Off-Grid Mesh'), findsOneWidget);
    expect(find.text('Broadcast a message...'), findsOneWidget);
  });
}
