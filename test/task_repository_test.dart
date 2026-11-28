import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/modules/tasks/task.dart';
import 'package:taskblasterplus/modules/tasks/task_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory directory;
  late TaskRepository repository;
  late String databasePath;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('taskblasterplus-test-');
    databasePath = '${directory.path}/tasks.db';
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
    );
  });

  tearDown(() async {
    await repository.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('creates tasks and restores them from SQLite', () async {
    final created = await repository.create(title: '  Finish reviewer  ', notes: 'AP');
    await repository.close();
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
    );
    final restored = await repository.getAll();

    expect(created.title, 'Finish reviewer');
    expect(restored, hasLength(1));
    expect(restored.single.id, created.id);
    expect(restored.single.notes, 'AP');
  });

  test('keeps every task when creates arrive concurrently', () async {
    await Future.wait(
      List.generate(32, (index) => repository.create(title: 'Concurrent $index')),
    );

    final saved = await repository.getAll();
    expect(saved, hasLength(32));
    expect(saved.map((task) => task.id).toSet(), hasLength(32));
  });

  test('rejects blank titles', () async {
    await expectLater(repository.create(title: '  '), throwsArgumentError);
  });

  test('updates without duplicating and can complete/reopen', () async {
    final created = await repository.create(title: 'Original');
    final edited = await repository.update(
      id: created.id,
      title: 'Updated',
      notes: '',
      priority: TaskPriority.high,
    );
    expect((await repository.getAll()), hasLength(1));
    expect(edited.title, 'Updated');
    expect(edited.priority, TaskPriority.high);

    await repository.setCompleted(created.id, true);
    expect((await repository.getAll()).single.isCompleted, isTrue);
    await repository.setCompleted(created.id, false);
    expect((await repository.getAll()).single.isCompleted, isFalse);
  });

  test('deletes a task', () async {
    final task = await repository.create(title: 'Delete me');
    await repository.delete(task.id);
    expect(await repository.getAll(), isEmpty);
  });


  test('persists validated task tags', () async {
    final task = await repository.create(title: 'Review', tags: ['School', 'AP']);
    await repository.close();
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
    );
    expect((await repository.getAll()).single.tags, ['School', 'AP']);
    await expectLater(
      repository.create(title: 'Bad tags', tags: List.filled(11, 'tag')),
      throwsArgumentError,
    );
    expect(task.tags, ['School', 'AP']);
  });

  test('stores module documents and safely snapshots before restore', () async {
    final task = await repository.create(title: 'Original');
    await repository.putDocument('settings.theme', 'dark');
    final backup = await repository.exportWorkspace();

    await repository.update(
      id: task.id,
      title: 'Changed after backup',
      notes: '',
      priority: TaskPriority.normal,
    );
    await repository.putDocument('settings.theme', 'light');
    await repository.importWorkspace(backup);

    expect((await repository.getAll()).single.title, 'Original');
    expect(await repository.getDocument('settings.theme'), 'dark');

    await repository.rollbackWorkspace();
    expect((await repository.getAll()).single.title, 'Changed after backup');
    expect(await repository.getDocument('settings.theme'), 'light');
  });

  test('rejects invalid backup without replacing current data', () async {
    await repository.create(title: 'Keep me');
    await expectLater(
      repository.importWorkspace({'schemaVersion': 999, 'tasks': [], 'documents': {}}),
      throwsFormatException,
    );
    expect((await repository.getAll()).single.title, 'Keep me');
  });

  test('imports the previous JSON save into SQLite', () async {
    final timestamp = DateTime.utc(2026, 11, 28).toIso8601String();
    final legacyFile = File('${directory.path}/tasks-v1.json');
    await legacyFile.writeAsString(jsonEncode({
      'schemaVersion': 1,
      'tasks': [
        {
          'id': 'legacy-task-1',
          'title': 'Migrated task',
          'notes': 'Preserve existing work',
          'priority': 'high',
          'createdAt': timestamp,
          'updatedAt': timestamp,
          'dueAt': null,
          'isCompleted': false,
        }
      ],
    }));

    await repository.close();
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
      legacyFile: legacyFile,
    );

    final tasks = await repository.getAll();
    expect(tasks, hasLength(1));
    expect(tasks.single.id, 'legacy-task-1');
    expect(tasks.single.title, 'Migrated task');
    expect(await legacyFile.exists(), isTrue);

    await repository.delete('legacy-task-1');
    await repository.close();
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
      legacyFile: legacyFile,
    );
    expect(await repository.getAll(), isEmpty);
  });

  test('rejects corrupted legacy JSON without deleting the source file', () async {
    final legacyFile = File('${directory.path}/tasks-v1.json');
    await legacyFile.writeAsString('not json');
    await repository.close();
    repository = await TaskRepository.openAt(
      factory: databaseFactoryFfi,
      path: databasePath,
    );

    await expectLater(
      TaskRepository.openAt(
        factory: databaseFactoryFfi,
        path: '${directory.path}/broken.db',
        legacyFile: legacyFile,
      ),
      throwsFormatException,
    );
    expect(await legacyFile.readAsString(), 'not json');
  });
}
