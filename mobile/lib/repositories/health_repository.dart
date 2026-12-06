import '../core/api_client.dart';
import '../models/health_status.dart';

/// Backend sağlık kontrolü için ince veri katmanı (Repository).
class HealthRepository {
  const HealthRepository(this._apiClient);

  final ApiClient _apiClient;

  String get baseUrl => _apiClient.baseUrl;

  Future<HealthStatus> checkHealth() async {
    final json = await _apiClient.getJson('/v1/health');
    return HealthStatus.fromJson(json);
  }
}
