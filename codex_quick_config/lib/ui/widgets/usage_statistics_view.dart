import 'package:flutter/material.dart';

import '../../models/token_usage.dart';
import '../../services/usage_service.dart';
import '../../theme.dart';

/// Token usage dashboard: KPI cards, daily bar chart, per-model breakdown and
/// the recent request table. Renders inside whatever container the caller
/// provides (a tab or a dialog).
class UsageStatisticsView extends StatelessWidget {
  const UsageStatisticsView({
    super.key,
    required this.summary,
    required this.records,
    required this.rangeDays,
    required this.onRangeChanged,
    this.onClear,
    this.compact = false,
  });

  final UsageSummary summary;
  final List<TokenUsageRecord> records;
  final int rangeDays;
  final ValueChanged<int> onRangeChanged;
  final VoidCallback? onClear;
  final bool compact;

  static const _palette = [
    Color(0xFF2F5BEA),
    Color(0xFF16A34A),
    Color(0xFFF59E0B),
    Color(0xFF7C3AED),
    Color(0xFFEC4899),
    Color(0xFF0891B2),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(14, 10, 14, compact ? 10 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(),
          const SizedBox(height: 10),
          _kpiRow(),
          const SizedBox(height: 10),
          _dayChart(),
          const SizedBox(height: 10),
          if (summary.byModel.isNotEmpty) ...[
            _modelBreakdown(context),
            const SizedBox(height: 10),
          ],
          _recentTable(),
        ],
      ),
    );
  }

  Widget _toolbar() {
    return Row(
      children: [
        const Text('用量统计',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            '仅统计经本地代理转发的请求',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ),
        _rangeChip('今日', 1),
        const SizedBox(width: 4),
        _rangeChip('近 7 天', 7),
        const SizedBox(width: 4),
        _rangeChip('近 30 天', 30),
        if (onClear != null) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: '清空本地用量记录（不影响任何配置）',
            child: TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.delete_sweep_outlined, size: 14),
              label: const Text('清空'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: AppColors.textSecondary,
                textStyle: const TextStyle(fontSize: 11.5),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _rangeChip(String label, int days) {
    final active = rangeDays == days;
    return InkWell(
      onTap: () => onRangeChanged(days),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: active ? AppColors.primary : AppColors.outline),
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

  Widget _kpiRow() {
    final t = summary.total;
    return Row(
      children: [
        Expanded(
          child: _kpi('请求数', '${t.requests}', '失败 ${t.failed} 次',
              Icons.swap_horiz_rounded, AppColors.primary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _kpi('输入 tokens', UsageService.formatCount(t.inputTokens),
              '缓存命中 ${UsageService.formatCount(t.cachedInputTokens)}',
              Icons.login_rounded, const Color(0xFF0891B2)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _kpi('输出 tokens', UsageService.formatCount(t.outputTokens),
              '推理 ${UsageService.formatCount(t.reasoningOutputTokens)}',
              Icons.logout_rounded, const Color(0xFF7C3AED)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _kpi('总计 tokens', UsageService.formatCount(t.totalTokens),
              '输入 + 输出', Icons.all_inclusive_rounded, AppColors.success),
        ),
      ],
    );
  }

  Widget _kpi(String label, String value, String sub, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                const SizedBox(height: 1),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        fontFamily: 'Consolas')),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayChart() {
    final days = summary.byDay;
    final maxTotal = days.fold<int>(0, (m, d) => d.totalTokens > m ? d.totalTokens : m);
    const chartHeight = 96.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('每日 token 用量',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: AppColors.primary, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 4),
              Text('输入',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
              const SizedBox(width: 8),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B), borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 4),
              Text('输出',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: chartHeight + 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: 34,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(maxTotal == 0 ? '' : UsageService.formatCompact(maxTotal),
                          style: const TextStyle(fontSize: 9, color: AppColors.textMuted)),
                      const Text('0',
                          style: TextStyle(fontSize: 9, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < days.length; i++)
                        Expanded(
                          child: _dayBar(
                            days[i],
                            maxTotal,
                            chartHeight,
                            showLabel: days.length <= 8 ||
                                i == 0 ||
                                i == days.length - 1 ||
                                i % _labelStep(days.length) == 0,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  int _labelStep(int count) {
    if (count <= 8) return 1;
    if (count <= 16) return 2;
    return 5;
  }

  Widget _dayBar(UsageBucket day, int maxTotal, double chartHeight,
      {required bool showLabel}) {
    final input = day.freshInputTokens + day.cachedInputTokens;
    final output = day.outputTokens;
    double h(int v) => maxTotal == 0 ? 0 : (v / maxTotal) * chartHeight;
    final label = day.label.length >= 10 ? day.label.substring(5) : day.label;
    return Tooltip(
      message: '${day.label}\n请求 ${day.requests} 次\n'
          '输入 ${UsageService.formatCount(day.inputTokens)}（缓存 ${UsageService.formatCount(day.cachedInputTokens)}）\n'
          '输出 ${UsageService.formatCount(day.outputTokens)}（推理 ${UsageService.formatCount(day.reasoningOutputTokens)}）\n'
          '总计 ${UsageService.formatCount(day.totalTokens)}',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          SizedBox(
            height: chartHeight,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: day.totalTokens == 0
                  ? Container(
                      width: 10,
                      height: 1,
                      color: AppColors.outline,
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (h(output) > 0)
                          Container(
                            width: 10,
                            height: h(output).clamp(1.0, chartHeight),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF59E0B),
                              borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
                            ),
                          ),
                        if (h(input) > 0)
                          Container(
                            width: 10,
                            height: h(input).clamp(1.0, chartHeight),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(h(output) > 0 ? 0 : 2),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 12,
            child: showLabel
                ? Text(label,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 8.5, color: AppColors.textMuted))
                : null,
          ),
        ],
      ),
    );
  }

  Widget _modelBreakdown(BuildContext context) {
    final models = summary.byModel;
    final maxTotal = models.fold<int>(0, (m, b) => b.totalTokens > m ? b.totalTokens : m);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('按模型分布',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (var i = 0; i < models.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            _modelRow(models[i], maxTotal, _palette[i % _palette.length]),
          ],
        ],
      ),
    );
  }

  Widget _modelRow(UsageBucket b, int maxTotal, Color color) {
    final fraction = maxTotal == 0 ? 0.0 : b.totalTokens / maxTotal;
    final share = summary.total.totalTokens == 0
        ? 0.0
        : b.totalTokens / summary.total.totalTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                b.label == b.key ? b.key : '${b.label}  ·  ${b.key}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${(share * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
            ),
            const SizedBox(width: 8),
            Text(
              '${UsageService.formatCompact(b.totalTokens)}  (${b.requests}次)',
              style: const TextStyle(
                  fontSize: 11, fontFamily: 'Consolas', color: AppColors.textPrimary),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0,
                  minHeight: 5,
                  backgroundColor: AppColors.outline,
                  valueColor: AlwaysStoppedAnimation(color),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '入 ${UsageService.formatCompact(b.inputTokens)} · 出 ${UsageService.formatCompact(b.outputTokens)}',
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
          ],
        ),
      ],
    );
  }

  Widget _recentTable() {
    final rows = records.take(50).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('最近请求',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text('共 ${records.length} 条，显示最近 ${rows.length} 条',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text('暂无请求。切到「代理热切换」模式后，用 Codex 发一条消息就会出现记录。',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
            )
          else
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.5),
                1: FlexColumnWidth(1.6),
                2: FlexColumnWidth(1.2),
                3: FlexColumnWidth(1.0),
                4: FlexColumnWidth(1.0),
                5: FlexColumnWidth(1.0),
                6: FixedColumnWidth(48),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                _headerRow(['时间', '模型', '总 tokens', '输入', '输出', '耗时', '状态']),
                for (final r in rows) _dataRow(r),
              ],
            ),
        ],
      ),
    );
  }

  TableRow _headerRow(List<String> cells) {
    return TableRow(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.outline)),
      ),
      children: [
        for (final c in cells)
          Padding(
            padding: const EdgeInsets.only(bottom: 5, right: 6),
            child: Text(c,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary)),
          ),
      ],
    );
  }

  TableRow _dataRow(TokenUsageRecord r) {
    String two(int v) => v.toString().padLeft(2, '0');
    final t = r.createdAt;
    final ts = '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    final dur = r.durationMs >= 1000
        ? '${(r.durationMs / 1000).toStringAsFixed(1)}s'
        : '${r.durationMs}ms';
    TextStyle cellStyle() => const TextStyle(fontSize: 11, fontFamily: 'Consolas');
    Widget cell(String text, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4, right: 6),
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style ?? cellStyle()),
        );
    return TableRow(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      children: [
        cell(ts, style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
        Tooltip(
          message: '${r.model}${r.providerId.isEmpty ? '' : '  ·  ${r.providerId}'}',
          child: cell(r.model,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, fontFamily: 'Consolas')),
        ),
        cell(UsageService.formatCount(r.totalTokens),
            style: const TextStyle(
                fontSize: 11,
                fontFamily: 'Consolas',
                fontWeight: FontWeight.w700)),
        cell(UsageService.formatCount(r.inputTokens)),
        Text(
          UsageService.formatCount(r.outputTokens),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontFamily: 'Consolas'),
        ),
        cell(dur, style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
        Center(
          child: r.success
              ? const Icon(Icons.check_circle_rounded, size: 14, color: AppColors.success)
              : Tooltip(
                  message: r.error.isEmpty ? '失败' : r.error,
                  child: const Icon(Icons.error_rounded, size: 14, color: AppColors.danger),
                ),
        ),
      ],
    );
  }
}
