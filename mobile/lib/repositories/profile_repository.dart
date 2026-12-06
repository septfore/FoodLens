import '../core/api_client.dart';
import '../models/user_profile.dart';
import '../models/user_restriction.dart';

/// Kullanıcı profili, kısıtlama kataloğu ve KVKK işlemleri için backend
/// repository katmanı.
class ProfileRepository {
  const ProfileRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<List<RestrictionOption>> listCatalog() async {
    final list = await _apiClient.getJsonList('/v1/restrictions');
    return list
        .whereType<Map<String, dynamic>>()
        .map(RestrictionOption.fromJson)
        .toList();
  }

  Future<UserProfile> fetchProfile() async {
    final json = await _apiClient.getJson('/v1/me/profile');
    return UserProfile.fromJson(json);
  }

  Future<UserProfile> updateHealthConsent({required bool granted}) async {
    final json = await _apiClient.postJson(
      '/v1/me/consent',
      body: {'granted': granted},
    );
    return UserProfile.fromJson(json);
  }

  Future<UserProfile> replaceRestrictions(List<UserRestriction> items) async {
    final json = await _apiClient.putJson(
      '/v1/me/restrictions',
      body: {
        'restrictions': items.map((e) => e.toApiInputJson()).toList(),
      },
    );
    return UserProfile.fromJson(json);
  }

  Future<void> deleteAccount() async {
    await _apiClient.deleteJson('/v1/me');
  }
}
