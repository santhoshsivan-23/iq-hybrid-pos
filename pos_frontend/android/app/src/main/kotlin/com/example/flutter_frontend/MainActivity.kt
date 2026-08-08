package com.example.flutter_frontend

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Android has no print spooler to hand a receipt to, so a USB printer
        // plugged into the device is driven directly. Registered on the
        // application context: the channel outlives a configuration change,
        // and its broadcast receivers must not hold this activity.
        val usbPrinter = UsbPrinterChannel(applicationContext)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UsbPrinterChannel.METHOD_CHANNEL
        ).setMethodCallHandler(usbPrinter)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UsbPrinterChannel.EVENT_CHANNEL
        ).setStreamHandler(usbPrinter)
    }
}
