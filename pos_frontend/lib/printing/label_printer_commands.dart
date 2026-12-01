import 'dart:convert';
import 'dart:typed_data';

import '../models/printer_settings_model.dart';
import '../models/receipt_model.dart';
import '../widgets/barcode_view.dart' show canEncodeCode39;
import 'esc_pos.dart';

// ══════════════════════════════════════════════════════
//  30 × 50 MM USB PRODUCT LABEL BUILDER
//
//  Used ONLY by USB printers switched into Label Printer mode
//  (`labelPrinterToggle == false`). Completely independent of LAN printers,
//  regular Order/Kitchen receipt templates, and the SKU barcode strip tool.
// ══════════════════════════════════════════════════════

const int _esc = 0x1b;
const int _gs = 0x1d;

/// Standard thermal dot density assumed by POS label printers (203 dpi = 8 dots/mm).
const int labelDotsPerMm = 8;

/// Legacy fallback constants kept for backwards compatibility; runtime callers
/// pass explicit `widthMm` / `heightMm` from [UsbLabelSize].
const int labelWidthMm = 40;
const int labelHeightMm = 30;

/// ESC/POS character columns matching ~30–40 mm width.
const int labelEscPosColumns = 20;

/// Safety cap so malformed/huge quantities cannot lock up a USB queue.
const int _maxLabelsPerLineItem = 100;

/// Supported wire protocols for USB 30 × 50 mm label printers.
class UsbLabelProtocol {
  UsbLabelProtocol._();

  static const String tspl = 'tspl';
  static const String escpos = 'escpos';

  static String normalize(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    return v == escpos ? escpos : tspl;
  }

  static String displayName(String protocol) => normalize(protocol) == escpos
      ? 'ESC/POS (30×50 mm Thermal)'
      : 'TSPL (30×50 mm Sticker)';
}

/// One physical 30 × 50 mm sticker label representing a single product unit.
class ProductLabelItem {
  final String productName;
  final String orderNumber;
  final String destination;
  final double unitPrice;
  final int unitIndex;
  final int totalUnits;
  final List<String> customizationLines;
  final String businessName;
  final DateTime timestamp;

  const ProductLabelItem({
    required this.productName,
    required this.orderNumber,
    required this.destination,
    required this.unitPrice,
    this.unitIndex = 1,
    this.totalUnits = 1,
    this.customizationLines = const [],
    this.businessName = '',
    required this.timestamp,
  });

  String get unitCounterTag => '$unitIndex/$totalUnits';
}

/// Returns true for refund documents/items that must NOT trigger product labels.
bool isRefundReceiptData(ReceiptData receipt) {
  final status = (receipt.order.status ?? '').trim().toUpperCase();
  if (status.startsWith('REFUND')) return true;
  if (receipt.document == PrintDocument.voidTicket) return true;
  if (receipt.items.isEmpty) return true;
  final active = extractNonRefundedItems(receipt.items);
  if (active.isEmpty) return true;
  if (active.every((i) => i.name.trim().toUpperCase().endsWith('(REFUND)'))) {
    return true;
  }
  return false;
}

/// Extracts non-refunded quantities from [items].
List<ReceiptItem> extractNonRefundedItems(List<ReceiptItem> items) {
  return ReceiptData.partitionItemsForDisplay(items)
      .where((i) => !i.isRefunded && i.quantity > 0)
      .toList();
}

/// Expands a [ReceiptData] into individual product labels (one sticker per unit).
List<ProductLabelItem> buildProductLabelsFromReceipt(ReceiptData receipt) {
  if (isRefundReceiptData(receipt)) return const [];

  final activeItems = extractNonRefundedItems(receipt.items);
  if (activeItems.isEmpty) return const [];

  final order = receipt.order;
  final orderNum = (order.orderNumber ?? '').trim().isNotEmpty
      ? order.orderNumber!.trim()
      : 'ORDER';
  final destination = _resolveDestination(order);
  final businessName = (receipt.businessName ?? '').trim();
  final timestamp = order.createdAt ?? DateTime.now();

  final labels = <ProductLabelItem>[];
  for (final item in activeItems) {
    final totalQty = item.quantity.clamp(1, _maxLabelsPerLineItem);
    final unitPrice = item.quantity > 0 ? (item.lineTotal / item.quantity) : 0.0;
    final customizations = _collectCustomizationLines(item);

    for (var unit = 1; unit <= totalQty; unit++) {
      labels.add(
        ProductLabelItem(
          productName: item.name.trim().isEmpty ? 'Item' : item.name.trim(),
          orderNumber: orderNum,
          destination: destination,
          unitPrice: unitPrice,
          unitIndex: unit,
          totalUnits: totalQty,
          customizationLines: customizations,
          businessName: businessName,
          timestamp: timestamp,
        ),
      );
    }
  }
  return labels;
}

/// Builds a sample 30 × 50 mm label payload for "Test label" on a USB label printer.
ReceiptData buildSampleProductLabelReceipt(PrinterSettings printer) {
  return ReceiptData(
    businessName:
        printer.businessName.trim().isNotEmpty ? printer.businessName.trim() : 'IQ POS',
    order: ReceiptOrder(
      orderNumber: 'TEST-01',
      status: 'label test',
      subtotal: 150,
      total: 150,
      orderType: 'QuickSale',
      createdAt: DateTime.now(),
    ),
    items: const [
      ReceiptItem(
        cartItemId: 0,
        quantity: 1,
        name: 'Cold Coffee 350ml',
        lineTotal: 150,
        selectedModifiers: [
          ReceiptSubItem(id: 0, name: 'Less Sugar'),
          ReceiptSubItem(id: 1, name: 'Extra Ice'),
        ],
      ),
    ],
    paperSize: printer.paperSize,
    document: PrintDocument.receipt,
  );
}

/// Encodes [labels] using the printer's configured protocol (`tspl` or `escpos`)
/// and separate [widthMm] × [heightMm] label dimensions.
Uint8List buildProductLabelsBytes(
  List<ProductLabelItem> labels, {
  String protocol = UsbLabelProtocol.tspl,
  int widthMm = 40,
  int heightMm = 30,
}) {
  if (labels.isEmpty) return Uint8List(0);
  return UsbLabelProtocol.normalize(protocol) == UsbLabelProtocol.escpos
      ? buildProductLabelsEscPosBuffer(labels)
      : buildProductLabelsTsplBuffer(
          labels,
          widthMm: widthMm,
          heightMm: heightMm,
        );
}

/// Builds TSPL2 commands sized for die-cut product label stickers
/// at 203 dpi (8 dots/mm) with 2 mm inter-label gap.
Uint8List buildProductLabelsTsplBuffer(
  List<ProductLabelItem> labels, {
  int widthMm = 40,
  int heightMm = 30,
}) {
  if (labels.isEmpty) return Uint8List(0);

  final effectiveW = widthMm > 0 ? widthMm : 40;
  final effectiveH = heightMm > 0 ? heightMm : 30;
  final wDots = effectiveW * labelDotsPerMm;
  final hDots = effectiveH * labelDotsPerMm;
  final font2MaxChars = ((wDots - 28) ~/ 12).clamp(14, 40);
  final font1MaxChars = ((wDots - 28) ~/ 8).clamp(20, 60);

  final footerDividerY = (hDots - 46).clamp(120, hDots - 36);
  final footerPriceY = footerDividerY + 5;
  final footerTimeY = footerDividerY + 26;
  final maxCustomLines = ((footerDividerY - 94) ~/ 16).clamp(1, 9);

  final sb = StringBuffer()
    ..write('SIZE $effectiveW mm,$effectiveH mm\r\n')
    ..write('GAP 2 mm,0 mm\r\n')
    ..write('DIRECTION 1\r\n')
    ..write('REFERENCE 0,0\r\n')
    ..write('SET TEAR ON\r\n');

  for (final label in labels) {
    sb.write('CLS\r\n');
    sb.write('BOX 6,6,${wDots - 6},${hDots - 6},2\r\n');

    // Header: Order # (left) + Unit counter (right)
    final orderTag =
        _clipTspl(_sanitizeTspl('#${label.orderNumber}'), font2MaxChars - 6);
    final counterTag = _sanitizeTspl(label.unitCounterTag);
    final counterX =
        (wDots - 14 - (counterTag.length * 12)).clamp(wDots ~/ 2, wDots - 26);
    sb.write('TEXT 14,12,"2",0,1,1,"$orderTag"\r\n');
    sb.write('TEXT $counterX,12,"2",0,1,1,"$counterTag"\r\n');

    sb.write('BAR 10,36,${wDots - 20},2\r\n');

    // Product Name (prominent Font 2: 12x20 dots)
    final nameLines = _wrapText(
      _sanitizeTspl(label.productName),
      font2MaxChars,
      maxLines: 2,
    );
    for (var i = 0; i < nameLines.length; i++) {
      final y = 42 + (i * 22);
      sb.write('TEXT 14,$y,"2",0,1,1,"${nameLines[i]}"\r\n');
    }

    // Customization / combo / modifier lines (Font 1: 8x12 dots)
    final customStartY = 42 + (nameLines.length * 22) + 4;
    if (label.customizationLines.isNotEmpty &&
        customStartY + 20 < footerDividerY) {
      sb.write('BAR 12,$customStartY,${wDots - 24},1\r\n');
      final wrappedCustoms = <String>[];
      for (final rawLine in label.customizationLines) {
        final parts =
            _wrapText(_sanitizeTspl(rawLine), font1MaxChars, maxLines: 2);
        wrappedCustoms.addAll(parts);
        if (wrappedCustoms.length >= maxCustomLines) break;
      }
      final visibleCustoms = wrappedCustoms.take(maxCustomLines).toList();
      for (var i = 0; i < visibleCustoms.length; i++) {
        final y = customStartY + 5 + (i * 16);
        if (y + 12 >= footerDividerY) break;
        sb.write('TEXT 14,$y,"1",0,1,1,"${visibleCustoms[i]}"\r\n');
      }
    }

    // Bottom footer: Divider + Price + Timestamp / Destination
    sb.write('BAR 10,$footerDividerY,${wDots - 20},2\r\n');
    final priceStr = _clipTspl(_sanitizeTspl(formatMoney(label.unitPrice)), 14);
    sb.write('TEXT 14,$footerPriceY,"2",0,1,1,"$priceStr"\r\n');

    final destShort = _clipTspl(_sanitizeTspl(label.destination), 14);
    final destX = (wDots - 14 - (destShort.length * 8))
        .clamp(wDots ~/ 2, wDots - 22);
    sb.write('TEXT $destX,${footerPriceY + 4},"1",0,1,1,"$destShort"\r\n');

    final footerLeft = _formatShortDateTime(label.timestamp);
    final store = _sanitizeTspl(label.businessName);
    final footerText = store.isNotEmpty
        ? _clipTspl('$footerLeft - $store', font1MaxChars)
        : _clipTspl(footerLeft, font1MaxChars);
    sb.write('TEXT 14,$footerTimeY,"1",0,1,1,"$footerText"\r\n');

    sb.write('PRINT 1,1\r\n');
  }

  return Uint8List.fromList(utf8.encode(sb.toString()));
}

/// One individual product barcode sticker printed via the Barcode Label flow.
class BarcodeStickerLabel {
  final String productName;
  final String sku;
  final double? price;

  const BarcodeStickerLabel({
    required this.productName,
    required this.sku,
    this.price,
  });

  bool get isPrintable => canEncodeCode39(sku);
  String get encodedSku => sku.trim().toUpperCase();
}

/// Builds TSPL2 barcode sticker commands sized to [widthMm] × [heightMm]
/// (one `CLS ... BARCODE ... PRINT 1,1` sticker block per item in [stickers]).
Uint8List buildBarcodeStickersTsplBuffer(
  List<BarcodeStickerLabel> stickers, {
  int widthMm = 40,
  int heightMm = 30,
}) {
  final printable = stickers.where((s) => s.isPrintable).toList();
  if (printable.isEmpty) return Uint8List(0);

  final effectiveW = widthMm > 0 ? widthMm : 40;
  final effectiveH = heightMm > 0 ? heightMm : 30;
  final wDots = effectiveW * labelDotsPerMm;
  final hDots = effectiveH * labelDotsPerMm;
  final font2MaxChars = ((wDots - 28) ~/ 12).clamp(14, 40);
  final maxNameLines = effectiveH >= 30 ? 2 : 1;

  final sb = StringBuffer()
    ..write('SIZE $effectiveW mm,$effectiveH mm\r\n')
    ..write('GAP 2 mm,0 mm\r\n')
    ..write('DIRECTION 1\r\n')
    ..write('REFERENCE 0,0\r\n')
    ..write('SET TEAR ON\r\n');

  for (final sticker in printable) {
    sb.write('CLS\r\n');
    sb.write('BOX 6,6,${wDots - 6},${hDots - 6},2\r\n');

    final nameLines = _wrapText(
      _sanitizeTspl(sticker.productName),
      font2MaxChars,
      maxLines: maxNameLines,
    );
    var cursorY = 12;
    for (final line in nameLines) {
      sb.write('TEXT 14,$cursorY,"2",0,1,1,"$line"\r\n');
      cursorY += 22;
    }

    if (sticker.price != null && sticker.price! > 0) {
      final priceStr = _clipTspl(_sanitizeTspl(formatMoney(sticker.price)), 18);
      sb.write('TEXT 14,$cursorY,"1",0,1,1,"$priceStr"\r\n');
      cursorY += 16;
    } else {
      cursorY += 4;
    }

    final barY = cursorY.clamp(38, hDots - 92);
    final barHeight = (hDots - barY - 34).clamp(48, 96);
    final sku = _sanitizeTspl(sticker.encodedSku);
    final usableDots = wDots - 32;
    // Choose narrow/wide ratio so Code 39 symbol + quiet zone fit cleanly within width.
    final wideFits = (sku.length + 2) * 26 <= usableDots;
    final narrow = wideFits ? 2 : 1;
    final wide = wideFits ? 4 : 3;

    sb.write('BARCODE 16,$barY,"39",$barHeight,1,0,$narrow,$wide,"$sku"\r\n');
    sb.write('PRINT 1,1\r\n');
  }

  return Uint8List.fromList(utf8.encode(sb.toString()));
}

/// Builds ESC/POS sticker blocks formatted to ~30 × 50 mm (20 chars wide),
/// cutting/separating after every individual product label.
Uint8List buildProductLabelsEscPosBuffer(List<ProductLabelItem> labels) {
  if (labels.isEmpty) return Uint8List(0);

  final chunks = <Uint8List>[
    Uint8List.fromList([_esc, 0x40]), // ESC @ Init
    Uint8List.fromList([_gs, 0x4c, 0x00, 0x00]), // GS L 0 0
  ];

  final borderTop = '+${'-' * (labelEscPosColumns - 2)}+\n';
  final divider = '${'-' * labelEscPosColumns}\n';
  final boldOn = Uint8List.fromList([_esc, 0x45, 0x01]);
  final boldOff = Uint8List.fromList([_esc, 0x45, 0x00]);
  final cut = Uint8List.fromList([_gs, 0x56, 0x41, 0x03]);

  for (final label in labels) {
    final header = _padColumns(
      _clipTspl(_sanitizeEscPos('#${label.orderNumber}'), 13),
      label.unitCounterTag,
      labelEscPosColumns,
    );
    final dest = _clipTspl(_sanitizeEscPos(label.destination), labelEscPosColumns);
    final nameLines =
        _wrapText(_sanitizeEscPos(label.productName), labelEscPosColumns, maxLines: 3);

    chunks.add(_ascii(borderTop));
    chunks.add(boldOn);
    chunks.add(_ascii('$header\n'));
    chunks.add(boldOff);
    chunks.add(_ascii('$dest\n'));
    chunks.add(_ascii(divider));

    chunks.add(boldOn);
    for (final line in nameLines) {
      chunks.add(_ascii('$line\n'));
    }
    chunks.add(boldOff);

    if (label.customizationLines.isNotEmpty) {
      final wrappedCustoms = <String>[];
      for (final raw in label.customizationLines) {
        wrappedCustoms.addAll(_wrapText(_sanitizeEscPos(raw), labelEscPosColumns, maxLines: 2));
        if (wrappedCustoms.length >= 4) break;
      }
      for (final line in wrappedCustoms.take(4)) {
        chunks.add(_ascii('$line\n'));
      }
    }

    chunks.add(_ascii(divider));
    final priceRow = _padColumns(
      _sanitizeEscPos(formatMoney(label.unitPrice)),
      label.totalUnits > 1 ? '(${label.unitIndex}/${label.totalUnits})' : 'QTY 1',
      labelEscPosColumns,
    );
    chunks.add(boldOn);
    chunks.add(_ascii('$priceRow\n'));
    chunks.add(boldOff);

    final timeRow = _clipTspl(_formatShortDateTime(label.timestamp), labelEscPosColumns);
    chunks.add(_ascii('$timeRow\n'));
    chunks.add(_ascii(borderTop));
    chunks.add(_ascii('\n\n'));
    chunks.add(cut);
  }

  return _concat(chunks);
}

List<String> _collectCustomizationLines(ReceiptItem item) {
  final out = <String>[];
  for (final combo in item.comboItems) {
    final cname = combo.name.trim();
    if (cname.isNotEmpty) out.add('> $cname');
    for (final mod in combo.modifiers) {
      final mname = mod.name.trim();
      if (mname.isNotEmpty) out.add('  + $mname');
    }
  }
  for (final mod in item.selectedModifiers) {
    final mname = mod.name.trim();
    if (mname.isNotEmpty) out.add('+ $mname');
  }
  if (out.isEmpty && item.rawSubLines.isNotEmpty) {
    for (final raw in item.rawSubLines) {
      final t = raw.trim();
      if (t.isNotEmpty) out.add(t);
    }
  }
  return out;
}

String _resolveDestination(ReceiptOrder order) {
  if (order.orderType == 'DineIn') {
    final tbl = (order.tableName ?? '').trim();
    if (tbl.isNotEmpty) return tbl;
    return 'Dine-In';
  }
  final cust = (order.customerName ?? '').trim();
  if (cust.isNotEmpty) return cust;
  if (order.orderType == 'SmartOrdering') return 'Online Order';
  return 'Quick Sale';
}

String _formatShortDateTime(DateTime dt) {
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$d/$m $h:$min';
}

String _sanitizeTspl(String input) {
  final cleaned = _sanitizeEscPos(input).replaceAll('"', "'");
  final out = StringBuffer();
  for (final code in cleaned.codeUnits) {
    if (code >= 0x20 && code <= 0x7E) {
      out.writeCharCode(code);
    } else if (code == 0x20B9) {
      out.write('Rs ');
    }
  }
  return out.toString().trim();
}

String _sanitizeEscPos(String input) {
  return input
      .replaceAll('₹', 'Rs ')
      .replaceAll('•', '-')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('\r', ' ')
      .replaceAll('\n', ' ')
      .trim();
}

String _clipTspl(String s, int maxLen) {
  if (s.length <= maxLen) return s;
  if (maxLen <= 2) return s.substring(0, maxLen);
  return '${s.substring(0, maxLen - 2)}..';
}

List<String> _wrapText(String text, int maxChars, {int maxLines = 3}) {
  final clean = text.trim();
  if (clean.isEmpty) return ['Item'];
  if (clean.length <= maxChars) return [clean];

  final lines = <String>[];
  final words = clean.split(RegExp(r'\s+'));
  var current = '';

  for (final w in words) {
    if (w.isEmpty) continue;
    final candidate = current.isEmpty ? w : '$current $w';
    if (candidate.length <= maxChars) {
      current = candidate;
      continue;
    }

    if (current.isNotEmpty) {
      lines.add(current);
      current = '';
      if (lines.length >= maxLines) break;
    }

    if (w.length > maxChars) {
      var offset = 0;
      while (offset < w.length && lines.length < maxLines) {
        final end = (offset + maxChars < w.length) ? offset + maxChars : w.length;
        final chunk = w.substring(offset, end);
        if (end < w.length) {
          lines.add(chunk);
        } else {
          current = chunk;
        }
        offset = end;
      }
      if (lines.length >= maxLines) break;
    } else {
      current = w;
    }
  }

  if (current.isNotEmpty && lines.length < maxLines) {
    lines.add(current);
  }

  if (lines.length == maxLines && words.join(' ').length > lines.join(' ').length) {
    lines[maxLines - 1] = _clipTspl(lines[maxLines - 1], maxChars);
  }
  return lines;
}

String _padColumns(String left, String right, int width) {
  final gap = (width - left.length - right.length).clamp(1, width);
  return '$left${' ' * gap}$right';
}

Uint8List _ascii(String s) => Uint8List.fromList(utf8.encode(s));

Uint8List _concat(List<Uint8List> parts) {
  var total = 0;
  for (final p in parts) {
    total += p.length;
  }
  final out = Uint8List(total);
  var offset = 0;
  for (final p in parts) {
    out.setRange(offset, offset + p.length, p);
    offset += p.length;
  }
  return out;
}
