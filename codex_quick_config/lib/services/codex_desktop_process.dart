import 'dart:convert';
import 'dart:io';

/// Locates, stops and restarts the Codex Desktop app on Windows.
///
/// All process queries are asynchronous so the UI thread never blocks while
/// tasklist / PowerShell run (they take a few hundred milliseconds each).
class CodexDesktopProcess {
  static const _image = 'ChatGPT.exe';
  static const _appEntry = r'shell:AppsFolder\OpenAI.Codex_2p2nqsd0c76g0!App';

  static bool get _isWindows => Platform.isWindows;

  /// Fast check via `tasklist`.
  static Future<bool> isRunning() async {
    if (!_isWindows) return false;
    try {
      final result = await Process.run(
        'tasklist',
        ['/FI', 'IMAGENAME eq $_image', '/NH'],
        runInShell: false,
      );
      final out = (result.stdout as String? ?? '').toLowerCase();
      return out.contains(_image.toLowerCase());
    } catch (_) {
      return false;
    }
  }

  /// Main (non-helper) Codex Desktop processes: PID, exe path, command line.
  static Future<List<({int pid, String exe, String commandLine})>>
      _mainInstances() async {
    if (!_isWindows) return const [];
    const script =
        'Get-CimInstance Win32_Process -Filter "Name=\'ChatGPT.exe\'" | '
        'Select-Object ProcessId,ExecutablePath,CommandLine | '
        'ConvertTo-Json -Compress';
    try {
      final result = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', script],
        runInShell: false,
      );
      final out = (result.stdout as String? ?? '').trim();
      if (out.isEmpty) return const [];
      final decoded = jsonDecode(out);
      final list = decoded is List ? decoded : [decoded];
      final instances = <({int pid, String exe, String commandLine})>[];
      for (final item in list.whereType<Map>()) {
        final cmd = '${item['CommandLine'] ?? ''}';
        if (cmd.contains(' --type=')) continue;
        final exe = '${item['ExecutablePath'] ?? ''}';
        final pid = int.tryParse('${item['ProcessId'] ?? ''}');
        if (exe.isEmpty || pid == null) continue;
        instances.add((pid: pid, exe: exe, commandLine: cmd));
      }
      return instances;
    } catch (_) {
      return const [];
    }
  }

  /// Executable path of the running main process, if any.
  static Future<String?> runningExecutablePath() async {
    final instances = await _mainInstances();
    return instances.isEmpty ? null : instances.first.exe;
  }

  /// Stops every Codex Desktop process (main + helpers) and waits until the
  /// image is gone. Returns true when nothing is left running.
  static Future<bool> stop({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!_isWindows) return true;
    for (final instance in await _mainInstances()) {
      await Process.run('taskkill', ['/PID', '${instance.pid}', '/T', '/F']);
    }
    await Process.run('taskkill', ['/IM', _image, '/T', '/F']);
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (!await isRunning()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return !(await isRunning());
  }

  /// Launches Codex Desktop again, preferring the exact executable captured
  /// before stopping, then the packaged install, then the shell app entry.
  static Future<bool> start({String? executablePath}) async {
    if (!_isWindows) return false;
    final candidates = <String>[
      if (executablePath != null && executablePath.trim().isNotEmpty)
        executablePath.trim(),
      ...await _installedExecutables(),
    ];
    for (final exe in candidates) {
      if (!await File(exe).exists()) continue;
      try {
        final proc = await Process.start(
          exe,
          const [],
          mode: ProcessStartMode.detached,
        );
        proc.stdin.close().catchError((_) {});
        return true;
      } catch (_) {
        continue;
      }
    }
    try {
      await Process.start(
        'explorer.exe',
        [_appEntry],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>> _installedExecutables() async {
    final out = <String>[];
    const roots = [
      r'C:\Program Files\WindowsApps',
      r'C:\Program Files\OpenAI\Codex',
    ];
    for (final root in roots) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! Directory) continue;
          final name = entity.path.split(Platform.pathSeparator).last;
          if (!name.toLowerCase().startsWith('openai.codex')) continue;
          final exe =
              '${entity.path}${Platform.pathSeparator}app${Platform.pathSeparator}ChatGPT.exe';
          if (await File(exe).exists()) out.add(exe);
        }
      } catch (_) {}
    }
    out.sort((a, b) => b.compareTo(a));
    return out;
  }
}
