import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../config/theme.dart';

/// Google ML Kit + CameraX tabanlı canlı barkod tarama bileşeni.
///
/// Yalnızca gıda ambalajlarında kullanılan perakende barkod biçimlerini
/// (EAN-13, EAN-8, UPC-A, UPC-E, ITF-14) dinler; paket üzerindeki rastgele
/// QR kodlarının yanlış tetiklenmesini önler.
class BarcodeCameraView extends StatefulWidget {
  const BarcodeCameraView({
    super.key,
    required this.onBarcodeDetected,
    required this.onClose,
  });

  final ValueChanged<String> onBarcodeDetected;
  final VoidCallback onClose;

  @override
  State<BarcodeCameraView> createState() => _BarcodeCameraViewState();
}

class _BarcodeCameraViewState extends State<BarcodeCameraView> {
  late final MobileScannerController _controller;
  bool _hasHandledDetection = false;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const <BarcodeFormat>[
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.itf14,
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasHandledDetection) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.replaceAll(RegExp(r'[\s\-]'), '');
      if (raw != null && RegExp(r'^\d{8,14}$').hasMatch(raw)) {
        _hasHandledDetection = true;
        _controller.stop();
        widget.onBarcodeDetected(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 260,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              placeholderBuilder: (_) => ColoredBox(
                color: theme.colorScheme.surfaceContainerHighest,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Kamera başlatılıyor...'),
                    ],
                  ),
                ),
              ),
              errorBuilder: (_, error) => _CameraErrorView(
                error: error,
                onClose: widget.onClose,
              ),
              overlayBuilder: (_, _) => IgnorePointer(
                child: Center(
                  child: Container(
                    width: 248,
                    height: 122,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: AppTheme.mintAccent,
                        width: 2.5,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.mintAccent.withValues(alpha: 0.28),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Üst sağ kontroller: fener + kamerayı kapat
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: [
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _controller,
                    builder: (_, state, _) {
                      if (state.torchState == TorchState.unavailable) {
                        return const SizedBox.shrink();
                      }
                      final isTorchOn = state.torchState == TorchState.on;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: IconButton.filledTonal(
                          tooltip: isTorchOn ? 'Feneri kapat' : 'Feneri aç',
                          onPressed: _controller.toggleTorch,
                          icon: Icon(
                            isTorchOn ? Icons.flash_on : Icons.flash_off,
                          ),
                        ),
                      );
                    },
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Kamerayı kapat',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),

            // Alt yönlendirme etiketi
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Ürün barkodunu çerçevenin içine tutun',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraErrorView extends StatelessWidget {
  const _CameraErrorView({
    required this.error,
    required this.onClose,
  });

  final MobileScannerException error;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'Kamera izni verilmedi. İzin verebilir veya aşağıdan barkodu manuel girebilirsiniz.',
      MobileScannerErrorCode.unsupported =>
        'Bu cihazda veya tarayıcıda kamera barkod tarama desteklenmiyor. Aşağıdan manuel barkod girebilirsiniz.',
      _ =>
        'Kamera başlatılamadı (${error.errorCode.name}). Aşağıdan manuel barkod girebilirsiniz.',
    };

    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.no_photography_outlined,
              size: 40,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onClose,
              child: const Text('Kamerayı Kapat'),
            ),
          ],
        ),
      ),
    );
  }
}
