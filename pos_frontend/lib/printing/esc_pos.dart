// Minimal ESC/POS command builder — enough to print a receipt to any
// standard thermal printer listening on a raw TCP port (typically 9100).
//
// Direct Dart port of `electron/printing/escpos.js`. Every command byte,
// column width, label and ordering is kept identical so the paper output
// matches the JavaScript implementation exactly.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../models/receipt_model.dart';

class PaperSize {
  PaperSize._();
  static const String mm58 = 'mm58';
  static const String mm80 = 'mm80';
}

const Map<String, int> charsPerLine = {
  PaperSize.mm58: 32,
  PaperSize.mm80: 48,
};

const int _esc = 0x1b;
const int _gs = 0x1d;

final Uint8List _init = Uint8List.fromList([_esc, 0x40]);
final Uint8List _setLeftMarginZero = Uint8List.fromList([_gs, 0x4c, 0x00, 0x00]);
final Uint8List _alignCenter = Uint8List.fromList([_esc, 0x61, 0x01]);
final Uint8List _alignLeft = Uint8List.fromList([_esc, 0x61, 0x00]);
final Uint8List _boldOn = Uint8List.fromList([_esc, 0x45, 0x01]);
final Uint8List _boldOff = Uint8List.fromList([_esc, 0x45, 0x00]);
final Uint8List _cut = Uint8List.fromList([_gs, 0x56, 0x41, 0x03]);
final Uint8List _feed = _bytes('\n\n\n');

/// `GS !` character-size selector. The kitchen ticket is read across a hot
/// pass at arm's length, so its dish lines print double-width and -height.
final Uint8List _sizeDouble = Uint8List.fromList([_gs, 0x21, 0x11]);
final Uint8List _sizeNormal = Uint8List.fromList([_gs, 0x21, 0x00]);

/// `Buffer.from(str)` — Node defaults to UTF-8, so does this.
Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// Mirrors JS `formatMoney`: `'Rs ' + Number(amount || 0).toFixed(2)`.
String formatMoney(num? amount) {
  final value = (amount == null || amount == 0) ? 0.0 : amount.toDouble();
  return 'Rs ${value.toStringAsFixed(2)}';
}

/// JS `String.prototype.substring(0, n)` never throws — it clamps.
String _clip(String s, int n) => s.length <= n ? s : s.substring(0, n);

/// Pad left and right strings to fill exactly [width] chars.
String padLine(String left, String right, int width) {
  final space = (width - left.length - right.length) < 1
      ? 1
      : (width - left.length - right.length);
  return left + ' ' * space + right;
}

/// Format a 3-column item row:
/// qty (5 chars) | name (fills) | price (right-aligned).
String itemRow(String qty, String name, String price, int width) {
  final priceWidth = (width * 0.25).floor() < 12 ? (width * 0.25).floor() : 12;
  const qtyWidth = 5;
  final nameWidth = width - qtyWidth - priceWidth - 1; // 1 space before price
  final qtyStr = _clip(qty.padRight(qtyWidth), qtyWidth);
  final nameStr = _clip(name, nameWidth).padRight(nameWidth);
  final priceStr = price.padLeft(priceWidth);
  return '$qtyStr$nameStr $priceStr';
}

/// Rasterises the store logo into a `GS v 0` bit-image command.
///
/// Port of `convertLogoToEscPos`: the source image is stretched to a fixed
/// 160x160 px block (2 cm, divisible by 8) and thresholded to 1-bit using the
/// same luminance/alpha rules as the Electron version.
Future<Uint8List> convertLogoToEscPos(Uint8List? logoBytes) async {
  if (logoBytes == null || logoBytes.isEmpty) return Uint8List(0);

  try {
    const targetWidth = 160; // 2cm = 160px (divisible by 8)
    const targetHeight = 160; // 2cm = 160px

    final buffer = await ui.ImmutableBuffer.fromUint8List(logoBytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final codec = await descriptor.instantiateCodec(
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;

    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    if (byteData == null) return Uint8List(0);

    final bitmap = byteData.buffer.asUint8List();

    const width = targetWidth;
    const height = targetHeight;

    final widthBytes = (width / 8).ceil();
    final xL = widthBytes % 256;
    final xH = (widthBytes / 256).floor();
    final yL = height % 256;
    final yH = (height / 256).floor();

    final header =
        Uint8List.fromList([_gs, 0x76, 0x30, 0x00, xL, xH, yL, yH]);
    final data = Uint8List(widthBytes * height);

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final offset = (y * width + x) * 4;
        // dart:ui hands back RGBA; the Electron bitmap was BGRA. The channel
        // values fed into the luminance formula below are the same either way.
        final r = bitmap[offset];
        final g = bitmap[offset + 1];
        final b = bitmap[offset + 2];
        final a = bitmap[offset + 3];

        var isBlack = false;
        if (a > 50) {
          final luminance = 0.299 * r + 0.587 * g + 0.114 * b;
          if (luminance < 128) {
            isBlack = true;
          }
        }

        if (isBlack) {
          final byteIdx = y * widthBytes + (x / 8).floor();
          final bitIdx = 7 - (x % 8);
          data[byteIdx] |= (1 << bitIdx);
        }
      }
    }

    return _concat([header, data, _bytes('\n')]);
  } catch (err) {
    // ignore: avoid_print
    print('Failed to convert logo to ESC/POS: $err');
    return Uint8List(0);
  }
}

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

/// Two-digit zero padding used by the `en-GB` date/time formats below.
String _two(int v) => v.toString().padLeft(2, '0');

/// `new Date(...).toLocaleDateString('en-GB')` → `dd/mm/yyyy`.
String formatReceiptDate(DateTime dt) =>
    '${_two(dt.day)}/${_two(dt.month)}/${dt.year.toString().padLeft(4, '0')}';

/// `toLocaleTimeString('en-GB', { hour/minute/second: '2-digit', hour12: false })`
/// → `HH:mm:ss`.
String formatReceiptTime(DateTime dt) =>
    '${_two(dt.hour)}:${_two(dt.minute)}:${_two(dt.second)}';

/// Builds the raw ESC/POS byte stream for one print job.
///
/// Dispatches on [ReceiptData.document] so every existing call site — USB, LAN,
/// test print — picks up kitchen tickets without needing its own branch.
///
/// Async only because the logo has to be decoded through `dart:ui`; the
/// resulting receipt bytes are identical to the synchronous JS builder.
Future<Uint8List> buildReceiptBuffer(ReceiptData receipt) async {
  if (receipt.document == PrintDocument.kitchenTicket) {
    return buildKitchenTicketBuffer(receipt);
  }

  final width = charsPerLine[receipt.paperSize] ?? charsPerLine[PaperSize.mm80]!;
  final sep = _bytes('${'-' * width}\n');

  final order = receipt.order;
  final items = receipt.items;

  final dateObj = order.createdAt ?? DateTime.now();
  final formattedDate = formatReceiptDate(dateObj);
  final formattedTime = formatReceiptTime(dateObj);
  final dateTimeLine =
      '${padLine('Date: $formattedDate', 'Time: $formattedTime', width)}\n';

  final parts = <Uint8List>[
    _init,
    _setLeftMarginZero,
  ];

  if (receipt.logoBytes != null && receipt.logoBytes!.isNotEmpty) {
    final logoBuffer = await convertLogoToEscPos(receipt.logoBytes);
    if (logoBuffer.isNotEmpty) {
      parts.addAll([_alignCenter, logoBuffer]);
    }
  }

  // ── Store Name (centered, before address lines) ──
  final businessName =
      (receipt.businessName == null || receipt.businessName!.isEmpty)
          ? 'Store'
          : receipt.businessName!;
  parts.addAll([
    _alignCenter,
    _boldOn,
    _bytes('$businessName\n'),
    _boldOff,
  ]);

  // ── Address / Phone lines (optional, centered) ──
  final addrFields = [
    receipt.addrLine1,
    receipt.addrLine2,
    receipt.addrLine3,
    receipt.addrLine4,
    receipt.phoneNumber,
  ].where((l) => l != null && l.isNotEmpty).cast<String>();
  for (final line in addrFields) {
    parts.addAll([_alignCenter, _bytes('$line\n')]);
  }

  parts.addAll([
    sep,

    // ── Date & Time ──
    _alignLeft,
    _bytes(dateTimeLine),
    sep,

    // ── Order Number ──
    _alignCenter,
    _bytes('${order.orderNumber ?? ''}\n'),
    sep,

    // ── "Order Receipt" title ──
    _boldOn,
    _bytes('Order Receipt\n'),
    _boldOff,
    sep,

    // ── Item table header (switch to left-align for columnar data) ──
    _alignLeft,
    _boldOn,
    _bytes('${itemRow('Qty', 'Product Name', 'Price', width)}\n'),
    _boldOff,
    sep,
  ]);

  // ── Item rows ──
  final displayItems = ReceiptData.partitionItemsForDisplay(items);
  final priceWidth = (width * 0.25).floor() < 12 ? (width * 0.25).floor() : 12;
  const qtyWidth = 5;
  final nameWidth = width - qtyWidth - priceWidth - 1;

  for (final item in displayItems) {
    if (item.isRefunded) {
      final labeledName = '${item.name} (Refunded)';
      if (labeledName.length <= nameWidth) {
        parts.add(_bytes(
            '${itemRow('${item.quantity}x', labeledName, formatMoney(item.lineTotal), width)}\n'));
      } else {
        parts.add(_bytes(
            '${itemRow('${item.quantity}x', item.name, formatMoney(item.lineTotal), width)}\n'));
        parts.add(_bytes('${' ' * qtyWidth}(Refunded)\n'));
      }
    } else {
      parts.add(_bytes(
          '${itemRow('${item.quantity}x', item.name, formatMoney(item.lineTotal), width)}\n'));
    }
    for (final combo in item.comboItems) {
      parts.add(_bytes('  > ${combo.name}\n'));
    }
    for (final mod in item.selectedModifiers) {
      parts.add(_bytes('  > ${mod.name}\n'));
    }
  }

  parts.add(sep);

  final taxVal = order.taxAmount ?? 0;
  final discVal = order.discount ?? 0;
  final taxLabel = (order.taxPercentage != null && order.taxPercentage != 0)
      ? 'Tax (${jsNumberToString(order.taxPercentage!)}%)'
      : 'Tax';

  if (!order.hasCoupon) {
    // ── Subtotal ──
    if (order.subtotal != null) {
      parts.add(
          _bytes('${padLine('Subtotal', formatMoney(order.subtotal), width)}\n'));
    }

    // ── Tax (printed above discount section) ──
    if (taxVal > 0) {
      parts.add(_bytes(
          '${padLine(taxLabel, '+ ${formatMoney(taxVal)}', width)}\n'));
    }

    // ── Discount (only when > 0) ──
    if (discVal > 0) {
      parts.add(_bytes(
          '${padLine('Discount', '- ${formatMoney(discVal)}', width)}\n'));
    }
  } else {
    final subVal = order.subtotal ?? 0;
    final couponDisc = order.couponDiscount;
    final typeLabel = (order.couponType != null && order.couponType!.trim().isNotEmpty)
        ? order.couponType!.trim()
        : (order.isAfterGstCoupon ? 'Voucher' : 'Discount');
    final couponLineLabel = 'Coupon ($typeLabel)';

    void emitIndentedWrapped(String text) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) return;
      final avail = (width - 2).clamp(8, width);
      var i = 0;
      while (i < trimmed.length) {
        final end = (i + avail) > trimmed.length ? trimmed.length : (i + avail);
        parts.add(_bytes('  ${trimmed.substring(i, end)}\n'));
        i = end;
      }
    }

    void emitCouponLines() {
      parts.add(_bytes(
          '${padLine(couponLineLabel, '- ${formatMoney(couponDisc)}', width)}\n'));
      final name = order.couponName?.trim() ?? '';
      final code = order.couponCode?.trim() ?? '';
      if (name.isNotEmpty) {
        emitIndentedWrapped(name);
      }
      if (code.isNotEmpty) {
        emitIndentedWrapped('Code: $code [$typeLabel]');
      } else if (order.couponType != null && order.couponType!.trim().isNotEmpty) {
        emitIndentedWrapped('Type: $typeLabel');
      }
    }

    if (order.subtotal != null) {
      parts.add(
          _bytes('${padLine('Subtotal', formatMoney(subVal), width)}\n'));
    }

    if (discVal > 0) {
      parts.add(_bytes(
          '${padLine('Discount', '- ${formatMoney(discVal)}', width)}\n'));
    }

    if (order.isAfterGstCoupon) {
      if (discVal > 0 && order.subtotal != null) {
        final taxableAfterNorm = (subVal - discVal).clamp(0.0, double.infinity);
        parts.add(_bytes(
            '${padLine('Taxable Subtotal', formatMoney(taxableAfterNorm), width)}\n'));
      }
      if (taxVal > 0) {
        parts.add(_bytes(
            '${padLine(taxLabel, '+ ${formatMoney(taxVal)}', width)}\n'));
      }
      if (order.subtotal != null) {
        final totalInclGst =
            ((subVal - discVal).clamp(0.0, double.infinity)) + taxVal;
        parts.add(_bytes(
            '${padLine('Total Incl. GST', formatMoney(totalInclGst), width)}\n'));
      }
      emitCouponLines();
    } else {
      emitCouponLines();
      if (order.subtotal != null) {
        final taxableSubtotal =
            (subVal - discVal - couponDisc).clamp(0.0, double.infinity);
        parts.add(_bytes(
            '${padLine('Taxable Subtotal', formatMoney(taxableSubtotal), width)}\n'));
      }
      if (taxVal > 0) {
        parts.add(_bytes(
            '${padLine(taxLabel, '+ ${formatMoney(taxVal)}', width)}\n'));
      }
    }
  }

  // ── Total ──
  parts.addAll([
    _boldOn,
    _bytes('${padLine('Total', formatMoney(order.total), width)}\n'),
    _boldOff,
  ]);
  if (order.totalRefundedAmount > 0) {
    parts.add(_bytes(
        '${padLine('Refunded Amount', '- ${formatMoney(order.totalRefundedAmount)}', width)}\n'));
    parts.addAll([
      _boldOn,
      _bytes('${padLine('Net Amount', formatMoney(order.netAmount), width)}\n'),
      _boldOff,
    ]);
    if (order.hasProportionalRefundDetails) {
      final rem = order.remainingSummary;
      parts.add(sep);
      parts.add(_bytes('Remaining After Refund:\n'));
      parts.add(_bytes(
          '${padLine('Rem. Subtotal', formatMoney(rem.subtotal), width)}\n'));
      if ((order.discount ?? 0) > 0) {
        parts.add(_bytes(
            '${padLine('Rem. Discount', '- ${formatMoney(rem.discountAmount)}', width)}\n'));
      }
      if (order.isBeforeGstCoupon && order.couponDiscount > 0) {
        parts.add(_bytes(
            '${padLine('Rem. Coupon', '- ${formatMoney(rem.couponAmount)}', width)}\n'));
      }
      if ((order.taxAmount ?? 0) > 0) {
        parts.add(_bytes(
            '${padLine('Rem. Tax', '+ ${formatMoney(rem.taxAmount)}', width)}\n'));
      }
      if (order.isAfterGstCoupon && order.couponDiscount > 0) {
        parts.add(_bytes(
            '${padLine('Rem. Coupon', '- ${formatMoney(rem.couponAmount)}', width)}\n'));
      }
      parts.addAll([
        _boldOn,
        _bytes('${padLine('Rem. Final Total', formatMoney(rem.finalTotal), width)}\n'),
        _boldOff,
      ]);
    }
  }
  if (order.paymentMethod != null && order.paymentMethod!.trim().isNotEmpty) {
    parts.add(
        _bytes('${padLine('Payment', order.paymentMethod!.trim(), width)}\n'));
  }
  parts.addAll([
    sep,

    // ── "Thank You!" centered ──
    _alignCenter,
    _boldOn,
    _bytes('Thank You!\n'),
    _boldOff,

    // ── "Powered by IQ POS" centered ──
    _bytes('Powered by IQ POS\n'),

    _feed,
    _cut,
  ]);

  return _concat(parts);
}

/// Builds the kitchen ticket — what to cook, and nothing else.
///
/// Deliberately not a variant of the receipt: no logo, no address block, no
/// prices, no totals and no "Thank You". A ticket that carried a total could be
/// handed to a customer by mistake, and the money on it would be a promise the
/// till never made. What stays is the order number to call it back by, the
/// destination (table or customer), the time, and the dishes at double size.
///
/// When [ReceiptData.kitchenAmendment] is set, the dishes are printed as two
/// headed sections rather than one list: [ReceiptData.voidedItems] under VOID,
/// [ReceiptData.items] under NEW PRODUCTS. Each heading appears only when it
/// has lines beneath it, so a press that only added food never prints an empty
/// VOID heading for a cook to double-take at.
///
/// One ticket carries both. They are opposite instructions sharing dish names,
/// and splitting them across two pieces of paper means one can be picked up
/// without the other.
///
/// Synchronous in substance — it decodes no image — but returns a Future to
/// match [buildReceiptBuffer]'s signature.
Future<Uint8List> buildKitchenTicketBuffer(ReceiptData receipt) async {
  final width = charsPerLine[receipt.paperSize] ?? charsPerLine[PaperSize.mm80]!;
  final sep = _bytes('${'-' * width}\n');

  final order = receipt.order;
  final dateObj = order.createdAt ?? DateTime.now();

  final parts = <Uint8List>[
    _init,
    _setLeftMarginZero,
  ];

  parts.addAll([
    // ── Title ──
    _alignCenter,
    _sizeDouble,
    _boldOn,
    _bytes('KITCHEN\n'),
    _boldOff,
    _sizeNormal,
    sep,

    // ── Order number, big enough to call across the pass ──
    _alignCenter,
    _sizeDouble,
    _boldOn,
    _bytes('${order.orderNumber ?? ''}\n'),
    _boldOff,
    _sizeNormal,
  ]);

  // ── Destination ──
  //
  // A dine-in ticket belongs to a table; a quick sale belongs to a name, and
  // falls back to the order type when the customer gave none.
  final isDineIn = order.orderType == 'DineIn';
  final destination = isDineIn
      ? (order.tableName?.isNotEmpty ?? false ? order.tableName! : 'Dine In')
      : (order.customerName?.isNotEmpty ?? false
          ? order.customerName!
          : 'Quick Sale');

  parts.addAll([
    _alignCenter,
    _boldOn,
    _bytes('$destination\n'),
    _boldOff,
  ]);

  if (order.terminalName != null && order.terminalName!.isNotEmpty) {
    parts.add(_bytes('${order.terminalName}\n'));
  }

  parts.addAll([
    _alignLeft,
    _bytes(
        '${padLine('Date: ${formatReceiptDate(dateObj)}', 'Time: ${formatReceiptTime(dateObj)}', width)}\n'),
    sep,
  ]);

  // ── Dishes ──
  //
  // Two lines per item rather than the receipt's single columnar row: the name
  // is printed double-size, which halves the usable width, and a truncated dish
  // name is a wrong dish. The quantity leads its own line for the same reason.
  void addDishes(List<ReceiptItem> items) {
    for (final item in items) {
      parts.addAll([
        _sizeDouble,
        _boldOn,
        _bytes('${item.quantity} x ${item.name}\n'),
        _boldOff,
        _sizeNormal,
      ]);
      for (final combo in item.comboItems) {
        parts.add(_bytes('    > ${combo.name}\n'));
      }
      for (final mod in item.selectedModifiers) {
        parts.add(_bytes('    * ${mod.name}\n'));
      }
      parts.add(_bytes('\n'));
    }
  }

  void addSectionHeading(String heading) {
    parts.addAll([
      _alignCenter,
      _sizeDouble,
      _boldOn,
      _bytes('$heading\n'),
      _boldOff,
      _sizeNormal,
      sep,
      _alignLeft,
    ]);
  }

  if (receipt.kitchenAmendment) {
    // Voids lead. When a press both cancels and adds, the cancelled dish may be
    // the one already on the stove, so the stop is read before the start.
    //
    // Each heading is conditional on having lines under it. An empty VOID on a
    // ticket that only added food is worse than noise — it is a cook stopping
    // to work out what was cancelled, in the middle of service.
    if (receipt.voidedItems.isNotEmpty) {
      addSectionHeading(kitchenVoidHeading);
      addDishes(receipt.voidedItems);
    }
    if (receipt.items.isNotEmpty) {
      addSectionHeading(kitchenNewItemsHeading);
      addDishes(receipt.items);
    }
  } else {
    // A first ticket is the whole order, not an amendment. No headings: there
    // is nothing to distinguish it from, and this is the paper the pass has
    // always been handed.
    addDishes(receipt.items);
  }

  parts.addAll([
    sep,
    _alignCenter,
    _bytes('** KITCHEN COPY **\n'),
    _feed,
    _cut,
  ]);

  return _concat(parts);
}

/// Heading over quantity the kitchen was already told about and must now stop
/// — a reduced line, or a dish deleted outright.
const String kitchenVoidHeading = 'VOID';

/// Heading over food added since the kitchen last heard about this order.
const String kitchenNewItemsHeading = 'NEW PRODUCTS';

/// Reproduces JavaScript's `Number -> String` conversion so the tax label
/// reads `Tax (5%)` rather than `Tax (5.0%)` for whole percentages.
String jsNumberToString(num value) {
  if (value == value.roundToDouble() && value.abs() < 1e21) {
    return value.toInt().toString();
  }
  var s = value.toString();
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}

// ══════════════════════════════════════════════════════
//  CASH DRAWER & CASH FLOAT THERMAL FORMATTING
// ══════════════════════════════════════════════════════

/// Generates standard ESC/POS pulse command bytes to trigger physical cash drawer kick.
/// Emits dual pulses (pin 2 and pin 5) to guarantee compatibility across all drawer wiring standards.
Uint8List buildCashDrawerKick() {
  final pin2Pulse = Uint8List.fromList([0x1B, 0x70, 0x00, 0x19, 0xFA]);
  final pin5Pulse = Uint8List.fromList([0x1B, 0x70, 0x01, 0x19, 0xFA]);
  return _concat([pin2Pulse, pin5Pulse]);
}

/// Builds an audit slip for manual Cash Movement (Cash In, Cash Out, Safe Drop).
Uint8List buildCashMovementSlip({
  required String businessName,
  String? addrLine1,
  String? phoneNumber,
  required String slipType,
  required String shiftNumber,
  required String terminalName,
  required String cashierName,
  required double amount,
  required String reason,
  String? notes,
  DateTime? timestamp,
  String paperSize = PaperSize.mm80,
}) {
  final width = charsPerLine[paperSize] ?? 48;
  final sep = _bytes('${'-' * width}\n');
  final dSep = _bytes('${'=' * width}\n');

  final timeStr = (timestamp ?? DateTime.now()).toString().substring(0, 19);

  final parts = <Uint8List>[
    _init,
    _setLeftMarginZero,
    _alignCenter,
    if (businessName.isNotEmpty) ...[
      _boldOn,
      _bytes('$businessName\n'),
      _boldOff,
    ],
    if (addrLine1 != null && addrLine1.isNotEmpty) _bytes('$addrLine1\n'),
    if (phoneNumber != null && phoneNumber.isNotEmpty) _bytes('Tel: $phoneNumber\n'),
    dSep,
    _boldOn,
    _sizeDouble,
    _bytes('*** $slipType ***\n'),
    _sizeNormal,
    _bytes('CASH DRAWER VOUCHER\n'),
    _boldOff,
    dSep,
    _alignLeft,
    _bytes('${padLine('Date & Time:', timeStr, width)}\n'),
    _bytes('${padLine('Shift #:', shiftNumber, width)}\n'),
    _bytes('${padLine('Terminal:', terminalName, width)}\n'),
    _bytes('${padLine('Cashier:', cashierName, width)}\n'),
    sep,
    _boldOn,
    _bytes('${padLine('Amount:', 'Rs ${amount.toStringAsFixed(2)}', width)}\n'),
    _boldOff,
    _bytes('${padLine('Reason:', reason, width)}\n'),
    if (notes != null && notes.trim().isNotEmpty) ...[
      _bytes('Notes: ${notes.trim()}\n'),
    ],
    sep,
    _bytes('\n\n'),
    _bytes('${padLine('Cashier Signature', 'Manager Signature', width)}\n'),
    _bytes('${padLine('_________________', '_________________', width)}\n'),
    _feed,
    _cut,
  ];

  return _concat(parts);
}

/// Builds the full End-of-Shift Z-Report thermal slip.
Uint8List buildShiftZReport({
  required String businessName,
  String? addrLine1,
  String? phoneNumber,
  required Map<String, dynamic> summary,
  String paperSize = PaperSize.mm80,
}) {
  final width = charsPerLine[paperSize] ?? 48;
  final sep = _bytes('${'-' * width}\n');
  final dSep = _bytes('${'=' * width}\n');

  String formatRs(num? amt) => 'Rs ${(amt ?? 0).toDouble().toStringAsFixed(2)}';
  double parseNum(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }
  double? parseNullableNum(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString());
  }
  int parseCount(dynamic val) {
    if (val == null) return 0;
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val.toString()) ?? 0;
  }
  String formatShortTs(dynamic raw) {
    if (raw == null) return '-';
    final s = raw.toString().trim();
    if (s.isEmpty) return '-';
    final hasZone = s.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(s);
    final parsed = DateTime.tryParse(s);
    if (parsed != null) {
      final dt = hasZone ? parsed.toLocal() : parsed;
      final y = dt.year.toString().padLeft(4, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$y-$m-$d $hh:$mm';
    }
    return s.length >= 16 ? s.substring(0, 16) : s;
  }

  final shiftNumber = summary['shift_number']?.toString() ?? 'SHIFT-UNKNOWN';
  final terminalName = summary['terminal_name']?.toString() ?? 'Primary Terminal';
  final terminalType = summary['terminal_type']?.toString() ?? 'Primary';
  final isTerminalReport = summary['is_terminal_report'] == true;
  final isOpenShift = summary['status']?.toString() == 'Open';
  final openedBy = summary['opened_by']?.toString() ?? 'Staff';
  final closedBy = summary['closed_by']?.toString() ??
      (isOpenShift ? 'Active' : 'Staff');
  final openedAt = formatShortTs(summary['opened_at']);
  final closedAt = summary['closed_at'] != null
      ? formatShortTs(summary['closed_at'])
      : (isOpenShift ? 'In Progress' : '-');

  final openingFloat = parseNum(summary['opening_float']);
  final cashIn = parseNum(summary['cash_in']);
  final cashOut = parseNum(summary['cash_out']);
  final cashSales = parseNum(summary['cash_sales']);
  final cashOrders = parseCount(summary['cash_order_count']);
  final cashRefunds = parseNum(summary['cash_refunds']);
  final cashRefundCnt = parseCount(summary['cash_refund_count']);

  final computedExpectedCash =
      openingFloat + cashIn - cashOut + cashSales - cashRefunds;
  final expectedCash =
      parseNullableNum(summary['expected_cash']) ?? computedExpectedCash;
  final actualCash = parseNullableNum(summary['actual_cash']);
  final discrepancy = parseNullableNum(summary['discrepancy']);

  final cardSales = parseNum(summary['card_sales']);
  final cardOrders = parseCount(summary['card_order_count']);
  final upiSales = parseNum(summary['upi_sales']);
  final upiOrders = parseCount(summary['upi_order_count']);
  final otherSales = parseNum(summary['other_sales']);
  final otherOrders = parseCount(summary['other_order_count']);

  final breakdownList = <Map<String, dynamic>>[];
  final rawBreakdown = summary['payment_breakdown'];
  if (rawBreakdown is List) {
    for (final entry in rawBreakdown) {
      if (entry is Map) {
        breakdownList.add(Map<String, dynamic>.from(entry));
      }
    }
  }

  final grossSales = parseNullableNum(summary['gross_sales']) ??
      (cashSales + cardSales + upiSales + otherSales);
  final totalRefunds =
      parseNullableNum(summary['total_refunds']) ?? cashRefunds;
  final netSales =
      parseNullableNum(summary['net_sales']) ?? (grossSales - totalRefunds);

  String discrepancyLabel = '[BALANCED]';
  if (discrepancy != null) {
    if (discrepancy > 0.005) {
      discrepancyLabel = '[OVER +${formatRs(discrepancy)}]';
    } else if (discrepancy < -0.005) {
      discrepancyLabel = '[SHORT -${formatRs(discrepancy.abs())}]';
    }
  }

  final parts = <Uint8List>[
    _init,
    _setLeftMarginZero,
    _alignCenter,
    if (businessName.isNotEmpty) ...[
      _boldOn,
      _bytes('$businessName\n'),
      _boldOff,
    ],
    if (addrLine1 != null && addrLine1.isNotEmpty) _bytes('$addrLine1\n'),
    if (phoneNumber != null && phoneNumber.isNotEmpty) _bytes('Tel: $phoneNumber\n'),
    dSep,
    _boldOn,
    _sizeDouble,
    _bytes(isTerminalReport ? 'TERMINAL Z-REPORT\n' : '*** SHIFT Z-REPORT ***\n'),
    _sizeNormal,
    _bytes(isTerminalReport
        ? 'TERMINAL SHIFT (${terminalType.toUpperCase()})\n'
        : 'END OF SHIFT RECONCILIATION\n'),
    _boldOff,
    dSep,
    _alignLeft,
    _bytes('${padLine('Shift #:', shiftNumber, width)}\n'),
    _bytes('${padLine('Terminal:', isTerminalReport ? '$terminalName ($terminalType)' : terminalName, width)}\n'),
    _bytes('${padLine('Opened At:', openedAt, width)}\n'),
    _bytes('${padLine('Closed At:', closedAt, width)}\n'),
    _bytes('${padLine('Opened By:', openedBy, width)}\n'),
    _bytes('${padLine('Closed By:', closedBy, width)}\n'),
    sep,
    _boldOn,
    _bytes('--- CASH RECONCILIATION ---\n'),
    _boldOff,
    _bytes('${padLine('Opening Float:', formatRs(openingFloat), width)}\n'),
    _bytes('${padLine('(+) Cash In / Float In:', formatRs(cashIn), width)}\n'),
    _bytes('${padLine('(-) Cash Out / Payouts:', formatRs(cashOut), width)}\n'),
    _bytes('${padLine('(+) Cash Sales ($cashOrders orders):', formatRs(cashSales), width)}\n'),
    _bytes('${padLine('(-) Cash Refunds ($cashRefundCnt refunds):', formatRs(cashRefunds), width)}\n'),
    sep,
    _boldOn,
    _bytes('${padLine('Expected in Drawer:', formatRs(expectedCash), width)}\n'),
    if (actualCash != null)
      _bytes('${padLine('Actual Counted Cash:', formatRs(actualCash), width)}\n'),
    if (discrepancy != null)
      _bytes('${padLine('Discrepancy (Variance):', discrepancyLabel, width)}\n'),
    _boldOff,
    sep,
  ];

  if (isTerminalReport) {
    parts.addAll([
      _boldOn,
      _bytes('--- PAYMENT DETAILS ---\n'),
      _boldOff,
    ]);
    if (breakdownList.isNotEmpty) {
      for (final item in breakdownList) {
        final pmName = item['payment_method']?.toString() ?? 'Cash';
        final cnt = parseCount(item['order_count']);
        final amt = parseNum(item['total_amount']);
        parts.add(_bytes('${padLine('$pmName ($cnt orders):', formatRs(amt), width)}\n'));
      }
    } else if (cashOrders > 0 || cardOrders > 0 || upiOrders > 0 || otherOrders > 0 || grossSales > 0) {
      if (cashSales > 0 || cashOrders > 0) {
        parts.add(_bytes('${padLine('Cash ($cashOrders orders):', formatRs(cashSales), width)}\n'));
      }
      if (cardSales > 0 || cardOrders > 0) {
        parts.add(_bytes('${padLine('Credit Card ($cardOrders orders):', formatRs(cardSales), width)}\n'));
      }
      if (upiSales > 0 || upiOrders > 0) {
        parts.add(_bytes('${padLine('UPI / QR Pay ($upiOrders orders):', formatRs(upiSales), width)}\n'));
      }
      if (otherSales > 0 || otherOrders > 0) {
        parts.add(_bytes('${padLine(otherOrders > 0 ? 'Other Non-Cash ($otherOrders orders):' : 'Other Non-Cash:', formatRs(otherSales), width)}\n'));
      }
    } else {
      parts.add(_bytes('No payments recorded on terminal\n'));
    }
  } else {
    final customMethods = breakdownList.where((item) {
      final pm = (item['payment_method']?.toString() ?? '').trim().toLowerCase();
      return pm != 'cash' && !pm.contains('card') && !pm.contains('upi') && !pm.contains('qr');
    }).toList();

    parts.addAll([
      _boldOn,
      _bytes('--- OTHER PAYMENT METHODS ---\n'),
      _boldOff,
      _bytes('${padLine('Credit Card ($cardOrders orders):', formatRs(cardSales), width)}\n'),
      _bytes('${padLine('UPI / QR Pay ($upiOrders orders):', formatRs(upiSales), width)}\n'),
      if (customMethods.isNotEmpty)
        for (final item in customMethods)
          _bytes('${padLine('${item['payment_method']} (${parseCount(item['order_count'])} orders):', formatRs(parseNum(item['total_amount'])), width)}\n')
      else if (otherSales > 0 || otherOrders > 0)
        _bytes('${padLine(otherOrders > 0 ? 'Other Non-Cash ($otherOrders orders):' : 'Other Non-Cash:', formatRs(otherSales), width)}\n'),
    ]);
  }

  parts.addAll([
    sep,
    _boldOn,
    _bytes('--- TOTAL SHIFT REVENUE ---\n'),
    _bytes('${padLine('Gross Sales:', formatRs(grossSales), width)}\n'),
    _bytes('${padLine('Total Refunds:', formatRs(totalRefunds), width)}\n'),
    _bytes('${padLine('Net Sales:', formatRs(netSales), width)}\n'),
    _boldOff,
  ]);

  // Denominations breakdown if present
  final denoms = summary['denominations'];
  if (denoms is Map && denoms.isNotEmpty) {
    parts.addAll([
      sep,
      _boldOn,
      _bytes('--- DENOMINATION BREAKDOWN ---\n'),
      _boldOff,
    ]);
    denoms.forEach((key, count) {
      final cnt = int.tryParse(count.toString()) ?? 0;
      if (cnt > 0) {
        final dVal = double.tryParse(key.toString()) ?? 0;
        final subtotal = dVal * cnt;
        parts.add(_bytes('${padLine('Rs $key x $cnt', formatRs(subtotal), width)}\n'));
      }
    });
  }

  if (summary['closing_notes'] != null && summary['closing_notes'].toString().trim().isNotEmpty) {
    parts.addAll([
      sep,
      _bytes('Notes: ${summary['closing_notes']}\n'),
    ]);
  }

  parts.addAll([
    sep,
    _bytes('\n\n'),
    _bytes('${padLine('Cashier Signature', 'Manager Signature', width)}\n'),
    _bytes('${padLine('_________________', '_________________', width)}\n'),
    _feed,
    _cut,
  ]);

  return _concat(parts);
}

/// Builds thermal print bytes for Daily Consolidated Cash Report across all shifts for a date.
Uint8List buildDailyConsolidatedReport({
  required String businessName,
  String? addrLine1,
  String? phoneNumber,
  required String targetDate,
  required Map<String, dynamic> summary,
  required List<dynamic> shifts,
  String paperSize = PaperSize.mm80,
}) {
  final width = charsPerLine[paperSize] ?? 48;
  final sep = _bytes('${'-' * width}\n');
  final dSep = _bytes('${'=' * width}\n');

  String formatRs(num? amt) => 'Rs ${(amt ?? 0).toDouble().toStringAsFixed(2)}';
  double parseNum(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }
  double? parseNullableNum(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString());
  }

  final totalShifts = summary['total_shifts'] ?? shifts.length;
  final totalOpeningFloat = parseNum(summary['total_opening_float']);
  final totalCashIn = parseNum(summary['total_cash_in']);
  final totalCashOut = parseNum(summary['total_cash_out']);
  final totalCashSales = parseNum(summary['total_cash_sales']);
  final totalCashRefunds = parseNum(summary['total_cash_refunds']);
  final totalCardSales = parseNum(summary['total_card_sales']);
  final totalUpiSales = parseNum(summary['total_upi_sales']);
  final totalOtherSales = parseNum(summary['total_other_sales']);
  final totalGrossSales = parseNullableNum(summary['total_gross_sales']) ??
      (totalCashSales + totalCardSales + totalUpiSales + totalOtherSales);
  final totalAllRefunds =
      parseNullableNum(summary['total_refunds']) ?? totalCashRefunds;
  final totalNetSales = parseNullableNum(summary['total_net_sales']) ??
      (totalGrossSales - totalAllRefunds);
  final totalExpectedCash = parseNullableNum(summary['total_expected_cash']) ??
      (totalOpeningFloat +
          totalCashIn -
          totalCashOut +
          totalCashSales -
          totalCashRefunds);
  final totalActualCash = parseNum(summary['total_actual_cash']);
  final totalDiscrepancy = parseNum(summary['total_discrepancy']);

  String discrepancyLabel = '[BALANCED]';
  if (totalDiscrepancy > 0.005) {
    discrepancyLabel = '[OVER +${formatRs(totalDiscrepancy)}]';
  } else if (totalDiscrepancy < -0.005) {
    discrepancyLabel = '[SHORT -${formatRs(totalDiscrepancy.abs())}]';
  }

  final parts = <Uint8List>[
    _init,
    _setLeftMarginZero,
    _alignCenter,
    if (businessName.isNotEmpty) ...[
      _boldOn,
      _bytes('$businessName\n'),
      _boldOff,
    ],
    if (addrLine1 != null && addrLine1.isNotEmpty) _bytes('$addrLine1\n'),
    if (phoneNumber != null && phoneNumber.isNotEmpty) _bytes('Tel: $phoneNumber\n'),
    dSep,
    _boldOn,
    _sizeDouble,
    _bytes('DAILY CASH REPORT\n'),
    _sizeNormal,
    _bytes('CONSOLIDATED ALL SHIFTS\n'),
    _boldOff,
    dSep,
    _alignLeft,
    _bytes('${padLine('Business Date:', targetDate, width)}\n'),
    _bytes('${padLine('Total Shifts:', '$totalShifts', width)}\n'),
    _bytes('${padLine('Printed At:', DateTime.now().toString().substring(0, 16), width)}\n'),
    sep,
    _boldOn,
    _bytes('--- CONSOLIDATED TOTALS ---\n'),
    _boldOff,
    _bytes('${padLine('Total Opening Floats:', formatRs(totalOpeningFloat), width)}\n'),
    _bytes('${padLine('(+) Total Cash In:', formatRs(totalCashIn), width)}\n'),
    _bytes('${padLine('(-) Total Cash Out:', formatRs(totalCashOut), width)}\n'),
    _bytes('${padLine('(+) Total Cash Sales:', formatRs(totalCashSales), width)}\n'),
    _bytes('${padLine('(-) Total Cash Refunds:', formatRs(totalCashRefunds), width)}\n'),
    sep,
    _boldOn,
    _bytes('${padLine('Net Expected Cash:', formatRs(totalExpectedCash), width)}\n'),
    _bytes('${padLine('Total Counted Cash:', formatRs(totalActualCash), width)}\n'),
    _bytes('${padLine('Net Discrepancy:', discrepancyLabel, width)}\n'),
    _boldOff,
    sep,
    _boldOn,
    _bytes('--- DAILY SALES REVENUE ---\n'),
    _boldOff,
    if (totalCardSales > 0)
      _bytes('${padLine('Total Card Sales:', formatRs(totalCardSales), width)}\n'),
    if (totalUpiSales > 0)
      _bytes('${padLine('Total UPI / QR Sales:', formatRs(totalUpiSales), width)}\n'),
    if (totalOtherSales > 0)
      _bytes('${padLine('Total Other Non-Cash:', formatRs(totalOtherSales), width)}\n'),
    _boldOn,
    _bytes('${padLine('Total Gross Sales:', formatRs(totalGrossSales), width)}\n'),
    _bytes('${padLine('Total Refunds:', formatRs(totalAllRefunds), width)}\n'),
    _bytes('${padLine('Total Net Sales:', formatRs(totalNetSales), width)}\n'),
    _boldOff,
  ];

  if (shifts.isNotEmpty) {
    parts.addAll([
      sep,
      _boldOn,
      _bytes('--- SHIFT SUMMARY BREAKDOWN ---\n'),
      _boldOff,
    ]);
    for (final s in shifts) {
      if (s is! Map) continue;
      final sNum = s['shift_number']?.toString() ?? '#';
      final sStatus = s['status']?.toString() ?? '';
      final exp = parseNum(s['expected_cash']);
      final act = parseNullableNum(s['actual_cash']);
      final disc = parseNullableNum(s['discrepancy']);

      String dText = sStatus == 'Open'
          ? '[ACTIVE]'
          : (disc != null && disc.abs() < 0.01
              ? 'BAL'
              : (disc != null && disc > 0
                  ? '+${formatRs(disc)}'
                  : '-${formatRs((disc ?? 0).abs())}'));
      parts.add(_bytes('${padLine('Shift $sNum ($sStatus):', dText, width)}\n'));
      parts.add(_bytes('${padLine('  Exp: ${formatRs(exp)}', 'Act: ${act != null ? formatRs(act) : "Pending"}', width)}\n'));
    }
  }

  parts.addAll([
    sep,
    _bytes('\n\n'),
    _bytes('${padLine('Manager Signature', 'Auditor Signature', width)}\n'),
    _bytes('${padLine('_________________', '_________________', width)}\n'),
    _feed,
    _cut,
  ]);

  return _concat(parts);
}
