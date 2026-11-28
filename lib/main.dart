import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:taskblasterplus/bridge/bridge_protocol.dart';
import 'package:taskblasterplus/modules/tasks/task.dart';
import 'package:taskblasterplus/modules/tasks/task_repository.dart';
import 'package:taskblasterplus/modules/quiz/quiz_validator.dart';
import 'package:webview_flutter/webview_flutter.dart' as android_web;
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as windows_web;



List<int> _derivePinVerifier(String pin, List<int> salt) {
  final password = utf8.encode(pin);
  final hmac = Hmac(sha256, password);
  final firstBlock = <int>[...salt, 0, 0, 0, 1];
  var u = hmac.convert(firstBlock).bytes;
  final output = List<int>.from(u);
  for (var iteration = 1; iteration < 60000; iteration++) {
    u = hmac.convert(u).bytes;
    for (var index = 0; index < output.length; index++) {
      output[index] ^= u[index];
    }
  }
  return output;
}

const _secureStorage = FlutterSecureStorage();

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
  bool _unlocked = false;
  int _failedPinAttempts = 0;
  DateTime? _pinLockoutUntil;
  TaskRepository? _tasks;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }


  Future<bool> _verifyPin(String pin) async {
    final now = DateTime.now();
    final lockout = _pinLockoutUntil;
    if (lockout != null && now.isBefore(lockout)) {
      final seconds = lockout.difference(now).inSeconds + 1;
      throw _BridgeFailure('RATE_LIMITED', 'Too many attempts. Try again in $seconds seconds.');
    }
    final saltText = await _secureStorage.read(key: 'taskblasterplus.pin.salt');
    final verifierText = await _secureStorage.read(key: 'taskblasterplus.pin.verifier');
    if (saltText == null && verifierText == null) return true;
    if (saltText == null || verifierText == null) {
      throw const _BridgeFailure('LOCK_CORRUPT', 'Secure app-lock data is incomplete. The workspace remains locked.');
    }
    final expected = base64Decode(verifierText);
    final actual = _derivePinVerifier(pin, base64Decode(saltText));
    var difference = expected.length ^ actual.length;
    for (var i = 0; i < min(expected.length, actual.length); i++) {
      difference |= expected[i] ^ actual[i];
    }
    if (difference != 0) {
      _failedPinAttempts++;
      if (_failedPinAttempts >= 5) {
        _failedPinAttempts = 0;
        _pinLockoutUntil = now.add(const Duration(minutes: 1));
      }
      throw const _BridgeFailure('INVALID_PIN', 'Incorrect PIN. Five failed attempts trigger a temporary lockout.');
    }
    _failedPinAttempts = 0;
    _pinLockoutUntil = null;
    return true;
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

      List<String> tagsFrom(Object? value) {
        if (value == null) return const [];
        if (value is! List || value.any((tag) => tag is! String)) {
          throw const FormatException('Tags must be a list of text values.');
        }
        return value.cast<String>();
      }

      DateTime? dueDateFrom(Map<String, dynamic> params) {
        final value = params['dueAt'];
        if (value == null || value == '') return null;
        if (value is! String) throw const FormatException('Due date must be an ISO date string.');
        final parsed = DateTime.tryParse(value);
        if (parsed == null) throw const FormatException('Due date is invalid.');
        return parsed;
      }

      String? lockSalt;
      try {
        lockSalt = await _secureStorage.read(key: 'taskblasterplus.pin.salt');
      } on PlatformException {
        if (method.startsWith('app.lock.')) rethrow;
        lockSalt = null;
      }
      if (lockSalt != null && !_unlocked && !['app.ping', 'app.lock.status', 'app.lock.unlock'].contains(method)) {
        throw const _BridgeFailure('LOCKED', 'Unlock TaskBlasterPlus to continue.');
      }
      Object result;
      switch (method) {
        case 'app.lock.status':
          final salt = await _secureStorage.read(key: 'taskblasterplus.pin.salt');
          result = {'enabled': salt != null, 'unlocked': _unlocked || salt == null};
          break;
        case 'app.lock.configure':
          final pin = requiredValue('pin', String) as String;
          final confirmation = requiredValue('confirmation', String) as String;
          if (pin != confirmation) throw const FormatException('PIN entries do not match.');
          if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
            throw const FormatException('PIN must contain 4 to 8 digits.');
          }
          if (await _secureStorage.read(key: 'taskblasterplus.pin.salt') != null && !_unlocked) {
            throw const _BridgeFailure('LOCKED', 'Unlock before changing the app PIN.');
          }
          final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
          final verifier = _derivePinVerifier(pin, salt);
          await _secureStorage.write(key: 'taskblasterplus.pin.salt', value: base64Encode(salt));
          await _secureStorage.write(key: 'taskblasterplus.pin.verifier', value: base64Encode(verifier));
          _unlocked = true;
          result = {'enabled': true};
          break;
        case 'app.lock.unlock':
          final pin = requiredValue('pin', String) as String;
          await _verifyPin(pin);
          _unlocked = true;
          result = {'unlocked': true};
          break;
        case 'app.lock.disable':
          final pin = requiredValue('pin', String) as String;
          await _verifyPin(pin);
          await _secureStorage.delete(key: 'taskblasterplus.pin.salt');
          await _secureStorage.delete(key: 'taskblasterplus.pin.verifier');
          _unlocked = true;
          result = {'enabled': false};
          break;
        case 'app.lock.relock':
          _unlocked = false;
          result = {'locked': true};
          break;
        case 'app.ping':
          result = {
            'message': 'Dart bridge connected',
            'platform': Platform.isAndroid ? 'android' : 'windows',
            'protocolVersion': 1,
            'isDebugBuild': kDebugMode,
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
            tags: tagsFrom(request.params['tags']),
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
            tags: tagsFrom(request.params['tags']),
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
        case 'workspace.rollback':
          await repository.rollbackWorkspace();
          result = {'rolledBack': true};
          break;
        case 'workspace.import':
          if (!request.params.containsKey('backup')) throw const FormatException('Missing backup data.');
          await repository.importWorkspace(request.params['backup']);
          result = {'imported': true};
          break;
        case 'quiz.validate':
          final quiz = request.params['quiz'];
          if (quiz is! Map<String, dynamic>) throw const FormatException('Quiz must be a JSON object.');
          result = {'quiz': validateQuiz(quiz)};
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
).hasMatch(pin)) {
            throw const FormatException('PIN must contain 4 to 8 digits.');
          }
          if (await _secureStorage.read(key: 'taskblasterplus.pin.salt') != null && !_unlocked) {
            throw const _BridgeFailure('LOCKED', 'Unlock before changing the app PIN.');
          }
          final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
          final verifier = _derivePinVerifier(pin, salt);
          await _secureStorage.write(key: 'taskblasterplus.pin.salt', value: base64Encode(salt));
          await _secureStorage.write(key: 'taskblasterplus.pin.verifier', value: base64Encode(verifier));
          _unlocked = true;
          result = {'enabled': true};
          break;
        case 'app.lock.unlock':
          final pin = requiredValue('pin', String) as String;
          final saltText = await _secureStorage.read(key: 'taskblasterplus.pin.salt');
          final verifierText = await _secureStorage.read(key: 'taskblasterplus.pin.verifier');
          if (saltText == null || verifierText == null) {
            _unlocked = true;
            result = {'unlocked': true};
            break;
          }
          final expected = base64Decode(verifierText);
          final actual = _derivePinVerifier(pin, base64Decode(saltText));
          var matches = expected.length == actual.length;
          for (var i = 0; i < min(expected.length, actual.length); i++) {
            matches = matches && expected[i] == actual[i];
          }
          if (!matches) throw const _BridgeFailure('INVALID_PIN', 'Incorrect PIN. Try again.');
          _unlocked = true;
          result = {'unlocked': true};
          break;
        case 'app.lock.disable':
          final pin = requiredValue('pin', String) as String;
          final saltText = await _secureStorage.read(key: 'taskblasterplus.pin.salt');
          final verifierText = await _secureStorage.read(key: 'taskblasterplus.pin.verifier');
          if (saltText != null && verifierText != null) {
            final expected = base64Decode(verifierText);
            final actual = _derivePinVerifier(pin, base64Decode(saltText));
            var matches = expected.length == actual.length;
            for (var i = 0; i < min(expected.length, actual.length); i++) {
              matches = matches && expected[i] == actual[i];
            }
            if (!matches) throw const _BridgeFailure('INVALID_PIN', 'Incorrect PIN. App lock remains enabled.');
          }
          await _secureStorage.delete(key: 'taskblasterplus.pin.salt');
          await _secureStorage.delete(key: 'taskblasterplus.pin.verifier');
          _unlocked = true;
          result = {'enabled': false};
          break;
        case 'app.lock.relock':
          _unlocked = false;
          result = {'locked': true};
          break;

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
