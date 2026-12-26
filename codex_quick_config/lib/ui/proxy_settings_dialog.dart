import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/codex_config_service.dart';
import '../state/app_state.dart';
import '../theme.dart';

class ProxySettingsDialog extends StatefulWidget {
  const ProxySettingsDialog({super.key, required this.state});

  final AppState state;

  @override
  State<ProxySettingsDialog> createState() => _ProxySettingsDialogState();
}

class _ProxySettingsDialogState extends State<ProxySettingsDialog> {
  late final TextEditingController _port;
  late final TextEditingController _key;
  late String _host;
  bool _obscure = true;
  String? _portError;
  String? _keyError;
  String? _saveError;
  bool _saving = false;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _port = TextEditingController(text: '${state.proxyPort}');
    _key = TextEditingController(text: state.proxyAccessKey);
    _host = state.proxyHost;
  }

  @override
  void dispose() {
    _port.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exposed = _host == '0.0.0.0';
    final keyEmpty = _key.text.trim().isEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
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
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.settings_ethernet_rounded,
                          color: AppColors.primary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('代理设置',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          SizedBox(height: 2),
                          Text('保存后立即重启代理并更新 config.toml；Codex 正在运行会自动重启一次',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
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
                const SizedBox(height: 18),
                _sectionLabel('监听范围'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _hostOption(
                        value: '127.0.0.1',
                        icon: Icons.computer_rounded,
                        title: '仅本机访问',
                        subtitle: '127.0.0.1 · 其他设备无法访问（推荐）',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _hostOption(
                        value: '0.0.0.0',
                        icon: Icons.lan_rounded,
                        title: '外网 / 局域网可访问',
                        subtitle: '0.0.0.0 · 需开放防火墙端口',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _sectionLabel('端口'),
                const SizedBox(height: 8),
                TextField(
                  controller: _port,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(fontSize: 13, fontFamily: 'Consolas'),
                  decoration: InputDecoration(
                    labelText: '监听端口（1024–65535）',
                    errorText: _portError,
                    suffixIcon: Tooltip(
                      message: '恢复默认端口 ${CodexConfigService.defaultProxyPort}',
                      child: IconButton(
                        onPressed: () {
                          setState(() {
                            _port.text = '${CodexConfigService.defaultProxyPort}';
                            _portError = null;
                          });
                        },
                        icon: const Icon(Icons.settings_backup_restore_rounded, size: 19),
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() => _portError = null),
                ),
                const SizedBox(height: 14),
                _sectionLabel('访问密钥'),
                const SizedBox(height: 8),
                TextField(
                  controller: _key,
                  obscureText: _obscure,
                  style: const TextStyle(fontSize: 13, fontFamily: 'Consolas'),
                  decoration: InputDecoration(
                    labelText: '代理访问密钥（可选，建议设置）',
                    hintText: '至少 8 位，不含空格',
                    errorText: _keyError,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Tooltip(
                          message: '随机生成密钥',
                          child: IconButton(
                            onPressed: _generateKey,
                            icon: const Icon(Icons.casino_outlined, size: 19),
                          ),
                        ),
                        Tooltip(
                          message: _obscure ? '显示密钥' : '隐藏密钥',
                          child: IconButton(
                            onPressed: () => setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 19,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  onChanged: (_) {
                    setState(() {
                      _keyError = null;
                      _saveError = null;
                    });
                  },
                ),
                const SizedBox(height: 6),
                const Text(
                  '设置后，所有请求必须携带 Authorization: Bearer <密钥>。程序会把密钥写入 config.toml 的 '
                  'experimental_bearer_token，Codex 会自动带上；没有密钥的本机程序或外部设备会被 401 拒绝。',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.5),
                ),
                const SizedBox(height: 12),
                _statusPreview(exposed: exposed, keyEmpty: keyEmpty),
                if (_saveError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: const Color(0xFFF6B4B4)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 15, color: AppColors.danger),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _saveError!,
                            style: const TextStyle(
                                fontSize: 12, height: 1.5, color: AppColors.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: _saving ? null : _resetDefaults,
                      child: const Text('恢复默认'),
                    ),
                    const Spacer(),
                    OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('保存并立即生效'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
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

  Widget _hostOption({
    required String value,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _host == value;
    return InkWell(
      onTap: () => setState(() {
        _host = value;
        _saveError = null;
      }),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.outline,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon,
                size: 18,
                color: selected ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? AppColors.primary : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                        fontSize: 10.8, color: AppColors.textMuted, height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusPreview({required bool exposed, required bool keyEmpty}) {
    final port = AppState.validateProxyPort(_port.text) == null
        ? int.parse(_port.text.trim())
        : state.proxyPort;
    final host = exposed ? (state.lanAddresses.firstOrNull ?? '192.168.x.x') : '127.0.0.1';
    final url = 'http://$host:$port/v1'
        '${exposed ? '  ← 外网/局域网可访问的地址' : '  ← 仅本机'}';
    final Color bg;
    final Color border;
    final Color fg;
    final IconData icon;
    final String headline;
    final String detail;
    if (exposed && keyEmpty) {
      bg = AppColors.dangerSoft;
      border = const Color(0xFFF6B4B4);
      fg = AppColors.danger;
      icon = Icons.warning_amber_rounded;
      headline = '风险：已允许外网访问但未设置访问密钥';
      detail = '本机其他程序或外部设备可以直接用你保存的上游 API Key 转发请求。请设置访问密钥，或改回「仅本机访问」。';
    } else if (exposed) {
      bg = AppColors.warningSoft;
      border = const Color(0xFFF5D48B);
      fg = AppColors.warning;
      icon = Icons.lan_rounded;
      headline = '外部设备可访问（需带访问密钥）';
      detail = '请确认已在 Windows 防火墙放行 TCP $port 入站端口，并只在需要时把地址和密钥提供给对方。';
    } else if (keyEmpty) {
      bg = AppColors.warningSoft;
      border = const Color(0xFFF5D48B);
      fg = AppColors.warning;
      icon = Icons.info_outline_rounded;
      headline = '本机可访问，但未设置访问密钥';
      detail = '本机上任何程序（包括网页）都可以调用这个代理，借用你保存的上游 API Key 和额度。建议设置访问密钥。';
    } else {
      bg = AppColors.successSoft;
      border = const Color(0xFFB7E4C7);
      fg = AppColors.success;
      icon = Icons.verified_user_outlined;
      headline = '仅本机可访问，且已启用访问密钥';
      detail = '外部设备无法连接；本机程序没有密钥也会被 401 拒绝。';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: fg),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline,
                    style: TextStyle(
                        fontSize: 12.3, fontWeight: FontWeight.w700, color: fg)),
                const SizedBox(height: 3),
                Text(detail,
                    style: const TextStyle(
                        fontSize: 11.5, height: 1.5, color: AppColors.textSecondary)),
                const SizedBox(height: 4),
                SelectableText(
                  url,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'Consolas',
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _generateKey() {
    const chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final random = Random.secure();
    final key = List.generate(32, (_) => chars[random.nextInt(chars.length)]).join();
    setState(() {
      _key.text = key;
      _keyError = null;
      _obscure = false;
      _saveError = null;
    });
  }

  void _resetDefaults() {
    setState(() {
      _host = CodexConfigService.defaultProxyHost;
      _port.text = '${CodexConfigService.defaultProxyPort}';
      _key.text = '';
      _portError = null;
      _keyError = null;
      _saveError = null;
    });
  }

  Future<void> _submit() async {
    final portError = AppState.validateProxyPort(_port.text);
    final keyError = AppState.validateProxyAccessKey(_key.text);
    if (portError != null || keyError != null) {
      setState(() {
        _portError = portError;
        _keyError = keyError;
      });
      return;
    }
    final key = _key.text.trim();
    final exposed = _host == '0.0.0.0';
    if (exposed && key.isEmpty) {
      setState(() {
        _keyError = '外网可访问时必须设置访问密钥（至少 8 位）';
      });
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await state.saveProxySettings(
        host: _host,
        port: int.parse(_port.text.trim()),
        accessKey: key,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = '保存失败：$e';
      });
    }
  }
}
