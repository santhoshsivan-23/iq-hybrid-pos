import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_frontend/services/upload_service.dart';
import 'package:flutter_frontend/widgets/image_upload_field.dart';

/// Multipart requests only reach a MockClient's handler as a finalized
/// http.Request, which is all these assertions need.
http.Client _client(http.Response Function(http.BaseRequest) respond) {
  return MockClient.streaming((request, _) async {
    final response = respond(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
    );
  });
}

void main() {
  group('UploadService.uploadBytes', () {
    test('returns the stored URL the backend generated', () async {
      late Uri seenUri;
      UploadService.instance.client = _client((request) {
        seenUri = request.url;
        return http.Response(
          jsonEncode({
            'success': true,
            'imageUrl': 'http://localhost:5000/uploads/product-123-456.png',
            'path': '/uploads/product-123-456.png',
            'filename': 'product-123-456.png',
          }),
          200,
        );
      });

      final result = await UploadService.instance.uploadBytes([1, 2, 3], 'burger.png');

      expect(result.isSuccess, isTrue);
      expect(result.imageUrl, 'http://localhost:5000/uploads/product-123-456.png');
      // The unique name comes from the server, never from the picked file.
      expect(result.filename, 'product-123-456.png');
      expect(result.originalName, 'burger.png');
      expect(seenUri.path, '/api/upload');
    });

    test('surfaces a rejection message from the backend', () async {
      UploadService.instance.client = _client(
        (_) => http.Response(
          jsonEncode({
            'success': false,
            'message': 'Only PNG, JPG, WEBP and GIF images are supported.',
          }),
          200,
        ),
      );

      final result = await UploadService.instance.uploadBytes([1, 2, 3], 'notes.txt');

      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Only PNG'));
    });

    test('reports a non-200 as a failure rather than throwing', () async {
      UploadService.instance.client = _client((_) => http.Response('boom', 500));

      final result = await UploadService.instance.uploadBytes([1, 2, 3], 'x.png');

      expect(result.isSuccess, isFalse);
      expect(result.error, contains('500'));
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
