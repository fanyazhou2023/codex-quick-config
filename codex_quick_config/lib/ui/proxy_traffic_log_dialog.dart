import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/proxy_traffic_entry.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Live view of proxied request/response payloads (Codex <-> local proxy <->
/// upstream). Refreshes as streamed SSE chunks arrive.
class ProxyTrafficLogDialog extends StatefulWidget {
  const ProxyTrafficLogDialog({super.key, required this.state});

  final AppState state;

  @override
  State<ProxyTrafficLogDialog> createState() => _ProxyTrafficLogDialogState();
}

class _ProxyTrafficLogDialogState extends State<ProxyTrafficLogDialog> {
  int? _selectedId;
  String _view = 'response'; // response | request | sse
  bool _fullscreen = false;
  bool _showList = true;

  final ScrollController _detailScroll = ScrollController();
  int _lastRenderedId = -1;
  int _lastRenderedLength = -1;

  AppState get state => widget.state;

  @override
  void dispose() {
    _detailScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width * 0.96).clamp(760.0, 1600.0);
    final height = (size.height * 0.94).clamp(460.0, 1100.0);
    final body = CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.f11): () =>
            setState(() => _fullscreen = !_fullscreen),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_fullscreen) {
            setState(() => _fullscreen = false);
          } else {
            Navigator.of(context).maybePop();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const Divider(height: 1),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: state.proxyTrafficRevision,
                builder: (context, _, _) {
                  final entries = state.proxyTraffic;
                  if (entries.isEmpty) return _emptyState();
                  final selected = _selected(entries);
                  _maybeAutoFollow(selected);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_showList) ...[
                        SizedBox(
                          width: _fullscreen ? 330 : 310,
                          child: _entryList(entries, selected),
                        ),
                        const VerticalDivider(width: 1),
                      ],
                      Expanded(child: _detail(selected)),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (_fullscreen) {
      return Dialog.fullscreen(
        backgroundColor: AppColors.surface,
        child: SafeArea(child: body),
      );
    }
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: SizedBox(width: width, height: height, child: body),
    );
  }

  /// While an SSE response is still streaming, keep the view pinned to the
  /// newest content so the user can watch events arrive.
  void _maybeAutoFollow(ProxyTrafficEntry selected) {
    final length = selected.responseBody.length;
    final switched = selected.id != _lastRenderedId;
    final grew = length != _lastRenderedLength;
    _lastRenderedId = selected.id;
    _lastRenderedLength = length;
    if (!switched && !grew) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_detailScroll.hasClients) return;
      if (switched) {
        _detailScroll.jumpTo(0);
      } else if (!selected.finished) {
        _detailScroll.jumpTo(_detailScroll.position.maxScrollExtent);
      }
    });
  }

  ProxyTrafficEntry _selected(List<ProxyTrafficEntry> entries) {
    if (_selectedId != null) {
      for (final e in entries) {
        if (e.id == _selectedId) return e;
      }
    }
    return entries.first;
  }

  Widget _header() {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12, right: 6),
      child: Row(
        children: [
          const Icon(Icons.receipt_long_rounded,
              size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          const Text('代理实时报文日志',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: state.proxyTrafficRevision,
              builder: (context, _, _) {
                final entries = state.proxyTraffic;
                final running = entries.where((e) => !e.finished).length;
                return Text(
                  '${state.proxyBaseUrl}  ·  共 ${entries.length} 条'
                  '${running > 0 ? '  ·  $running 个进行中' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontFamily: 'Consolas',
                  ),
                );
              },
            ),
          ),
          Tooltip(
            message: _showList ? '隐藏左侧列表，让报文区更大' : '显示左侧列表',
            child: IconButton(
              onPressed: () => setState(() => _showList = !_showList),
              icon: Icon(
                _showList
                    ? Icons.keyboard_double_arrow_left_rounded
                    : Icons.keyboard_double_arrow_right_rounded,
                size: 18,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              color: AppColors.textSecondary,
            ),
          ),
          TextButton.icon(
            onPressed: () {
              state.clearProxyTraffic();
              setState(() => _selectedId = null);
            },
            icon: const Icon(Icons.delete_sweep_outlined, size: 14),
            label: const Text('清空'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 11.5),
            ),
          ),
          Tooltip(
            message: _fullscreen ? '退出全屏（Esc）' : '全屏查看（F11）',
            child: TextButton.icon(
              onPressed: () => setState(() => _fullscreen = !_fullscreen),
              icon: Icon(
                _fullscreen
                    ? Icons.fullscreen_exit_rounded
                    : Icons.fullscreen_rounded,
                size: 15,
              ),
              label: Text(_fullscreen ? '退出全屏' : '全屏'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 11.5),
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: '关闭',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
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
          const Icon(Icons.swap_horiz_rounded,
              size: 40, color: AppColors.textMuted),
          const SizedBox(height: 10),
          const Text('暂无报文',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              '在代理模式下用 Codex 发一条消息，这里会实时显示 Codex → 本地代理 → 上游服务商的请求与响应报文（含流式事件）。',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12, height: 1.6, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryList(List<ProxyTrafficEntry> entries, ProxyTrafficEntry selected) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final e = entries[index];
        final active = e.id == selected.id;
        return InkWell(
          onTap: () => setState(() => _selectedId = e.id),
          child: Container(
            color: active ? AppColors.primarySoft : Colors.transparent,
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _statusDot(e),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        e.model.isEmpty ? '(未知模型)' : e.model,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'Consolas',
                        ),
                      ),
                    ),
                    Text(_clock(e.at),
                        style: const TextStyle(
                            fontSize: 10.5, color: AppColors.textMuted)),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      e.finished
                          ? '${e.statusCode ?? '-'} · ${e.durationMs ?? 0}ms'
                          : '进行中…',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.w600,
                        color: e.finished
                            ? (e.success ? AppColors.success : AppColors.danger)
                            : AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (e.stream)
                      const Text('SSE',
                          style: TextStyle(
                              fontSize: 10,
                              color: AppColors.textMuted,
                              fontFamily: 'Consolas')),
                    const Spacer(),
                    Text('${e.requestBytes}B → ${e.responseBytes}B',
                        style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textMuted,
                            fontFamily: 'Consolas')),
                  ],
                ),
                if (e.summary.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    e.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                        height: 1.3),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusDot(ProxyTrafficEntry e) {
    if (!e.finished) {
      return const SizedBox(
        width: 10,
        height: 10,
        child: CircularProgressIndicator(strokeWidth: 1.6),
      );
    }
    return Icon(
      e.success ? Icons.check_circle_rounded : Icons.error_rounded,
      size: 12,
      color: e.success ? AppColors.success : AppColors.danger,
    );
  }

  String _clock(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  Widget _detail(ProxyTrafficEntry e) {
    final tabs = <(String, String)>[
      ('response', '响应'),
      ('request', '请求'),
      ('sse', 'SSE 事件'),
    ];
    final meta = <String>[
      '模型：${e.model}',
      '服务商：${e.providerId.isEmpty ? '-' : e.providerId}',
      if (e.upstreamUrl.isNotEmpty) '上游：${e.upstreamUrl}',
    ].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One compact info row instead of a multi-line block: the black
        // payload pane should take nearly all of the dialog's height.
        SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: 8),
            child: Row(
              children: [
                SelectableText(
                  '${e.method} ${e.endpoint}',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'Consolas'),
                ),
                const SizedBox(width: 8),
                _pill(e.finished
                    ? (e.success
                        ? 'HTTP ${e.statusCode}'
                        : 'HTTP ${e.statusCode ?? '-'}')
                    : '进行中'),
                if (e.finished) ...[
                  const SizedBox(width: 4),
                  _pill('${e.durationMs ?? 0} ms'),
                ],
                const SizedBox(width: 10),
                Expanded(
                  child: Tooltip(
                    message: meta,
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          fontFamily: 'Consolas'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (e.note.isNotEmpty || e.error.isNotEmpty || e.unauthorized)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (e.unauthorized)
                  const Text(
                    '该请求因缺少或错误的代理访问密钥被拒绝，未转发到任何上游，也不计入用量。',
                    style: TextStyle(
                        fontSize: 11, color: AppColors.warning, height: 1.35),
                  ),
                if (e.note.isNotEmpty)
                  Text(
                    e.note,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.warning, height: 1.35),
                  ),
                if (e.error.isNotEmpty)
                  Text(
                    '错误：${e.error}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.danger, height: 1.35),
                  ),
              ],
            ),
          ),
        const Divider(height: 1),
        Container(
          height: 34,
          padding: const EdgeInsets.only(left: 4, right: 4),
          color: const Color(0xFFF8FAFC),
          child: Row(
            children: [
              for (final tab in tabs) ...[
                _tabChip(tab.$1, tab.$2),
                const SizedBox(width: 2),
              ],
              const Spacer(),
              TextButton.icon(
                onPressed: () => _copy(e),
                icon: const Icon(Icons.copy_rounded, size: 13),
                label: const Text('复制'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Scrollbar(
              controller: _detailScroll,
              child: SingleChildScrollView(
                controller: _detailScroll,
                child: SelectableText(
                  _contentFor(e),
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: Color(0xFFE2E8F0),
                    fontFamily: 'Consolas',
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.outline),
      ),
      child: Text(text,
          style: const TextStyle(
              fontSize: 10.5, fontFamily: 'Consolas', color: AppColors.textSecondary)),
    );
  }

  Widget _tabChip(String id, String label) {
    final active = _view == id;
    return InkWell(
      onTap: () => setState(() => _view = id),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  String _contentFor(ProxyTrafficEntry e) {
    switch (_view) {
      case 'request':
        return e.requestBody.isEmpty ? '（无请求体）' : e.requestBody;
      case 'sse':
        return _sseEvents(e.responseBody);
      default:
        return e.responseBody.isEmpty
            ? (e.finished ? '（无响应体）' : '等待上游响应…')
            : e.responseBody;
    }
  }

  /// Turns an SSE stream into a readable event list.
  String _sseEvents(String body) {
    if (body.trim().isEmpty) return '（无 SSE 数据）';
    final out = StringBuffer();
    var index = 0;
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('event:')) {
        out.writeln('── ${line.substring(6).trim()} ──');
        continue;
      }
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      index++;
      if (data == '[DONE]') {
        out.writeln('[$index] [DONE]');
        continue;
      }
      try {
        final decoded = jsonDecode(data);
        final pretty = const JsonEncoder.withIndent('  ').convert(decoded);
        out.writeln('[$index] $pretty');
      } catch (_) {
        out.writeln('[$index] $data');
      }
      out.writeln();
    }
    final text = out.toString().trimRight();
    return text.isEmpty ? body : text;
  }

  Future<void> _copy(ProxyTrafficEntry e) async {
    final content = _contentFor(e);
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('已复制到剪贴板'),
        duration: Duration(seconds: 2),
      ));
  }
}
