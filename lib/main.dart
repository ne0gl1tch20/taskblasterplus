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


Map<String, dynamic> _validateQuiz(Map<String, dynamic> input) {
  if (input['schemaVersion'] != 1) {
    throw const FormatException('Unsupported quiz schema. Expected schemaVersion 1.');
  }
  final title = input['title'];
  final questions = input['questions'];
  if (title is! String || title.trim().isEmpty || title.length > 120) {
    throw const FormatException('Quiz title must contain 1 to 120 characters.');
  }
  if (questions is! List || questions.isEmpty || questions.length > 200) {
    throw const FormatException('A quiz must contain 1 to 200 questions.');
  }
  final ids = <String>{};
  final normalized = <Map<String, dynamic>>[];
  for (var index = 0; index < questions.length; index++) {
    final item = questions[index];
    if (item is! Map<String, dynamic>) {
      throw FormatException('Question ${index + 1} must be an object.');
    }
    final id = item['id'];
    final type = item['type'];
    final prompt = item['prompt'];
    final points = item['points'] ?? 1;
    if (id is! String || id.isEmpty || !ids.add(id)) {
      throw FormatException('Question ${index + 1} has a missing or duplicate ID.');
    }
    if (!['single', 'multiple', 'true_false', 'short_answer'].contains(type)) {
      throw FormatException('Question ${index + 1} uses an unsupported type.');
    }
    if (prompt is! String || prompt.trim().isEmpty || prompt.length > 2000) {
      throw FormatException('Question ${index + 1} needs a prompt under 2,000 characters.');
    }
    if (points is! int || points < 1 || points > 100) {
      throw FormatException('Question ${index + 1} points must be between 1 and 100.');
    }
    final question = <String, dynamic>{
      'id': id, 'type': type, 'prompt': prompt.trim(), 'points': points,
      if (item['explanation'] is String) 'explanation': item['explanation'],
    };
    if (type == 'single' || type == 'multiple') {
      final options = item['options'];
      final answer = item['answer'];
      if (options is! List || options.length < 2 || options.length > 8 ||
          options.any((option) => option is! String || option.trim().isEmpty)) {
        throw FormatException('Question ${index + 1} needs 2 to 8 text options.');
      }
      final optionSet = options.map((option) => (option as String).trim()).toSet();
      if (optionSet.length != options.length) {
        throw FormatException('Question ${index + 1} has duplicate options.');
      }
      if (type == 'single') {
        if (answer is! String || !optionSet.contains(answer)) {
          throw FormatException('Question ${index + 1} needs exactly one valid answer.');
        }
      } else {
        if (answer is! List || answer.length < 2 ||
            answer.any((entry) => entry is! String || !optionSet.contains(entry))) {
          throw FormatException('Question ${index + 1} needs at least two valid answers.');
        }
      }
      question['options'] = options.map((option) => (option as String).trim()).toList();
      question['answer'] = answer;
    } else if (type == 'true_false') {
      if (item['answer'] is! bool) {
        throw FormatException('Question ${index + 1} answer must be true or false.');
      }
      question['answer'] = item['answer'];
    } else {
      final answer = item['answer'];
      final accepted = item['acceptedAnswers'] ?? (answer is String ? [answer] : null);
      if (accepted is! List || accepted.isEmpty ||
          accepted.any((entry) => entry is! String || entry.trim().isEmpty)) {
        throw FormatException('Question ${index + 1} needs one or more accepted text answers.');
      }
      question['acceptedAnswers'] = accepted.map((entry) => (entry as String).trim()).toList();
    }
    normalized.add(question);
  }
  return {
    'schemaVersion': 1,
    'title': title.trim(),
    'description': input['description'] is String ? input['description'] : '',
    'questions': normalized,
  };
}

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
        case 'documents.get':
          final key = requiredValue('key', String) as String;
          result = {'value': await repository.getDocument(key)};
          break;
        case 'documents.list':
          final prefix = request.params['prefix'];
          if (prefix != null && prefix is! String) throw const FormatException('Prefix must be text.');
          result = {'documents': await repository.listDocuments(prefix: prefix as String?)};
          break;
        case 'documents.put':
          final key = requiredValue('key', String) as String;
          if (!request.params.containsKey('value')) throw const FormatException('Missing document value.');
          await repository.putDocument(key, request.params['value']);
          result = {'key': key, 'saved': true};
          break;
        case 'documents.delete':
          final key = requiredValue('key', String) as String;
          await repository.deleteDocument(key);
          result = {'key': key, 'deleted': true};
          break;
        case 'workspace.export':
          result = await repository.exportWorkspace();
          break;
        case 'workspace.import':
          if (!request.params.containsKey('backup')) throw const FormatException('Missing backup data.');
          await repository.importWorkspace(request.params['backup']);
          result = {'imported': true};
          break;
        case 'quiz.validate':
          final quiz = request.params['quiz'];
          if (quiz is! Map<String, dynamic>) throw const FormatException('Quiz must be a JSON object.');
          result = {'quiz': _validateQuiz(quiz)};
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
