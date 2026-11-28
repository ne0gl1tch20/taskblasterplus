import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'task.dart';

class TaskRepository {
  TaskRepository(this._file);

  final File _file;
  Future<void> _writeQueue = Future<void>.value();
  int _lastGeneratedIdMicros = 0;

  static Future<TaskRepository> openDefault() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return TaskRepository(File('${directory.path}/tasks-v1.json'));
  }

  /// Serializes read-modify-write operations so concurrent bridge requests
  /// cannot silently overwrite one another.
  Future<T> _serialize<T>(Future<T> Function() operation) async {
    final previous = _writeQueue;
    final release = Completer<void>();
    _writeQueue = release.future;
    await previous;
    try {
      return await operation();
    } finally {
      release.complete();
    }
  }

  Future<List<Task>> getAll() async {
    await _writeQueue;
    return _readAll();
  }

  Future<List<Task>> _readAll() async {
    if (!await _file.exists()) return <Task>[];
    final source = await _file.readAsString();
    if (source.trim().isEmpty) return <Task>[];

    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['tasks'] is! List) {
      throw const FormatException('Saved task data has an unsupported format.');
    }

    final tasks = <Task>[];
    final ids = <String>{};
    for (final item in decoded['tasks'] as List) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Saved task data contains an invalid task.');
      }
      final task = Task.fromJson(item);
      if (!ids.add(task.id)) {
        throw const FormatException('Saved task data contains duplicate IDs.');
      }
      tasks.add(task);
    }
    tasks.sort((a, b) {
      if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
      if (a.dueAt == null && b.dueAt != null) return 1;
      if (a.dueAt != null && b.dueAt == null) return -1;
      final dueOrder = a.dueAt?.compareTo(b.dueAt!) ?? 0;
      return dueOrder != 0 ? dueOrder : b.createdAt.compareTo(a.createdAt);
    });
    return tasks;
  }

  Future<Task> create({
    required String title,
    String notes = '',
    TaskPriority priority = TaskPriority.normal,
    DateTime? dueAt,
  }) {
    return _serialize(() async {
      final cleanTitle = title.trim();
      if (cleanTitle.isEmpty || cleanTitle.length > 160) {
        throw ArgumentError('Task title must contain 1 to 160 characters.');
      }
      if (notes.length > 5000) {
        throw ArgumentError('Notes cannot exceed 5000 characters.');
      }

      final now = DateTime.now().toUtc();
      final tasks = await _readAll();
      var highestStoredId = 0;
      for (final existing in tasks) {
        if (existing.id.startsWith('task-')) {
          final suffix = int.tryParse(existing.id.substring(5));
          if (suffix != null && suffix > highestStoredId) highestStoredId = suffix;
        }
      }
      final currentMicros = now.microsecondsSinceEpoch;
      final idMicros = [
        currentMicros,
        _lastGeneratedIdMicros + 1,
        highestStoredId + 1,
      ].reduce((left, right) => left > right ? left : right);
      _lastGeneratedIdMicros = idMicros;
      final task = Task(
        id: 'task-$idMicros',
        title: cleanTitle,
        notes: notes.trim(),
        priority: priority,
        createdAt: now,
        updatedAt: now,
        dueAt: dueAt?.toUtc(),
        isCompleted: false,
      );
      tasks.add(task);
      await _save(tasks);
      return task;
    });
  }

  Future<Task> update({
    required String id,
    required String title,
    required String notes,
    required TaskPriority priority,
    DateTime? dueAt,
  }) {
    return _serialize(() async {
      final cleanTitle = title.trim();
      if (cleanTitle.isEmpty || cleanTitle.length > 160) {
        throw ArgumentError('Task title must contain 1 to 160 characters.');
      }
      if (notes.length > 5000) {
        throw ArgumentError('Notes cannot exceed 5000 characters.');
      }

      final tasks = await _readAll();
      final index = tasks.indexWhere((task) => task.id == id);
      if (index < 0) throw StateError('Task not found.');
      final updated = tasks[index].copyWith(
        title: cleanTitle,
        notes: notes.trim(),
        priority: priority,
        dueAt: dueAt?.toUtc(),
        clearDueAt: dueAt == null,
        updatedAt: DateTime.now().toUtc(),
      );
      tasks[index] = updated;
      await _save(tasks);
      return updated;
    });
  }

  Future<Task> setCompleted(String id, bool completed) {
    return _serialize(() async {
      final tasks = await _readAll();
      final index = tasks.indexWhere((task) => task.id == id);
      if (index < 0) throw StateError('Task not found.');
      final updated = tasks[index].copyWith(
        isCompleted: completed,
        updatedAt: DateTime.now().toUtc(),
      );
      tasks[index] = updated;
      await _save(tasks);
      return updated;
    });
  }

  Future<void> delete(String id) {
    return _serialize(() async {
      final tasks = await _readAll();
      final count = tasks.length;
      tasks.removeWhere((task) => task.id == id);
      if (tasks.length == count) throw StateError('Task not found.');
      await _save(tasks);
    });
  }

  Future<void> _save(List<Task> tasks) async {
    await _file.parent.create(recursive: true);
    final content = const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 1,
      'tasks': tasks.map((task) => task.toJson()).toList(),
    });
    await _file.writeAsString(content, flush: true);
  }
}
