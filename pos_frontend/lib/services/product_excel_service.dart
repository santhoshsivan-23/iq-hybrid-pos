import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';

import '../data/database_service.dart';
import '../state/product_catalog.dart';
import 'export_storage.dart';

class ProductImportSummary {
  final int total;
  final int added;
  final int skipped;
  final int invalid;

  const ProductImportSummary({
    required this.total,
    required this.added,
    required this.skipped,
    required this.invalid,
  });
}

class ProductExcelService {
  ProductExcelService._();
  static final ProductExcelService instance = ProductExcelService._();

  /// Exports all products from local SQLite to an Excel sheet saved in `IQ POS/Product Excel`.
  Future<SavedExport> exportProductsToExcel() async {
    final products = await DatabaseService.instance.getAllProductsRaw();

    final excel = Excel.createExcel();
    const sheetName = 'Products';
    excel.rename('Sheet1', sheetName);
    final sheet = excel[sheetName];

    // Append headers
    sheet.appendRow([
      TextCellValue('Product ID'),
      TextCellValue('SKU'),
      TextCellValue('Name'),
      TextCellValue('Subtitle'),
      TextCellValue('Category ID'),
      TextCellValue('Category Name'),
      TextCellValue('Price'),
      TextCellValue('Stock'),
      TextCellValue('Stock Status'),
      TextCellValue('Product Type'),
      TextCellValue('Status'),
      TextCellValue('Barcode'),
      TextCellValue('Brand'),
      TextCellValue('Image URL'),
      TextCellValue('Local Image Path'),
    ]);

    for (final p in products) {
      sheet.appendRow([
        IntCellValue(p['id'] as int? ?? 0),
        TextCellValue(p['sku']?.toString() ?? ''),
        TextCellValue(p['name']?.toString() ?? ''),
        TextCellValue(p['subtitle']?.toString() ?? ''),
        IntCellValue((p['category_id'] as num?)?.toInt() ?? 0),
        TextCellValue(p['category_name']?.toString() ?? ''),
        DoubleCellValue((p['price'] as num?)?.toDouble() ?? 0.0),
        IntCellValue((p['stock'] as num?)?.toInt() ?? 0),
        TextCellValue(p['stock_status']?.toString() ?? 'InStock'),
        TextCellValue(p['product_type']?.toString() ?? 'normal'),
        TextCellValue(p['status']?.toString() ?? 'Active'),
        TextCellValue(p['barcode']?.toString() ?? ''),
        TextCellValue(p['brand']?.toString() ?? ''),
        TextCellValue(p['image_url']?.toString() ?? ''),
        TextCellValue(p['local_image_path']?.toString() ?? ''),
      ]);
    }

    final bytes = excel.save();
    if (bytes == null || bytes.isEmpty) {
      throw Exception('Failed to generate Excel file bytes.');
    }

    final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final fileName = 'products-export-$timestamp.xlsx';

    return await ExportStorage.instance.saveProductExcel(
      bytes: Uint8List.fromList(bytes),
      fileName: fileName,
    );
  }

  /// Reads Excel bytes, validates rows, skips duplicates by Product ID or SKU,
  /// and inserts new products into SQLite.
  Future<ProductImportSummary> importProductsFromExcel(Uint8List bytes) async {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) {
      return const ProductImportSummary(total: 0, added: 0, skipped: 0, invalid: 0);
    }

    // Pick 'Products' table if present, otherwise the first sheet
    final sheetName = excel.tables.containsKey('Products') ? 'Products' : excel.tables.keys.first;
    final table = excel.tables[sheetName];
    if (table == null || table.rows.length <= 1) {
      return const ProductImportSummary(total: 0, added: 0, skipped: 0, invalid: 0);
    }

    final rows = table.rows;
    final headerRow = rows.first;

    // Build column index mapping
    final colMap = <String, int>{};
    for (int i = 0; i < headerRow.length; i++) {
      final val = _cellToString(headerRow[i]).trim().toLowerCase();
      if (val.isNotEmpty) {
        colMap[val] = i;
      }
    }

    int total = 0;
    int added = 0;
    int skipped = 0;
    int invalid = 0;

    final nowIso = DateTime.now().toIso8601String();

    for (int r = 1; r < rows.length; r++) {
      final row = rows[r];
      if (row.isEmpty || row.every((cell) => _cellToString(cell).trim().isEmpty)) {
        continue; // Skip empty rows silently
      }

      total++;

      final idValStr = _getColValue(row, colMap, ['product id', 'id']);
      final skuVal = _getColValue(row, colMap, ['sku']);
      final nameVal = _getColValue(row, colMap, ['name', 'product name']);
      final subtitleVal = _getColValue(row, colMap, ['subtitle']);
      final categoryIdStr = _getColValue(row, colMap, ['category id', 'category_id']);
      final priceStr = _getColValue(row, colMap, ['price']);
      final stockStr = _getColValue(row, colMap, ['stock']);
      final stockStatusVal = _getColValue(row, colMap, ['stock status', 'stock_status']);
      final productTypeVal = _getColValue(row, colMap, ['product type', 'product_type']);
      final statusVal = _getColValue(row, colMap, ['status']);
      final barcodeVal = _getColValue(row, colMap, ['barcode']);
      final brandVal = _getColValue(row, colMap, ['brand']);
      final imageUrlVal = _getColValue(row, colMap, ['image url', 'image_url']);
      final localImagePathVal = _getColValue(row, colMap, ['local image path', 'local_image_path']);

      // Basic validation: Name must be present
      if (nameVal.isEmpty) {
        invalid++;
        continue;
      }

      final parsedId = int.tryParse(idValStr);
      final parsedPrice = double.tryParse(priceStr) ?? 0.0;
      final parsedStock = int.tryParse(stockStr) ?? 0;
      final parsedCategoryId = int.tryParse(categoryIdStr);

      // Check duplicates: Product ID OR SKU
      final exists = await DatabaseService.instance.productExistsByIdOrSku(
        parsedId,
        skuVal.isNotEmpty ? skuVal : null,
      );

      if (exists) {
        skipped++;
        continue;
      }

      // Build product insert map
      final productData = <String, dynamic>{
        if (parsedId != null && parsedId > 0) 'id': parsedId,
        'name': nameVal,
        if (subtitleVal.isNotEmpty) 'subtitle': subtitleVal,
        if (parsedCategoryId != null && parsedCategoryId > 0) 'category_id': parsedCategoryId,
        if (skuVal.isNotEmpty) 'sku': skuVal,
        if (barcodeVal.isNotEmpty) 'barcode': barcodeVal,
        if (brandVal.isNotEmpty) 'brand': brandVal,
        'price': parsedPrice,
        'stock': parsedStock,
        'stock_status': stockStatusVal.isNotEmpty ? stockStatusVal : 'InStock',
        'product_type': productTypeVal.isNotEmpty ? productTypeVal : 'normal',
        'status': statusVal.isNotEmpty ? statusVal : 'Active',
        if (imageUrlVal.isNotEmpty) 'image_url': imageUrlVal,
        if (localImagePathVal.isNotEmpty) 'local_image_path': localImagePathVal,
        'created_at': nowIso,
        'updated_at': nowIso,
      };

      try {
        final insertedId = await DatabaseService.instance.insertProductRaw(productData);
        if (insertedId > 0) {
          added++;
        } else {
          skipped++;
        }
      } catch (e) {
        debugPrint('Error inserting product row from Excel: $e');
        skipped++;
      }
    }

    // Refresh local product catalog in memory
    await ProductCatalog.instance.refresh();

    return ProductImportSummary(
      total: total,
      added: added,
      skipped: skipped,
      invalid: invalid,
    );
  }

  String _getColValue(List<Data?> row, Map<String, int> colMap, List<String> possibleHeaders) {
    for (final header in possibleHeaders) {
      if (colMap.containsKey(header)) {
        final idx = colMap[header]!;
        if (idx < row.length) {
          return _cellToString(row[idx]).trim();
        }
      }
    }
    return '';
  }

  String _cellToString(Data? cell) {
    if (cell == null || cell.value == null) return '';
    return cell.value.toString();
  }
}
