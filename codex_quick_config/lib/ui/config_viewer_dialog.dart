import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

class ConfigViewerDialog extends StatefulWidget {
  const ConfigViewerDialog({super.key, required this.path});

  final String path;

  @override
  State<ConfigViewerDialog> createState() => _ConfigViewerDialogState();
}

class _ConfigViewerDialogState extends State<ConfigViewerDialog> {
  String? _content;
  String? _error;
  DateTime? _modifiedAt;
  bool _maskSecrets = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final file = File(widget.path);
    try {
      if (!file.existsSync()) {
        setState(() {
          _loading = false;
          _content = null;
          _error = '配置文件不存在：${widget.path}';
          _modifiedAt = null;
        });
        return;
      }
      final raw = file.readAsStringSync();
      final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
      final stat = file.statSync();
      setState(() {
        _loading = false;
        _content = content;
        _error = null;
        _modifiedAt = stat.modified;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _content = null;
        _error = '读取失败：$e';
        _modifiedAt = null;
      });
    }
  }

  String get _displayContent {
    final content = _content ?? '';
    if (!_maskSecrets) return content;
    return _maskSecretsInToml(content);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width * 0.72).clamp(560.0, 900.0);
    final height = (size.height * 0.78).clamp(380.0, 700.0);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            const Divider(height: 1),
            Expanded(child: _body()),
            const Divider(height: 1),
            _footer(context),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.description_outlined,
                color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('查看配置',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    if (_modifiedAt != null)
                      Text(
                        '最后修改 ${_formatTime(_modifiedAt!)}',
                        style: const TextStyle(
                            fontSize: 10.8, color: AppColors.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  widget.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontFamily: 'Consolas',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _toolButton(
            icon: _maskSecrets
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            label: _maskSecrets ? '显示密钥' : '隐藏密钥',
            active: !_maskSecrets,
            onTap: () => setState(() => _maskSecrets = !_maskSecrets),
          ),
          const SizedBox(width: 6),
          _toolButton(
            icon: Icons.refresh_rounded,
            label: '刷新',
            onTap: _loading ? null : _load,
          ),
          const SizedBox(width: 2),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 19),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: AppColors.danger, size: 30),
              const SizedBox(height: 10),
              SelectableText(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.textSecondary, height: 1.6),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('重新读取'),
              ),
            ],
          ),
        ),
      );
    }

    final text = _displayContent;
    if (text.trim().isEmpty) {
      return const Center(
        child: Text('配置文件为空',
            style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
      );
    }

    final lines = text.split('\n');
    return Container(
      color: const Color(0xFFF8FAFC),
      child: Scrollbar(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 8, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                padding: const EdgeInsets.only(right: 10),
                alignment: Alignment.topRight,
                child: Text(
                  [for (var i = 1; i <= lines.length; i++) '$i'].join('\n'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.6,
                    color: AppColors.textMuted,
                    fontFamily: 'Consolas',
                  ),
                ),
              ),
              Expanded(
                child: SelectableText.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      fontFamily: 'Consolas',
                      color: AppColors.textPrimary,
                    ),
                    children: _highlight(lines),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final lineCount = _content == null ? 0 : _content!.split('\n').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 9, 12, 9),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded,
              size: 13, color: AppColors.textMuted),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              _maskSecrets
                  ? '已隐藏敏感字段（experimental_bearer_token 等），仅供查看，修改请用编辑或设为默认'
                  : '正在显示完整内容，请注意密钥安全',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.8, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$lineCount 行',
            style: const TextStyle(fontSize: 10.8, color: AppColors.textMuted),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _content == null
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: _displayContent));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(const SnackBar(
                        content: Text('已复制配置内容'),
                        duration: Duration(seconds: 2),
                      ));
                  },
            icon: const Icon(Icons.copy_rounded, size: 14),
            label: const Text('复制'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active ? const Color(0xFFC7D4FB) : AppColors.outline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 14,
                color: active ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: active ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<TextSpan> _highlight(List<String> lines) {
    final spans = <TextSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      spans.addAll(_highlightLine(line));
      if (i < lines.length - 1) spans.add(const TextSpan(text: '\n'));
    }
    return spans;
  }

  static List<TextSpan> _highlightLine(String line) {
    final trimmed = line.trim();
    if (trimmed.startsWith('#') || trimmed.startsWith(';')) {
      return [TextSpan(text: line, style: const TextStyle(color: AppColors.textMuted))];
    }
    final header = RegExp(r'^(\s*\[\[?)(.+?)(\]\]?)(\s*(?:#.*)?)$').firstMatch(line);
    if (header != null) {
      return [
        TextSpan(text: header.group(1), style: const TextStyle(color: AppColors.textSecondary)),
        TextSpan(
          text: header.group(2),
          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
        ),
        TextSpan(text: header.group(3), style: const TextStyle(color: AppColors.textSecondary)),
        TextSpan(text: header.group(4), style: const TextStyle(color: AppColors.textMuted)),
      ];
    }
    final kv = RegExp(r'^(\s*)([^=]+?)(\s*=\s*)(.*)$').firstMatch(line);
    if (kv != null) {
      final value = kv.group(4) ?? '';
      final isSecret = _secretKey.hasMatch(kv.group(2) ?? '');
      return [
        TextSpan(text: kv.group(1)),
        TextSpan(
          text: kv.group(2),
          style: const TextStyle(color: Color(0xFF0F766E)),
        ),
        TextSpan(text: kv.group(3), style: const TextStyle(color: AppColors.textSecondary)),
        TextSpan(
          text: value,
          style: TextStyle(
            color: isSecret ? const Color(0xFFB45309) : const Color(0xFF1D4ED8),
            fontWeight: isSecret ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ];
    }
    return [TextSpan(text: line)];
  }

  static final RegExp _secretKey = RegExp(
    r'(token|api_?key|secret|password|bearer)',
    caseSensitive: false,
  );

  /// Replaces the value of sensitive keys with a masked placeholder while
  /// keeping the rest of the file byte-identical for reading.
  static String _maskSecretsInToml(String content) {
    final lines = content.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final match = RegExp(r'^(\s*[^=#]+?\s*=\s*)(".*"|\x27.*\x27)(\s*(?:#.*)?)$')
          .firstMatch(lines[i]);
      if (match == null) continue;
      final key = match.group(1)!;
      if (!_secretKey.hasMatch(key)) continue;
      final rawValue = match.group(2)!;
      final inner = rawValue.length >= 2
          ? rawValue.substring(1, rawValue.length - 1)
          : rawValue;
      if (inner.trim().isEmpty) continue;
      lines[i] = '$key"${_maskValue(inner)}"${match.group(3) ?? ''}';
    }
    return lines.join('\n');
  }

  static String _maskValue(String value) {
    if (value.length <= 8) return '••••';
    return '${value.substring(0, 6)}••••${value.substring(value.length - 4)}';
  }

  static String _formatTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}
