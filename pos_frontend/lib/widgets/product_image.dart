import 'dart:io';

import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../models/product_model.dart';
import '../services/image_sync_service.dart';

// ══════════════════════════════════════════════════════
//  PRODUCT IMAGE WIDGET
//
//  Displays a product image with a three-tier fallback:
//    1. Local file (localImagePath) — offline-capable, no request
//    2. Remote URL (resolvedImageUrl) — used when local path is absent
//    3. Caller-supplied fallback widget (emoji placeholder, icon…)
//
//  All screens that show a product image use this widget so the
//  fallback order is defined exactly once and in one place.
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
    String? localPath = product.localImagePath;
    File? localFile;

    if (localPath != null && localPath.isNotEmpty) {
      final file = File(localPath);
      if (file.existsSync()) {
        localFile = file;
      }
    }

    // If localPath was absent or points to a non-existent file (e.g. path changed,
    // drive letter shifted, or database restored), check the active local cache directory.
    if (localFile == null) {
      final cachedPath = ImageSyncService.getCachedLocalPath(
        product.id,
        product.resolvedImageUrl,
      );
      if (cachedPath != null && cachedPath.isNotEmpty) {
        final file = File(cachedPath);
        if (file.existsSync()) {
          localFile = file;
        }
      }
    }

    final remoteUrl = product.resolvedImageUrl;

    // ── Tier 1: local file ──────────────────────────────────
    if (localFile != null) {
      return _clip(
        Image.file(
          localFile,
          fit: fit,
          errorBuilder: (_, _, _) => _networkOrFallback(remoteUrl),
        ),
      );
    }

    // ── Tier 2 + 3: network then fallback ───────────────────
    return _networkOrFallback(remoteUrl);
  }

  Widget _networkOrFallback(String? url) {
    if (url != null && url.isNotEmpty) {
      return _clip(
        Image.network(
          url,
          headers: AppConstants.apiHeaders,
          fit: fit,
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
