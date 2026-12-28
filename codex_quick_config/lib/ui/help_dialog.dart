import 'package:flutter/material.dart';

import '../theme.dart';

/// Scrollable in-app user manual: explains every part of the app, both
/// working modes, the local proxy, token statistics and the message log.
class HelpDialog extends StatefulWidget {
  const HelpDialog({super.key});

  @override
  State<HelpDialog> createState() => _HelpDialogState();
}

class _HelpDialogState extends State<HelpDialog> {
  final ScrollController _navScroll = ScrollController();
  final ScrollController _bodyScroll = ScrollController();
  final List<GlobalKey> _sectionKeys =
      List.generate(_sections.length, (_) => GlobalKey());
  int _active = 0;

  @override
  void dispose() {
    _navScroll.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  void _jumpTo(int index) {
    setState(() => _active = index);
    final ctx = _sectionKeys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: 0.0,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width * 0.94).clamp(760.0, 1220.0);
    final height = (size.height * 0.92).clamp(480.0, 860.0);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const Divider(height: 1),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 214, child: _nav()),
                  const VerticalDivider(width: 1),
                  Expanded(child: _body()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      height: 52,
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.help_outline_rounded,
                size: 18, color: AppColors.primary),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('使用说明',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                SizedBox(height: 1),
                Text('Codex 快速配置 · 修改配置 与 代理热切换 两种模式',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 19),
            tooltip: '关闭（Esc）',
          ),
        ],
      ),
    );
  }

  Widget _nav() {
    return ListView.builder(
      controller: _navScroll,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      itemCount: _sections.length,
      itemBuilder: (context, index) {
        final s = _sections[index];
        final active = _active == index;
        return Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: InkWell(
            onTap: () => _jumpTo(index),
            borderRadius: BorderRadius.circular(7),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: active ? AppColors.primarySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                children: [
                  Icon(s.icon,
                      size: 14,
                      color: active ? AppColors.primary : AppColors.textMuted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      s.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body() {
    return Scrollbar(
      controller: _bodyScroll,
      child: SingleChildScrollView(
        controller: _bodyScroll,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _sections.length; i++) ...[
              KeyedSubtree(
                key: _sectionKeys[i],
                child: _section(_sections[i]),
              ),
              const SizedBox(height: 18),
            ],
          ],
        ),
      ),
    );
  }

  Widget _section(_HelpSection s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(s.icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 7),
            Text(s.title,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 8),
        for (final block in s.blocks) _block(block),
      ],
    );
  }

  Widget _block(_HelpBlock block) {
    switch (block.kind) {
      case _BlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SelectableText(
            block.text,
            style: const TextStyle(
                fontSize: 12.5, height: 1.65, color: AppColors.textPrimary),
          ),
        );
      case _BlockKind.bullet:
        return Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 7),
                child: Icon(Icons.circle, size: 4, color: AppColors.primary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SelectableText(
                  block.text,
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.6, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        );
      case _BlockKind.step:
        return Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  block.number,
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: SelectableText(
                    block.text,
                    style: const TextStyle(
                        fontSize: 12.5, height: 1.6, color: AppColors.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        );
      case _BlockKind.note:
        return Container(
          margin: const EdgeInsets.only(top: 2, bottom: 8),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: AppColors.warningSoft,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: const Color(0xFFF5D48B)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.lightbulb_outline_rounded,
                    size: 15, color: AppColors.warning),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: SelectableText(
                  block.text,
                  style: const TextStyle(
                      fontSize: 12,
                      height: 1.55,
                      color: Color(0xFF92400E)),
                ),
              ),
            ],
          ),
        );
      case _BlockKind.table:
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: AppColors.outline),
          ),
          child: Column(
            children: [
              for (var r = 0; r < block.rows.length; r++)
                Container(
                  decoration: BoxDecoration(
                    color: r == 0 ? const Color(0xFFF8FAFC) : AppColors.surface,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(r == 0 ? 8 : 0),
                      topRight: Radius.circular(r == 0 ? 8 : 0),
                      bottomLeft:
                          Radius.circular(r == block.rows.length - 1 ? 8 : 0),
                      bottomRight:
                          Radius.circular(r == block.rows.length - 1 ? 8 : 0),
                    ),
                    border: r == 0
                        ? null
                        : const Border(top: BorderSide(color: AppColors.outline)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 118,
                        child: Text(
                          block.rows[r][0],
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            fontWeight:
                                r == 0 ? FontWeight.w700 : FontWeight.w600,
                            color: r == 0
                                ? AppColors.textSecondary
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          block.rows[r][1],
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            fontWeight:
                                r == 0 ? FontWeight.w700 : FontWeight.w400,
                            color: r == 0
                                ? AppColors.textSecondary
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
    }
  }
}

enum _BlockKind { paragraph, bullet, step, note, table }

class _HelpBlock {
  const _HelpBlock.paragraph(this.text)
      : kind = _BlockKind.paragraph,
        number = '',
        rows = const [];
  const _HelpBlock.bullet(this.text)
      : kind = _BlockKind.bullet,
        number = '',
        rows = const [];
  const _HelpBlock.step(this.number, this.text)
      : kind = _BlockKind.step,
        rows = const [];
  const _HelpBlock.note(this.text)
      : kind = _BlockKind.note,
        number = '',
        rows = const [];
  const _HelpBlock.table(this.rows)
      : kind = _BlockKind.table,
        text = '',
        number = '';

  final _BlockKind kind;
  final String text;
  final String number;
  final List<List<String>> rows;
}

class _HelpSection {
  const _HelpSection(this.icon, this.title, this.blocks);
  final IconData icon;
  final String title;
  final List<_HelpBlock> blocks;
}

const List<_HelpSection> _sections = [
  _HelpSection(Icons.auto_awesome_rounded, '这是什么软件', [
    _HelpBlock.paragraph(
        'Codex 快速配置是一个帮你管理 Codex Desktop（Windows 桌面版）模型与配置文件的小工具。它把 config.toml 中容易写错的模型、服务商、密钥、模型目录统一保存到本地，点几下就能切换，并支持在 Codex 运行中热切换模型、统计每个模型消耗的 token。'),
    _HelpBlock.paragraph('软件只做两件事，对应顶栏中间的模式开关：'),
    _HelpBlock.table([
      ['模式', '作用'],
      ['修改配置', '直接改写 config.toml，让 Codex 使用你选定的模型和服务商。稳定、简单，切换后需要重启 Codex。'],
      [
        '代理热切换',
        '让 Codex 连接本机代理 127.0.0.1:17890，由代理按模型名转发到各自服务商。无需重启 Codex，旧会话也能直接用新模型，并能统计 token 用量与查看实时报文。'
      ],
    ]),
    _HelpBlock.note(
        '软件不会自动上传任何数据：所有配置、模型、用量记录都保存在本机。配置文件和自定义模型保存在程序目录下的 codex_quick_config.db（SQLite）。'),
  ]),
  _HelpSection(Icons.home_rounded, '界面总览', [
    _HelpBlock.paragraph('主窗口分成顶栏、左侧「当前默认模型」、右侧「模型列表 / 用量统计」和底部状态栏：'),
    _HelpBlock.table([
      ['区域', '说明'],
      ['顶栏', '连接状态 · 配置文件路径（点击可改） · 模式开关 · 报文日志 / 代理设置（仅代理模式） · 刷新 · 配置文件路径 · 帮助'],
      [
        '左侧面板',
        '显示当前 config.toml 正在使用的模型、服务商与 Base URL，以及 profile、推理强度等标签。「打开配置目录」「查看配置」「导入为自定义模型」。'
      ],
      [
        '右侧标签页',
        '「模型列表」管理你保存的所有自定义模型；「用量统计」查看代理模式下的 token 消耗。'
      ],
      [
        '底部状态栏',
        '显示本地数据库位置、以及当前 Codex 走本地代理还是直接写入。'
      ],
    ]),
    _HelpBlock.note(
        '顶栏状态点：绿点「已连接」= config.toml 存在且解析正常；黄点「文件不存在」或红点「解析失败」时请先检查配置路径或文件内容。'),
    _HelpBlock.paragraph('关闭与托盘：'),
    _HelpBlock.bullet('点击窗口右上角 X 只是把窗口隐藏到系统托盘（任务栏右下角），程序不会退出，本地代理继续在后台运行，Codex 可以继续使用；'),
    _HelpBlock.bullet('单击托盘图标可重新打开主窗口；右键托盘图标选择「显示主窗口」或「退出（停止代理）」；'),
    _HelpBlock.bullet('只有托盘菜单里的「退出」才会真正关闭程序并停止本地代理。'),
    _HelpBlock.bullet('同一时间只允许运行一个程序实例：如果已经在运行（包括隐藏在托盘），再次双击程序会直接唤出已有窗口，不会多开进程，避免多个实例用不同端口互相覆盖 config.toml。'),
  ]),
  _HelpSection(Icons.tune_rounded, '模型列表（自定义模型）', [
    _HelpBlock.paragraph(
        '模型列表保存的是你的「模型预设」，每个预设包含：显示名称、模型 ID、服务商 ID/名称、Base URL、Wire API（responses 或 chat）、API Key、推理强度。'),
    _HelpBlock.paragraph('每张模型卡右侧的按钮：'),
    _HelpBlock.table([
      ['按钮', '说明'],
      ['设为默认 / 设为初始', '修改配置模式下是「设为默认」，写入 config.toml 让 Codex 使用此模型；代理模式下是「设为初始」，只改 config.toml 的初始模型，在 Codex 选择器里切换即可热切换。'],
      ['测试连接图标', '向该模型的 Base URL 发送一条最小请求，验证地址、密钥、模型是否可用（超时 25 秒）。'],
      ['编辑', '修改预设，可勾选「保存后立即设为默认模型」。'],
      ['复制', '创建一个副本预设。'],
      ['删除', '只删除本地保存的预设，不改 config.toml。'],
    ]),
    _HelpBlock.paragraph('模型列表上方的按钮：'),
    _HelpBlock.bullet('「新增模型」：填写各项字段保存。模型 ID 必须与服务商一致；服务商 ID 会写入 config.toml 的 [model_providers.<ID>]。'),
    _HelpBlock.bullet('「从当前配置导入」：把 config.toml 中已有的默认模型导入为一个自定义模型，方便旧配置继续管理。'),
  ]),
  _HelpSection(Icons.edit_note_rounded, '修改配置模式：直接写入 config.toml', [
    _HelpBlock.paragraph(
        '适合只在固定服务商之间切换、不需要统计 token 的场景。每次把某模型「设为默认」，软件会：'),
    _HelpBlock.step('1', '解析你选中的模型预设，在 config.toml 中写入 model、model_provider、model_reasoning_effort、model_catalog_json，并更新 [model_providers.<ID>] 与 [profiles.<ID>]。'),
    _HelpBlock.step('2', '写出 custom_models_catalog.json 并让 config.toml 的 model_catalog_json 指向它，使 Codex 的模型选择器列出所有自定义模型。'),
    _HelpBlock.step('3', '修改前把原文件备份为 config.toml.bak；config.toml 中其它内容（插件、MCP、桌面设置等）保持原样。'),
    _HelpBlock.step('4', '若 Codex Desktop 正在运行，会先自动关闭它，写入完成后再自动重新打开，并同步修复旧会话绑定。'),
    _HelpBlock.note(
        'Codex 的旧会话会固定创建时的服务商。如果旧会话仍使用旧服务商，在 Codex 里切换模型会报「此模型不可用」。请留意模型列表上方的黄色提示条，点「修复会话绑定」一键修复。'),
  ]),
  _HelpSection(Icons.swap_horiz_rounded, '代理热切换模式', [
    _HelpBlock.paragraph(
        '代理模式是推荐用法。顶栏切到「代理热切换」后，软件会做三件事：'),
    _HelpBlock.step('1', '在本机启动代理服务 http://127.0.0.1:17890/v1（端口可在「代理设置」修改）；'),
    _HelpBlock.step('2', '把 config.toml 的 model_provider 改为 codex_proxy，并把所有活动会话的模型服务商也改为 codex_proxy，旧会话不再绕过代理；'),
    _HelpBlock.step('3', '刷新模型目录，让 Codex 选择器显示全部已保存模型。'),
    _HelpBlock.paragraph(
        '启用后，Codex 的所有请求都会先发到本地代理，代理根据请求里的模型名（而不是 config.toml）选择对应的服务商、Base URL 和 API Key 转发到上游，所以：'),
    _HelpBlock.bullet('在 Codex 自己的模型选择器里切换模型立即生效，不需要在本软件里点「设为默认」，也不需要重启 Codex；'),
    _HelpBlock.bullet('旧会话可以直接使用新模型，不会再报「此模型不可用」；'),
    _HelpBlock.bullet('每个请求的 token 用量都会被记录，用于「用量统计」；'),
    _HelpBlock.bullet('同一回复内部的流式事件会被原样转发，不影响 Codex 的交互。'),
    _HelpBlock.paragraph('代理路由规则：'),
    _HelpBlock.table([
      ['情况', '代理如何处理'],
      ['模型名与某个预设完全匹配', '转发到该预设的服务商和密钥。'],
      ['模型名带日期等后缀（如 deepseek-v4.1-flash-1214）', '按最长前缀匹配到对应预设。'],
      ['模型名未保存为预设', '按 config.toml 的初始模型（或第一个预设）转发，并在报文日志中用橙色注明「已按默认模型转发」。'],
      ['没有任何可用预设', '返回 404 并在报文日志记录错误。'],
    ]),
    _HelpBlock.note(
        '代理只在「Codex 快速配置」运行期间工作。退出本软件或切回「修改配置」模式时，代理会停止，config.toml 的 model_provider 会写回所选模型的真实服务商，旧会话绑定也会同步还原。Codex 正在运行时切模式会自动先关闭再重新打开 Codex。'),
    _HelpBlock.note(
        '切到代理模式后，Codex 的模型选择器只会显示「自定义模型」目录中的模型（即你保存的预设）。想用的模型请先在模型列表里「新增模型」。'),
  ]),
  _HelpSection(Icons.settings_ethernet_rounded, '代理设置（端口 / 密钥 / 外网访问）', [
    _HelpBlock.paragraph(
        '代理默认只监听本机 127.0.0.1:17890，且没有访问密钥。代理会用你保存的真实上游 API Key 转发请求，所以任何能连到代理的程序或设备都可能“借用”你的额度。代理模式下顶栏的「代理设置」可以解决这个问题：'),
    _HelpBlock.bullet('监听范围：「仅本机访问」只允许本机程序连接；「外网 / 局域网可访问」监听 0.0.0.0，同一局域网或做了端口映射的外部设备也能连。'),
    _HelpBlock.bullet('端口：1024–65535 任意可用端口，默认 17890。'),
    _HelpBlock.bullet('访问密钥：可选，建议设置（至少 8 位、不含空格，可点骰子随机生成）。设置后所有请求必须携带 Authorization: Bearer <密钥>，否则返回 401 并记入报文日志；程序会自动把密钥写入 config.toml 的 experimental_bearer_token，Codex 无需手动配置。'),
    _HelpBlock.paragraph('保存即生效：'),
    _HelpBlock.step('1', '软件立即重启本地代理（新端口、新密钥对下一个请求生效）；'),
    _HelpBlock.step('2', '代理模式下同步改写 config.toml 中 codex_proxy 的 base_url 与 experimental_bearer_token；'),
    _HelpBlock.step('3', '若 Codex Desktop 正在运行，会自动关闭并重新打开一次，让它立刻用上新端口和新密钥。'),
    _HelpBlock.note(
        '选择「外网 / 局域网可访问」时必须设置访问密钥，否则无法保存。要让外网真正连进来，还需要在 Windows 防火墙放行该 TCP 端口入站，必要时在路由器做端口映射；外网访问请只把地址和密钥提供给你信任的人。'),
    _HelpBlock.note(
        '如果设置的端口已被其他程序占用，代理会临时改用随机端口并在代理设置中提示，此时 config.toml 里的地址与实际端口不一致，请换一个端口重新保存。'),
  ]),
  _HelpSection(Icons.receipt_long_rounded, '报文日志', [
    _HelpBlock.paragraph(
        '代理模式下顶栏会出现「报文日志」按钮（带未读条数徽标）。点击打开「代理实时报文日志」窗口，可以实时查看每一次 Codex → 本地代理 → 上游服务商的请求与响应：'),
    _HelpBlock.bullet('左侧是请求列表：状态（成功/失败/进行中）、模型、时间、状态码与耗时、是否为 SSE、请求与响应字节数、内容摘要。'),
    _HelpBlock.bullet('右侧是详情：POST /responses、HTTP 状态、耗时、模型、服务商、实际上游地址，以及错误或转发提示。'),
    _HelpBlock.bullet('三个页签：「响应」显示原始响应体；「请求」显示发往上游的完整 JSON；「SSE 事件」把流式响应按事件分组并格式化 JSON。'),
    _HelpBlock.bullet('「复制」复制当前页签内容；「清空」清空内存日志；右上角图标可隐藏/显示左侧请求列表，让报文区更宽。'),
    _HelpBlock.bullet('支持「全屏」：点头部「全屏」或按 F11 进入，按 Esc 退出全屏或关闭窗口。流式响应到达时会自动滚动到最新内容。'),
    _HelpBlock.note('日志只保存在内存中，最多保留最近 100 条，程序关闭即清空；单个报文正文最多截取 20 万字符。'),
  ]),
  _HelpSection(Icons.insights_rounded, '用量统计', [
    _HelpBlock.paragraph(
        '右侧「用量统计」页签展示经本地代理转发的请求所消耗的 token（修改配置模式下不统计）：'),
    _HelpBlock.bullet('时间范围：今日 / 近 7 天 / 近 30 天。'),
    _HelpBlock.bullet('四个指标卡：请求数（含失败次数）、输入 tokens（含缓存命中）、输出 tokens（含推理 token）、总计 tokens。'),
    _HelpBlock.bullet('「每日 token 用量」堆叠柱状图与「按模型分布」列表；「最近请求」表格列出每条请求的时间、模型、输入/输出 token、耗时和状态。'),
    _HelpBlock.bullet('「清空」删除本地保存的全部用量记录，只影响统计，不影响配置和模型。'),
    _HelpBlock.paragraph(
        '用量数据来自上游返回的 usage 字段（支持 Responses 接口的 input_tokens/output_tokens、Chat 接口的 prompt_tokens/completion_tokens，以及中转服务的嵌套 billing_usage），保存在本地数据库的 token_usage 表中。'),
  ]),
  _HelpSection(Icons.link_off_rounded, '会话绑定修复', [
    _HelpBlock.paragraph(
        'Codex Desktop 的每个会话都会在 state_5.sqlite 中固定创建时的 model_provider。只在旧会话里换模型，会话仍会用旧服务商和旧密钥去请求新模型，而中转商对不存在的模型组合会返回 404，表现为「此模型不可用」。'),
    _HelpBlock.paragraph('软件会在两种模式中自动检测并提示：'),
    _HelpBlock.table([
      ['模式', '黄色提示'],
      ['代理模式', '「有 N 个旧会话没有走本地代理」——这些会话绕过代理直连会报错。'],
      ['修改配置模式', '「有 N 个旧会话仍绑定在旧服务商上」——其当前模型与绑定的服务商不匹配。'],
    ]),
    _HelpBlock.paragraph(
        '点提示条右侧按钮（代理模式为「接入本地代理」，修改配置模式为「修复会话绑定」）即可修复：修复前先把 state_5.sqlite 备份到 .codex\\backups\\ 目录（最多保留 5 份），再修改对应会话的 model_provider。若 Codex 正在运行，修复后会自动重启它一次使绑定生效；否则重新打开 Codex 即可。'),
    _HelpBlock.note(
        '代理模式下切模式时，软件会自动把所有活动会话接入代理，并在退出时还原为真实服务商，一般不需要手动修复。'),
  ]),
  _HelpSection(Icons.settings_rounded, '配置文件与配置路径', [
    _HelpBlock.paragraph(
        '软件默认读取 Codex 的配置文件：优先取环境变量 %CODEX_HOME%\\config.toml，否则取 %USERPROFILE%\\.codex\\config.toml。'),
    _HelpBlock.paragraph('相关文件：'),
    _HelpBlock.table([
      ['文件', '说明'],
      [
        'config.toml',
        'Codex 主配置。每次写入前备份为 config.toml.bak；软件只改动模型、服务商、模型目录等相关项，其余内容保持不变。'
      ],
      [
        'custom_models_catalog.json',
        '模型目录文件，与 config.toml 同目录，由软件生成，让 Codex 选择器显示自定义模型。'
      ],
      ['state_5.sqlite', 'Codex Desktop 的会话数据库，会话绑定的服务商记录在这里。'],
      [
        '.codex\\backups\\',
        '修复会话前的 state_5.sqlite 备份（state_5.sqlite.qcc-时间.bak），最多保留最近 5 份，旧版散落在根目录的备份也会自动迁移到这里。'
      ],
      [
        'codex_quick_config.db',
        '本软件的本地数据库（程序目录下或其回退目录），保存自定义模型、配置路径和用量记录。'
      ],
    ]),
    _HelpBlock.paragraph('顶栏操作：'),
    _HelpBlock.bullet('点击路径或「配置文件路径」按钮：更换要管理的 config.toml。'),
    _HelpBlock.bullet('刷新按钮：重新读取 config.toml（软件每 2 秒也会自动检测文件变化）。'),
    _HelpBlock.bullet('「查看配置」：以脱敏方式查看当前 config.toml（可切换显示密钥）。'),
  ]),
  _HelpSection(Icons.help_outline_rounded, '常见问题与提示', [
    _HelpBlock.paragraph('Q1：切换模型后 Codex 提示「此模型不可用」？'),
    _HelpBlock.paragraph(
        '多为旧会话仍绑定旧服务商：看黄色提示条点修复。推荐直接启用「代理热切换」模式，软件会自动把所有会话接入代理，此后在 Codex 里换模型不再出现该问题。'),
    _HelpBlock.paragraph('Q2：代理模式下还需要在软件里设默认模型吗？'),
    _HelpBlock.paragraph(
        '不需要。在 Codex 自己的模型选择器里切换即可立即生效。软件里的「设为初始」只影响 Codex 下次启动时的初始选中模型。'),
    _HelpBlock.paragraph('Q3：加了新模型，但 Codex 选择器里看不到？'),
    _HelpBlock.paragraph(
        '在模型列表保存（新增/编辑）后，代理模式会自动重写模型目录。若 Codex 已经打开，请重新打开 Codex 选择器或切换一次模型；修改配置模式下需要先「设为默认」才会刷新目录。'),
    _HelpBlock.paragraph('Q4：切换模式时提示 Codex 正在运行？'),
    _HelpBlock.paragraph(
        '在 Codex 里切换模式需要先关闭它，软件会自动关闭 Codex、写入配置后再重新打开；若自动关闭失败，请手动完全退出 Codex（包括托盘图标）后重试。'),
    _HelpBlock.paragraph('Q5：代理模式下 Codex 的请求会发到哪里？'),
    _HelpBlock.paragraph(
        '只发到本机代理（默认 127.0.0.1:17890，可在「代理设置」修改），然后由本机代理按模型名转发到你保存的服务商地址。开启了外网访问时，其他设备也可以带访问密钥连接你的代理。可在「报文日志」中查看每个请求的实际上游地址。'),
    _HelpBlock.paragraph('Q6：别人能用我的代理吗？'),
    _HelpBlock.paragraph(
        '默认只监听本机且无密钥：外网连不上，但本机上的任何程序都能调用。建议在「代理设置」里设置访问密钥；开启外网访问时软件强制要求设置密钥。被拒绝的请求返回 401，并在报文日志中标为未授权。'),
    _HelpBlock.paragraph('Q7：自定义模型的 Base URL、Wire API 怎么填？'),
    _HelpBlock.paragraph(
        'Base URL 通常以 /v1 结尾（如 https://aiapix.cn/v1）；Wire API 选 responses（OpenAI Responses 接口）或 chat（Chat Completions 接口），取决于服务商支持的接口。填好后可先点「测试连接」再保存。'),
    _HelpBlock.paragraph('Q8：如何备份/迁移？'),
    _HelpBlock.paragraph(
        '复制 config.toml、custom_models_catalog.json 与 codex_quick_config.db 即可备份模型与用量；会话修复备份在 .codex\\backups\\。'),
    _HelpBlock.paragraph('Q9：点了右上角关闭，程序去哪了？'),
    _HelpBlock.paragraph(
        '窗口被隐藏到系统托盘（任务栏右下角，可能需要点小箭头展开）。程序仍在后台运行，本地代理不会中断。单击托盘图标恢复窗口；右键图标选「退出（停止代理）」才会真正退出。'),
  ]),
];
