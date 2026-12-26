import '../core/api_client.dart';
import '../models/entitlement_status.dart';

/// Abonelik durumu, satın alımları geri yükleme ve Apple Review kalıcı hesap
/// silme uç noktalarını yöneten repository (`GET /v1/me/entitlement`,
/// `POST /v1/me/restore`, `DELETE /v1/me/account`).
class EntitlementRepository {
  const EntitlementRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<EntitlementStatus> getEntitlement() async {
    final json = await _apiClient.getJson('/v1/me/entitlement');
    return EntitlementStatus.fromJson(json);
  }

  Future<RestorePurchaseResult> restorePurchases() async {
    final json = await _apiClient.postJson('/v1/me/restore');
    return RestorePurchaseResult.fromJson(json);
  }

  Future<DeleteAccountResult> deleteAccount() async {
    final json = await _apiClient.deleteJson('/v1/me/account');
    return DeleteAccountResult.fromJson(json);
  }
}
