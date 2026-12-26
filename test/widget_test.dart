import 'package:flutter_test/flutter_test.dart';

import 'package:my_mobile_app/main.dart';

void main() {
  testWidgets('UgandaPrisonsApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const UgandaPrisonsApp());
    expect(find.byType(UgandaPrisonsApp), findsOneWidget);
  });
}