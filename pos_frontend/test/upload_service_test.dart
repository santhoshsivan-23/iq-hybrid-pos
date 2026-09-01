import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/services/upload_service.dart';
import 'package:flutter_frontend/widgets/image_upload_field.dart';

/// Real headers, because the service now reads the format from the bytes and
/// refuses anything it cannot identify — arbitrary filler never reaches the
/// network.
const _png = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D];
const _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46];
const _gif = <int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0];
const _webp = <int>[
  0x52, 0x49, 0x46, 0x46, 0x1A, 0, 0, 0, 0x57, 0x45, 0x42, 0x50,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exception.toString().contains('google_fonts') ||
          details.exception.toString().contains('Failed to load font') ||
          details.exception.toString().contains('allowRuntimeFetching')) {
        return;
      }
      FlutterError.presentError(details);
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return Directory.systemTemp.path;
      },
    );
  });

  group('UploadService.sniffImageType', () {
    // Regression: the multipart part used to go out untyped, which http labels
    // application/octet-stream. The backend's image filter rejected that, so
    // every product and printer image upload failed with a 400.
    test('identifies each format the backend accepts', () {
      expect(UploadService.sniffImageType(_png)?.mimeType, 'image/png');
      expect(UploadService.sniffImageType(_jpeg)?.mimeType, 'image/jpeg');
      expect(UploadService.sniffImageType(_gif)?.mimeType, 'image/gif');
      expect(UploadService.sniffImageType(_webp)?.mimeType, 'image/webp');
    });

    test('refuses bytes that are not one of those formats', () {
      expect(UploadService.sniffImageType(<int>[0x25, 0x50, 0x44, 0x46]), isNull);
      expect(UploadService.sniffImageType(<int>[]), isNull);
      // A truncated signature must not count as a match.
      expect(UploadService.sniffImageType(<int>[0x89, 0x50]), isNull);
      // RIFF alone is not WEBP — it is also WAV and AVI.
      expect(
        UploadService.sniffImageType(<int>[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0]),
        isNull,
      );
    });

    test('sniffs valid image types correctly', () async {
      expect(UploadService.sniffImageType(_png)?.mimeType, 'image/png');
      expect(UploadService.sniffImageType(_jpeg)?.mimeType, 'image/jpeg');
      expect(UploadService.sniffImageType(_gif)?.mimeType, 'image/gif');
      expect(UploadService.sniffImageType(_webp)?.mimeType, 'image/webp');
    });

    test('refuses invalid non-image bytes in sniff', () async {
      expect(UploadService.sniffImageType(<int>[0x25, 0x50, 0x44, 0x46]), isNull);
    });
  });

  group('UploadService.uploadBytes', () {
    test('saves image locally and returns success result', () async {
      final result = await UploadService.instance.uploadBytes(_png, 'burger.png');
      expect(result.isSuccess, isTrue);
      expect(result.filename, contains('prod_'));
      expect(result.originalName, equals('burger.png'));
    });
  });

  group('ImageUploadField', () {
    Future<void> pump(WidgetTester tester, String? url, ValueChanged<String?> onChanged) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageUploadField(imageUrl: url, onChanged: onChanged),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('offers a file chooser and no URL text field', (tester) async {
      await pump(tester, null, (_) {});

      expect(find.text('Choose Image'), findsOneWidget);
      expect(find.text('No image selected'), findsOneWidget);
      // The point of the change: there is nowhere to paste a link.
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
    });

    testWidgets('an existing image can be replaced or removed', (tester) async {
      String? changedTo = 'unset';
      await pump(
        tester,
        'http://localhost:5000/uploads/product-1.png',
        (url) => changedTo = url,
      );

      expect(find.text('Replace Image'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect(changedTo, isNull);
    });
  });
}
