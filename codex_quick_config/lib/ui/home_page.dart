import 'dart:io';

import 'package:flutter/material.dart';

import '../models/custom_model.dart';
import '../services/codex_config_service.dart';
import '../services/codex_desktop_process.dart';
import '../services/connection_tester.dart';
import '../services/thread_binding_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'config_path_dialog.dart';
import 'config_viewer_dialog.dart';
import 'dialogs.dart';
import 'help_dialog.dart';
import 'model_editor_dialog.dart';
import 'proxy_settings_dialog.dart';
import 'proxy_traffic_log_dialog.dart';
import 'widgets/default_model_panel.dart';
import 'widgets/model_tile.dart';
import 'widgets/usage_statistics_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});

  final AppState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppState get state => widget.state;

  final Map<int, ConnectionTestResult> _testResults = {};
  final Set<int> _testingIds = {};
  int _rightTab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final connected = state.config.exists && state.config.error == null;
          final statusText = !state.config.exists
              ? '文件不存在'
              : (state.config.error != null ? '解析失败' : '已连接');
          final statusColor = connected
              ? AppColors.success
              : (state.config.error != null
                  ? AppColors.danger
                  : AppColors.warning);

          return Column(
            children: [
              _TopBar(
                state: state,
                configPath: state.configPath,
                statusText: statusText,
                statusColor: statusColor,
                onReload: _reload,
                onChangePath: _chooseConfigPath,
                busy: state.busy,
                proxyMode: state.isProxyMode,
                proxyRunning: state.proxyRunning,
                onToggleMode: _toggleMode,
                onOpenTrafficLog: _openTrafficLog,
                onOpenProxySettings: _openProxySettings,
                onOpenHelp: _openHelp,
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DefaultModelPanel(
                      config: state.config,
                      matchedModel: state.activeModel,
                      onChoosePath: _chooseConfigPath,
                      onOpenLocation: _openConfigLocation,
                      onViewConfig: _viewConfig,
                      onReload: _reload,
                      onImport: _importCurrent,
                      proxyMode: state.isProxyMode,
                      proxyRunning: state.proxyRunning,
                      proxyBaseUrl: state.proxyBaseUrl,
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _rightTabs(),
                          const Divider(height: 1),
                          Expanded(
                            child: _rightTab == 0
                                ? _modelsPane()
                                : UsageStatisticsView(
                                    summary: state.usageSummary,
                                    records: state.recentUsage,
                                    rangeDays: state.usageRangeDays,
                                    onRangeChanged: _changeUsageRange,
                                    onClear: _clearUsage,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _Footer(state: state),
            ],
          );
        },
      ),
    );
  }

  Widget _rightTabs() {
    final total = state.usageSummary.total;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: AppColors.surface,
      child: Row(
        children: [
          _tabButton('模型列表', Icons.tune_rounded, 0, badge: '${state.models.length}'),
          const SizedBox(width: 4),
          _tabButton(
            '用量统计',
            Icons.insights_rounded,
            1,
            badge: total.requests > 0 ? '${total.requests}' : null,
          ),
          const Spacer(),
          if (state.isProxyMode)
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: state.proxyRunning
                        ? AppColors.success
                        : AppColors.warning,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Tooltip(
                  message: state.proxyFallbackNote.isNotEmpty
                      ? state.proxyFallbackNote
                      : (state.proxyExposed
                          ? '代理当前对本机及局域网/外网开放（需访问密钥）'
                          : '代理仅本机可访问'),
                  child: Text(
                    state.proxyRunning
                        ? '代理运行中 · ${state.proxyBaseUrl}'
                            '${state.proxyExposed ? ' · 外网可访问' : ''}'
                            '${state.proxyAccessKey.isEmpty ? ' · 无密钥' : ' · 已设密钥'}'
                        : '代理未启动',
                    style: TextStyle(
                      fontSize: 11,
                      color: state.proxyRunning
                          ? (state.proxyFallbackNote.isNotEmpty
                              ? AppColors.warning
                              : AppColors.textSecondary)
                          : AppColors.warning,
                      fontFamily: 'Consolas',
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _tabButton(String label, IconData icon, int index, {String? badge}) {
    final active = _rightTab == index;
    return InkWell(
      onTap: () => setState(() => _rightTab = index),
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 15,
                color: active ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : AppColors.outline,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _changeUsageRange(int days) async {
    await state.setUsageRange(days);
  }

  Future<void> _openTrafficLog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => ProxyTrafficLogDialog(state: state),
    );
  }

  Future<void> _openHelp() async {
    await showDialog<void>(
      context: context,
      builder: (context) => const HelpDialog(),
    );
  }

  Future<void> _openProxySettings() async {
    await state.refreshLanAddresses();
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => ProxySettingsDialog(state: state),
    );
    if (saved != true || !mounted) return;
    var restarted = false;
    if (state.isProxyMode) {
      // config.toml already carries the new port/key; restart Codex so its
      // in-memory provider config picks them up immediately. Check the process
      // after saving: Codex may have been started or closed while the dialog
      // was open.
      try {
        final running = await state.codexRunningCheck();
        if (running) {
          final exe = await CodexDesktopProcess.runningExecutablePath();
          final stopped = await CodexDesktopProcess.stop();
          if (stopped) {
            restarted = await CodexDesktopProcess.start(executablePath: exe);
          }
        }
      } catch (_) {}
      if (!mounted) return;
    }
    _snack('代理设置已保存并立即生效：${state.proxyBaseUrl}'
        '${state.proxyAccessKey.isEmpty ? '（未设置访问密钥）' : '（已启用访问密钥）'}'
        '${restarted ? '，已重启 Codex 使配置生效' : ''}');
  }

  Future<void> _clearUsage() async {
    final ok = await showConfirmDialog(
      context,
      title: '清空用量统计',
      message: '将删除本地保存的全部 token 用量记录（只影响统计，不影响任何配置或模型）。',
      confirmLabel: '清空',
      danger: true,
    );
    if (!ok || !mounted) return;
    await state.clearUsage();
    if (!mounted) return;
    _snack('已清空用量记录');
  }

  Future<void> _toggleMode() async {
    if (state.busy) return;
    if (state.isProxyMode) {
      final active = state.activeModel ?? state.models.firstOrNull;
      if (active == null) {
        _snackError('请先添加至少一个自定义模型，再退出代理模式');
        return;
      }
      final confirmed = await showConfirmDialog(
        context,
        title: '退出代理模式',
        message: '将把 config.toml 的 model_provider 改回真实服务商「${active.providerId}」，'
            '并停止本地代理（${state.proxyBaseUrl}）。\n\n'
            'Codex Desktop 正在运行时会自动先关闭它，写入后再重新打开。\n\n'
            '退出后旧会话若切到别的模型，可能再次出现“模型不可用”，需要再修复会话绑定。',
        confirmLabel: '退出并写回配置',
      );
      if (!confirmed || !mounted) return;
      await _runWithCodexRestart(() async {
        final result = await state.disableProxyMode(active);
        return '已退出代理模式：${active.model} → ${active.providerId}'
            '${result.backupPath != null ? '（已备份 config.toml.bak）' : ''}';
      });
      return;
    }

    if (state.models.isEmpty) {
      _snackError('请先添加至少一个自定义模型，再启用代理模式');
      return;
    }
    final lines = state.previewProxyMode().map((e) => '• $e').join('\n');
    final confirmed = await showConfirmDialog(
      context,
      title: '启用代理热切换',
      message: '将把 Codex 指向本机代理（${state.proxyBaseUrl}），由代理按模型名转发到各自服务商：\n\n'
          '$lines\n\n'
          '效果：在 Codex 里切换模型立即生效，旧会话也能直接用新模型，不再报“模型不可用”，也不需要重启 Codex。\n\n'
          '每 2 秒会检测代理是否在运行；代理只在程序运行期间工作。\n\n'
          'Codex Desktop 正在运行时会自动先关闭它，写入后再重新打开。',
      confirmLabel: '启用代理模式',
    );
    if (!confirmed || !mounted) return;
    await _runWithCodexRestart(() async {
      final result = await state.enableProxyMode(active: state.activeModel);
      return '已启用代理热切换：${result.catalogCount} 个模型可通过 ${state.proxyBaseUrl} 热切换';
    });
  }

  /// Runs [action] while making sure Codex is closed first (when running) and
  /// reopened afterwards, so the config write cannot be overwritten.
  Future<void> _runWithCodexRestart(Future<String> Function() action) async {
    final running = await state.codexRunningCheck();
    final exe = running ? await CodexDesktopProcess.runningExecutablePath() : null;
    var stopped = false;
    try {
      if (running) {
        stopped = await CodexDesktopProcess.stop();
        if (!stopped) {
          if (!mounted) return;
          _snackError('无法关闭 Codex Desktop，请手动退出 Codex 后重试');
          return;
        }
      }
      final message = await action();
      if (!mounted) return;
      _snack(message);
    } catch (e) {
      if (!mounted) return;
      _snackError('$e');
    } finally {
      if (stopped) {
        await CodexDesktopProcess.start(executablePath: exe);
      }
    }
  }

  Widget _modelsPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _modelsHeader(),
        const Divider(height: 1),
        if (state.threadMismatches.isNotEmpty) _mismatchBanner(),
        Expanded(
          child: state.models.isEmpty
              ? _emptyState()
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  itemCount: state.models.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 7),
                  itemBuilder: (context, index) {
                    final model = state.models[index];
                    final id = model.id;
                    final testing = id != null && _testingIds.contains(id);
                    return ModelTile(
                      model: model,
                      isActive: state.isCurrentDefault(model),
                      proxyMode: state.isProxyMode,
                      onSetDefault: () => _setDefault(model),
                      onEdit: () => _editModel(model),
                      onDuplicate: () => _duplicateModel(model),
                      onDelete: () => _deleteModel(model),
                      onTest: () => _testModel(model),
                      testResult: testing
                          ? ConnectionTestResult(
                              ok: true,
                              title: '正在测试连接…',
                              detail: '请求中',
                            )
                          : (id == null ? null : _testResults[id]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _mismatchBanner() {
    final mismatches = state.threadMismatches;
    final first = mismatches.first;
    final proxy = state.isProxyMode;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
      decoration: const BoxDecoration(
        color: AppColors.warningSoft,
        border: Border(bottom: BorderSide(color: Color(0xFFF5D48B))),
      ),
      child: Row(
        children: [
          const Icon(Icons.link_off_rounded, size: 16, color: AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  proxy
                      ? '有 ${mismatches.length} 个旧会话没有走本地代理'
                      : '有 ${mismatches.length} 个旧会话仍绑定在旧服务商上',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  proxy
                      ? '「${first.label}」仍固定使用 ${first.currentProvider}，绕过代理直连会报“模型不可用”；修复后全部改走代理'
                      : '「${first.label}」当前模型 ${first.model}，却使用 ${first.currentProvider}，'
                          '在 Codex 里继续对话会报“模型不可用”',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF92400E),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: proxy
                ? '把这些旧会话的 model_provider 改为本地代理 codex_proxy（备份到 .codex\\backups\\），'
                    'Codex 正在运行时会自动重启它使修复生效'
                : '把旧会话的 model_provider 改成当前模型对应的服务商（备份到 .codex\\backups\\），'
                    'Codex 正在运行时会自动重启它使修复生效',
            child: FilledButton.icon(
              onPressed: state.busy ? null : _repairThreadBindings,
              icon: const Icon(Icons.build_circle_outlined, size: 15),
              label: Text(proxy ? '接入本地代理' : '修复会话绑定'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.warning,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Proxy-mode "initial model" switch: no Codex restart, no provider/key
  /// rewrite. The proxy routes every request by model name, so switching in
  /// Codex's own picker already works; this only syncs config.toml's `model`.
  Future<void> _setDefaultInProxyMode(CustomModel model) async {
    final confirmed = await showConfirmDialog(
      context,
      title: '设为初始模型（代理模式）',
      message: '代理模式下不需要设默认模型：在 Codex 自己的模型选择器里切换即可立即生效。\n\n'
          '此操作只是把 config.toml 的 model 改为「${model.model}」，'
          '让 Codex 下次启动时默认选中它，并刷新模型目录。\n\n'
          'Codex 仍指向本地代理（${state.proxyBaseUrl}），代理会按请求里的模型名转发到：\n'
          '• ${model.providerId} · ${model.baseUrl}\n\n'
          '无需退出或重启 Codex。',
      confirmLabel: '设为初始模型',
    );
    if (!confirmed || !mounted) return;
    try {
      final result = await state.switchProxyModel(model);
      if (!mounted) return;
      final backup = result.backupPath != null ? '，已备份 config.toml.bak' : '';
      _snack('已将初始模型设为：${model.name}（代理模式，无需重启 Codex$backup）');
    } catch (e) {
      if (!mounted) return;
      _snackError('切换失败：$e');
    }
  }

  Future<void> _repairThreadBindings() async {
    final mismatches = List.of(state.threadMismatches);
    if (mismatches.isEmpty) return;
    final lines = mismatches
        .take(6)
        .map((m) => '• 「${m.label}」 ${m.currentProvider} → ${m.expectedProvider}')
        .join('\n');
    final more = mismatches.length > 6 ? '\n… 以及另外 ${mismatches.length - 6} 个' : '';
    final running = await ThreadBindingService.isCodexDesktopRunning();
    if (!mounted) return;
    final proxy = state.isProxyMode;
    final confirmed = await showConfirmDialog(
      context,
      title: proxy ? '让旧会话走本地代理' : '修复会话绑定',
      message: proxy
          ? 'Codex 恢复旧会话时会用会话自己固定的服务商，而不是 config.toml 里的本地代理，'
              '所以旧会话仍直连真实服务商并报“模型不可用”。\n\n'
              '将把以下会话的 model_provider 改为本地代理 codex_proxy：\n$lines$more\n\n'
              '修改前会备份到 .codex\\backups\\（最多保留 5 份）。'
              '${running ? 'Codex Desktop 正在运行，修复后会自动重启它一次使绑定生效。' : '修复后重新打开 Codex Desktop 即可生效。'}'
          : 'Codex 旧会话会固定创建时的服务商，只改模型不换密钥，'
              '所以切到新模型后仍会报“模型不可用”。\n\n'
              '将把以下会话的 model_provider 改为当前模型对应的服务商：\n$lines$more\n\n'
              '修改前会备份到 .codex\\backups\\（最多保留 5 份）。'
              '${running ? 'Codex Desktop 正在运行，修复后会自动重启它一次使绑定生效。' : '修复后重新打开 Codex Desktop 即可生效。'}',
      confirmLabel: running ? (proxy ? '接入代理并重启 Codex' : '修复并重启 Codex') : (proxy ? '接入代理' : '修复'),
    );
    if (!confirmed || !mounted) return;
    final result = running
        ? await state.repairAndRestartCodex()
        : await state.repairThreadBindings();
    if (!mounted) return;
    if (result.error != null) {
      _snackError('修复失败：${result.error}');
      return;
    }
    if (state.threadMismatches.isNotEmpty) {
      _snackError('已修复 ${result.repaired} 个，仍有 ${state.threadMismatches.length} 个未生效，请退出 Codex Desktop 后重试');
      return;
    }
    final restart = result.requiresCodexRestart ? '，请手动重启 Codex Desktop 生效' : '';
    _snack(proxy
        ? '已将 ${result.repaired} 个旧会话接入本地代理$restart'
        : '已修复 ${result.repaired} 个会话绑定$restart');
  }

  Widget _modelsHeader() {
    final canImport = state.buildPresetFromConfig() != null;
    final proxy = state.isProxyMode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              proxy
                  ? '代理模式：在 Codex 的模型选择器里直接切换即可，这里只需维护模型列表；「设为初始」只改启动时的初始模型'
                  : '在代理模式下切换默认模型无需重启 Codex；修改配置模式写入真实 config.toml',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.3),
            ),
          ),
          Tooltip(
            message: canImport
                ? '将当前 config.toml 的默认模型保存为自定义模型'
                : '当前配置没有可导入的默认模型',
            child: TextButton.icon(
              onPressed: canImport ? _importCurrent : null,
              icon: const Icon(Icons.download_rounded, size: 15),
              label: const Text('从当前配置导入'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            onPressed: _addModel,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('新增模型'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.dashboard_customize_outlined, color: AppColors.primary, size: 23),
          ),
          const SizedBox(height: 10),
          const Text('还没有自定义模型',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
            '新增一个模型，或把当前 config.toml 中的默认模型导入进来。',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: _importCurrent,
                icon: const Icon(Icons.download_rounded, size: 15),
                label: const Text('导入当前配置'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _addModel,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('新增模型'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _reload() async {
    await state.reloadConfig();
    _snack('已重新读取配置文件');
  }

  Future<void> _chooseConfigPath() async {
    final path = await showDialog<String>(
      context: context,
      builder: (context) => ConfigPathDialog(currentPath: state.configPath),
    );
    if (path == null || !mounted) return;
    if (path == state.configPath) return;
    await state.changeConfigPath(path);
    if (!mounted) return;
    _snack('已切换配置文件：$path');
  }

  Future<void> _viewConfig() async {
    await state.reloadConfig();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => ConfigViewerDialog(path: state.configPath),
    );
  }

  Future<void> _openConfigLocation() async {
    final file = File(state.configPath);
    try {
      if (file.existsSync()) {
        await Process.run('explorer.exe', ['/select,', file.path]);
      } else {
        final parent = file.parent;
        if (parent.existsSync()) {
          await Process.run('explorer.exe', [parent.path]);
        } else {
          _snackError('目录不存在：${parent.path}');
        }
      }
    } catch (e) {
      _snackError('无法打开目录：$e');
    }
  }

  Future<void> _addModel() async {
    final result = await showDialog<ModelEditorResult>(
      context: context,
      builder: (context) => ModelEditorDialog(existing: state.models),
    );
    if (result == null || !mounted) return;
    final saved = await state.saveModel(result.model);
    if (!mounted) return;
    _snack('已保存模型：${saved.name}');
    if (result.setAsDefault) {
      await _setDefault(saved);
    }
  }

  Future<void> _editModel(CustomModel model) async {
    final result = await showDialog<ModelEditorResult>(
      context: context,
      builder: (context) => ModelEditorDialog(initial: model, existing: state.models),
    );
    if (result == null || !mounted) return;
    final saved = await state.saveModel(result.model);
    if (!mounted) return;
    _snack('已更新模型：${saved.name}');
    if (result.setAsDefault) {
      await _setDefault(saved);
    }
  }

  Future<void> _duplicateModel(CustomModel model) async {
    final copy = model.copyWith(
      id: null,
      name: '${model.name} 副本',
      createdAt: null,
      updatedAt: null,
    );
    final result = await showDialog<ModelEditorResult>(
      context: context,
      builder: (context) => ModelEditorDialog(initial: copy, existing: state.models),
    );
    if (result == null || !mounted) return;
    final saved = await state.saveModel(result.model);
    if (!mounted) return;
    _snack('已复制模型：${saved.name}');
    if (result.setAsDefault) {
      await _setDefault(saved);
    }
  }

  Future<void> _testModel(CustomModel model) async {
    final id = model.id;
    if (id == null) return;
    setState(() {
      _testingIds.add(id);
      _testResults.remove(id);
    });
    final result = await ConnectionTester.test(
      baseUrl: model.baseUrl,
      model: model.model,
      wireApi: model.wireApi,
      apiKey: model.apiKey,
      providerId: model.providerId,
      providerName: model.providerName,
      reasoningEffort: model.reasoningEffort,
    );
    if (!mounted) return;
    setState(() {
      _testingIds.remove(id);
      _testResults[id] = result;
    });
    if (result.ok) {
      _snack('连接成功：${model.name}（${result.summary}）');
    } else {
      _snackError('连接失败：${result.title} · ${result.summary}');
    }
  }

  Future<void> _deleteModel(CustomModel model) async {
    final confirmed = await showConfirmDialog(
      context,
      title: '删除自定义模型',
      message: '确定删除「${model.name}」吗？\n\n只删除本地保存的模型配置，不会修改当前 config.toml。',
      confirmLabel: '删除',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    if (model.id != null) {
      await state.deleteModel(model.id!);
      setState(() => _testResults.remove(model.id));
    }
    if (!mounted) return;
    _snack('已删除：${model.name}');
  }

  Future<void> _setDefault(CustomModel model) async {
    if (state.isProxyMode) {
      await _setDefaultInProxyMode(model);
      return;
    }
    final running = await ThreadBindingService.isCodexDesktopRunning();
    final codexExe =
        running ? await CodexDesktopProcess.runningExecutablePath() : null;

    final List<String> changes;
    try {
      changes = CodexConfigService.previewChanges(
        configPath: state.configPath,
        model: model,
        saved: state.models,
      );
    } catch (e) {
      _snackError('$e');
      return;
    }
    if (!mounted) return;

    final usesBuiltinProvider =
        model.providerId == 'openai' && model.baseUrl.trim().isEmpty;
    final isNewProvider =
        !usesBuiltinProvider && !state.config.providers.containsKey(model.providerId);
    final confirmed = await showApplyDefaultDialog(
      context,
      model: model,
      configPath: state.configPath,
      changes: changes,
      isNewProvider: isNewProvider,
      usesBuiltinProvider: usesBuiltinProvider,
    );
    if (!confirmed || !mounted) return;

    var codexStopped = false;
    try {
      if (running) {
        codexStopped = await CodexDesktopProcess.stop();
        if (!codexStopped) {
          if (!mounted) return;
          _snackError('无法关闭 Codex Desktop，请手动退出 Codex 后再设为默认');
          return;
        }
      }
      final result = await state.applyDefault(model);
      if (!mounted) return;
      var repaired = 0;
      if (state.threadMismatches.isNotEmpty) {
        final repair = await state.repairThreadBindings();
        repaired = repair.repaired;
      }
      var restarted = false;
      if (running) {
        restarted = await CodexDesktopProcess.start(executablePath: codexExe);
      }
      if (!mounted) return;
      final backup = result.backupPath != null ? '，已备份 config.toml.bak' : '';
      final repairNote = repaired > 0 ? '，已同步修复 $repaired 个旧会话绑定' : '';
      final restartNote = running
          ? (restarted ? '，已自动重启 Codex Desktop' : '，请手动重新打开 Codex Desktop')
          : '';
      _snack('已设为默认：${model.name}（已写入模型目录 ${result.catalogCount} 个模型$backup）$repairNote$restartNote');
    } catch (e) {
      if (codexStopped) {
        await CodexDesktopProcess.start(executablePath: codexExe);
      }
      if (!mounted) return;
      _snackError('写入配置失败：$e');
    }
  }

  Future<void> _importCurrent() async {
    final preset = state.buildPresetFromConfig();
    if (preset == null) {
      _snackError('当前配置没有可导入的默认模型');
      return;
    }
    final duplicate = state.models.any(
      (m) => m.model == preset.model && m.providerId == preset.providerId,
    );
    if (duplicate) {
      _snack('该模型已在自定义列表中');
      return;
    }
    final result = await showDialog<ModelEditorResult>(
      context: context,
      builder: (context) => ModelEditorDialog(
        initial: preset,
        existing: state.models,
        allowSetDefault: false,
      ),
    );
    if (result == null || !mounted) return;
    final saved = await state.saveModel(result.model);
    if (!mounted) return;
    _snack('已导入模型：${saved.name}');
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
      ));
  }

  void _snackError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        backgroundColor: AppColors.danger,
        content: Text(message),
        duration: const Duration(seconds: 4),
      ));
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.state,
    required this.configPath,
    required this.statusText,
    required this.statusColor,
    required this.onReload,
    required this.onChangePath,
    required this.busy,
    required this.proxyMode,
    required this.proxyRunning,
    required this.onToggleMode,
    required this.onOpenTrafficLog,
    required this.onOpenProxySettings,
    required this.onOpenHelp,
  });

  final AppState state;
  final String configPath;
  final String statusText;
  final Color statusColor;
  final VoidCallback onReload;
  final VoidCallback onChangePath;
  final bool busy;
  final bool proxyMode;
  final bool proxyRunning;
  final VoidCallback onToggleMode;
  final VoidCallback onOpenTrafficLog;
  final VoidCallback onOpenProxySettings;
  final VoidCallback onOpenHelp;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.outline)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Image.asset(
              'assets/app_icon.png',
              width: 26,
              height: 26,
              filterQuality: FilterQuality.high,
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Codex 快速配置',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.2),
          ),
          const SizedBox(width: 12),
          Container(width: 1, height: 16, color: AppColors.outline),
          const SizedBox(width: 12),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            statusText,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: statusColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: '当前配置文件路径，点击可更改',
              child: InkWell(
                onTap: onChangePath,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    configPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                      fontFamily: 'Consolas',
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _modeSwitch(),
          if (proxyMode) ...[
            const SizedBox(width: 6),
            _trafficLogButton(),
            const SizedBox(width: 6),
            _proxySettingsButton(),
          ],
          const SizedBox(width: 8),
          Tooltip(
            message: '重新读取配置',
            child: InkWell(
              onTap: busy ? null : onReload,
              borderRadius: BorderRadius.circular(7),
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: AppColors.outline),
                ),
                child: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 17, color: AppColors.textSecondary),
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            onPressed: onChangePath,
            icon: const Icon(Icons.folder_open_rounded, size: 15),
            label: const Text('配置文件路径'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '使用说明',
            child: OutlinedButton.icon(
              onPressed: onOpenHelp,
              icon: const Icon(Icons.help_outline_rounded, size: 15),
              label: const Text('帮助'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trafficLogButton() {
    return ValueListenableBuilder<int>(
      valueListenable: state.proxyTrafficRevision,
      builder: (context, _, _) {
        final count = state.proxyTraffic.length;
        return Tooltip(
          message: '查看代理实时交互报文（Codex → 本地代理 → 上游服务商）',
          child: OutlinedButton.icon(
            onPressed: onOpenTrafficLog,
            icon: const Icon(Icons.receipt_long_rounded, size: 15),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('报文日志'),
                if (count > 0) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        );
      },
    );
  }

  Widget _proxySettingsButton() {
    return Tooltip(
      message: '修改代理监听地址、端口与访问密钥（保存立即生效）',
      child: OutlinedButton.icon(
        onPressed: onOpenProxySettings,
        icon: Icon(
          state.proxyAccessKey.isEmpty
              ? Icons.settings_ethernet_rounded
              : Icons.verified_user_outlined,
          size: 15,
          color: state.proxyAccessKey.isEmpty ? AppColors.warning : AppColors.success,
        ),
        label: const Text('代理设置'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          minimumSize: const Size(0, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _modeSwitch() {
    Widget option(
      String label,
      IconData icon,
      bool active,
      String tip,
    ) {
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: busy ? null : (active ? null : onToggleMode),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: active ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 14,
                    color: active ? Colors.white : AppColors.textSecondary),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: proxyMode
          ? '代理热切换模式：Codex 走本地代理，切换模型无需重启'
          : '两种模式：修改配置（写入 config.toml）与代理热切换（本地代理）',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.outline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            option('修改配置', Icons.edit_note_rounded, !proxyMode,
                '修改配置模式：直接写入 config.toml（当前：${proxyMode ? '代理热切换' : '修改配置'}）'),
            option('代理热切换', Icons.swap_horiz_rounded, proxyMode,
                proxyMode
                    ? (proxyRunning ? '本地代理运行中' : '代理未启动')
                    : '代理热切换：本地代理按模型名转发，可统计 token'),
          ],
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.outline)),
      ),
      child: Row(
        children: [
          const Icon(Icons.storage_rounded, size: 12, color: AppColors.textMuted),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '数据库：${state.databasePath}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            '配置路径与自定义模型均保存在本地数据库',
            style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
