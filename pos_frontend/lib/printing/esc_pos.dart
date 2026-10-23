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
  for (final item in items) {
    parts.add(_bytes(
        '${itemRow('${item.quantity}x', item.name, formatMoney(item.lineTotal), width)}\n'));
    for (final combo in item.comboItems) {
      parts.add(_bytes('  > ${combo.name}\n'));
    }
    for (final mod in item.selectedModifiers) {
      parts.add(_bytes('  > ${mod.name}\n'));
    }
  }

  parts.add(sep);

  // ── Subtotal ──
  if (order.subtotal != null) {
    parts.add(
        _bytes('${padLine('Subtotal', formatMoney(order.subtotal), width)}\n'));
  }

  // ── Tax (printed above discount section) ──
  final taxVal = order.taxAmount ?? 0;
  if (taxVal > 0) {
    final taxLabel = (order.taxPercentage != null && order.taxPercentage != 0)
        ? 'Tax (${jsNumberToString(order.taxPercentage!)}%)'
        : 'Tax';
    parts.add(_bytes(
        '${padLine(taxLabel, '+ ${formatMoney(taxVal)}', width)}\n'));
  }

  // ── Discount (only when > 0) ──
  final discVal = order.discount ?? 0;
  if (discVal > 0) {
    parts.add(_bytes(
        '${padLine('Discount', '- ${formatMoney(discVal)}', width)}\n'));
  }

  // ── Total ──
  parts.addAll([
    _boldOn,
    _bytes('${padLine('Total', formatMoney(order.total), width)}\n'),
    _boldOff,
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
  void addDishes(List<ReceiptItem> items, {bool isVoid = false}) {
    for (final item in items) {
      final voidBadge = isVoid ? ' [VOIDED]' : '';
      parts.addAll([
        _sizeDouble,
        _boldOn,
        _bytes('${item.quantity} x ${item.name}$voidBadge\n'),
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
      addDishes(receipt.voidedItems, isVoid: true);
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
