import 'dart:io';
import 'dart:typed_data';

import '../models/receipt_model.dart';
import 'esc_pos.dart';

/// PowerShell raw-print helper script using C# winspool.drv P/Invoke.
///
/// Copied verbatim from `electron/printing/usbPrinter.js` so the bytes reach
/// the Windows spooler through the exact same RAW datatype path.
const String _psScriptContent = r'''
$code = @"
using System;
using System.Runtime.InteropServices;

public class RawPrinterHelper {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public class DOCINFOA {
        [MarshalAs(UnmanagedType.LPStr)]
        public string pDocName;
        [MarshalAs(UnmanagedType.LPStr)]
        public string pOutputFile;
        [MarshalAs(UnmanagedType.LPStr)]
        public string pDataType;
    }

    [DllImport("winspool.drv", EntryPoint = "OpenPrinterA", CharSet = CharSet.Ansi, SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool OpenPrinter([MarshalAs(UnmanagedType.LPStr)] string szPrinter, out IntPtr hPrinter, IntPtr pd);

    [DllImport("winspool.drv", EntryPoint = "ClosePrinter", SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool ClosePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", EntryPoint = "StartDocPrinterA", CharSet = CharSet.Ansi, SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool StartDocPrinter(IntPtr hPrinter, Int32 level, [In, MarshalAs(UnmanagedType.LPStruct)] DOCINFOA di);

    [DllImport("winspool.drv", EntryPoint = "EndDocPrinter", SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool EndDocPrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", EntryPoint = "StartPagePrinter", SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool StartPagePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", EntryPoint = "EndPagePrinter", SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool EndPagePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", EntryPoint = "WritePrinter", SetLastError = true, ExactSpelling = true, CallingConvention = CallingConvention.StdCall)]
    public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, Int32 dwCount, out Int32 dwWritten);

    public static bool SendBytesToPrinter(string szPrinterName, byte[] bytes) {
        IntPtr hPrinter = IntPtr.Zero;
        DOCINFOA di = new DOCINFOA();
        bool bSuccess = false;

        di.pDocName = "POS Receipt";
        di.pDataType = "RAW";

        if (OpenPrinter(szPrinterName.Normalize(), out hPrinter, IntPtr.Zero)) {
            if (StartDocPrinter(hPrinter, 1, di)) {
                if (StartPagePrinter(hPrinter)) {
                    IntPtr pUnmanagedBytes = Marshal.AllocCoTaskMem(bytes.Length);
                    Marshal.Copy(bytes, 0, pUnmanagedBytes, bytes.Length);
                    Int32 dwWritten = 0;
                    bSuccess = WritePrinter(hPrinter, pUnmanagedBytes, bytes.Length, out dwWritten);
                    Marshal.FreeCoTaskMem(pUnmanagedBytes);
                    EndPagePrinter(hPrinter);
                }
                EndDocPrinter(hPrinter);
            }
            ClosePrinter(hPrinter);
        }
        return bSuccess;
    }
}
"@

Add-Type -TypeDefinition $code
$bytes = [System.IO.File]::ReadAllBytes($args[0])
$success = [RawPrinterHelper]::SendBytesToPrinter($args[1], $bytes)
if (-not $success) {
    throw "Failed to send bytes to printer spooler."
}
''';

/// Direct port of `printViaUsb` from `electron/printing/usbPrinter.js`.
///
/// 1. Builds the exact ESC/POS raw buffer using the shared builder.
/// 2. Writes the buffer and PowerShell script to temp files.
/// 3. Runs PowerShell to push the raw bytes into the Windows printer queue.
Future<void> printViaUsb({
  required String deviceName,
  required ReceiptData receipt,
}) async {
  // 1. Build the exact ESC/POS raw buffer using the shared builder
  Uint8List buffer;
  try {
    buffer = await buildReceiptBuffer(receipt);
  } catch (err) {
    throw Exception('Failed to build ESC/POS buffer: $err');
  }

  // 2. Write the buffer and powershell script to temp files
  final tempDir = Directory.systemTemp.path;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final binPath = '$tempDir${Platform.pathSeparator}receipt-$stamp.bin';
  final scriptPath = '$tempDir${Platform.pathSeparator}print-raw-$stamp.ps1';

  try {
    await File(binPath).writeAsBytes(buffer, flush: true);
    await File(scriptPath).writeAsString(_psScriptContent, flush: true);
  } catch (err) {
    throw Exception('Failed to create print temp files: $err');
  }

  // 3. Execute powershell to send raw bytes to Windows printer queue
  try {
    final result = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        binPath,
        deviceName,
      ],
      runInShell: false,
    );

    if (result.exitCode != 0) {
      final stderr = (result.stderr ?? '').toString().trim();
      throw Exception(
          'USB printing failed: ${stderr.isNotEmpty ? stderr : 'exit code ${result.exitCode}'}');
    }
  } finally {
    // Cleanup temp files
    try {
      await File(binPath).delete();
    } catch (_) {}
    try {
      await File(scriptPath).delete();
    } catch (_) {}
  }
}
