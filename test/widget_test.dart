import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tracktify/app/router.dart';
import 'package:tracktify/main.dart';

void main() {
  testWidgets('Tracktify app dapat dijalankan', (WidgetTester tester) async {
    final testRouter = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: Center(child: Text('Test route')),
          ),
        ),
      ],
    );

    addTearDown(testRouter.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => testRouter),
        ],
        child: const TracktifyApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(TracktifyApp), findsOneWidget);
    expect(find.text('Test route'), findsOneWidget);
  });
}