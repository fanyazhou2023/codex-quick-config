import 'package:flutter/material.dart';

import '../models/custom_model.dart';
import '../services/connection_tester.dart';
import '../theme.dart';

const wireApiOptions = ['responses', 'chat'];
const reasoningOptions = <String, String>{
  '': '不设置',
  'minimal': 'minimal',
  'low': 'low',
  'medium': 'medium',
  'high': 'high',
  'xhigh': 'xhigh',
};

class ModelEditorResult {
  ModelEditorResult(this.model, this.setAsDefault);
  final CustomModel model;
  final bool setAsDefault;
}

class ModelEditorDialog extends StatefulWidget {
  const ModelEditorDialog({
    super.key,
    this.initial,
    required this.existing,
    this.allowSetDefault = true,
  });

  final CustomModel? initial;
  final List<CustomModel> existing;
  final bool allowSetDefault;

  @override
  State<ModelEditorDialog> createState() => _ModelEditorDialogState();
}

class _ModelEditorDialogState extends State<ModelEditorDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _model;
  late final TextEditingController _providerId;
  late final TextEditingController _providerName;
  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;

  late String _wireApi;
  late String _reasoning;
  bool _obscureKey = true;
  bool _setAsDefault = false;
  bool _testing = false;
  ConnectionTestResult? _testResult;

  bool get _isEditing => widget.initial?.id != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.name ?? '');
    _model = TextEditingController(text: initial?.model ?? '');
    _providerId = TextEditingController(text: initial?.providerId ?? '');
    _providerName = TextEditingController(text: initial?.providerName ?? '');
    _baseUrl = TextEditingController(text: initial?.baseUrl ?? '');
    _apiKey = TextEditingController(text: initial?.apiKey ?? '');
    _wireApi = wireApiOptions.contains(initial?.wireApi) ? initial!.wireApi : 'responses';
    _reasoning = reasoningOptions.containsKey(initial?.reasoningEffort)
        ? initial!.reasoningEffort
        : '';
  }

  @override
  void dispose() {
    _name.dispose();
    _model.dispose();
    _providerId.dispose();
    _providerName.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionLabel('基础信息'),
                      const SizedBox(height: 10),
                      _row(
                        wide,
                        _field(
                          controller: _name,
                          label: '显示名称',
                          hint: '例如：DeepSeek V4 Flash',
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? '请输入显示名称' : null,
                        ),
                        _field(
                          controller: _model,
                          label: '模型 ID *',
                          hint: '例如：deepseek-v4.1-flash',
                          validator: _validateModelId,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _sectionLabel('服务商'),
                      const SizedBox(height: 10),
                      _row(
                        wide,
                        _field(
                          controller: _providerId,
                          label: '服务商 ID *',
                          hint: '例如：aiapix_deepseek',
                          helper: '写入 config.toml 的 [model_providers.<ID>]',
                          validator: _validateProviderId,
                        ),
                        _field(
                          controller: _providerName,
                          label: '服务商名称',
                          hint: '例如：Aiapix DeepSeek',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _row(
                        wide,
                        _field(
                          controller: _baseUrl,
                          label: 'Base URL',
                          hint: '例如：https://aiapix.cn/v1',
                          helper: '使用官方 openai 服务时可留空',
                          validator: _validateBaseUrl,
                        ),
                        _dropdown(
                          label: 'Wire API',
                          value: _wireApi,
                          items: wireApiOptions,
                          onChanged: (v) => setState(() => _wireApi = v),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _sectionLabel('认证与推理'),
                      const SizedBox(height: 10),
                      _row(
                        wide,
                        _apiKeyField(),
                        _dropdown(
                          label: '推理强度',
                          value: _reasoning,
                          items: reasoningOptions.keys.toList(),
                          display: (v) => reasoningOptions[v] ?? v,
                          onChanged: (v) => setState(() => _reasoning = v),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _connectionTestSection(),
                      if (widget.allowSetDefault) ...[
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          value: _setAsDefault,
                          onChanged: (v) => setState(() => _setAsDefault = v ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          activeColor: AppColors.primary,
                          title: const Text(
                            '保存后立即设为默认模型',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                          ),
                          subtitle: const Text(
                            '将写入当前选中的实际 config.toml，原文件会备份为 config.toml.bak；'
                            '保存后会自动刷新 Codex 模型选择器',
                            style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 17),
                    label: Text(_testing ? '测试中…' : '测试连接'),
                  ),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _submit,
                    child: Text(_isEditing ? '保存修改' : '保存模型'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _connectionTestSection() {
    final result = _testResult;
    final Color color;
    final Color background;
    final Color border;
    final IconData icon;
    if (_testing) {
      color = AppColors.textSecondary;
      background = const Color(0xFFF8FAFC);
      border = AppColors.outline;
      icon = Icons.sync_rounded;
    } else if (result == null) {
      return const SizedBox.shrink();
    } else if (result.ok) {
      color = AppColors.success;
      background = AppColors.successSoft;
      border = const Color(0xFFB7E4C7);
      icon = Icons.check_circle_outline_rounded;
    } else {
      color = AppColors.danger;
      background = AppColors.dangerSoft;
      border = const Color(0xFFF6B4B4);
      icon = Icons.error_outline_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _testing ? '正在测试连接…' : (result?.title ?? ''),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color),
                ),
                if (!_testing && result != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    result.summary,
                    style: const TextStyle(fontSize: 11.5, height: 1.45, color: AppColors.textSecondary),
                  ),
                  if (result.endpoint != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      result.endpoint!,
                      style: const TextStyle(
                        fontSize: 10.8,
                        color: AppColors.textMuted,
                        fontFamily: 'Consolas',
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final result = await ConnectionTester.test(
      baseUrl: _baseUrl.text,
      model: _model.text,
      wireApi: _wireApi,
      apiKey: _apiKey.text,
      providerId: _providerId.text,
      providerName: _providerName.text,
      reasoningEffort: _reasoning,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result;
    });
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 18, 18),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing ? '编辑模型' : '新增模型',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                const Text(
                  '保存后会持久化到本地数据库，可随时切换为默认模型',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 20),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
        letterSpacing: 0.3,
      ),
    );
  }

  Widget _row(bool wide, Widget a, Widget b) {
    if (!wide) {
      return Column(children: [a, const SizedBox(height: 14), b]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 3, child: a),
        const SizedBox(width: 14),
        Expanded(flex: 2, child: b),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    String? helper,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      style: const TextStyle(fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 2,
      ),
    );
  }

  Widget _dropdown({
    required String label,
    required String value,
    required List<String> items,
    String Function(String)? display,
    required ValueChanged<String> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: items.contains(value) ? value : items.first,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
      items: [
        for (final item in items)
          DropdownMenuItem(
            value: item,
            child: Text(display?.call(item) ?? item),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _apiKeyField() {
    return TextFormField(
      controller: _apiKey,
      obscureText: _obscureKey,
      style: const TextStyle(fontSize: 13.5),
      decoration: InputDecoration(
        labelText: 'API Key',
        hintText: 'sk-...（可留空）',
        helperText: '写入 experimental_bearer_token；留空则保留原有密钥',
        helperMaxLines: 2,
        suffixIcon: IconButton(
          icon: Icon(
            _obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 18,
          ),
          onPressed: () => setState(() => _obscureKey = !_obscureKey),
          tooltip: _obscureKey ? '显示' : '隐藏',
        ),
      ),
    );
  }

  String? _validateModelId(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '请输入模型 ID';
    final duplicate = widget.existing.any(
      (m) =>
          m.id != widget.initial?.id &&
          m.model == v &&
          m.providerId == _providerId.text.trim(),
    );
    if (duplicate) return '已存在相同「模型 ID + 服务商 ID」的配置';
    return null;
  }

  String? _validateProviderId(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '请输入服务商 ID';
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(v)) {
      return '仅支持字母、数字、下划线、短横线';
    }
    return null;
  }

  String? _validateBaseUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) {
      if (_providerId.text.trim() == 'openai') return null;
      return '请输入 Base URL';
    }
    final uri = Uri.tryParse(v);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return '需以 http:// 或 https:// 开头';
    }
    return null;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final initial = widget.initial;
    final model = CustomModel(
      id: initial?.id,
      name: _name.text.trim(),
      model: _model.text.trim(),
      providerId: _providerId.text.trim(),
      providerName: _providerName.text.trim(),
      baseUrl: _baseUrl.text.trim(),
      wireApi: _wireApi,
      apiKey: _apiKey.text.trim(),
      reasoningEffort: _reasoning,
      createdAt: initial?.createdAt,
      updatedAt: initial?.updatedAt,
    );
    Navigator.of(context).pop(ModelEditorResult(model, _setAsDefault));
  }
}
