import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:taskblasterplus/bridge/bridge_protocol.dart';
import 'package:webview_flutter/webview_flutter.dart' as android_web;
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as windows_web;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TaskBlasterPlusApp());
}

class TaskBlasterPlusApp extends StatelessWidget {
  const TaskBlasterPlusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TaskBlasterPlus',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFF6750A4)),
      home: const AppHost(),
    );
  }
}

class AppHost extends StatefulWidget {
  const AppHost({super.key});

  @override
  State<AppHost> createState() => _AppHostState();
}

class _AppHostState extends State<AppHost> {
  android_web.WebViewController? _androidController;
  windows_web.WebviewController? _windowsController;
  StreamSubscription<dynamic>? _windowsMessages;
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      if (Platform.isAndroid) {
        final controller = android_web.WebViewController()
          ..setJavaScriptMode(android_web.JavaScriptMode.unrestricted)
          ..addJavaScriptChannel(
            'TaskBlasterBridge',
            onMessageReceived: (message) => unawaited(_handleMessage(message.message)),
          );
        await controller.loadFlutterAsset('assets/web/index.html');
        _androidController = controller;
      } else if (Platform.isWindows) {
        final controller = windows_web.WebviewController();
        await controller.initialize();
        await controller.setPopupWindowPolicy(windows_web.WebviewPopupWindowPolicy.deny);
        _windowsMessages = controller.webMessage.listen(
          (message) => unawaited(_handleMessage(jsonEncode(message))),
        );
        final html = await rootBundle.loadString('assets/web/index.html');
        await controller.loadStringContent(html);
        _windowsController = controller;
      } else {
        throw UnsupportedError('TaskBlasterPlus currently supports Android and Windows.');
      }
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _handleMessage(String rawMessage) async {
    Map<String, dynamic> decoded;
    try {
      final value = jsonDecode(rawMessage);
      if (value is! Map<String, dynamic>) return;
      decoded = value;
    } on FormatException {
      return;
    }
    final request = BridgeRequest.tryParse(decoded);
    if (request == null) return;
    final id = request.id;
    final method = request.method;

    Map<String, dynamic> response;
    switch (method) {
      case 'app.ping':
        response = {
          'id': id,
          'ok': true,
          'result': {
            'message': 'Dart bridge connected',
            'platform': Platform.isAndroid ? 'android' : 'windows',
            'protocolVersion': 1,
          },
        };
      default:
        response = {
          'id': id,
          'ok': false,
          'error': {'code': 'METHOD_NOT_FOUND', 'message': 'Unknown bridge method.'},
        };
    }

    final encoded = jsonEncode(response);
    final escaped = jsonEncode(encoded);
    if (Platform.isAndroid && _androidController != null) {
      await _androidController!.runJavaScript('window.TaskBlasterBridgeReceive($escaped);');
    } else if (Platform.isWindows && _windowsController != null) {
      await _windowsController!.executeScript('window.TaskBlasterBridgeReceive($escaped);');
    }
  }

  @override
  void dispose() {
    _windowsMessages?.cancel();
    _windowsController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 40),
                const SizedBox(height: 12),
                const Text('TaskBlasterPlus could not start', style: TextStyle(fontSize: 20)),
                const SizedBox(height: 8),
                SelectableText(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => setState(() {
                  _error = null;
                  _ready = false;
                  unawaited(_initialize());
                }), child: const Text('Try again')),
              ],
            ),
          ),
        ),
      );
    }

    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (Platform.isAndroid && _androidController != null) {
      return Scaffold(body: SafeArea(child: android_web.WebViewWidget(controller: _androidController!)));
    }
    if (Platform.isWindows && _windowsController != null) {
      return Scaffold(body: windows_web.Webview(_windowsController!));
    }
    return const Scaffold(body: Center(child: Text('Unsupported platform')));
  }
}
