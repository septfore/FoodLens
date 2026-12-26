import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Kırpma ekranından dönen yüksek çözünürlüklü PNG görsel çıktısı.
class CroppedImageResult {
  const CroppedImageResult({
    required this.bytes,
    this.mimeType = 'image/png',
  });

  final Uint8List bytes;
  final String mimeType;
}

/// Paket fotoğrafını kırpmak ve gerekirse 90° döndürmek için tam ekran etkileşimli
/// kırpıcıyı açar. Kullanıcı iptal ederse `null` döner.
Future<CroppedImageResult?> showLabelCropScreen(
  BuildContext context, {
  required Uint8List imageBytes,
  String title = 'Etiketi Kırp',
}) {
  return Navigator.of(context).push<CroppedImageResult>(
    MaterialPageRoute<CroppedImageResult>(
      fullscreenDialog: true,
      builder: (_) => LabelCropScreen(
        imageBytes: imageBytes,
        title: title,
      ),
    ),
  );
}

/// Platform bağımsız (Android/iOS/Web) saf Flutter etiket kırpma & 90° döndürme
/// ekranı. Parlak kenarları ve gereksiz arka planı kırparak OCR/Vision doğruluğunu
/// belirgin biçimde artırır.
class LabelCropScreen extends StatefulWidget {
  const LabelCropScreen({
    super.key,
    required this.imageBytes,
    this.title = 'Etiketi Kırp',
  });

  final Uint8List imageBytes;
  final String title;

  @override
  State<LabelCropScreen> createState() => _LabelCropScreenState();
}

enum _DragHandle { none, move, topLeft, topRight, bottomLeft, bottomRight }

class _LabelCropScreenState extends State<LabelCropScreen> {
  ui.Image? _decodedImage;
  int _quarterTurns = 0; // 0, 1, 2, 3 (saat yönünde 90° adımlar)
  // Normalize edilmiş (0..1) kırpma dikdörtgeni (döndürülmüş görsel üzerinde)
  Rect _cropNorm = const Rect.fromLTWH(0.06, 0.10, 0.88, 0.80);
  _DragHandle _activeHandle = _DragHandle.none;
  Offset? _lastPanPos;
  bool _isExporting = false;
  String? _loadError;

  static const double _minSizeNorm = 0.14;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _decodedImage = frame.image);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadError = 'Görsel kırpma için açılamadı.');
    }
  }

  Size get _rotatedSize {
    final img = _decodedImage;
    if (img == null) return const Size(1, 1);
    final odd = _quarterTurns % 2 == 1;
    return Size(
      (odd ? img.height : img.width).toDouble(),
      (odd ? img.width : img.height).toDouble(),
    );
  }

  Rect _computeDisplayRect(Size viewport) {
    final imgSize = _rotatedSize;
    final scale = math.min(
      viewport.width / imgSize.width,
      viewport.height / imgSize.height,
    );
    final w = imgSize.width * scale;
    final h = imgSize.height * scale;
    return Rect.fromLTWH(
      (viewport.width - w) / 2,
      (viewport.height - h) / 2,
      w,
      h,
    );
  }

  Rect _normToScreen(Rect norm, Rect display) {
    return Rect.fromLTRB(
      display.left + norm.left * display.width,
      display.top + norm.top * display.height,
      display.left + norm.right * display.width,
      display.top + norm.bottom * display.height,
    );
  }

  _DragHandle _hitTestHandle(Offset localPos, Rect cropScreen) {
    const cornerRadius = 32.0;
    if ((localPos - cropScreen.topLeft).distance <= cornerRadius) {
      return _DragHandle.topLeft;
    }
    if ((localPos - cropScreen.topRight).distance <= cornerRadius) {
      return _DragHandle.topRight;
    }
    if ((localPos - cropScreen.bottomLeft).distance <= cornerRadius) {
      return _DragHandle.bottomLeft;
    }
    if ((localPos - cropScreen.bottomRight).distance <= cornerRadius) {
      return _DragHandle.bottomRight;
    }
    if (cropScreen.contains(localPos)) {
      return _DragHandle.move;
    }
    return _DragHandle.none;
  }

  void _onPanStart(DragStartDetails details, Rect display) {
    final cropScreen = _normToScreen(_cropNorm, display);
    _activeHandle = _hitTestHandle(details.localPosition, cropScreen);
    _lastPanPos = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details, Rect display) {
    if (_activeHandle == _DragHandle.none || _lastPanPos == null) return;
    final delta = details.localPosition - _lastPanPos!;
    _lastPanPos = details.localPosition;

    final dx = delta.dx / display.width;
    final dy = delta.dy / display.height;

    double l = _cropNorm.left;
    double t = _cropNorm.top;
    double r = _cropNorm.right;
    double b = _cropNorm.bottom;

    switch (_activeHandle) {
      case _DragHandle.move:
        final w = r - l;
        final h = b - t;
        l = (l + dx).clamp(0.0, 1.0 - w);
        t = (t + dy).clamp(0.0, 1.0 - h);
        r = l + w;
        b = t + h;
      case _DragHandle.topLeft:
        l = (l + dx).clamp(0.0, r - _minSizeNorm);
        t = (t + dy).clamp(0.0, b - _minSizeNorm);
      case _DragHandle.topRight:
        r = (r + dx).clamp(l + _minSizeNorm, 1.0);
        t = (t + dy).clamp(0.0, b - _minSizeNorm);
      case _DragHandle.bottomLeft:
        l = (l + dx).clamp(0.0, r - _minSizeNorm);
        b = (b + dy).clamp(t + _minSizeNorm, 1.0);
      case _DragHandle.bottomRight:
        r = (r + dx).clamp(l + _minSizeNorm, 1.0);
        b = (b + dy).clamp(t + _minSizeNorm, 1.0);
      case _DragHandle.none:
        return;
    }

    setState(() => _cropNorm = Rect.fromLTRB(l, t, r, b));
  }

  void _onPanEnd(DragEndDetails _) {
    _activeHandle = _DragHandle.none;
    _lastPanPos = null;
  }

  Future<void> _exportCropped() async {
    final img = _decodedImage;
    if (img == null || _isExporting) return;

    setState(() => _isExporting = true);
    try {
      final rotSize = _rotatedSize;
      final cropPx = Rect.fromLTRB(
        _cropNorm.left * rotSize.width,
        _cropNorm.top * rotSize.height,
        _cropNorm.right * rotSize.width,
        _cropNorm.bottom * rotSize.height,
      );

      // Metin keskinliğini koruyarak en uzun kenarı 1600 px ile sınırla
      const maxEdge = 1600.0;
      final longest = math.max(cropPx.width, cropPx.height);
      final scale = longest > maxEdge ? (maxEdge / longest) : 1.0;
      final outW = math.max(1, (cropPx.width * scale).round());
      final outH = math.max(1, (cropPx.height * scale).round());

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.scale(scale, scale);
      canvas.translate(-cropPx.left, -cropPx.top);

      // Saat yönünde `_quarterTurns * 90°` döndürülmüş koordinat uzayı
      switch (_quarterTurns % 4) {
        case 1:
          canvas.translate(img.height.toDouble(), 0);
          canvas.rotate(math.pi / 2);
        case 2:
          canvas.translate(img.width.toDouble(), img.height.toDouble());
          canvas.rotate(math.pi);
        case 3:
          canvas.translate(0, img.width.toDouble());
          canvas.rotate(-math.pi / 2);
        default:
          break;
      }

      canvas.drawImage(
        img,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.high,
      );

      final picture = recorder.endRecording();
      final rendered = await picture.toImage(outW, outH);
      final byteData = await rendered.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      picture.dispose();

      if (!mounted) return;
      if (byteData == null) {
        Navigator.of(context).pop(
          CroppedImageResult(bytes: widget.imageBytes, mimeType: 'image/jpeg'),
        );
        return;
      }
      Navigator.of(context).pop(
        CroppedImageResult(
          bytes: byteData.buffer.asUint8List(),
          mimeType: 'image/png',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      // Kırpma başarısız olursa orijinal görselle güvenle devam et
      Navigator.of(context).pop(
        CroppedImageResult(bytes: widget.imageBytes, mimeType: 'image/jpeg'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: _isExporting
                ? null
                : () => setState(() {
                    _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
                  }),
            child: const Text(
              'Tümünü Seç',
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'Köşeleri sürükleyerek yalnızca "İçindekiler" ve "Besin Değerleri" '
              'alanını seçin — daha keskin okuma sağlar.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white70,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: _loadError != null
                ? Center(
                    child: Text(
                      _loadError!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  )
                : _decodedImage == null
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : Padding(
                    padding: const EdgeInsets.all(14),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final viewport = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final display = _computeDisplayRect(viewport);
                        final cropScreen = _normToScreen(_cropNorm, display);

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (d) => _onPanStart(d, display),
                          onPanUpdate: (d) => _onPanUpdate(d, display),
                          onPanEnd: _onPanEnd,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fromRect(
                                rect: display,
                                child: RotatedBox(
                                  quarterTurns: _quarterTurns,
                                  child: RawImage(
                                    image: _decodedImage,
                                    fit: BoxFit.fill,
                                  ),
                                ),
                              ),
                              CustomPaint(
                                painter: _CropOverlayPainter(
                                  cropRect: cropScreen,
                                  accentColor: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF111827),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white30),
                    ),
                    onPressed: _isExporting
                        ? null
                        : () => setState(() {
                            _quarterTurns = (_quarterTurns + 1) % 4;
                          }),
                    icon: const Icon(Icons.rotate_right, size: 18),
                    label: const Text('90° Döndür'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: (_decodedImage == null || _isExporting)
                        ? null
                        : _exportCropped,
                    icon: _isExporting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.crop, size: 18),
                    label: Text(
                      _isExporting ? 'Kırpılıyor...' : 'Kırp ve Oku',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({
    required this.cropRect,
    required this.accentColor,
  });

  final Rect cropRect;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Dış alanı karart
    final fullPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final holePath = Path()..addRect(cropRect);
    final overlayPath = Path.combine(
      PathOperation.difference,
      fullPath,
      holePath,
    );
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    // Kırpma çerçevesi
    canvas.drawRect(
      cropRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // 3×3 hizalama ızgarası
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..strokeWidth = 1;
    final thirdW = cropRect.width / 3;
    final thirdH = cropRect.height / 3;
    for (int i = 1; i <= 2; i++) {
      canvas.drawLine(
        Offset(cropRect.left + thirdW * i, cropRect.top),
        Offset(cropRect.left + thirdW * i, cropRect.bottom),
        gridPaint,
      );
      canvas.drawLine(
        Offset(cropRect.left, cropRect.top + thirdH * i),
        Offset(cropRect.right, cropRect.top + thirdH * i),
        gridPaint,
      );
    }

    // 4 köşe tutamacı
    final handlePaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;
    final handleBorder = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (final pt in [
      cropRect.topLeft,
      cropRect.topRight,
      cropRect.bottomLeft,
      cropRect.bottomRight,
    ]) {
      canvas.drawCircle(pt, 10, handlePaint);
      canvas.drawCircle(pt, 10, handleBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.accentColor != accentColor;
  }
}
