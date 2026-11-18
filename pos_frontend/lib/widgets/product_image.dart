import 'dart:io';

import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../models/product_model.dart';
import '../services/image_sync_service.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT IMAGE WIDGET
//
//  Displays a product image with a three-tier strategy:
//    1. Local file (localImagePath in Android/desktop storage) —
//       offline-capable, zero network requests.
//    2. Remote URL (resolvedImageUrl) — fallback ONLY when the
//       local file is unavailable (e.g., transient download failure).
//    3. Caller-supplied fallback widget (emoji placeholder, icon…) —
//       ensures no broken image icon is ever displayed.
//
//  Uses `gaplessPlayback: true` so switching to freshly synced local
//  image paths never flashes a blank or broken frame during refresh.
// ══════════════════════════════════════════════════════

class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.product,
    this.fit = BoxFit.cover,
    required this.fallback,
    this.borderRadius,
  });

  final ProductModel product;
  final BoxFit fit;

  /// Shown when neither a local file nor the remote URL produces an image.
  final Widget fallback;

  /// Applied to both the local-file and network images. Clip is done here so
  /// callers do not need a wrapping `ClipRRect`.
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final remoteUrl = product.resolvedImageUrl;

    // Product has no image configured → render fallback directly without
    // reading disk or network (prevents displaying deleted/stale images).
    if (remoteUrl == null || remoteUrl.isEmpty) {
      return fallback;
    }

    File? localFile;
    final localPath = product.localImagePath;

    if (localPath != null && localPath.isNotEmpty) {
      final file = File(localPath);
      if (file.existsSync() && file.lengthSync() > 0) {
        localFile = file;
      }
    }

    // If localPath was absent or points to a moved file, check the active local
    // cache directory for an exact URL-hash match.
    if (localFile == null) {
      final cachedPath = ImageSyncService.getCachedLocalPath(
        product.id,
        remoteUrl,
      );
      if (cachedPath != null && cachedPath.isNotEmpty) {
        final file = File(cachedPath);
        if (file.existsSync() && file.lengthSync() > 0) {
          localFile = file;
        }
      }
    }

    // ── Tier 1: local Android/desktop storage file ──────────
    if (localFile != null) {
      return _clip(
        Image.file(
          localFile,
          key: ValueKey(localFile.path),
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _networkOrFallback(remoteUrl),
        ),
      );
    }

    // ── Tier 2 + 3: network fallback then placeholder ───────
    return _networkOrFallback(remoteUrl);
  }

  Widget _networkOrFallback(String? url) {
    if (url != null && url.isNotEmpty) {
      return _clip(
        Image.network(
          url,
          headers: AppConstants.apiHeaders,
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }

  Widget _clip(Widget child) {
    final radius = borderRadius;
    if (radius == null) return child;
    return ClipRRect(borderRadius: radius, child: child);
  }
}
