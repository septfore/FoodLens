import 'dart:typed_data';

import 'analysis_result.dart';
import 'compare_result.dart';
import 'enums.dart';

/// Fotoğraftan okunan net miktar ve birim (`g` / `ml`).
class OcrQuantity {
  const OcrQuantity({
    this.value,
    this.unit,
    this.raw,
  });

  final double? value;
  final String? unit;
  final String? raw;

  String? get displayText {
    if (raw != null && raw!.trim().isNotEmpty) return raw!.trim();
    if (value != null && unit != null) {
      final formatted = value! == value!.roundToDouble()
          ? value!.toInt().toString()
          : value!.toStringAsFixed(1);
      return '$formatted $unit';
    }
    return null;
  }

  factory OcrQuantity.fromJson(Map<String, dynamic> json) {
    return OcrQuantity(
      value: (json['value'] as num?)?.toDouble(),
      unit: json['unit'] as String?,
      raw: json['raw'] as String?,
    );
  }
}

/// Backend `POST /v1/ocr/extract` (Gemini Vision) yanıt modeli.
class VisionOcrResult {
  const VisionOcrResult({
    this.engine = 'gemini_vision',
    this.model,
    this.cached = false,
    this.productName,
    this.brand,
    this.barcode,
    this.ingredientsText,
    this.traceStatements = const <String>[],
    this.nutritionPer100,
    this.quantity,
    this.macroConsistent = true,
    this.confidenceNotesTr = const <String>[],
    this.previewBytes,
  });

  final String engine;
  final String? model;
  final bool cached;
  final String? productName;
  final String? brand;
  final String? barcode;
  final String? ingredientsText;
  final List<String> traceStatements;
  final NutritionInfo? nutritionPer100;
  final OcrQuantity? quantity;
  final bool macroConsistent;
  final List<String> confidenceNotesTr;
  final Uint8List? previewBytes;

  bool get hasBarcode => barcode != null && barcode!.trim().isNotEmpty;

  bool get hasIngredients =>
      ingredientsText != null && ingredientsText!.trim().isNotEmpty;

  bool get hasNutrition => nutritionPer100 != null;

  VisionOcrResult copyWithPreview(Uint8List? bytes) {
    return VisionOcrResult(
      engine: engine,
      model: model,
      cached: cached,
      productName: productName,
      brand: brand,
      barcode: barcode,
      ingredientsText: ingredientsText,
      traceStatements: traceStatements,
      nutritionPer100: nutritionPer100,
      quantity: quantity,
      macroConsistent: macroConsistent,
      confidenceNotesTr: confidenceNotesTr,
      previewBytes: bytes,
    );
  }

  /// Okunan paket fotoğrafını doğrudan `POST /v1/compare` (A vs B) girdisine dönüştürür.
  CompareItemInput toCompareItemInput({String fallbackName = 'Etiket Fotoğrafı'}) {
    return CompareItemInput(
      name: (productName != null && productName!.trim().isNotEmpty)
          ? productName!.trim()
          : fallbackName,
      brand: brand,
      ingredientsText: ingredientsText,
      nutrition: nutritionPer100,
      quantityValue: quantity?.value,
      quantityUnit: quantity?.unit,
      sourceLabelTr: 'Etiket Fotoğrafı',
    );
  }

  factory VisionOcrResult.fromJson(Map<String, dynamic> json) {
    final rawNut = json['nutrition_per_100'];
    final rawQty = json['quantity'];
    final rawTraces = json['trace_statements'];
    final rawNotes = json['confidence_notes_tr'];

    NutritionInfo? parsedNut;
    if (rawNut is Map<String, dynamic>) {
      final rawBasis = rawNut['basis'] as String?;
      final basis = switch (rawBasis) {
        'per_100ml' => NutritionBasis.per100ml,
        'per_serving' => NutritionBasis.perServing,
        _ => NutritionBasis.per100g,
      };
      parsedNut = NutritionInfo(
        basis: basis,
        servingLabel: rawNut['serving_label'] as String?,
        energyKcal: (rawNut['energy_kcal'] as num?)?.toDouble(),
        fatG: (rawNut['fat_g'] as num?)?.toDouble(),
        saturatedFatG: (rawNut['saturated_fat_g'] as num?)?.toDouble(),
        carbohydratesG: (rawNut['carbohydrates_g'] as num?)?.toDouble(),
        sugarsG: (rawNut['sugars_g'] as num?)?.toDouble(),
        fiberG: (rawNut['fiber_g'] as num?)?.toDouble(),
        proteinG: (rawNut['protein_g'] as num?)?.toDouble(),
        saltG: (rawNut['salt_g'] as num?)?.toDouble(),
      );
    }

    return VisionOcrResult(
      engine: json['engine'] as String? ?? 'gemini_vision',
      model: json['model'] as String?,
      cached: json['cached'] as bool? ?? false,
      productName: json['product_name'] as String?,
      brand: json['brand'] as String?,
      barcode: json['barcode'] as String?,
      ingredientsText: json['ingredients_text'] as String?,
      traceStatements: rawTraces is List
          ? rawTraces.whereType<String>().toList()
          : const <String>[],
      nutritionPer100: parsedNut,
      quantity: rawQty is Map<String, dynamic>
          ? OcrQuantity.fromJson(rawQty)
          : null,
      macroConsistent: json['macro_consistent'] as bool? ?? true,
      confidenceNotesTr: rawNotes is List
          ? rawNotes.whereType<String>().toList()
          : const <String>[],
    );
  }
}
