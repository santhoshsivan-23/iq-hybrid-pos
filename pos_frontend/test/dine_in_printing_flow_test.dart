import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/utils/kitchen_delta.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Dine-In Printing Requirement Flow Tests', () {
    late Database db;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (d, v) async {
          await d.execute('''
            CREATE TABLE orders (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              order_number TEXT NOT NULL UNIQUE,
              business_id TEXT NOT NULL DEFAULT '100',
              order_type TEXT NOT NULL DEFAULT 'DineIn',
              table_id INTEGER,
              table_name TEXT,
              floor_id INTEGER,
              floor_name TEXT,
              customer_name TEXT,
              terminal_id INTEGER,
              terminal_name TEXT,
              terminal_type TEXT,
              user_id INTEGER,
              username TEXT,
              subtotal REAL NOT NULL DEFAULT 0.0,
              discount_type TEXT DEFAULT 'none',
              discount_value REAL DEFAULT 0.0,
              discount_amount REAL DEFAULT 0.0,
              tax_percentage REAL DEFAULT 5.0,
              tax_amount REAL DEFAULT 0.0,
              grand_total REAL NOT NULL DEFAULT 0.0,
              payment_status TEXT DEFAULT 'Paid',
              payment_method TEXT NOT NULL DEFAULT 'Cash',
              order_status TEXT NOT NULL DEFAULT 'Pending',
              kitchen_printed_at TEXT,
              created_at TEXT NOT NULL DEFAULT (datetime('now')),
              updated_at TEXT NOT NULL DEFAULT (datetime('now'))
            )
          ''');

          await d.execute('''
            CREATE TABLE order_items (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              order_id INTEGER NOT NULL,
              product_id INTEGER,
              product_name TEXT NOT NULL,
              quantity INTEGER NOT NULL DEFAULT 1,
              price REAL NOT NULL,
              total REAL NOT NULL,
              created_at TEXT NOT NULL DEFAULT (datetime('now')),
              FOREIGN KEY (order_id) REFERENCES orders(id)
            )
          ''');

          await d.execute('''
            CREATE TABLE order_kitchen_items (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              order_id INTEGER NOT NULL,
              item_key TEXT NOT NULL,
              product_id INTEGER,
              product_name TEXT NOT NULL,
              price REAL NOT NULL DEFAULT 0.0,
              sent_quantity INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL DEFAULT (datetime('now')),
              updated_at TEXT NOT NULL DEFAULT (datetime('now')),
              UNIQUE (order_id, item_key)
            )
          ''');

          await d.execute('''
            CREATE TABLE kitchen_print_batches (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              order_id INTEGER NOT NULL,
              status TEXT NOT NULL DEFAULT 'Claimed',
              payload TEXT NOT NULL,
              created_at TEXT NOT NULL DEFAULT (datetime('now')),
              settled_at TEXT
            )
          ''');

          await d.execute('''
            CREATE TABLE tables (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              floor_id INTEGER NOT NULL DEFAULT 1,
              table_name TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'Available',
              has_active_order INTEGER DEFAULT 0,
              active_order_id INTEGER,
              active_order_number TEXT,
              created_at TEXT NOT NULL DEFAULT (datetime('now')),
              updated_at TEXT NOT NULL DEFAULT (datetime('now'))
            )
          ''');
        },
      );
      DatabaseService.setMockDatabase(db);
    });

    tearDown(() async {
      DatabaseService.setMockDatabase(null);
      await db.close();
    });

    test('Flow 1: Initial Kitchen In -> Kitchen Receipt printed & button disabled', () async {
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Pizza', 'quantity': 2, 'price': 250.0},
        ],
        subtotal: 500.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 25.0,
        grandTotal: 525.0,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 1,
        tableName: 'Table 1',
      );
      final orderId = orderRes['order_id'] as int;

      // Kitchen In claims batch: delta contains all items
      final batch = await OrderService.instance.claimKitchenBatch(orderId);
      expect(batch, isNotNull);
      expect(batch!.delta.newItems.length, equals(1));
      expect(batch.delta.voidItems.isEmpty, isTrue);

      // Settle batch as printed
      await OrderService.instance.settleKitchenBatch(orderId, batch.batchId, printed: true);

      // Verify no pending changes remain after Kitchen In
      final pending = await OrderService.instance.getKitchenPending(orderId);
      expect(pending.isEmpty, isTrue);
    });

    test('Flow 2: Reopen Same Table -> Existing Order Data Shown & Kitchen In Disabled', () async {
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Pizza', 'quantity': 2, 'price': 250.0},
        ],
        subtotal: 500.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 25.0,
        grandTotal: 525.0,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 2,
        tableName: 'Table 2',
      );
      final orderId = orderRes['order_id'] as int;

      // Settle initial Kitchen In
      final batch = await OrderService.instance.claimKitchenBatch(orderId);
      await OrderService.instance.settleKitchenBatch(orderId, batch!.batchId, printed: true);

      // Reopen table: read active order & kitchen sent quantities
      final activeOrder = await OrderService.instance.getActiveOrderForTable(2);
      expect(activeOrder, isNotNull);
      final sentMap = await OrderService.instance.getKitchenSentQuantities(orderId);

      final currentCart = {
        kitchenItemKey(1, 'Pizza', 250.0): 2,
      };

      // Kitchen In button state must be disabled (hasPendingKitchenChanges = false)
      expect(hasPendingKitchenChanges(currentCart, sentMap!), isFalse);
    });

    test('Flow 3: Add Product -> Kitchen In Enabled -> Kitchen In -> New Product Receipt printed', () async {
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Burger', 'quantity': 1, 'price': 150.0},
        ],
        subtotal: 150.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 7.5,
        grandTotal: 157.5,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 3,
        tableName: 'Table 3',
      );
      final orderId = orderRes['order_id'] as int;

      // Settle initial Kitchen In
      var batch = await OrderService.instance.claimKitchenBatch(orderId);
      await OrderService.instance.settleKitchenBatch(orderId, batch!.batchId, printed: true);

      // Add a new product (Soda)
      await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Burger', 'quantity': 1, 'price': 150.0},
          {'product_id': 2, 'product_name': 'Soda', 'quantity': 1, 'price': 50.0},
        ],
        subtotal: 200.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 10.0,
        grandTotal: 210.0,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 3,
        tableName: 'Table 3',
      );

      // Kitchen In button must be enabled
      final sentMap = await OrderService.instance.getKitchenSentQuantities(orderId);
      final updatedCart = {
        kitchenItemKey(1, 'Burger', 150.0): 1,
        kitchenItemKey(2, 'Soda', 50.0): 1,
      };
      expect(hasPendingKitchenChanges(updatedCart, sentMap!), isTrue);

      // Kitchen In is clicked: claimKitchenBatch returns ONLY the new product (Soda)
      batch = await OrderService.instance.claimKitchenBatch(orderId);
      expect(batch, isNotNull);
      expect(batch!.delta.newItems.length, equals(1));
      expect(batch.delta.newItems.first.productName, equals('Soda'));
      expect(batch.delta.voidItems.isEmpty, isTrue);

      await OrderService.instance.settleKitchenBatch(orderId, batch.batchId, printed: true);
      final pendingAfter = await OrderService.instance.getKitchenPending(orderId);
      expect(pendingAfter.isEmpty, isTrue);
    });

    test('Flow 4: Delete Product -> Kitchen In Enabled -> Click Kitchen In -> Void Kitchen Receipt printed -> Button Disabled', () async {
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Pizza', 'quantity': 1, 'price': 250.0},
          {'product_id': 2, 'product_name': 'Salad', 'quantity': 1, 'price': 120.0},
        ],
        subtotal: 370.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 18.5,
        grandTotal: 388.5,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 4,
        tableName: 'Table 4',
      );
      final orderId = orderRes['order_id'] as int;

      // Initial Kitchen In settlement
      var batch = await OrderService.instance.claimKitchenBatch(orderId);
      await OrderService.instance.settleKitchenBatch(orderId, batch!.batchId, printed: true);

      // Verify button disabled after initial Kitchen In
      var sentMap = await OrderService.instance.getKitchenSentQuantities(orderId);
      var currentCart = {
        kitchenItemKey(1, 'Pizza', 250.0): 1,
        kitchenItemKey(2, 'Salad', 120.0): 1,
      };
      expect(hasPendingKitchenChanges(currentCart, sentMap!), isFalse);

      // Delete Salad from order (No automatic printing happens)
      await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Pizza', 'quantity': 1, 'price': 250.0},
        ],
        subtotal: 250.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 12.5,
        grandTotal: 262.5,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 4,
        tableName: 'Table 4',
      );

      // Verify Kitchen In button is NOW ENABLED because cart has deleted product
      currentCart = {
        kitchenItemKey(1, 'Pizza', 250.0): 1,
      };
      expect(hasPendingKitchenChanges(currentCart, sentMap), isTrue);

      // User explicitly clicks Kitchen In -> Kitchen batch claim detects Salad in voidItems
      batch = await OrderService.instance.claimKitchenBatch(orderId);
      expect(batch, isNotNull);
      expect(batch!.delta.voidItems.length, equals(1));
      expect(batch.delta.voidItems.first.productName, equals('Salad'));
      expect(batch.delta.newItems.isEmpty, isTrue);

      await OrderService.instance.settleKitchenBatch(orderId, batch.batchId, printed: true);

      // Verify button is greyed out/disabled again after printing
      sentMap = await OrderService.instance.getKitchenSentQuantities(orderId);
      expect(hasPendingKitchenChanges(currentCart, sentMap!), isFalse);
    });

    test('Flow 5: Complete Without Kitchen In -> Kitchen Receipt + Order Receipt printed', () async {
      // Place order directly without Kitchen In
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Steak', 'quantity': 1, 'price': 450.0},
        ],
        subtotal: 450.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 22.5,
        grandTotal: 472.5,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 5,
        tableName: 'Table 5',
      );
      final orderId = orderRes['order_id'] as int;

      // Complete is pressed without previous Kitchen In: Kitchen batch has all items
      final batch = await OrderService.instance.claimKitchenBatch(orderId);
      expect(batch, isNotNull);
      expect(batch!.delta.isFirstSend, isTrue);
      expect(batch.delta.newItems.length, equals(1));

      // Settle kitchen print & complete order
      await OrderService.instance.settleKitchenBatch(orderId, batch.batchId, printed: true);
      final statusRes = await OrderService.instance.updateOrderStatus(orderId, OrderService.statusCompleted);
      expect(statusRes['success'], isTrue);
    });

    test('Flow 6: Kitchen In -> Kitchen Receipt -> Complete -> Only Order Receipt printed', () async {
      final orderRes = await OrderService.instance.placeOrder(
        items: [
          {'product_id': 1, 'product_name': 'Pasta', 'quantity': 1, 'price': 220.0},
        ],
        subtotal: 220.0,
        discountType: 'none',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 5.0,
        taxAmount: 11.0,
        grandTotal: 231.0,
        orderStatus: OrderService.statusKitchenIn,
        orderType: OrderService.typeDineIn,
        tableId: 6,
        tableName: 'Table 6',
      );
      final orderId = orderRes['order_id'] as int;

      // 1. Kitchen In is pressed & settled
      final batch = await OrderService.instance.claimKitchenBatch(orderId);
      await OrderService.instance.settleKitchenBatch(orderId, batch!.batchId, printed: true);

      // 2. Complete is pressed after Kitchen In: claimKitchenBatch returns null (no pending kitchen work)
      final noPendingBatch = await OrderService.instance.claimKitchenBatch(orderId);
      expect(noPendingBatch, isNull);

      // Update status to Completed
      final statusRes = await OrderService.instance.updateOrderStatus(orderId, OrderService.statusCompleted);
      expect(statusRes['success'], isTrue);
    });
  });
}
