import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'state/app_state.dart';
import 'theme.dart';
import 'ui/home_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  String? configOverride;
  for (final arg in args) {
    if (arg.startsWith('--config=')) {
      configOverride = arg.substring('--config='.length);
    }
  }

  try {
    final state = await AppState.create(configOverride: configOverride);
    runApp(CodexQuickConfigApp(state: state));
  } catch (error, stack) {
    runApp(StartupErrorApp(error: '$error\n\n$stack'));
  }
}

class CodexQuickConfigApp extends StatelessWidget {
  const CodexQuickConfigApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Codex 快速配置',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomePage(state: state),
    );
  }
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Codex 快速配置',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: AppColors.danger, size: 36),
                  const SizedBox(height: 12),
                  const Text('启动失败',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SelectableText(
                    error,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: AppColors.textSecondary,
                      fontFamily: 'Consolas',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
