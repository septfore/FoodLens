import '../core/api_client.dart';
import '../models/analysis_result.dart';
import '../models/enums.dart';
import '../models/user_restriction.dart';

/// Ürün barkodu veya içerik metni için backend `POST /v1/analyses` çağrılarını
/// yürüten repository.
///
/// Kullanıcının cihazdaki yerel kısıtlamaları yalnızca analiz isteğinde anlık
/// gönderilir, sunucuda saklanmaz.
class AnalysisRepository {
  const AnalysisRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<AnalysisResult> analyzeBarcode({
    required String barcode,
    required List<UserRestriction> restrictions,
  }) async {
    final json = await _apiClient.postJson(
      '/v1/analyses',
      body: {
        'input_type': 'barcode',
        'barcode': barcode,
        'restrictions': [
          for (final item in restrictions) item.toApiInputJson(),
        ],
      },
    );
    return AnalysisResult.fromJson(json);
  }

  Future<AnalysisResult> analyzeText({
    required AnalysisInputType inputType,
    required String ingredientsText,
    required bool textConfirmedByUser,
    required List<UserRestriction> restrictions,
    String? productName,
    String? barcode,
  }) async {
    final inputTypeApi = switch (inputType) {
      AnalysisInputType.barcode => 'barcode',
      AnalysisInputType.labelPhoto => 'label_photo',
      AnalysisInputType.manual => 'manual',
    };

    final json = await _apiClient.postJson(
      '/v1/analyses',
      body: {
        'input_type': inputTypeApi,
        if (barcode != null && barcode.trim().isNotEmpty)
          'barcode': barcode.trim(),
        if (productName != null && productName.trim().isNotEmpty)
          'product_name': productName.trim(),
        'ingredients_text': ingredientsText,
        'text_confirmed_by_user': textConfirmedByUser,
        'restrictions': [
          for (final item in restrictions) item.toApiInputJson(),
        ],
      },
    );
    return AnalysisResult.fromJson(json);
  }
}
