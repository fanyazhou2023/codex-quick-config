# Codex 快速配置 (codex-quick-config)

一个面向 Windows 的 Flutter 桌面小工具，用来管理 **Codex Desktop** 的 `config.toml`：
保存自定义模型预设，一键切换默认模型，并在「代理热切换」模式下由本地代理按模型名转发请求，
无需重启 Codex 即可切换模型、统计 token 用量、查看实时报文。

## 功能特性

- **自定义模型预设**：保存显示名称、模型 ID、服务商 ID/名称、Base URL、Wire API（`responses` / `chat`）、API Key、推理强度；支持新增、编辑、复制、删除、测试连接、从当前配置导入。
- **修改配置模式**：直接改写 `config.toml` 的 `model`、`model_provider`、`model_reasoning_effort` 与对应 `[model_providers.<id>]`、`[profiles.<id>]`，只动相关字段，写入前自动备份为 `config.toml.bak`；同时生成 `custom_models_catalog.json` 让 Codex 模型选择器列出全部自定义模型。
- **代理热切换模式**：在本机启动代理（默认 `127.0.0.1:17890`），把 Codex 的 `model_provider` 指向 `codex_proxy`，按请求中的模型名路由到对应服务商并流式转发 SSE；在 Codex 里切换模型立即生效，旧会话不再报「此模型不可用」。
- **代理设置**：可改监听范围（仅本机 / 外网·局域网）、端口（1024–65535）、访问密钥（`Authorization: Bearer <key>`，可选，至少 8 位，可随机生成），保存即生效并同步写入 `config.toml` 的 `experimental_bearer_token`；开启外网访问时强制要求密钥。
- **报文日志**：实时查看 Codex → 本地代理 → 上游的请求与响应，含请求/响应体、SSE 事件分组、耗时、状态码，支持复制、清空、全屏（F11）。
- **用量统计**：今日 / 近 7 天 / 近 30 天的请求数、输入/输出/总计 tokens、每日堆叠柱状图、按模型分布与最近请求表格。
- **会话绑定修复**：自动检测 `state_5.sqlite` 中仍绑定旧服务商的会话，一键修复（修复前备份到 `.codex\backups\`，最多保留 5 份）；代理模式下切模式自动接入 / 还原。
- **配置路径与查看**：可更换要管理的 `config.toml`，以脱敏方式查看当前配置（可切换显示密钥），每 2 秒自动检测文件变化。
- **关闭即托盘**：点右上角 X 只隐藏到系统托盘，代理继续后台运行；单击托盘图标恢复窗口，右键托盘图标选「退出（停止代理）」才真正退出。
- **单实例**：同一用户会话只允许运行一个实例；再次启动会唤出已有窗口（包括隐藏在托盘的），不会多开进程互相覆盖 `config.toml`。
- **应用内使用说明**：顶栏「帮助」内置完整图文手册（含常见问题 Q1–Q9）。

## 截图

> 截图待补充：主界面、代理设置、报文日志、用量统计。

## 环境要求

- Windows 10/11（x64）
- Flutter 3.41+ / Dart 3.11+（开发构建需要；仅运行发布版不需要）
- Visual Studio 2022（含「使用 C++ 的桌面开发」工作负载，用于编译 Windows runner）

## 构建与运行

应用源码位于 `codex_quick_config/` 子目录，以下命令在该目录下执行：

```bash
cd codex_quick_config

# 开发运行
flutter pub get
flutter run -d windows

# 静态检查与测试
flutter analyze
flutter test

# 发布构建（产物在 build/windows/x64/runner/Release）
flutter build windows --release
```

仓库根目录的 `build_release.bat`（不在版本库中）会把源码复制到 ASCII 临时路径构建，
再将 `Release` 输出与 `codex_quick_config.exe` 复制到 `CodexQuickConfig\` 部署目录（保留其中的数据库）。

## 使用方式

1. 首次启动后，在「模型列表」点「新增模型」或「从当前配置导入」，保存你的模型预设。
2. 顶栏切换模式：
   - **修改配置**：在模型卡上点「设为默认」，写入 `config.toml`，重启 Codex 生效。
   - **代理热切换**（推荐）：启动本地代理并把 Codex 指向它，之后在 Codex 自己的模型选择器里切换即可，无需重启。
3. 代理模式下可打开「代理设置」修改端口、监听范围与访问密钥；打开「报文日志」查看实时流量；在「用量统计」查看 token 消耗。

> 完整的界面说明、路由规则、常见问题请在软件内点击顶栏「帮助」查看。

## 数据与文件

| 文件 | 位置 | 说明 |
| --- | --- | --- |
| `config.toml` | `%CODEX_HOME%\config.toml` 或 `%USERPROFILE%\.codex\config.toml`（可用 `--config=<路径>` 覆盖） | Codex 主配置，写入前备份为 `config.toml.bak` |
| `custom_models_catalog.json` | 与 `config.toml` 同目录 | 由软件生成，供 Codex 模型选择器读取 |
| `state_5.sqlite` | 与 `config.toml` 同目录 | Codex Desktop 会话数据库，记录会话绑定的服务商 |
| `.codex\backups\` | 同上目录下 | 修复会话前的数据库备份（最多 5 份） |
| `codex_quick_config.db` | 程序所在目录（不可写时回退到用户目录） | 本软件 SQLite 数据库：自定义模型、配置路径、代理设置、用量记录 |

软件不会上传任何数据，所有配置与记录均保存在本机。

## 项目结构

```
codex_quick_config/             应用源码
  lib/
    main.dart                   应用入口、启动错误页
    theme.dart                  主题与配色
    models/                     数据模型（配置、自定义模型、token 用量、代理流量）
    services/
      codex_config_service.dart 读取/写入 config.toml、备份、切换模式
      toml_editor.dart          外科手术式 TOML 编辑（只改目标字段）
      codex_proxy_server.dart   本地 HTTP 代理：路由、SSE 转发、鉴权、用量解析
      model_catalog_builder.dart 生成 custom_models_catalog.json
      thread_binding_service.dart 检测/修复 state_5.sqlite 会话绑定与备份
      codex_desktop_process.dart 异步检测/停止/启动 Codex Desktop
      connection_tester.dart    模型连接测试
      usage_service.dart        用量统计查询
      database_service.dart     SQLite（sqflite_common_ffi）
    state/app_state.dart        应用状态与业务编排
    ui/                         主界面、各对话框（模型编辑、代理设置、报文日志、配置查看、帮助等）
  test/                         单元测试与状态流程测试
  windows/                      Windows runner（含系统托盘实现）
build_release.bat               发布构建脚本（复制到 ASCII 临时路径构建并输出到 CodexQuickConfig/）
```

## 版本与许可

版本见 `pubspec.yaml`（当前 `1.0.0+1`）。本仓库未附带开源许可证文件，默认保留所有权利。
