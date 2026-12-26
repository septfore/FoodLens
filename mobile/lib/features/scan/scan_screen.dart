import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/loading_view.dart';
import '../../repositories/product_repository.dart';
import '../label_input/label_input_screen.dart';
import '../product/contribute_product_screen.dart';
import 'barcode_camera_view.dart';
import 'scan_view_model.dart';

/// Barkod tarama ve manuel sorgulama ekranı.
///
/// Hem canlı kamera (`BarcodeCameraView` / `mobile_scanner`) hem de manuel
/// barkod girişiyle doğrudan backend (`GET /v1/products/{barcode}`) üzerinden
/// Open Food Facts verisini getirir. Ürün bulunamazsa barkodu koruyarak
/// kullanıcıyı etiket fotoğrafı / manuel giriş ekranına yönlendirir.
class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ScanViewModel>(
      create: (context) => ScanViewModel(context.read<ProductRepository>()),
      child: const _ScanScreenBody(),
    );
  }
}

class _ScanScreenBody extends StatefulWidget {
  const _ScanScreenBody();

  @override
  State<_ScanScreenBody> createState() => _ScanScreenBodyState();
}

class _ScanScreenBodyState extends State<_ScanScreenBody> {
  final TextEditingController _barcodeController = TextEditingController();
  bool _isCameraOpen = false;

  @override
  void dispose() {
    _barcodeController.dispose();
    super.dispose();
  }

  Future<void> _search(String rawBarcode) async {
    final vm = context.read<ScanViewModel>();
    final product = await vm.lookupBarcode(rawBarcode);
    if (!mounted || product == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.productDetail,
      arguments: product,
    );
  }

  void _handleCameraDetection(String barcode) {
    setState(() {
      _isCameraOpen = false;
      _barcodeController.text = barcode;
    });
    _search(barcode);
  }

  void _openLabelInput(String? barcode) {
    Navigator.of(context).pushNamed(
      AppRoutes.labelInput,
      arguments: LabelInputArgs(
        startInPhotoMode: true,
        initialBarcode: barcode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vm = context.watch<ScanViewModel>();
    final isLoading = vm.state == ScanLookupState.loading;

    return Scaffold(
      appBar: AppBar(title: const Text('Barkod Tara')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          // 1. Canlı kamera tarama alanı (isteğe bağlı açılır/kapanır)
          if (_isCameraOpen && !isLoading)
            BarcodeCameraView(
              onBarcodeDetected: _handleCameraDetection,
              onClose: () => setState(() => _isCameraOpen = false),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.14,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 34,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Kamera ile Barkod Tara',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ürün ambalajındaki EAN/UPC barkodunu mint çerçeve '
                      'içinde cihaz kamerasıyla okutabilirsiniz.',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: isLoading
                            ? null
                            : () {
                                vm.reset();
                                setState(() => _isCameraOpen = true);
                              },
                        icon: const Icon(Icons.videocam_outlined),
                        label: const Text('Kamerayı Aç ve Barkod Tara'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),

          // 2. Manuel barkod girişi
          Text(
            'Manuel Barkod Girişi',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _barcodeController,
            enabled: !isLoading,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Barkod numarası (ör. 3017620422003)',
              suffixIcon: IconButton(
                tooltip: 'Sorgula',
                onPressed: isLoading
                    ? null
                    : () => _search(_barcodeController.text),
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: isLoading ? null : _search,
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: isLoading
                ? null
                : () => _search(_barcodeController.text),
            icon: const Icon(Icons.search),
            label: const Text('Open Food Facts\'te Sorgula'),
          ),
          const SizedBox(height: 16),

          // 3. Canlı durum alanı (yükleniyor / ürün bulunamadı / hata)
          if (vm.state == ScanLookupState.loading)
            const Card(
              child: LoadingView(
                message: 'Ürün bilgisi Open Food Facts\'ten sorgulanıyor...',
              ),
            )
          else if (vm.state == ScanLookupState.notFound)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Ürün bulunamadı (${vm.lastBarcode})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${vm.message ?? 'Bu barkod Open Food Facts\'te kayıtlı değil.'} '
                      'Ürünün içindekiler etiketini fotoğraflayarak veya yazarak '
                      'devam edebilirsiniz.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _openLabelInput(vm.lastBarcode),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Bu Barkodla Etiket Gir'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).pushNamed(
                          AppRoutes.contributeProduct,
                          arguments: ContributeProductArgs(
                            barcode: vm.lastBarcode,
                          ),
                        ),
                        icon: const Icon(Icons.add_box_outlined),
                        label: const Text('Ürünü ve Besin Değerlerini Ekle'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (vm.state == ScanLookupState.error)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Sorgu tamamlanamadı',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      vm.message ?? 'Bir hata oluştu.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (vm.suggestLabelScan)
                          TextButton(
                            onPressed: () => _openLabelInput(vm.lastBarcode),
                            child: const Text('Etiket Gir'),
                          ),
                        FilledButton.tonal(
                          onPressed: () => _search(_barcodeController.text),
                          child: const Text('Tekrar Dene'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 20),
          Text(
            'Gerçek Open Food Facts Test Barkodları',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _QuickBarcodeChip(
                label: '86903103 (Pınar Süt 200 ml)',
                barcode: '86903103',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8695077002563 (Dost Kakaolu Süt 200 ml)',
                barcode: '8695077002563',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8690504114598 (Ülker Biskrem 184 g)',
                barcode: '8690504114598',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8690504142973 (Ülker %60 Bitter 60 g)',
                barcode: '8690504142973',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8695077102010 (Dost Tam Yağlı Süt 1 L)',
                barcode: '8695077102010',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '3017620422003 (Nutella · 100g)',
                barcode: '3017620422003',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '5449000000996 (Coca-Cola · 100ml)',
                barcode: '5449000000996',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8690504016502 (Türkiye ürünü)',
                barcode: '8690504016502',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
              _QuickBarcodeChip(
                label: '8699999999999 (Bulunamayan)',
                barcode: '8699999999999',
                enabled: !isLoading,
                onTap: (code) {
                  _barcodeController.text = code;
                  _search(code);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickBarcodeChip extends StatelessWidget {
  const _QuickBarcodeChip({
    required this.label,
    required this.barcode,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String barcode;
  final bool enabled;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: enabled ? () => onTap(barcode) : null,
    );
  }
}
