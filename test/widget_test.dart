import 'package:flutter_test/flutter_test.dart';
import 'package:studyflow/main.dart';

void main() {
  testWidgets('StudyFlow opens the home screen', (tester) async {
    await tester.pumpWidget(const StudyFlowApp());
    await tester.pumpAndSettle();

    expect(find.text('StudyFlow'), findsOneWidget);
    expect(find.text('Чаты:'), findsOneWidget);
  });
}
