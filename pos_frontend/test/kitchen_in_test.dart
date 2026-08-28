import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/screens/kitchen_in_screen.dart';
import 'package:flutter_frontend/services/order_service.dart';

Map<String, dynamic> _dineInOrder({
  required int id,
  required String number,
}) {
  return {
    'id': id,
    'order_number': number,
    'order_type': 'DineIn',
    'order_status': 'KitchenIn',
    'floor_name': 'First Floor',
    'table_name': 'T-05',
    'table_id': 12,
    'grand_total': 450.0,
    'created_at': DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String(),
    'items': [
      {
        'product_id': 101,
        'product_name': 'Special Pizza\n> Extra Cheese\n> Olives',
        'quantity': 2,
        'price': 150.0,
      },
      {
        'product_id': 102,
        'product_name': 'Iced Tea\n• Less Sugar',
        'quantity': 3,
        'price': 50.0,
      },
    ],
  };
}

http.Response _json(Map<String, dynamic> body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Client _client() {
  return MockClient((request) async {
    final path = request.url.path;

    if (path.startsWith('/api/orders') && request.method == 'GET') {
      return _json({
        'success': true,
        'orders': [
          _dineInOrder(id: 601, number: 'ORD-600001'),
        ],
      });
    }

    if (path.startsWith('/api/orders') && request.method == 'PUT') {
      return http.Response('{"success":true,"message":"ok"}', 200);
    }

    return http.Response('{"success":false}', 404);
  });
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1500, 950);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: KitchenInScreen())),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OrderService.instance.client = _client();
  });

  group('Kitchen In Orders', () {
    testWidgets('shows main order details initially with items collapsed', (tester) async {
      await _pump(tester);

      // Main order information is visible
      expect(find.text('ORD-600001'), findsOneWidget);
      expect(find.text('Kitchen In Orders'), findsOneWidget); // top bar title
      expect(find.text('Kitchen In'), findsOneWidget); // card status badge
      expect(find.text('T-05'), findsNWidgets(2)); // header badge + floor/table chip
      expect(find.text('First Floor'), findsOneWidget);
      expect(find.text('12 min ago'), findsOneWidget);
      expect(find.text('₹450.00'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Complete Order'), findsOneWidget);

      // Items are hidden initially
      expect(find.text('Special Pizza'), findsNothing);
      expect(find.text('Iced Tea'), findsNothing);
    });

    testWidgets('expands and collapses item details smoothly when dropdown icon is clicked', (tester) async {
      await _pump(tester);

      // Tap dropdown arrow to expand
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();

      // Items, modifiers and prices are now visible
      expect(find.text('Special Pizza'), findsOneWidget);
      expect(find.text('> Extra Cheese'), findsOneWidget);
      expect(find.text('> Olives'), findsOneWidget);
      expect(find.text('Iced Tea'), findsOneWidget);
      expect(find.text('• Less Sugar'), findsOneWidget);
      expect(find.text('₹300.00'), findsOneWidget); // 150 x 2
      expect(find.text('₹150.00'), findsOneWidget); // 50 x 3

      // Tap dropdown arrow again to collapse
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();

      // Items are hidden again
      expect(find.text('Special Pizza'), findsNothing);
      expect(find.text('Iced Tea'), findsNothing);
    });
  });
}
