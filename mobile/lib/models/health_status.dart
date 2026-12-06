/// Backend `/v1/health` yanıtını temsil eden model.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.service,
    required this.version,
    required this.environment,
    required this.timestampUtc,
  });

  final String status;
  final String service;
  final String version;
  final String environment;
  final String timestampUtc;

  bool get isOk => status.toLowerCase() == 'ok';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      status: json['status'] as String? ?? 'unknown',
      service: json['service'] as String? ?? 'foodwise-api',
      version: json['version'] as String? ?? '-',
      environment: json['environment'] as String? ?? '-',
      timestampUtc: json['timestamp_utc'] as String? ?? '',
    );
  }
}
