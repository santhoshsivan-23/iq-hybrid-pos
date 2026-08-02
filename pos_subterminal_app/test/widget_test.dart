import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_subterminal_app/main.dart';
import 'package:pos_subterminal_app/models/models.dart';
import 'package:pos_subterminal_app/screens/login_screen.dart';
import 'package:pos_subterminal_app/screens/terminal_selection_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('starts at login when there is no session',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MobilePosApp(initialRoute: '/login'));
    await tester.pump();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    // There is deliberately no registration path in the mobile app.
    expect(find.textContaining('Create Account'), findsNothing);
  });

  testWidgets('a signed-in session with no terminal lands on the picker',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MobilePosApp(initialRoute: '/terminal'));
    await tester.pump();

    expect(find.byType(TerminalSelectionScreen), findsOneWidget);
    expect(find.text('Select Terminal'), findsOneWidget);
  });

  group('CartItem', () {
    const product = ProductModel(id: 7, name: 'Masala Dosa', price: 120);

    test('line total multiplies price by quantity', () {
      final item = CartItem(product: product, quantity: 3);
      expect(item.lineTotal, 360);
    });

    test('order payload carries the fields the API expects', () {
      final payload = CartItem(product: product, quantity: 2).toOrderItem();
      expect(payload['product_id'], 7);
      expect(payload['product_name'], 'Masala Dosa');
      expect(payload['quantity'], 2);
      expect(payload['price'], 120);
    });
  });

  group('TerminalModel', () {
    test('reads the API shape and classifies the type', () {
      final terminal = TerminalModel.fromJson(const {
        'id': 3,
        'business_id': '101',
        'terminal_name': 'Waiter Tablet A',
        'terminal_code': 'MOB-01',
        'terminal_type': 'Sub',
        'status': 'Active',
      });

      expect(terminal.terminalName, 'Waiter Tablet A');
      expect(terminal.isSub, isTrue);
      expect(terminal.isPrimary, isFalse);
    });

    test('survives a round trip through storage', () {
      const original = TerminalModel(
        id: 9,
        businessId: '101',
        terminalName: 'Bar Station',
        terminalCode: 'POS-02',
        terminalType: 'Sub',
        status: 'Active',
      );

      final restored = TerminalModel.fromJsonString(original.toJsonString());
      expect(restored.id, original.id);
      expect(restored.terminalName, original.terminalName);
      expect(restored.isSub, isTrue);
    });
  });

  group('ProductModel', () {
    test('turns a server-relative image path into an absolute URL', () {
      final product = ProductModel.fromJson(const {
        'id': 1,
        'name': 'Filter Coffee',
        'price': '45.00',
        'image_url': '/uploads/coffee.jpg',
      });

      expect(product.price, 45.0);
      expect(product.absoluteImageUrl, endsWith('/uploads/coffee.jpg'));
      expect(product.absoluteImageUrl, startsWith('http'));
    });

    test('leaves an already-absolute URL alone', () {
      final product = ProductModel.fromJson(const {
        'id': 2,
        'name': 'Tea',
        'price': 20,
        'image_url': 'https://cdn.example.com/tea.png',
      });

      expect(product.absoluteImageUrl, 'https://cdn.example.com/tea.png');
    });

    test('has no image URL when the product has no image', () {
      final product =
          ProductModel.fromJson(const {'id': 3, 'name': 'Water', 'price': 10});
      expect(product.absoluteImageUrl, isNull);
    });
  });
}
