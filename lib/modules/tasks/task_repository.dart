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
        version: 4,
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
              tags_json TEXT NOT NULL DEFAULT '[]',
              category TEXT NOT NULL DEFAULT 'General',
              is_completed INTEGER NOT NULL DEFAULT 0 CHECK(is_completed IN (0, 1))
            )
          ''');
          await db.execute(
            'CREATE INDEX tasks_due_status_idx ON tasks(is_completed, due_at)',
          );
          await db.execute('''
            CREATE TABLE app_documents (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE categories (
              name TEXT PRIMARY KEY COLLATE NOCASE NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');
          await db.insert('categories', {'name': 'General', 'created_at': DateTime.now().toUtc().toIso8601String()});
          await db.execute('''
            CREATE TABLE task_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              task_id TEXT NOT NULL,
              action TEXT NOT NULL,
              snapshot_json TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('CREATE INDEX task_history_task_idx ON task_history(task_id, id DESC)');
          await db.execute('''
            CREATE TABLE app_meta (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            )
          ''');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute('''
              CREATE TABLE app_documents (
                key TEXT PRIMARY KEY NOT NULL,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
          }
          if (oldVersion < 3) {
            await db.execute("ALTER TABLE tasks ADD COLUMN tags_json TEXT NOT NULL DEFAULT '[]'");
          }
          if (oldVersion < 4) {
            await db.execute("ALTER TABLE tasks ADD COLUMN category TEXT NOT NULL DEFAULT 'General'");
            await db.execute('''
              CREATE TABLE categories (
                name TEXT PRIMARY KEY COLLATE NOCASE NOT NULL,
                created_at TEXT NOT NULL
              )
            ''');
            await db.insert('categories', {'name': 'General', 'created_at': DateTime.now().toUtc().toIso8601String()});
            await db.execute('''
              CREATE TABLE task_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                task_id TEXT NOT NULL,
                action TEXT NOT NULL,
                snapshot_json TEXT NOT NULL,
                created_at TEXT NOT NULL
              )
            ''');
            await db.execute('CREATE INDEX task_history_task_idx ON task_history(task_id, id DESC)');
          }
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
    List<String> tags = const [],
    String category = 'General',
  }) {
    return _serialize(() async {
      final cleanTitle = title.trim();
      if (cleanTitle.isEmpty || cleanTitle.length > 160) {
        throw ArgumentError('Task title must contain 1 to 160 characters.');
      }
      _validateTags(tags);
      _validateCategory(category);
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
        tags: tags,
        category: category.trim(),
      );
      await _database.transaction((transaction) async {
        await _ensureCategory(transaction, task.category);
        await transaction.insert('tasks', _rowFromTask(task));
        await _recordHistory(transaction, task, 'created');
      });
      return task;
    });
  }

  Future<Task> update({
    required String id,
    required String title,
    required String notes,
    required TaskPriority priority,
    DateTime? dueAt,
    List<String> tags = const [],
    String category = 'General',
  }) {
    return _serialize(() async {
      final cleanTitle = title.trim();
      if (cleanTitle.isEmpty || cleanTitle.length > 160) {
        throw ArgumentError('Task title must contain 1 to 160 characters.');
      }
      _validateTags(tags);
      _validateCategory(category);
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
        tags: tags,
        category: category.trim(),
        updatedAt: DateTime.now().toUtc(),
      );
      await _database.transaction((transaction) async {
        await _ensureCategory(transaction, updated.category);
        await transaction.update('tasks', _rowFromTask(updated), where: 'id = ?', whereArgs: [id]);
        await _recordHistory(transaction, updated, 'updated');
      });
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
      await _database.transaction((transaction) async {
        await transaction.update('tasks', _rowFromTask(updated), where: 'id = ?', whereArgs: [id]);
        await _recordHistory(transaction, updated, completed ? 'completed' : 'reopened');
      });
      return updated;
    });
  }

  Future<void> delete(String id) {
    return _serialize(() async {
      await _database.transaction((transaction) async {
        final rows = await transaction.query('tasks', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) throw StateError('Task not found.');
        final task = _taskFromRow(rows.single);
        await _recordHistory(transaction, task, 'deleted');
        await transaction.delete('tasks', where: 'id = ?', whereArgs: [id]);
      });
    });
  }


  Future<List<String>> listCategories() async {
    await _writeQueue;
    final rows = await _database.query('categories', columns: ['name'], orderBy: 'name COLLATE NOCASE ASC');
    return rows.map((row) => row['name'] as String).toList(growable: false);
  }

  Future<void> createCategory(String name) {
    return _serialize(() async {
      _validateCategory(name);
      final existing = await _database.query('categories', where: 'name = ?', whereArgs: [name.trim()], limit: 1);
      if (existing.isNotEmpty) throw ArgumentError('That category already exists.');
      await _database.insert('categories', {
        'name': name.trim(),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<void> renameCategory(String oldName, String newName) {
    return _serialize(() async {
      _validateCategory(newName);
      if (oldName.trim().toLowerCase() == newName.trim().toLowerCase()) {
        throw ArgumentError('Choose a different category name.');
      }
      if (oldName.toLowerCase() == 'general') {
        throw ArgumentError('The General category is reserved and cannot be renamed.');
      }
      await _database.transaction((transaction) async {
        final rows = await transaction.query('categories', where: 'name = ?', whereArgs: [oldName], limit: 1);
        if (rows.isEmpty) throw StateError('Category not found.');
        await transaction.insert('categories', {
          'name': newName.trim(),
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        final affected = await transaction.query('tasks', where: 'category = ?', whereArgs: [oldName]);
        for (final row in affected) {
          final updated = _taskFromRow(row).copyWith(category: newName.trim(), updatedAt: DateTime.now().toUtc());
          await transaction.update('tasks', _rowFromTask(updated), where: 'id = ?', whereArgs: [updated.id]);
          await _recordHistory(transaction, updated, 'updated');
        }
        await transaction.delete('categories', where: 'name = ?', whereArgs: [oldName]);
      });
    });
  }

  Future<void> deleteCategory(String name) {
    return _serialize(() async {
      if (name.toLowerCase() == 'general') {
        throw ArgumentError('The General category cannot be deleted.');
      }
      await _database.transaction((transaction) async {
        final rows = await transaction.query('categories', where: 'name = ?', whereArgs: [name], limit: 1);
        if (rows.isEmpty) throw StateError('Category not found.');
        final affected = await transaction.query('tasks', where: 'category = ?', whereArgs: [name]);
        for (final row in affected) {
          final updated = _taskFromRow(row).copyWith(category: 'General', updatedAt: DateTime.now().toUtc());
          await transaction.update('tasks', _rowFromTask(updated), where: 'id = ?', whereArgs: [updated.id]);
          await _recordHistory(transaction, updated, 'updated');
        }
        await transaction.delete('categories', where: 'name = ?', whereArgs: [name]);
      });
    });
  }

  Future<List<Map<String, Object?>>> getTaskHistory({String? taskId, int limit = 100}) async {
    if (limit < 1 || limit > 500) throw ArgumentError('History limit must be between 1 and 500.');
    await _writeQueue;
    final rows = await _database.query(
      'task_history',
      where: taskId == null ? null : 'task_id = ?',
      whereArgs: taskId == null ? null : [taskId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map((row) => <String, Object?>{
      'id': row['id'],
      'taskId': row['task_id'],
      'action': row['action'],
      'snapshot': jsonDecode(row['snapshot_json'] as String),
      'createdAt': row['created_at'],
    }).toList(growable: false);
  }

  Future<void> _ensureCategory(Transaction transaction, String name) async {
    final rows = await transaction.query('categories', where: 'name = ?', whereArgs: [name], limit: 1);
    if (rows.isEmpty) {
      await transaction.insert('categories', {
        'name': name,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  Future<void> _recordHistory(Transaction transaction, Task task, String action) async {
    await transaction.insert('task_history', {
      'task_id': task.id,
      'action': action,
      'snapshot_json': jsonEncode(task.toJson()),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await transaction.rawDelete(
      'DELETE FROM task_history WHERE id NOT IN (SELECT id FROM task_history ORDER BY id DESC LIMIT 2000)',
    );
  }

  Future<Object?> getDocument(String key) async {
    _validateDocumentKey(key);
    await _writeQueue;
    final rows = await _database.query(
      'app_documents',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return jsonDecode(rows.single['value'] as String);
  }

  Future<Map<String, Object?>> listDocuments({String? prefix}) async {
    await _writeQueue;
    final rows = await _database.query(
      'app_documents',
      where: prefix == null ? null : 'key LIKE ?',
      whereArgs: prefix == null ? null : ['$prefix%'],
      orderBy: 'key ASC',
    );
    return {
      for (final row in rows)
        row['key'] as String: jsonDecode(row['value'] as String),
    };
  }

  Future<void> putDocument(String key, Object value) {
    return _serialize(() async {
      _validateDocumentKey(key);
      if (key.startsWith('app_lock.')) {
        throw ArgumentError('Protected app-lock values cannot be stored in workspace documents.');
      }
      final encoded = jsonEncode(value);
      if (encoded.length > 2 * 1024 * 1024) {
        throw ArgumentError('Saved module data cannot exceed 2 MB per item.');
      }
      await _database.insert(
        'app_documents',
        {
          'key': key,
          'value': encoded,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> rollbackWorkspace() async {
    await _writeQueue;
    final rows = await _database.query('app_meta', columns: ['value'], where: 'key = ?', whereArgs: ['workspace_snapshot'], limit: 1);
    if (rows.isEmpty) throw StateError('No workspace snapshot is available.');
    await importWorkspace(jsonDecode(rows.single['value'] as String));
  }

  Future<void> deleteDocument(String key) {
    return _serialize(() async {
      _validateDocumentKey(key);
      await _database.delete('app_documents', where: 'key = ?', whereArgs: [key]);
    });
  }

  Future<Map<String, Object?>> exportWorkspace() async {
    await _writeQueue;
    final taskRows = await _database.query('tasks', orderBy: 'created_at ASC');
    final documents = await listDocuments();
    documents.removeWhere((key, value) => key.startsWith('app_lock.') || key == 'workspace.rollback');
    final historyRows = await _database.query('task_history', orderBy: 'id ASC');
    return {
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'tasks': taskRows.map((row) => _taskFromRow(row).toJson()).toList(),
      'categories': await listCategories(),
      'history': historyRows.map((row) => {
        'taskId': row['task_id'],
        'action': row['action'],
        'snapshot': jsonDecode(row['snapshot_json'] as String),
        'createdAt': row['created_at'],
      }).toList(),
      'documents': documents,
    };
  }


  Future<Map<String, Object?>> previewWorkspaceImport(Object? value) async {
    if (value is! Map<String, dynamic> || value['schemaVersion'] != 1 ||
        value['tasks'] is! List || value['documents'] is! Map) {
      throw const FormatException('Backup must use TaskBlasterPlus schema version 1.');
    }
    final importedTasks = <Task>[];
    final ids = <String>{};
    for (final item in value['tasks'] as List) {
      if (item is! Map<String, dynamic>) throw const FormatException('Backup contains an invalid task record.');
      final task = Task.fromJson(item);
      if (!ids.add(task.id)) throw const FormatException('Backup contains duplicate task IDs.');
      importedTasks.add(task);
    }
    final importedDocuments = <String, Object?>{};
    for (final entry in (value['documents'] as Map).entries) {
      if (entry.key is! String) throw const FormatException('Backup contains an invalid document key.');
      final key = entry.key as String;
      _validateDocumentKey(key);
      if (key.startsWith('app_lock.')) throw const FormatException('Backups must not contain app-lock credentials.');
      if (key == 'workspace.rollback') throw const FormatException('Backups must not contain internal rollback snapshots.');
      final encoded = jsonEncode(entry.value);
      if (encoded.length > 2 * 1024 * 1024) throw const FormatException('Backup contains a module record larger than 2 MB.');
      importedDocuments[key] = entry.value;
    }
    final importedHistory = _parseHistory(value['history']);
    final importedCategories = <String, String>{'general': 'General'};
    final rawCategories = value['categories'];
    if (rawCategories != null) {
      if (rawCategories is! List || rawCategories.length > 100 || rawCategories.any((item) => item is! String)) {
        throw const FormatException('Backup categories are invalid.');
      }
      for (final item in rawCategories.cast<String>()) {
        _validateCategory(item);
        importedCategories.putIfAbsent(item.trim().toLowerCase(), () => item.trim());
      }
    }
    for (final task in importedTasks) importedCategories.putIfAbsent(task.category.toLowerCase(), () => task.category);
    final currentTasks = await getAll();
    final currentDocuments = await listDocuments();
    final currentCategories = await listCategories();
    final beforeTasks = {for (final task in currentTasks) task.id: task.toJson()};
    final afterTasks = {for (final task in importedTasks) task.id: task.toJson()};
    var changedTasks = 0;
    for (final entry in afterTasks.entries) {
      if (beforeTasks.containsKey(entry.key) && jsonEncode(beforeTasks[entry.key]) != jsonEncode(entry.value)) changedTasks++;
    }
    final addedTasks = afterTasks.keys.where((key) => !beforeTasks.containsKey(key)).length;
    final removedTasks = beforeTasks.keys.where((key) => !afterTasks.containsKey(key)).length;
    final changedDocs = importedDocuments.keys.where((key) => currentDocuments.containsKey(key) && jsonEncode(currentDocuments[key]) != jsonEncode(importedDocuments[key])).length;
    final addedDocs = importedDocuments.keys.where((key) => !currentDocuments.containsKey(key)).length;
    final removedDocs = currentDocuments.keys.where((key) => !importedDocuments.containsKey(key)).length;
    return {
      'tasks': {'current': currentTasks.length, 'incoming': importedTasks.length, 'added': addedTasks, 'changed': changedTasks, 'removed': removedTasks, 'unchanged': importedTasks.length - addedTasks - changedTasks},
      'documents': {'current': currentDocuments.length, 'incoming': importedDocuments.length, 'added': addedDocs, 'changed': changedDocs, 'removed': removedDocs, 'unchanged': importedDocuments.length - addedDocs - changedDocs},
      'history': {'current': (await _database.query('task_history')).length, 'incoming': importedHistory.length},
      'categories': {'current': currentCategories.length, 'incoming': importedCategories.length, 'added': importedCategories.keys.where((key) => !currentCategories.any((name) => name.toLowerCase() == key)).length, 'removed': currentCategories.where((name) => !importedCategories.containsKey(name.toLowerCase())).length},
    };
  }

  Future<void> importWorkspace(Object? value) {
    return _serialize(() async {
      if (value is! Map<String, dynamic> || value['schemaVersion'] != 1 ||
          value['tasks'] is! List || value['documents'] is! Map) {
        throw const FormatException('Backup must use TaskBlasterPlus schema version 1.');
      }
      final importedTasks = <Task>[];
      final ids = <String>{};
      for (final item in value['tasks'] as List) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Backup contains an invalid task record.');
        }
        final task = Task.fromJson(item);
        if (!ids.add(task.id)) throw const FormatException('Backup contains duplicate task IDs.');
        importedTasks.add(task);
      }
      final importedDocuments = <String, String>{};
      for (final entry in (value['documents'] as Map).entries) {
        if (entry.key is! String) throw const FormatException('Backup contains an invalid document key.');
        final key = entry.key as String;
        _validateDocumentKey(key);
        if (key.startsWith('app_lock.')) {
          throw const FormatException('Backups must not contain app-lock credentials.');
        }
        if (key == 'workspace.rollback') {
          throw const FormatException('Backups must not contain internal rollback snapshots.');
        }
        final encoded = jsonEncode(entry.value);
        if (encoded.length > 2 * 1024 * 1024) throw const FormatException('Backup contains a module record larger than 2 MB.');
        importedDocuments[key] = encoded;
      }
      final importedHistory = _parseHistory(value['history']);
      final importedCategories = <String, String>{'general': 'General'};
      final rawCategories = value['categories'];
      if (rawCategories != null) {
        if (rawCategories is! List || rawCategories.length > 100 || rawCategories.any((item) => item is! String)) {
          throw const FormatException('Backup categories are invalid.');
        }
        for (final item in rawCategories.cast<String>()) {
          _validateCategory(item);
          importedCategories.putIfAbsent(item.trim().toLowerCase(), () => item.trim());
        }
      }
      for (final task in importedTasks) importedCategories.putIfAbsent(task.category.toLowerCase(), () => task.category);
      await _database.transaction((transaction) async {
        final currentTasks = await transaction.query('tasks');
        final currentDocuments = await transaction.query('app_documents');
        final snapshot = jsonEncode({
          'schemaVersion': 1,
          'exportedAt': DateTime.now().toUtc().toIso8601String(),
          'tasks': currentTasks.map((row) => _taskFromRow(row).toJson()).toList(),
          'categories': (await transaction.query('categories', columns: ['name'])).map((row) => row['name']).toList(),
          'history': (await transaction.query('task_history', orderBy: 'id ASC')).map((row) => {
            'taskId': row['task_id'],
            'action': row['action'],
            'snapshot': jsonDecode(row['snapshot_json'] as String),
            'createdAt': row['created_at'],
          }).toList(),
          'documents': {
            for (final row in currentDocuments)
              if (!(row['key'] as String).startsWith('app_lock.'))
                row['key'] as String: jsonDecode(row['value'] as String),
          },
        });
        await transaction.insert(
          'app_meta',
          {'key': 'workspace_snapshot', 'value': snapshot},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await transaction.delete('tasks');
        await transaction.delete('app_documents');
        await transaction.delete('categories');
        await transaction.delete('task_history');
        for (final name in importedCategories.values) {
          await transaction.insert('categories', {'name': name, 'created_at': DateTime.now().toUtc().toIso8601String()});
        }
        for (final task in importedTasks) {
          await transaction.insert('tasks', _rowFromTask(task));
        }
        for (final entry in importedHistory) {
          await transaction.insert('task_history', {
            'task_id': entry['taskId'],
            'action': entry['action'],
            'snapshot_json': jsonEncode(entry['snapshot']),
            'created_at': entry['createdAt'],
          });
        }
        for (final entry in importedDocuments.entries) {
          await transaction.insert('app_documents', {
            'key': entry.key,
            'value': entry.value,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      });
    });
  }

  static List<Map<String, Object?>> _parseHistory(Object? value) {
    if (value == null) return [];
    if (value is! List || value.length > 2000) {
      throw const FormatException('Backup task history is invalid.');
    }
    final result = <Map<String, Object?>>[];
    for (final item in value) {
      if (item is! Map<String, dynamic> ||
          item['taskId'] is! String ||
          item['action'] is! String ||
          !['created', 'updated', 'completed', 'reopened', 'deleted'].contains(item['action']) ||
          item['snapshot'] is! Map<String, dynamic> ||
          item['createdAt'] is! String ||
          DateTime.tryParse(item['createdAt'] as String) == null) {
        throw const FormatException('Backup contains an invalid task history record.');
      }
      Task.fromJson(item['snapshot'] as Map<String, dynamic>);
      result.add({
        'taskId': item['taskId'] as String,
        'action': item['action'] as String,
        'snapshot': item['snapshot'],
        'createdAt': item['createdAt'] as String,
      });
    }
    return result;
  }

  static void _validateDocumentKey(String key) {
    if (key.trim().isEmpty || key.length > 120 ||
        !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(key)) {
      throw ArgumentError('Module data key is invalid.');
    }
  }

  static void _validateCategory(String category) {
    if (category.trim().isEmpty || category.trim().length > 40) {
      throw ArgumentError('Category must contain 1 to 40 characters.');
    }
  }

  static void _validateTags(List<String> tags) {
    if (tags.length > 10 || tags.any((tag) => tag.trim().isEmpty || tag.trim().length > 24)) {
      throw ArgumentError('Use up to 10 tags, each 1 to 24 characters.');
    }
  }

  static Map<String, Object?> _rowFromTask(Task task) => {
        'id': task.id,
        'title': task.title,
        'notes': task.notes,
        'priority': task.priority.name,
        'created_at': task.createdAt.toUtc().toIso8601String(),
        'updated_at': task.updatedAt.toUtc().toIso8601String(),
        'due_at': task.dueAt?.toUtc().toIso8601String(),
        'tags_json': jsonEncode(task.tags),
        'category': task.category,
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
        'tags': jsonDecode(row['tags_json'] as String),
        'category': row['category'] ?? 'General',
      });
  Future<void> close() => _database.close();
}
