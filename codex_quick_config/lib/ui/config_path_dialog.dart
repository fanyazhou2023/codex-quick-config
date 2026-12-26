import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/codex_config_service.dart';
import '../theme.dart';

class ConfigPathDialog extends StatefulWidget {
  const ConfigPathDialog({super.key, required this.currentPath});

  final String currentPath;

  @override
  State<ConfigPathDialog> createState() => _ConfigPathDialogState();
}

class _ConfigPathDialogState extends State<ConfigPathDialog> {
  late final TextEditingController _controller;
  String? _error;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentPath);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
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
                    child: const Icon(Icons.folder_open_rounded,
                        color: AppColors.primary, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('设置 Codex 配置文件路径',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        SizedBox(height: 2),
                        Text('所有修改都会写入这里指定的实际 config.toml',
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
              TextField(
                controller: _controller,
                style: const TextStyle(fontSize: 13),
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'config.toml 完整路径',
                  hintText: r'例如：C:\Users\你的用户名\.codex\config.toml',
                  errorText: _error,
                  suffixIcon: IconButton(
                    tooltip: '浏览…',
                    onPressed: _picking ? null : _pickFile,
                    icon: _picking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.folder_open_rounded, size: 19),
                  ),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 8),
              const Text(
                '支持任意位置的 config.toml，例如备用配置或桌面上的副本。',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _restoreDefault,
                    icon: const Icon(Icons.settings_backup_restore_rounded, size: 17),
                    label: const Text('恢复默认路径'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openFolder,
                    icon: const Icon(Icons.open_in_new_rounded, size: 17),
                    label: const Text('打开所在文件夹'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('保存路径'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickFile() async {
    setState(() => _picking = true);
    try {
      final current = _controller.text.trim();
      final picked = await FilePicker.pickFile(
        dialogTitle: '选择 Codex 配置文件',
        type: FileType.custom,
        allowedExtensions: const ['toml'],
        initialDirectory: current.isNotEmpty && File(current).existsSync()
            ? File(current).parent.path
            : null,
      );
      final path = picked?.path;
      if (path != null && path.isNotEmpty) {
        setState(() {
          _controller.text = path;
          _error = null;
        });
      }
    } catch (e) {
      setState(() => _error = '打开文件选择器失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _restoreDefault() {
    setState(() {
      _controller.text = CodexConfigService.resolveDefaultConfigPath();
      _error = null;
    });
  }

  Future<void> _openFolder() async {
    final path = _controller.text.trim();
    final file = File(path);
    try {
      if (file.existsSync()) {
        await Process.run('explorer.exe', ['/select,', file.path]);
      } else {
        final parent = file.parent;
        if (parent.existsSync()) {
          await Process.run('explorer.exe', [parent.path]);
        }
      }
    } catch (_) {}
  }

  void _submit() {
    final path = _controller.text.trim();
    if (path.isEmpty) {
      setState(() => _error = '请输入配置文件路径');
      return;
    }
    if (!path.toLowerCase().endsWith('.toml')) {
      setState(() => _error = '配置文件需以 .toml 结尾');
      return;
    }
    if (!File(path).existsSync()) {
      setState(() => _error = '该路径下没有找到文件，请确认后重试');
      return;
    }
    Navigator.of(context).pop(path);
  }
}
