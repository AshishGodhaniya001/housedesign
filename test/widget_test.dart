import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:royalnest_planner/main.dart';
import 'package:royalnest_planner/screens/input_screen.dart';
import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  testWidgets('shows startup screen then opens planner', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MyApp(themeController: ThemeController(ThemeMode.system)),
    );

    expect(find.text('RoyalNest Planner'), findsOneWidget);
    expect(find.byType(InputScreen), findsNothing);

    await tester.pump(const Duration(milliseconds: 3400));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(InputScreen), findsOneWidget);
  });
}
