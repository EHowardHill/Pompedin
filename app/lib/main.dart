import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app_commands.dart';
import 'app/app_controller.dart';
import 'app/app_shell.dart';
import 'app/window_channel.dart';
import 'render/assets.dart';
import 'services/audio/audio_engine.dart';
import 'services/preferences.dart';
import 'services/project_store.dart';
import 'tools/tools.dart';
import 'ui/dialogs/confirm.dart' as dialogs;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isMacOS) {
    await const MacosWindowUtilsConfig(toolbarStyle: NSWindowToolbarStyle.unified).apply();
  }
  final prefs = await Preferences.load();
  final support = await getApplicationSupportDirectory();
  runApp(PompedinApp(prefs: prefs, supportDir: support.path));
}

/// Root widget: builds the controller and hosts the native-themed app.
class PompedinApp extends StatefulWidget {
  const PompedinApp({
    super.key,
    required this.prefs,
    required this.supportDir,
    this.withAudio = true,
    this.attachWindow = true,
  });

  final Preferences prefs;
  final String supportDir;
  final bool withAudio;
  final bool attachWindow;

  @override
  State<PompedinApp> createState() => PompedinAppState();
}

class PompedinAppState extends State<PompedinApp> implements AppPrompts {
  final _navKey = GlobalKey<NavigatorState>();
  late final AppController controller;
  late final AppCommands commands;
  late final WindowChannel window;

  @override
  void initState() {
    super.initState();
    window = WindowChannel();
    controller = AppController(
      prefs: widget.prefs,
      store: ProjectStore(widget.supportDir),
      prompts: this,
      tools: buildTools,
      audio: widget.withAudio ? DesktopAudioEngine() : null,
      brushes: BrushLibrary(userFolder: p.join(widget.supportDir, 'brushes')),
      window: window,
    );
    commands = AppCommands(controller, _navKey);
    window
      ..onRequestClose = _requestClose
      ..onRequestQuit = _requestQuit
      ..onOpenFile = (path) => controller.openPath(path);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  Future<void> _start() async {
    if (widget.attachWindow) await window.attach();
    await controller.start();
    if (!widget.prefs.onboarded && mounted) await commands.gettingStarted();
  }

  bool _closing = false;

  Future<void> _requestClose() async {
    if (_closing) return;
    _closing = true;
    try {
      if (await controller.canClose()) await window.close();
    } finally {
      _closing = false;
    }
  }

  Future<void> _requestQuit() async {
    if (_closing) return;
    _closing = true;
    try {
      if (await controller.canClose()) await window.quit();
    } finally {
      _closing = false;
    }
  }

  BuildContext get _ctx => _navKey.currentContext!;

  @override
  Future<UnsavedAnswer> askUnsaved({required bool untitled}) async {
    return switch (await dialogs.askUnsaved(_ctx, untitled: untitled)) {
      dialogs.UnsavedChoice.save => UnsavedAnswer.save,
      dialogs.UnsavedChoice.discard => UnsavedAnswer.discard,
      dialogs.UnsavedChoice.cancel => UnsavedAnswer.cancel,
    };
  }

  @override
  Future<bool> confirm(
    String title,
    String message, {
    String confirmLabel = 'OK',
    bool destructive = false,
  }) => dialogs.confirm(
    _ctx,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    destructive: destructive,
  );

  @override
  Future<void> showError(String title, String message) => showMacosAlertDialog<void>(
    context: _ctx,
    builder: (ctx) => MacosAlertDialog(
      appIcon: const MacosIcon(CupertinoIcons.exclamationmark_triangle_fill, size: 56),
      title: Text(title),
      message: Text(message, textAlign: TextAlign.center),
      primaryButton: PushButton(
        controlSize: ControlSize.large,
        onPressed: () => Navigator.of(ctx).pop(),
        child: const Text('OK'),
      ),
    ),
  );

  @override
  void dispose() {
    commands.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: commands.themeMode,
      builder: (context, mode, _) => MacosApp(
        title: 'Pompedin',
        navigatorKey: _navKey,
        debugShowCheckedModeBanner: false,
        theme: MacosThemeData.light(),
        darkTheme: MacosThemeData.dark(),
        themeMode: switch (mode) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        home: AppShell(controller: controller, commands: commands),
      ),
    );
  }
}
