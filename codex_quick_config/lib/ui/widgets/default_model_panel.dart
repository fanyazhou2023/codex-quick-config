import 'package:flutter/material.dart';

import '../../models/codex_config.dart';
import '../../models/custom_model.dart';
import '../../theme.dart';

class DefaultModelPanel extends StatelessWidget {
  const DefaultModelPanel({
    super.key,
    required this.config,
    required this.matchedModel,
    required this.onChoosePath,
    required this.onOpenLocation,
    required this.onViewConfig,
    required this.onReload,
    required this.onImport,
    this.proxyMode = false,
    this.proxyRunning = false,
    this.proxyBaseUrl = '',
  });

  final CodexConfig config;
  final CustomModel? matchedModel;
  final VoidCallback onChoosePath;
  final VoidCallback onOpenLocation;
  final VoidCallback onViewConfig;
  final VoidCallback onReload;
  final VoidCallback onImport;
  final bool proxyMode;
  final bool proxyRunning;
  final String proxyBaseUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 316,
      color: AppColors.surface,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                proxyMode ? '当前默认模型 · 代理模式' : '当前默认模型',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.3,
                ),
              ),
              const Spacer(),
              _statusChip(),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(child: _body()),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(proxyMode ? Icons.alt_route_rounded : Icons.shield_outlined,
                  size: 13, color: AppColors.textMuted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  proxyMode
                      ? (proxyRunning
                          ? 'Codex 走本地代理 $proxyBaseUrl'
                          : '代理未启动，切回后会自动拉起')
                      : '写入前自动备份为 config.toml.bak',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
              ),
              IconButton(
                onPressed: onReload,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                tooltip: '重新读取配置',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 26, height: 26),
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip() {
    if (!config.exists) {
      return const Chip3(
        label: '文件不存在',
        color: AppColors.warning,
        background: AppColors.warningSoft,
      );
    }
    if (config.error != null) {
      return const Chip3(
        label: '解析失败',
        color: AppColors.danger,
        background: AppColors.dangerSoft,
      );
    }
    if (proxyMode) {
      return const Chip3(
        label: '代理热切换',
        icon: Icons.swap_horiz_rounded,
        color: AppColors.primary,
        background: AppColors.primarySoft,
      );
    }
    return const Chip3(
      label: '生效中',
      icon: Icons.bolt_rounded,
      color: AppColors.success,
      background: AppColors.successSoft,
    );
  }

  Widget _body() {
    if (!config.exists) {
      return _notice(
        icon: Icons.folder_off_outlined,
        color: AppColors.warning,
        background: AppColors.warningSoft,
        border: const Color(0xFFF5D48B),
        title: '未找到配置文件',
        message: '请确认文件存在，或重新选择 Codex 的 config.toml。',
        actions: [
          FilledButton(onPressed: onChoosePath, child: const Text('选择配置文件')),
        ],
      );
    }
    if (config.error != null) {
      return _notice(
        icon: Icons.error_outline_rounded,
        color: AppColors.danger,
        background: AppColors.dangerSoft,
        border: const Color(0xFFF6B4B4),
        title: '配置文件解析失败',
        message: config.error!,
        actions: [
          OutlinedButton(onPressed: onReload, child: const Text('重新读取')),
        ],
      );
    }
    if (!config.hasDefaultModel) {
      return _notice(
        icon: Icons.settings_ethernet_rounded,
        color: AppColors.primary,
        background: AppColors.primarySoft,
        border: const Color(0xFFC7D2FE),
        title: '配置文件中没有默认模型',
        message: '在右侧选择或新增模型，并设为默认。',
        actions: [
          OutlinedButton(onPressed: onViewConfig, child: const Text('查看配置')),
        ],
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (matchedModel != null) ...[
          Text(
            matchedModel!.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w800, height: 1.2),
          ),
          const SizedBox(height: 2),
        ],
        Text(
          matchedModel != null ? matchedModel!.model : config.model,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
            fontFamily: 'Consolas',
          ),
        ),
        if (matchedModel != null) ...[
          const SizedBox(height: 2),
          Text(
            '配置文件 model = ${config.model}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textMuted,
              fontFamily: 'Consolas',
            ),
          ),
        ],
        const SizedBox(height: 10),
        _chipRows(),
        const SizedBox(height: 10),
        _configCard(),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onOpenLocation,
          icon: const Icon(Icons.folder_open_rounded, size: 15),
          label: const Text('打开配置目录'),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: onViewConfig,
          icon: const Icon(Icons.article_outlined, size: 15),
          label: const Text('查看配置'),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: onImport,
          icon: const Icon(Icons.download_rounded, size: 15),
          label: const Text('导入为自定义模型'),
        ),
      ],
    );
  }

  Widget _chipRows() {
    final provider = config.activeProvider;
    final chips = <Widget>[
      if (provider != null && provider.name.isNotEmpty)
        Chip3(
          label: provider.name,
          color: AppColors.primary,
          background: AppColors.primarySoft,
        ),
      Chip3(
        label: proxyMode ? 'provider: $proxyId' : config.modelProvider,
        color: AppColors.textSecondary,
        background: const Color(0xFFF1F5F9),
      ),
      if (config.reasoningEffort.isNotEmpty)
        Chip3(
          label: '推理: ${config.reasoningEffort}',
          color: AppColors.textSecondary,
          background: const Color(0xFFF1F5F9),
        ),
      if (provider != null && provider.wireApi.isNotEmpty)
        Chip3(
          label: 'wire_api: ${provider.wireApi}',
          color: AppColors.textSecondary,
          background: const Color(0xFFF1F5F9),
        ),
      if (provider != null && provider.hasBearerToken)
        Chip3(
          label: 'Key: ${maskSecret(provider.apiKey)}',
          color: AppColors.textSecondary,
          background: const Color(0xFFF1F5F9),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }

  static const proxyId = 'codex_proxy';

  Widget _configCard() {
    final provider = config.activeProvider;
    final baseUrl = provider?.baseUrl ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (baseUrl.isNotEmpty) ...[
            const Text('BASE URL',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                    letterSpacing: 0.5)),
            const SizedBox(height: 3),
            Text(baseUrl,
                style: const TextStyle(
                    fontSize: 12, fontFamily: 'Consolas', height: 1.4)),
            const SizedBox(height: 8),
          ],
          const Text('配置文件',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                  letterSpacing: 0.5)),
          const SizedBox(height: 3),
          Text(config.path,
              style: const TextStyle(
                  fontSize: 11.5, fontFamily: 'Consolas', height: 1.4)),
        ],
      ),
    );
  }

  Widget _notice({
    required IconData icon,
    required Color color,
    required Color background,
    required Color border,
    required String title,
    required String message,
    required List<Widget> actions,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700, color: color)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message,
              style: const TextStyle(fontSize: 12, height: 1.5)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}
