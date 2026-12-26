import 'package:flutter/material.dart';

import '../models/custom_model.dart';
import '../theme.dart';

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(message, style: const TextStyle(fontSize: 13, height: 1.6)),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> showApplyDefaultDialog(
  BuildContext context, {
  required CustomModel model,
  required String configPath,
  required List<String> changes,
  required bool isNewProvider,
  bool usesBuiltinProvider = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.successSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.check_circle_outline_rounded,
                        color: AppColors.success, size: 21),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('设为默认模型',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    tooltip: '关闭',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.outline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(model.name,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      '${model.model}  ·  ${model.providerId}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        fontFamily: 'Consolas',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (changes.isNotEmpty) ...[
                const Text('将写入以下变更',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final change in changes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Icon(Icons.arrow_right_rounded,
                              size: 16, color: AppColors.primary),
                        ),
                        Expanded(
                          child: Text(change,
                              style: const TextStyle(fontSize: 12.5, height: 1.5)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
              ],
              _InfoLine(
                icon: usesBuiltinProvider
                    ? Icons.verified_outlined
                    : (isNewProvider
                        ? Icons.add_circle_outline_rounded
                        : Icons.sync_rounded),
                text: usesBuiltinProvider
                    ? '使用内置 openai 服务商，不写入 model_providers'
                    : (isNewProvider
                        ? '将新建 [model_providers.${model.providerId}] 服务商配置'
                        : '将更新 [model_providers.${model.providerId}] 服务商配置'),
              ),
              const SizedBox(height: 8),
              _InfoLine(
                icon: Icons.description_outlined,
                text: '目标文件：$configPath',
              ),
              const SizedBox(height: 8),
              const SizedBox(height: 8),
              _InfoLine(
                icon: Icons.widgets_outlined,
                text: '将生成 custom_models_catalog.json（模型目录）并写入 model_catalog_json，'
                    '让 Codex Desktop 的模型选择器显示自定义模型',
              ),
              const SizedBox(height: 8),
              _InfoLine(
                icon: Icons.restart_alt_rounded,
                text: '若 Codex Desktop 正在运行，会先自动关闭它再写入，并同步修复旧会话绑定，'
                    '写入完成后自动重新打开 Codex，无需手动重启',
              ),
              const SizedBox(height: 8),
              _InfoLine(
                icon: Icons.shield_outlined,
                text: '修改前会自动备份为 config.toml.bak，其余配置保持不变',
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('写入配置并设为默认'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return result ?? false;
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: AppColors.textMuted),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }
}
