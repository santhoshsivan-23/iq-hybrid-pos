import 'dart:io';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/image_sync_service.dart';
import '../state/product_catalog.dart';

/// Displays product images strictly from local storage (matching POS Front-End).
/// Never falls back to `Image.network` during scroll/rebuild; downloads once
/// via [ImageSyncService.ensureCachedLocally] if missing on disk.
class ProductImage extends StatefulWidget {
  final ProductModel product;
  final BoxFit fit;
  final Widget fallback;
  final BorderRadius? borderRadius;

  const ProductImage({
    super.key,
    required this.product,
    this.fit = BoxFit.cover,
    required this.fallback,
    this.borderRadius,
  });

  @override
  State<ProductImage> createState() => _ProductImageState();
}

class _ProductImageState extends State<ProductImage> {
  String? _resolvedLocalPath;
  bool _downloadInitiated = false;

  @override
  void initState() {
    super.initState();
    _resolveOrCacheLocally();
  }

  @override
  void didUpdateWidget(covariant ProductImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product.id != widget.product.id ||
        oldWidget.product.imageUrl != widget.product.imageUrl ||
        oldWidget.product.localImagePath != widget.product.localImagePath) {
      _resolvedLocalPath = null;
      _downloadInitiated = false;
      _resolveOrCacheLocally();
    }
  }

  void _resolveOrCacheLocally() {
    final product = widget.product;
    final remoteUrl = product.resolvedImageUrl;

    if (remoteUrl == null || remoteUrl.isEmpty) {
      _resolvedLocalPath = null;
      return;
    }

    final directPath = product.localImagePath;
    if (directPath != null && directPath.isNotEmpty) {
      final file = File(directPath);
      if (file.existsSync() && file.lengthSync() > 0) {
        _resolvedLocalPath = directPath;
        return;
      }
    }

    final cached = ImageSyncService.getCachedLocalPath(product.id, remoteUrl);
    if (cached != null && cached.isNotEmpty) {
      final file = File(cached);
      if (file.existsSync() && file.lengthSync() > 0) {
        _resolvedLocalPath = cached;
        ProductCatalog.instance.attachLocalImagePath(product.id, cached);
        return;
      }
    }

    if (!_downloadInitiated) {
      _downloadInitiated = true;
      ImageSyncService.instance.ensureCachedLocally(product).then((savedPath) {
        if (savedPath != null && savedPath.isNotEmpty) {
          ProductCatalog.instance.attachLocalImagePath(product.id, savedPath);
          if (mounted) {
            setState(() {
              _resolvedLocalPath = savedPath;
            });
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_resolvedLocalPath != null) {
      final file = File(_resolvedLocalPath!);
      if (file.existsSync() && file.lengthSync() > 0) {
        return _clip(
          Image.file(
            file,
            key: ValueKey(_resolvedLocalPath),
            fit: widget.fit,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => widget.fallback,
          ),
        );
      }
    }

    return widget.fallback;
  }

  Widget _clip(Widget child) {
    final radius = widget.borderRadius;
    if (radius == null) return child;
    return ClipRRect(borderRadius: radius, child: child);
  }
}
