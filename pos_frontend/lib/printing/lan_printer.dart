import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Direct port of `electron/printing/lanPrinter.js`.
///
/// Opens a raw TCP socket to the printer (typically port 9100), writes the
/// ESC/POS buffer and closes. A 5 second timeout guards the whole exchange,
/// matching the JavaScript behaviour and error message.
Future<void> sendToLanPrinter(
  String? ipAddress,
  int? port,
  Uint8List buffer,
) async {
  Socket? socket;
  try {
    socket = await Socket.connect(
      ipAddress ?? '',
      port ?? 9100,
      timeout: const Duration(seconds: 5),
    );
  } on TimeoutException {
    throw Exception('Connection to the printer timed out.');
  }

  try {
    socket.add(buffer);
    await socket.flush().timeout(
          const Duration(seconds: 5),
          onTimeout: () =>
              throw Exception('Connection to the printer timed out.'),
        );
    await socket.close();
  } catch (_) {
    socket.destroy();
    rethrow;
  }
}
