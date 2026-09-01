import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class UploadResult {
  final String? imageUrl;
  final String? filename;
  final String? originalName;
  final String? error;
  final bool cancelled;

  const UploadResult._({
    this.imageUrl,
    this.filename,
    this.originalName,
    this.error,
    this.cancelled = false,
  });

  const UploadResult.cancelled() : this._(cancelled: true);
  const UploadResult.failure(String message) : this._(error: message);
  const UploadResult.success({
    required String url,
    String? filename,
    String? originalName,
  }) : this._(imageUrl: url, filename: filename, originalName: originalName);

  bool get isSuccess => imageUrl != null;
}

class UploadService {
  UploadService._();
  static final UploadService instance = UploadService._();

  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp', 'gif'];
  static const int maxBytes = 10 * 1024 * 1024;

  Future<UploadResult> pickAndUploadImage() async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
        allowMultiple: false,
        withData: true,
      );
    } catch (e) {
      return UploadResult.failure('Could not open file picker: $e');
    }

    if (picked == null || picked.files.isEmpty) {
      return const UploadResult.cancelled();
    }

    final file = picked.files.first;
    final bytes = file.bytes;

    if (bytes == null || bytes.isEmpty) {
      return const UploadResult.failure('File is empty or unreadable.');
    }

    if (bytes.length > maxBytes) {
      return const UploadResult.failure('Image is larger than 10 MB.');
    }

    return uploadBytes(bytes, file.name);
  }

  static MediaType? sniffImageType(List<int> bytes) {
    bool startsWith(List<int> signature, [int offset = 0]) {
      if (bytes.length < offset + signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) return false;
      }
      return true;
    }

    if (startsWith([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return MediaType('image', 'png');
    }
    if (startsWith([0xFF, 0xD8, 0xFF])) {
      return MediaType('image', 'jpeg');
    }
    if (startsWith([0x47, 0x49, 0x46, 0x38])) {
      return MediaType('image', 'gif');
    }
    if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
        startsWith([0x57, 0x45, 0x42, 0x50], 8)) {
      return MediaType('image', 'webp');
    }
    return null;
  }

  Future<UploadResult> uploadBytes(List<int> bytes, String filename) async {
    try {
      final appDir = await getApplicationSupportDirectory();
      final imagesDir = Directory(p.join(appDir.path, 'pos_images'));
      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
      }

      final ext = p.extension(filename).isNotEmpty ? p.extension(filename) : '.png';
      final uniqueName = 'prod_${DateTime.now().millisecondsSinceEpoch}$ext';
      final targetFile = File(p.join(imagesDir.path, uniqueName));

      await targetFile.writeAsBytes(bytes);

      return UploadResult.success(
        url: targetFile.path,
        filename: uniqueName,
        originalName: filename,
      );
    } catch (e) {
      return UploadResult.failure('Failed to save image locally: $e');
    }
  }
}
