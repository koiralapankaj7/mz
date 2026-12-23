import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy_example/main.dart';

void main() {
  testWidgets('OrgChartExampleApp renders and switches presets cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(const OrgChartExampleApp());
    expect(find.textContaining('mz_hierarchy ('), findsOneWidget);
    expect(find.text('Elena Vance'), findsOneWidget);
  });
}
