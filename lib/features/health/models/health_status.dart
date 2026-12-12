import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Health probe response returned by `GET /api/health/`.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.database,
    this.extra = const <String, dynamic>{},
  });

  final String status;
  final String database;
  final Map<String, dynamic> extra;

  bool get isHealthy =>
      status.toLowerCase() == 'ok' && database.toLowerCase() == 'connected';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{'status', 'database'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return HealthStatus(
      status: JsonParsers.asString(json['status']) ?? 'unknown',
      database: JsonParsers.asString(json['database']) ?? 'unknown',
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'status': status,
    'database': database,
  };
}
