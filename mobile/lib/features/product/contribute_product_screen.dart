import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../models/alternative.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import '../../models/product.dart';
import '../../repositories/analysis_repository.dart';
import '../../repositories/product_repository.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';

/// `ContributeProductScreen` açılırken bilinen ürün alanlarını ön-doldurur.
class ContributeProductArgs {
  const ContributeProductArgs({
    this.barcode,
    this.productName,
    this.brand,
    this.categoryTag,
    this.quantityValue,
    this.quantityUnit,
    this.ingredientsText,
    this.nutrition,
  });

  final String? barcode;
  final String? productName;
  final String? brand;
  final String? categoryTag;
  final double? quantityValue;
  final String? quantityUnit;
  final String? ingredientsText;
  final NutritionInfo? nutrition;

  factory ContributeProductArgs.fromProduct(Product product) {
    final primaryNut = product.nutrition
        .where(
          (n) =>
              n.basis == NutritionBasis.per100g ||
              n.basis == NutritionBasis.per100ml,
        )
        .firstOrNull;
    return ContributeProductArgs(
      barcode: product.barcode,
      productName: product.name,
      brand: product.brand,
      categoryTag: product.categoryTag,
      quantityValue: product.quantity?.value,
      quantityUnit: product.quantity?.unit,
      ingredientsText: product.ingredientsText,
      nutrition: primaryNut,
    );
  }
}

/// Kullanıcının OFF'ta bulunmayan veya besin/içerik verisi eksik ürünleri
/// ortak Supabase kataloğuna ekleyip/tamamlamasını sağlayan ekran.
class ContributeProductScreen extends StatefulWidget {
  const ContributeProductScreen({
    super.key,
    this.args,
  });

  final ContributeProductArgs? args;

  @override
  State<ContributeProductScreen> createState() =>
      _ContributeProductScreenState();
}

class _ContributeProductScreenState extends State<ContributeProductScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _barcodeController;
  late final TextEditingController _nameController;
  late final TextEditingController _brandController;
  late final TextEditingController _quantityController;
  late final TextEditingController _ingredientsController;

  late final TextEditingController _energyController;
  late final TextEditingController _fatController;
  late final TextEditingController _satFatController;
  late final TextEditingController _carbsController;
  late final TextEditingController _sugarsController;
  late final TextEditingController _fiberController;
  late final TextEditingController _proteinController;
  late final TextEditingController _saltController;

  late String _categoryTag;
  late String _quantityUnit;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final a = widget.args;
    _barcodeController = TextEditingController(text: a?.barcode ?? '');
    _nameController = TextEditingController(text: a?.productName ?? '');
    _brandController = TextEditingController(text: a?.brand ?? '');
    _quantityController = TextEditingController(
      text: a?.quantityValue != null ? _fmtNum(a!.quantityValue!) : '',
    );
    _ingredientsController = TextEditingController(
      text: a?.ingredientsText ?? '',
    );

    final knownTags = {
      for (final opt in ProductCategoryOption.standard) opt.tag,
    };
    _categoryTag =
        (a?.categoryTag != null && knownTags.contains(a!.categoryTag))
        ? a.categoryTag!
        : ProductCategoryOption.standard.first.tag;
    _quantityUnit = a?.quantityUnit == 'ml' ? 'ml' : 'g';

    final n = a?.nutrition;
    _energyController = TextEditingController(
      text: n?.energyKcal != null ? _fmtNum(n!.energyKcal!) : '',
    );
    _fatController = TextEditingController(
      text: n?.fatG != null ? _fmtNum(n!.fatG!) : '',
    );
    _satFatController = TextEditingController(
      text: n?.saturatedFatG != null ? _fmtNum(n!.saturatedFatG!) : '',
    );
    _carbsController = TextEditingController(
      text: n?.carbohydratesG != null ? _fmtNum(n!.carbohydratesG!) : '',
    );
    _sugarsController = TextEditingController(
      text: n?.sugarsG != null ? _fmtNum(n!.sugarsG!) : '',
    );
    _fiberController = TextEditingController(
      text: n?.fiberG != null ? _fmtNum(n!.fiberG!) : '',
    );
    _proteinController = TextEditingController(
      text: n?.proteinG != null ? _fmtNum(n!.proteinG!) : '',
    );
    _saltController = TextEditingController(
      text: n?.saltG != null ? _fmtNum(n!.saltG!) : '',
    );
  }

  @override
  void dispose() {
    _barcodeController.dispose();
    _nameController.dispose();
    _brandController.dispose();
    _quantityController.dispose();
    _ingredientsController.dispose();
    _energyController.dispose();
    _fatController.dispose();
    _satFatController.dispose();
    _carbsController.dispose();
    _sugarsController.dispose();
    _fiberController.dispose();
    _proteinController.dispose();
    _saltController.dispose();
    super.dispose();
  }

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  double? _parseOptionalDouble(TextEditingController c) {
    final cleaned = c.text.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  Future<void> _submit({required bool analyzeAfterSave}) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final productRepo = context.read<ProductRepository>();
      final contribution = await productRepo.contributeProduct(
        barcode: _barcodeController.text,
        name: _nameController.text,
        brand: _brandController.text,
        categoryTag: _categoryTag,
        quantityValue: _parseOptionalDouble(_quantityController),
        quantityUnit: _quantityUnit,
        ingredientsText: _ingredientsController.text,
        energyKcal: _parseOptionalDouble(_energyController),
        fatG: _parseOptionalDouble(_fatController),
        saturatedFatG: _parseOptionalDouble(_satFatController),
        carbohydratesG: _parseOptionalDouble(_carbsController),
        sugarsG: _parseOptionalDouble(_sugarsController),
        fiberG: _parseOptionalDouble(_fiberController),
        proteinG: _parseOptionalDouble(_proteinController),
        saltG: _parseOptionalDouble(_saltController),
      );
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(contribution.messageTr)),
      );

      if (analyzeAfterSave) {
        final restrictions = context.read<ProfileViewModel>().restrictions;
        final analysisRepo = context.read<AnalysisRepository>();
        final analysis = await analysisRepo.analyzeBarcode(
          barcode: contribution.product.barcode,
          restrictions: restrictions,
        );
        if (!mounted) return;
        await context.read<HistoryViewModel>().addAnalysis(analysis);
        if (!mounted) return;
        await Navigator.of(context).pushReplacementNamed(
          AppRoutes.analysis,
          arguments: analysis,
        );
      } else {
        Navigator.of(context).pop(true);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Ürün kaydedilemedi. Lütfen alanları kontrol edin.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final basisLabel = _quantityUnit == 'ml' ? '100 ml başına' : '100 g başına';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Eksik Ürün / Besin Ekle'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.cloud_upload_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Eklediğin ürün ve besin değerleri kişisel veri '
                        'içermeden ortak kataloğa kaydedilir; hem besin veri '
                        'kalitesini tamamlar hem de alternatif karşılaştırma '
                        'havuzunu büyütür.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: _barcodeController,
              enabled: !_isSaving,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Barkod (8–14 hane rakam) *',
                hintText: 'Örn. 8690000123456',
              ),
              validator: (val) {
                final cleaned = (val ?? '').replaceAll(RegExp(r'[\s\-]'), '');
                if (!RegExp(r'^\d{8,14}$').hasMatch(cleaned)) {
                  return '8 ile 14 hane arasında rakam girin.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _nameController,
              enabled: !_isSaving,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Ürün adı *',
                hintText: 'Örn. Glütensiz Kakaolu Bisküvi',
              ),
              validator: (val) =>
                  (val == null || val.trim().length < 2)
                  ? 'Ürün adı en az 2 karakter olmalıdır.'
                  : null,
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _brandController,
              enabled: !_isSaving,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Marka (isteğe bağlı)',
              ),
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              initialValue: _categoryTag,
              decoration: const InputDecoration(labelText: 'Kategori *'),
              items: [
                for (final cat in ProductCategoryOption.standard)
                  DropdownMenuItem(value: cat.tag, child: Text(cat.labelTr)),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _categoryTag = value);
                      }
                    },
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _quantityController,
                    enabled: !_isSaving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Net miktar',
                      hintText: 'Örn. 150',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'g', label: Text('Katı (g)')),
                    ButtonSegment(value: 'ml', label: Text('Sıvı (ml)')),
                  ],
                  selected: {_quantityUnit},
                  onSelectionChanged: _isSaving
                      ? null
                      : (next) => setState(() => _quantityUnit = next.first),
                ),
              ],
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _ingredientsController,
              enabled: !_isSaving,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'İçindekiler metni *',
                hintText: 'Örn. Pirinç unu, şeker, ayçiçek yağı, kakao, tuz.',
                alignLabelWithHint: true,
              ),
              validator: (val) =>
                  (val == null || val.trim().length < 2)
                  ? 'İçindekiler metnini girin.'
                  : null,
            ),
            const SizedBox(height: 18),

            Text(
              'Besin Değerleri ($basisLabel)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Etiketteki tablodan bildiğiniz değerleri girin (en az 5 temel '
              'alan girildiğinde "Besin: Veri yeterli" olur).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),

            _nutritionRow(
              left: _numField(_energyController, 'Enerji (kcal)'),
              right: _numField(_fatController, 'Yağ (g)'),
            ),
            const SizedBox(height: 10),
            _nutritionRow(
              left: _numField(_satFatController, 'Doymuş yağ (g)'),
              right: _numField(_carbsController, 'Karbonhidrat (g)'),
            ),
            const SizedBox(height: 10),
            _nutritionRow(
              left: _numField(_sugarsController, 'Şeker (g)'),
              right: _numField(_fiberController, 'Lif (g)'),
            ),
            const SizedBox(height: 10),
            _nutritionRow(
              left: _numField(_proteinController, 'Protein (g)'),
              right: _numField(_saltController, 'Tuz (g)'),
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 14),
              Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isSaving
                  ? null
                  : () => _submit(analyzeAfterSave: true),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _isSaving ? 'Kaydediliyor...' : 'Kaydet ve Analiz Et',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _isSaving
                  ? null
                  : () => _submit(analyzeAfterSave: false),
              child: const Text('Yalnızca Kataloğa Kaydet'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nutritionRow({required Widget left, required Widget right}) {
    return Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: 10),
        Expanded(child: right),
      ],
    );
  }

  Widget _numField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      enabled: !_isSaving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, isDense: true),
      validator: (val) {
        final cleaned = (val ?? '').trim().replaceAll(',', '.');
        if (cleaned.isEmpty) return null;
        final parsed = double.tryParse(cleaned);
        if (parsed == null || parsed < 0) return 'Geçersiz sayı';
        return null;
      },
    );
  }
}
