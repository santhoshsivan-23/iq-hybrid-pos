import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/models/dashboard_model.dart';
import 'package:flutter_frontend/models/product_model.dart';
import 'package:flutter_frontend/widgets/category_donut_chart.dart';

void main() {
  group('Issue 4: Category Sales Verification & Calculation Tests', () {
    test('ProductModel correctly associates category_id and category_name', () {
      final jsonWithIntId = {
        'id': 101,
        'name': 'Double Cheeseburger',
        'category_id': 5,
        'category_name': 'Burgers',
        'price': 15.99,
      };

      final prod1 = ProductModel.fromJson(jsonWithIntId);
      expect(prod1.categoryId, equals(5));
      expect(prod1.categoryName, equals('Burgers'));

      final jsonWithCamelCase = {
        'id': 102,
        'name': 'Iced Caramel Macchiato',
        'categoryId': 8,
        'categoryName': 'Beverages',
        'price': 6.50,
      };

      final prod2 = ProductModel.fromJson(jsonWithCamelCase);
      expect(prod2.categoryId, equals(8));
      expect(prod2.categoryName, equals('Beverages'));

      final serialized = prod1.toJson();
      expect(serialized['category_id'], equals(5));
      expect(serialized['category_name'], equals('Burgers'));
    });

    test('CategorySalesShare and CategorySalesData parse daily summary and API payload aliases', () {
      final rawSummaryPayload = {
        'date': '2026-10-22',
        'total_sales': 1000.0,
        'category_sales': {
          'Burgers': {
            'category_id': 5,
            'category_name': 'Burgers',
            'sales': 500.0,
            'orders': 25,
            'units_sold': 35,
          },
          'Beverages': {
            'category_id': 8,
            'category_name': 'Beverages',
            'sales_amount': 300.0,
            'orders_count': 15,
            'quantity': 20,
          },
          'Desserts': {
            'id': 12,
            'name': 'Desserts',
            'revenue': 200.0,
            'orders': 10,
            'units_sold': 12,
          },
        },
      };

      final catData = CategorySalesData.fromJson(rawSummaryPayload);
      expect(catData.categories.length, equals(3));
      expect(catData.totalSales, equals(1000.0));
      expect(catData.effectiveTotalSales, equals(1000.0));
      expect(catData.isEmpty, isFalse);

      final burgers = catData.categories.firstWhere((c) => c.categoryName == 'Burgers');
      expect(burgers.categoryId, equals(5));
      expect(burgers.salesAmount, equals(500.0));
      expect(burgers.ordersCount, equals(25));
      expect(burgers.unitsSold, equals(35));
      expect(burgers.percentage, equals(50.0));

      final beverages = catData.categories.firstWhere((c) => c.categoryName == 'Beverages');
      expect(beverages.categoryId, equals(8));
      expect(beverages.salesAmount, equals(300.0));
      expect(beverages.ordersCount, equals(15));
      expect(beverages.percentage, equals(30.0));

      final desserts = catData.categories.firstWhere((c) => c.categoryName == 'Desserts');
      expect(desserts.categoryId, equals(12));
      expect(desserts.salesAmount, equals(200.0));
      expect(desserts.ordersCount, equals(10));
      expect(desserts.percentage, equals(20.0));
    });

    test('CategorySalesData falls back to calculating total sales from category items when total_sales is zero', () {
      final unsummedPayload = {
        'date': '2026-10-22',
        'categories': [
          {
            'category_id': 1,
            'category_name': 'Pizzas',
            'sales_amount': 750.0,
            'units_sold': 15,
            'orders_count': 10,
            'percentage': 0.0, // Needs recalculation
          },
          {
            'category_id': 2,
            'category_name': 'Salads',
            'sales_amount': 250.0,
            'units_sold': 10,
            'orders_count': 8,
            'percentage': 0.0, // Needs recalculation
          },
        ],
      };

      final data = CategorySalesData.fromJson(unsummedPayload);
      expect(data.effectiveTotalSales, equals(1000.0));
      expect(data.isEmpty, isFalse);

      final pizzas = data.categories.firstWhere((c) => c.categoryName == 'Pizzas');
      expect(pizzas.percentage, equals(75.0));

      final salads = data.categories.firstWhere((c) => c.categoryName == 'Salads');
      expect(salads.percentage, equals(25.0));
    });

    testWidgets('CategoryDonutChart renders donut visual and category legend correctly', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final testData = CategorySalesData(
        date: '2026-10-22',
        totalSales: 1000.0,
        categories: const [
          CategorySalesShare(
            categoryId: 1,
            categoryName: 'Main Course',
            salesAmount: 600.0,
            unitsSold: 20,
            ordersCount: 15,
            percentage: 60.0,
            color: Color(0xFF10B981),
          ),
          CategorySalesShare(
            categoryId: 2,
            categoryName: 'Drinks',
            salesAmount: 400.0,
            unitsSold: 30,
            ordersCount: 22,
            percentage: 40.0,
            color: Color(0xFF3B82F6),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CategoryDonutChart(data: testData),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Main Course'), findsOneWidget);
      expect(find.text('60.0%'), findsOneWidget);
      expect(find.text('Drinks'), findsOneWidget);
      expect(find.text('40.0%'), findsOneWidget);
    });
  });
}
