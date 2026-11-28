import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:taskblasterplus/bridge/bridge_protocol.dart';
import 'package:taskblasterplus/modules/tasks/task.dart';
import 'package:taskblasterplus/modules/tasks/task_repository.dart';
import 'package:webview_flutter/webview_flutter.dart' as android_web;
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as windows_web;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TaskBlasterPlusApp());
}

class _BridgeFailure implements Exception {
  const _BridgeFailure(this.code, this.message);
  final String code;
  final String message;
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
  TaskRepository? _tasks;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      _tasks ??= await TaskRepository.openDefault();
      if (Platform.isAndroid) {
        final controller = android_web.WebViewController();
        await controller.setJavaScriptMode(android_web.JavaScriptMode.unrestricted);
        await controller.addJavaScriptChannel(
          'TaskBlasterBridge',
          onMessageReceived: (message) => unawaited(_handleMessage(message.message)),
        );
        _androidController = controller;
        await controller.loadFlutterAsset('assets/web/index.html');
      } else if (Platform.isWindows) {
        final controller = windows_web.WebviewController();
        await controller.initialize();
        await controller.setPopupWindowPolicy(windows_web.WebviewPopupWindowPolicy.deny);
        _windowsMessages = controller.webMessage.listen(
          (message) => unawaited(_handleMessage(jsonEncode(message))),
        );
        _windowsController = controller;
        final html = await rootBundle.loadString('assets/web/index.html');
        await controller.loadStringContent(html);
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
    try {
      final repository = _tasks;
      if (repository == null) throw StateError('Task storage is not ready.');

      Object? requiredValue(String key, Type type) {
        final value = request.params[key];
        if (value == null) throw FormatException('Missing required field: $key');
        if (type == String && value is! String) throw FormatException('$key must be text.');
        return value;
      }

      TaskPriority priorityFrom(Object? value) {
        if (value == null) return TaskPriority.normal;
        if (value is! String) throw const FormatException('Priority must be text.');
        return TaskPriority.values.firstWhere(
          (item) => item.name == value,
          orElse: () => throw const FormatException('Priority must be low, normal or high.'),
        );
      }

      DateTime? dueDateFrom(Map<String, dynamic> params) {
        final value = params['dueAt'];
        if (value == null || value == '') return null;
        if (value is! String) throw const FormatException('Due date must be an ISO date string.');
        final parsed = DateTime.tryParse(value);
        if (parsed == null) throw const FormatException('Due date is invalid.');
        return parsed;
      }

      Object result;
      switch (method) {
        case 'app.ping':
          result = {
            'message': 'Dart bridge connected',
            'platform': Platform.isAndroid ? 'android' : 'windows',
            'protocolVersion': 1,
          };
          break;
        case 'tasks.list':
          result = {'tasks': (await repository.getAll()).map((task) => task.toJson()).toList()};
          break;
        case 'tasks.create':
          final createTitle = requiredValue('title', String) as String;
          final createNotes = request.params['notes'] ?? '';
          if (createNotes is! String) throw const FormatException('Notes must be text.');
          final createdTask = await repository.create(
            title: createTitle,
            notes: createNotes,
            priority: priorityFrom(request.params['priority']),
            dueAt: dueDateFrom(request.params),
          );
          result = {'task': createdTask.toJson()};
          break;
        case 'tasks.update':
          final updateTaskId = requiredValue('id', String) as String;
          final updateTitle = requiredValue('title', String) as String;
          final updateNotes = request.params['notes'] ?? '';
          if (updateNotes is! String) throw const FormatException('Notes must be text.');
          final updatedTask = await repository.update(
            id: updateTaskId,
            title: updateTitle,
            notes: updateNotes,
            priority: priorityFrom(request.params['priority']),
            dueAt: dueDateFrom(request.params),
          );
          result = {'task': updatedTask.toJson()};
          break;
        case 'tasks.complete':
          final completeTaskId = requiredValue('id', String) as String;
          final completed = request.params['completed'];
          if (completed is! bool) throw const FormatException('Completed must be true or false.');
          final completedTask = await repository.setCompleted(completeTaskId, completed);
          result = {'task': completedTask.toJson()};
          break;
        case 'tasks.delete':
          final deleteTaskId = requiredValue('id', String) as String;
          await repository.delete(deleteTaskId);
          result = {'deletedId': deleteTaskId};
          break;
        default:
          throw const _BridgeFailure('METHOD_NOT_FOUND', 'Unknown bridge method.');
      }
      response = {'id': id, 'ok': true, 'result': result};
    } on _BridgeFailure catch (error) {
      response = {'id': id, 'ok': false, 'error': {'code': error.code, 'message': error.message}};
    } on ArgumentError catch (error) {
      response = {'id': id, 'ok': false, 'error': {'code': 'INVALID_ARGUMENT', 'message': error.message ?? 'Invalid input.'}};
    } on FormatException catch (error) {
      response = {'id': id, 'ok': false, 'error': {'code': 'INVALID_DATA', 'message': error.message}};
    } on StateError catch (error) {
      response = {'id': id, 'ok': false, 'error': {'code': 'NOT_FOUND_OR_NOT_READY', 'message': error.message}};
    } catch (_) {
      response = {'id': id, 'ok': false, 'error': {'code': 'INTERNAL_ERROR', 'message': 'The operation failed. Your saved data was not intentionally changed.'}};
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
