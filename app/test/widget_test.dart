import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';

void main() {
  testWidgets('Orbit library shows seeded demo file', (tester) async {
    await tester.pumpWidget(const OrbitApp());
    expect(find.text('Orbit library'), findsOneWidget);
    expect(find.text('demo.txt'), findsOneWidget);
  });
}
