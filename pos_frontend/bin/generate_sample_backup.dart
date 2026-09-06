import 'dart:io';
import 'package:excel/excel.dart';

void main() {
  final excel = Excel.createExcel();
  const sheetName = 'Database Backup';
  excel.rename(excel.tables.keys.first, sheetName);
  final sheet = excel[sheetName];

  void addTable(String tableName, List<String> headers, List<List<dynamic>> rows) {
    sheet.appendRow([TextCellValue('TABLE: $tableName')]);
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

    for (final row in rows) {
      final cells = <CellValue>[];
      for (final val in row) {
        if (val == null) {
          cells.add(TextCellValue(''));
        } else if (val is int) {
          cells.add(IntCellValue(val));
        } else if (val is double) {
          cells.add(DoubleCellValue(val));
        } else if (val is bool) {
          cells.add(IntCellValue(val ? 1 : 0));
        } else {
          cells.add(TextCellValue(val.toString()));
        }
      }
      sheet.appendRow(cells);
    }

    sheet.appendRow([]);
  }

  // 1. Floors
  addTable(
    'floors',
    ['id', 'name', 'created_at', 'updated_at'],
    [
      [1, 'Ground Floor', '2026-09-05 08:00:00', '2026-09-05 08:00:00'],
      [2, 'First Floor', '2026-09-06 08:00:00', '2026-09-06 08:00:00'],
    ],
  );

  // 2. Tables
  addTable(
    'tables',
    ['id', 'floor_id', 'table_name', 'status', 'has_active_order', 'active_order_id', 'active_order_number', 'created_at', 'updated_at'],
    [
      [1, 1, 'Table 1', 'Available', 0, null, null, '2026-09-05 08:00:00', '2026-09-05 08:00:00'],
      [2, 1, 'Table 2', 'Available', 0, null, null, '2026-09-05 08:00:00', '2026-09-05 08:00:00'],
      [3, 2, 'Table 101', 'Available', 0, null, null, '2026-09-06 08:00:00', '2026-09-06 08:00:00'],
      [4, 2, 'Table 102', 'Available', 0, null, null, '2026-09-06 08:00:00', '2026-09-06 08:00:00'],
    ],
  );

  // 3. Payment Methods
  addTable(
    'payment_methods',
    ['id', 'name', 'code', 'is_enabled', 'display_order', 'created_at'],
    [
      [1, 'Cash', 'cash', 1, 1, '2026-09-05 08:00:00'],
      [2, 'UPI / QR Pay', 'upi', 1, 2, '2026-09-05 08:00:00'],
      [3, 'Credit / Debit Card', 'card', 1, 3, '2026-09-06 08:00:00'],
      [4, 'Online Wallet', 'wallet', 1, 4, '2026-09-06 08:00:00'],
    ],
  );

  // 4. Terminals
  addTable(
    'terminals',
    ['id', 'business_id', 'terminal_name', 'terminal_code', 'terminal_type', 'status', 'print_receipt', 'ip_address', 'created_by', 'created_at', 'updated_at'],
    [
      [1, '100', 'Primary Counter POS', 'POS-01', 'Primary', 'Active', 1, null, 1, '2026-09-05 08:00:00', '2026-09-05 08:00:00'],
      [2, '100', 'Sub Terminal 1', 'POS-02', 'Sub', 'Active', 1, null, 1, '2026-09-06 08:00:00', '2026-09-06 08:00:00'],
    ],
  );

  // 5. Settings
  addTable(
    'settings',
    ['id', 'setting_key', 'setting_value', 'updated_at'],
    [
      [1, 'tax_percentage', '5.0', '2026-09-05 08:00:00'],
      [2, 'currency_symbol', '₹', '2026-09-05 08:00:00'],
      [3, 'show_product_images', 'true', '2026-09-06 08:00:00'],
      [4, 'auto_print_receipt', 'true', '2026-09-06 08:00:00'],
    ],
  );

  // 6. Orders (Half dated 05-09-2026, half dated 06-09-2026)
  addTable(
    'orders',
    [
      'id', 'order_number', 'business_id', 'order_type', 'floor_id', 'floor_name', 'table_id', 'table_name',
      'customer_name', 'terminal_id', 'terminal_name', 'terminal_type', 'username', 'subtotal', 'discount_type',
      'discount_value', 'discount_amount', 'tax_percentage', 'tax_amount', 'grand_total', 'payment_status',
      'payment_method', 'order_status', 'kitchen_printed_at', 'created_at', 'updated_at'
    ],
    [
      // --- HALF 1: 05-09-2026 ---
      [200, 'ORD-200001', '100', 'QuickSale', null, null, null, null, 'John Doe', 1, 'Primary Counter POS', 'Primary', 'Admin', 450.0, 'none', 0.0, 0.0, 5.0, 22.5, 472.5, 'Paid', 'Cash', 'Completed', null, '2026-09-05 10:15:00', '2026-09-05 10:15:00'],
      [201, 'ORD-200002', '100', 'DineIn', 1, 'Ground Floor', 1, 'Table 1', 'Alice Smith', 1, 'Primary Counter POS', 'Primary', 'Admin', 800.0, 'percentage', 10.0, 80.0, 5.0, 36.0, 756.0, 'Paid', 'UPI / QR Pay', 'Completed', null, '2026-09-05 12:30:00', '2026-09-05 12:30:00'],
      [202, 'ORD-200003', '100', 'QuickSale', null, null, null, null, 'Bob Johnson', 1, 'Primary Counter POS', 'Primary', 'Admin', 300.0, 'none', 0.0, 0.0, 5.0, 15.0, 315.0, 'Paid', 'Cash', 'Completed', null, '2026-09-05 15:45:00', '2026-09-05 15:45:00'],
      [203, 'ORD-200004', '100', 'DineIn', 1, 'Ground Floor', 2, 'Table 2', 'Charlie Brown', 1, 'Primary Counter POS', 'Primary', 'Admin', 1200.0, 'fixed', 100.0, 100.0, 5.0, 55.0, 1155.0, 'Paid', 'Credit / Debit Card', 'Completed', null, '2026-09-05 19:20:00', '2026-09-05 19:20:00'],

      // --- HALF 2: 06-09-2026 ---
      [204, 'ORD-200005', '100', 'QuickSale', null, null, null, null, 'David Miller', 1, 'Primary Counter POS', 'Primary', 'Admin', 650.0, 'none', 0.0, 0.0, 5.0, 32.5, 682.5, 'Paid', 'UPI / QR Pay', 'Completed', null, '2026-09-06 09:10:00', '2026-09-06 09:10:00'],
      [205, 'ORD-200006', '100', 'DineIn', 2, 'First Floor', 3, 'Table 101', 'Emma Watson', 1, 'Primary Counter POS', 'Primary', 'Admin', 950.0, 'percentage', 5.0, 47.5, 5.0, 45.13, 947.63, 'Paid', 'Cash', 'Completed', null, '2026-09-06 11:35:00', '2026-09-06 11:35:00'],
      [206, 'ORD-200007', '100', 'QuickSale', null, null, null, null, 'Frank Thomas', 1, 'Primary Counter POS', 'Primary', 'Admin', 250.0, 'none', 0.0, 0.0, 5.0, 12.5, 262.5, 'Paid', 'Cash', 'Pending', null, '2026-09-06 13:50:00', '2026-09-06 13:50:00'],
      [207, 'ORD-200008', '100', 'DineIn', 2, 'First Floor', 4, 'Table 102', 'Grace Lee', 1, 'Primary Counter POS', 'Primary', 'Admin', 1500.0, 'fixed', 200.0, 200.0, 5.0, 65.0, 1365.0, 'Paid', 'Credit / Debit Card', 'Completed', null, '2026-09-06 14:15:00', '2026-09-06 14:15:00'],
    ],
  );

  // 7. Order Items
  addTable(
    'order_items',
    ['id', 'order_id', 'product_id', 'product_name', 'quantity', 'price', 'total'],
    [
      // 05-09-2026 order items
      [300, 200, 1, 'Veg Club Sandwich', 2, 150.0, 300.0],
      [301, 200, 2, 'Fresh Lime Soda', 1, 150.0, 150.0],
      [302, 201, 3, 'Paneer Butter Masala', 2, 250.0, 500.0],
      [303, 201, 4, 'Butter Naan', 6, 50.0, 300.0],
      [304, 202, 5, 'Cold Coffee', 2, 150.0, 300.0],
      [305, 203, 6, 'Chicken Biryani', 3, 300.0, 900.0],
      [306, 203, 7, 'Garlic Naan', 5, 60.0, 300.0],

      // 06-09-2026 order items
      [307, 204, 8, 'Cheese Burger', 2, 200.0, 400.0],
      [308, 204, 9, 'French Fries', 1, 250.0, 250.0],
      [309, 205, 10, 'Dal Makhani', 2, 220.0, 440.0],
      [310, 205, 11, 'Jeera Rice', 3, 170.0, 510.0],
      [311, 206, 12, 'Iced Tea', 2, 125.0, 250.0],
      [312, 207, 13, 'Grilled Salmon', 2, 600.0, 1200.0],
      [313, 207, 14, 'Caesar Salad', 1, 300.0, 300.0],
    ],
  );

  final bytes = excel.save();
  if (bytes == null) {
    print('Failed to encode Excel file');
    exit(1);
  }

  // Save both in root directory D:\Z-React\POS-Flutter\Offline-POS\
  final targetPath1 = r'd:\Z-React\POS-Flutter\Offline-POS\sample_database_backup.xlsx';
  final targetPath2 = r'd:\Z-React\POS-Flutter\Offline-POS\database_backup_2026_09_05_06.xlsx';

  File(targetPath1).writeAsBytesSync(bytes);
  File(targetPath2).writeAsBytesSync(bytes);

  print('✅ Successfully generated sample Excel backup files:');
  print('  1. $targetPath1');
  print('  2. $targetPath2');
}
