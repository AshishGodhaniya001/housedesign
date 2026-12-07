import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:royalnest_planner/screens/result_screen.dart';
import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  testWidgets('theme rebuild on the editor screen does not duplicate GlobalKey', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController(ThemeMode.dark);

    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeController>.value(
        value: controller,
        child: Consumer<ThemeController>(
          builder: (context, theme, _) => MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
            ),
            darkTheme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.blue,
                brightness: Brightness.dark,
              ),
            ),
            themeMode: theme.mode,
            routes: {
              '/result': (_) => const ResultScreen(),
            },
            home: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.pushNamed(context, '/result',
                      arguments: {
                        'floors': 1,
                        'rooms': [
                          {
                            'name': 'Living',
                            'type': 'living',
                            'x': 20,
                            'y': 20,
                            'width': 16,
                            'height': 12,
                            'floor': 0,
                          },
                        ],
                        'structures': [
                          {
                            'type': 'door',
                            'x': 50,
                            'y': 50,
                            'width': 12,
                            'height': 4,
                            'rotation': 0.0,
                            'floor': 0,
                          },
                        ],
                      }),
                  child: const Text('Open Editor'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Editor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ResultScreen), findsOneWidget);

    controller.setMode(ThemeMode.light);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final error = tester.takeException();
    expect(error, isNull, reason: 'Unexpected exception after theme rebuild');
  });
}
