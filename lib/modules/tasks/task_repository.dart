import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'task.dart';

class TaskRepository {
  TaskRepository._(this._database);

  final Database _database;
  Future<void> _writeQueue = Future<void>.value();

  static Future<TaskRepository> openDefault() async {
    final supportDirectory = await getApplicationSupportDirectory();
    final legacyFile = File(paths.join(supportDirectory.path, 'tasks-v1.json'));

    late final DatabaseFactory factory;
    late final String databasePath;
    if (Platform.isWindows) {
      ffi.sqfliteFfiInit();
      factory = ffi.databaseFactoryFfi;
      databasePath = paths.join(supportDirectory.path, 'taskblasterplus.db');
    } else if (Platform.isAndroid) {
      factory = sqflite.databaseFactory;
      databasePath = paths.join(await sqflite.getDatabasesPath(), 'taskblasterplus.db');
    } else {
      throw UnsupportedError('TaskBlasterPlus currently supports Android and Windows.');
    }

    return openAt(
      factory: factory,
      path: databasePath,
      legacyFile: legacyFile,
    );
  }

  /// Opens a database using an injected factory. This also keeps repository
  /// tests independent from a physical Android or Windows device.
  static Future<TaskRepository> openAt({
    required DatabaseFactory factory,
    required String path,
    File? legacyFile,
  }) async {
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE tasks (
              id TEXT PRIMARY KEY NOT NULL,
              title TEXT NOT NULL,
              notes TEXT NOT NULL DEFAULT '',
              priority TEXT NOT NULL CHECK(priority IN ('low', 'normal', 'high')),
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              due_at TEXT,
              is_completed INTEGER NOT NULL DEFAULT 0 CHECK(is_completed IN (0, 1))
            )
          ''');
          await db.execute(
            'CREATE INDEX tasks_due_status_idx ON tasks(is_completed, due_at)',
          );
          await db.execute('''
            CREATE TABLE app_meta (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            )
          ''');
        },
      ),
    );

    final repository = TaskRepository._(database);
    try {
      if (legacyFile != null) await repository._importLegacyJson(legacyFile);
      return repository;
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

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
    final rows = await _database.query(
      'tasks',
      orderBy: 'is_completed ASC, CASE WHEN due_at IS NULL THEN 1 ELSE 0 END, due_at ASC, created_at DESC',
    );
    return rows.map(_taskFromRow).toList(growable: false);
  }

  Future<void> _importLegacyJson(File legacyFile) async {
    if (!await legacyFile.exists()) return;
    final source = await legacyFile.readAsString();
    if (source.trim().isEmpty) return;

    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['tasks'] is! List) {
      throw const FormatException('Legacy task data has an unsupported format.');
    }

    final legacyTasks = <Task>[];
    final ids = <String>{};
    for (final item in decoded['tasks'] as List) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Legacy task data contains an invalid task.');
      }
      final task = Task.fromJson(item);
      if (!ids.add(task.id)) {
        throw const FormatException('Legacy task data contains duplicate IDs.');
      }
      legacyTasks.add(task);
    }

    await _database.transaction((transaction) async {
      final migration = await transaction.query(
        'app_meta',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['legacy_json_v1_migrated'],
        limit: 1,
      );
      if (migration.isNotEmpty) return;

      final countRows = await transaction.rawQuery('SELECT COUNT(*) AS count FROM tasks');
      final count = countRows.single['count'] as int;
      if (count == 0) {
        for (final task in legacyTasks) {
          await transaction.insert('tasks', _rowFromTask(task));
        }
      }
      await transaction.insert('app_meta', {
        'key': 'legacy_json_v1_migrated',
        'value': '1',
      });
    });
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
      final existingIds = (await _database.query('tasks', columns: ['id']))
          .map((row) => row['id'] as String)
          .toSet();
      var idMicros = now.microsecondsSinceEpoch;
      while (existingIds.contains('task-$idMicros')) {
        idMicros++;
      }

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
      await _database.insert('tasks', _rowFromTask(task));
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

      final rows = await _database.query('tasks', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw StateError('Task not found.');
      final updated = _taskFromRow(rows.single).copyWith(
        title: cleanTitle,
        notes: notes.trim(),
        priority: priority,
        dueAt: dueAt?.toUtc(),
        clearDueAt: dueAt == null,
        updatedAt: DateTime.now().toUtc(),
      );
      await _database.update(
        'tasks',
        _rowFromTask(updated),
        where: 'id = ?',
        whereArgs: [id],
      );
      return updated;
    });
  }

  Future<Task> setCompleted(String id, bool completed) {
    return _serialize(() async {
      final rows = await _database.query('tasks', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw StateError('Task not found.');
      final updated = _taskFromRow(rows.single).copyWith(
        isCompleted: completed,
        updatedAt: DateTime.now().toUtc(),
      );
      await _database.update(
        'tasks',
        _rowFromTask(updated),
        where: 'id = ?',
        whereArgs: [id],
      );
      return updated;
    });
  }

  Future<void> delete(String id) {
    return _serialize(() async {
      final count = await _database.delete('tasks', where: 'id = ?', whereArgs: [id]);
      if (count == 0) throw StateError('Task not found.');
    });
  }

  Future<void> close() => _database.close();

  static Map<String, Object?> _rowFromTask(Task task) => {
        'id': task.id,
        'title': task.title,
        'notes': task.notes,
        'priority': task.priority.name,
        'created_at': task.createdAt.toUtc().toIso8601String(),
        'updated_at': task.updatedAt.toUtc().toIso8601String(),
        'due_at': task.dueAt?.toUtc().toIso8601String(),
        'is_completed': task.isCompleted ? 1 : 0,
      };

  static Task _taskFromRow(Map<String, Object?> row) => Task.fromJson({
        'id': row['id'],
        'title': row['title'],
        'notes': row['notes'],
        'priority': row['priority'],
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
        'dueAt': row['due_at'],
        'isCompleted': row['is_completed'] == 1,
      });
}
