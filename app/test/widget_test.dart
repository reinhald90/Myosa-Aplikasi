import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/main.dart';

void main() {
  testWidgets('MyosaApp bisa dibangun tanpa error', (WidgetTester tester) async {
    await tester.pumpWidget(const MyosaApp());
    expect(find.byType(MyosaApp), findsOneWidget);
  });
}
