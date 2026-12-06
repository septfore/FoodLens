import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../history/history_view_model.dart';

/// Barkod tarama ekranı (Aşama 1 navigasyon ve manuel giriş önizlemesi).
///
/// Aşama 3'te buraya `mobile_scanner` ile kamera barkod okuyucu ve
/// FastAPI / Open Food Facts sorgusu eklenecek.
/// Manuel barkod girişi emülatörde kamerasız test için kalıcı özellik olacak.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final TextEditingController _barcodeController = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _barcodeController.dispose();
    super.dispose();
  }

  void _lookupDemoBarcode(String rawCode) {
    final code = rawCode.trim();
    if (code.length < 8) {
      setState(() {
        _validationError = 'Lütfen en az 8 haneli geçerli bir barkod girin.';
      });
      return;
    }

    setState(() => _validationError = null);

    // Aşama 1: Sahte analiz listesinde barkod eşleşmesi arar.
    final historyVm = context.read<HistoryViewModel>();
    final match = historyVm.items
        .where((item) => item.barcode == code)
        .firstOrNull;

    if (match != null) {
      Navigator.of(context).pushNamed(AppRoutes.analysis, arguments: match);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$code barkodu Aşama 1 örneklerinde yok. '
          'Gerçek Open Food Facts sorgusu Aşama 3\'te eklenecek.',
        ),
        action: SnackBarAction(
          label: 'Etiketi Gir',
          onPressed: () => Navigator.of(context).pushNamed(
            AppRoutes.labelInput,
            arguments: true,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Barkod Tara')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Kamera önizleme alanı (Aşama 3'te mobile_scanner eklenecek)
          Container(
            height: 200,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.qr_code_scanner,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  'Kamera barkod okuyucu Aşama 3\'te eklenecek',
                  style: theme.textTheme.titleSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Şimdilik aşağıdan manuel barkod ile akışı deneyebilirsiniz.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          Text(
            'Manuel Barkod Girişi',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _barcodeController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Barkod numarası (ör. 8690000000001)',
              errorText: _validationError,
              suffixIcon: IconButton(
                tooltip: 'Sorgula',
                onPressed: () => _lookupDemoBarcode(_barcodeController.text),
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: _lookupDemoBarcode,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _lookupDemoBarcode(_barcodeController.text),
            icon: const Icon(Icons.search),
            label: const Text('Ürünü Sorgula'),
          ),
          const SizedBox(height: 20),

          Text(
            'Örnek Barkodlar (Hızlı Test)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('8690000000001 (Bisküvi)'),
                onPressed: () {
                  _barcodeController.text = '8690000000001';
                  _lookupDemoBarcode('8690000000001');
                },
              ),
              ActionChip(
                label: const Text('8690000000002 (Kefir)'),
                onPressed: () {
                  _barcodeController.text = '8690000000002';
                  _lookupDemoBarcode('8690000000002');
                },
              ),
              ActionChip(
                label: const Text('8699999999999 (Bulunamayan)'),
                onPressed: () {
                  _barcodeController.text = '8699999999999';
                  _lookupDemoBarcode('8699999999999');
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
