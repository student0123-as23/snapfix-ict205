import 'package:flutter_test/flutter_test.dart';
import 'package:snapfixapp/main.dart';

void main() {
  testWidgets('SnapFixApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SnapFixApp(firebaseReady: false));
    expect(find.byType(SnapFixApp), findsOneWidget);
  });
}
