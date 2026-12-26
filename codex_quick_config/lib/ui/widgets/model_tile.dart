import 'package:flutter/material.dart';

import '../../models/codex_config.dart' show maskSecret;
import '../../models/custom_model.dart';
import '../../services/connection_tester.dart';
import '../../theme.dart';

/// Compact single-row card used in the scrollable model list.
class ModelTile extends StatelessWidget {
  const ModelTile({
    super.key,
    required this.model,
    required this.isActive,
    required this.onSetDefault,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onTest,
    this.testResult,
    this.proxyMode = false,
  });

  final CustomModel model;
  final bool isActive;
  final VoidCallback onSetDefault;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onTest;
  final ConnectionTestResult? testResult;

  /// In proxy mode the model is always listed in Codex's picker; "active"
  /// just marks which one config.toml names as the initial selection.
  final bool proxyMode;

  @override
  Widget build(BuildContext context) {
    final borderColor = isActive ? const Color(0xFF86E0AC) : AppColors.outline;
    final background = isActive ? const Color(0xFFF7FDF9) : AppColors.surface;

    final meta = <String>[
      if (model.baseUrl.isNotEmpty) model.baseUrl,
      'wire_api: ${model.wireApi}',
      if (model.reasoningEffort.isNotEmpty) '推理: ${model.reasoningEffort}',
      if (model.apiKey.isNotEmpty) 'Key: ${maskSecret(model.apiKey)}',
    ].join('  ·  ');

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: isActive ? AppColors.successSoft : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isActive ? Icons.check_rounded : Icons.data_object_rounded,
                  size: 16,
                  color: isActive ? AppColors.success : AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            model.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (isActive) ...[
                          const SizedBox(width: 7),
                          Chip3(
                            label: proxyMode ? '配置初始' : '当前默认',
                            icon: Icons.bolt_rounded,
                            color: AppColors.success,
                            background: AppColors.successSoft,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${model.model}  ·  ${model.providerId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        fontFamily: 'Consolas',
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!isActive)
                Tooltip(
                  message: proxyMode
                      ? '可选：只把 config.toml 的初始模型改成「${model.model}」；在 Codex 模型选择器里直接切换即可，无需点这里'
                      : '写入 config.toml，使 Codex 启动时默认使用此模型',
                  child: FilledButton(
                    onPressed: onSetDefault,
                    style: proxyMode
                        ? FilledButton.styleFrom(
                            backgroundColor: AppColors.primarySoft,
                            foregroundColor: AppColors.primary,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          )
                        : FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                    child: Text(proxyMode ? '设为初始' : '设为默认'),
                  ),
                ),
              const SizedBox(width: 2),
              _IconAction(
                icon: Icons.wifi_tethering_rounded,
                tooltip: '测试连接',
                onTap: onTest,
                color: AppColors.primary,
              ),
              _IconAction(icon: Icons.edit_outlined, tooltip: '编辑', onTap: onEdit),
              _IconAction(icon: Icons.copy_rounded, tooltip: '复制', onTap: onDuplicate),
              _IconAction(
                icon: Icons.delete_outline_rounded,
                tooltip: '删除',
                onTap: onDelete,
                color: AppColors.danger,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
                height: 1.4,
              ),
            ),
          ),
          if (testResult != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: _TestBanner(result: testResult!),
            ),
          ],
        ],
      ),
    );
  }
}

class _TestBanner extends StatelessWidget {
  const _TestBanner({required this.result});
  final ConnectionTestResult result;

  @override
  Widget build(BuildContext context) {
    final ok = result.ok;
    final color = ok ? AppColors.success : AppColors.danger;
    final background = ok ? AppColors.successSoft : AppColors.dangerSoft;
    final border = ok ? const Color(0xFFB7E4C7) : const Color(0xFFF6B4B4);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
            size: 13.5,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${result.title}：${result.summary}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.2, height: 1.4, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color = AppColors.textSecondary,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 17),
      tooltip: tooltip,
      color: color,
      hoverColor: const Color(0x0F0F172A),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      visualDensity: VisualDensity.compact,
    );
  }
}
