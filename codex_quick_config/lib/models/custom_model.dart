/// A saved model preset. Persisted in the local SQLite database.
class CustomModel {
  const CustomModel({
    this.id,
    required this.name,
    required this.model,
    required this.providerId,
    this.providerName = '',
    this.baseUrl = '',
    this.wireApi = 'responses',
    this.apiKey = '',
    this.reasoningEffort = '',
    this.createdAt,
    this.updatedAt,
  });

  final int? id;
  final String name;
  final String model;

  /// Key used for `[model_providers.<providerId>]` in config.toml.
  final String providerId;
  final String providerName;
  final String baseUrl;

  /// `responses` or `chat`.
  final String wireApi;

  /// Written to `experimental_bearer_token`. Empty means "keep existing".
  final String apiKey;

  /// `''` (unspecified), `minimal`, `low`, `medium`, `high` or `xhigh`.
  final String reasoningEffort;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool matchesDefault({required String model, required String providerId}) =>
      this.model == model && this.providerId == providerId;

  CustomModel copyWith({
    int? id,
    String? name,
    String? model,
    String? providerId,
    String? providerName,
    String? baseUrl,
    String? wireApi,
    String? apiKey,
    String? reasoningEffort,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CustomModel(
      id: id ?? this.id,
      name: name ?? this.name,
      model: model ?? this.model,
      providerId: providerId ?? this.providerId,
      providerName: providerName ?? this.providerName,
      baseUrl: baseUrl ?? this.baseUrl,
      wireApi: wireApi ?? this.wireApi,
      apiKey: apiKey ?? this.apiKey,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'model': model,
      'provider_id': providerId,
      'provider_name': providerName,
      'base_url': baseUrl,
      'wire_api': wireApi,
      'api_key': apiKey,
      'reasoning_effort': reasoningEffort,
      'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  factory CustomModel.fromMap(Map<String, Object?> map) {
    return CustomModel(
      id: map['id'] as int?,
      name: (map['name'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
      providerId: (map['provider_id'] as String?) ?? '',
      providerName: (map['provider_name'] as String?) ?? '',
      baseUrl: (map['base_url'] as String?) ?? '',
      wireApi: (map['wire_api'] as String?) ?? 'responses',
      apiKey: (map['api_key'] as String?) ?? '',
      reasoningEffort: (map['reasoning_effort'] as String?) ?? '',
      createdAt: DateTime.tryParse((map['created_at'] as String?) ?? ''),
      updatedAt: DateTime.tryParse((map['updated_at'] as String?) ?? ''),
    );
  }
}
