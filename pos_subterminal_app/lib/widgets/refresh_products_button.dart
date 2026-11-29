import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../services/settings_service.dart';
import '../state/product_catalog.dart';

/// App-bar action that runs a full product, modifier, local-image, and
/// settings refresh without blocking navigation or calling floor/table APIs.
class RefreshProductsButton extends StatefulWidget {
  final Future<void> Function()? alsoRefresh;

  const RefreshProductsButton({super.key, this.alsoRefresh});

  @override
  State<RefreshProductsButton> createState() => _RefreshProductsButtonState();
}

class _RefreshProductsButtonState extends State<RefreshProductsButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  bool _busyLocally = false;

  @override
  void initState() {
    super.initState();
    ProductCatalog.instance.addListener(_syncAnimationWithCatalog);
    if (ProductCatalog.instance.isRefreshing) _spin.repeat();
  }

  @override
  void dispose() {
    ProductCatalog.instance.removeListener(_syncAnimationWithCatalog);
    _spin.dispose();
    super.dispose();
  }

  void _syncAnimationWithCatalog() {
    if (!mounted) return;
    final busy = _busyLocally || ProductCatalog.instance.isRefreshing;
    if (busy && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!busy && _spin.isAnimating) {
      _spin.stop();
      _spin.reset();
    }
  }

  Future<void> _refresh() async {
    final catalog = ProductCatalog.instance;
    if (_busyLocally || catalog.isRefreshing) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyLocally = true);

    final results = await Future.wait<dynamic>([
      catalog.refresh(forceFull: true),
      SettingsService.instance.syncSettings(includeFloorTableFallback: false),
    ]);
    final ok = results[0] == true;
    final settingsRes = results[1] is Map<String, dynamic>
        ? results[1] as Map<String, dynamic>
        : <String, dynamic>{};

    if (ok) {
      await widget.alsoRefresh?.call();
    }

    if (!mounted) return;
    setState(() => _busyLocally = false);

    final settingsOk = settingsRes['success'] == true ||
        settingsRes['statusCode'] == 404;

    String snackText;
    Color? snackColor;
    if (ok && settingsOk) {
      snackText = 'Products and settings updated.';
      snackColor = AppConstants.greenDark;
    } else if (ok) {
      snackText = 'Products updated (settings sync needs retry).';
      snackColor = AppConstants.orange;
    } else {
      snackText = catalog.lastError ??
          'Unable to refresh products. Please try again.';
      snackColor = AppConstants.red;
    }

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(snackText),
        behavior: SnackBarBehavior.floating,
        backgroundColor: snackColor,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ProductCatalog.instance,
      builder: (context, _) {
        final busy = _busyLocally || ProductCatalog.instance.isRefreshing;
        if (busy && !_spin.isAnimating) {
          _spin.repeat();
        } else if (!busy && _spin.isAnimating) {
          _spin.stop();
          _spin.reset();
        }

        return IconButton(
          onPressed: busy ? null : _refresh,
          tooltip: busy ? 'Refreshing products…' : 'Refresh products',
          icon: RotationTransition(
            turns: _spin,
            child: const Icon(Icons.refresh_rounded),
          ),
        );
      },
    );
  }
}
