import 'dart:convert';

import 'package:path/path.dart' as p;

import '../models/custom_model.dart';

/// Builds the `model_catalog_json` document Codex reads for the model picker.
///
/// Codex only shows the built-in OpenAI catalog unless `model_catalog_json`
/// points at a complete catalog. Entries missing required fields make Codex
/// silently fall back to the built-in list, so the skeleton below keeps every
/// field the parser requires while leaving prompts empty.
class ModelCatalogBuilder {
  static String catalogPathFor(String configPath) =>
      p.join(p.dirname(configPath), 'custom_models_catalog.json');

  static String buildJson({
    required CustomModel? active,
    required List<CustomModel> saved,
  }) {
    final entries = <Map<String, Object?>>[];
    final seen = <String>{};

    void add(CustomModel model) {
      final key = model.model.trim();
      if (key.isEmpty || !seen.add(key)) return;
      entries.add(_entry(model, entries.length));
    }

    if (active != null) add(active);
    for (final model in saved) {
      add(model);
    }

    return const JsonEncoder.withIndent('  ')
        .convert(<String, Object?>{'models': entries});
  }

  static Map<String, Object?> _entry(CustomModel model, int index) {
    final efforts = _effortsFor(model.reasoningEffort);
    final defaultEffort = efforts.contains(model.reasoningEffort)
        ? model.reasoningEffort
        : efforts[min(1, efforts.length - 1)];

    return <String, Object?>{
      'slug': model.model.trim(),
      'display_name': model.name.trim().isEmpty
          ? model.model.trim()
          : model.name.trim(),
      'description': model.providerName.trim().isEmpty
          ? '自定义模型'
          : '${model.providerName.trim()} · ${model.providerId}',
      'priority': index,
      'visibility': 'list',
      'supported_in_api': true,
      'shell_type': 'unified_exec',
      'supported_reasoning_levels': [
        for (final effort in efforts)
          {'effort': effort, 'description': _effortLabel(effort)},
      ],
      'default_reasoning_level': defaultEffort,
      'support_verbosity': false,
      'truncation_policy': {'mode': 'tokens', 'limit': 10000},
      'experimental_supported_tools': <String>[],
      'model_messages': {
        'async_compaction': <String, Object?>{},
        'persistent_instructions': '',
        'instructions_template': '',
        'approvals': <String, Object?>{},
        'collaboration_modes': <String, Object?>{},
        'auto_review': <String, Object?>{},
        'multi_agent': <String, Object?>{},
        'guardian_v2': <String, Object?>{},
        'confirmation_policies': <String, Object?>{},
      },
    };
  }

  static List<String> _effortsFor(String reasoningEffort) {
    const base = ['low', 'medium', 'high'];
    const extra = ['xhigh', 'max'];
    if (reasoningEffort == 'minimal') return ['minimal', ...base];
    if (extra.contains(reasoningEffort)) return [...base, ...extra];
    return base;
  }

  static String _effortLabel(String effort) {
    switch (effort) {
      case 'minimal':
        return 'Fastest responses';
      case 'low':
        return 'Fast responses with lighter reasoning';
      case 'medium':
        return 'Balances speed and reasoning depth';
      case 'high':
        return 'Greater reasoning depth';
      case 'xhigh':
        return 'Extra high reasoning depth';
      case 'max':
        return 'Maximum reasoning depth';
      default:
        return effort;
    }
  }

  static int min(int a, int b) => a < b ? a : b;
}
