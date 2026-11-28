import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/modules/tasks/task.dart';
import 'package:taskblasterplus/modules/tasks/task_repository.dart';

void main() {
  late Directory directory;
  late TaskRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('taskblasterplus-test-');
    repository = TaskRepository(File('${directory.path}/tasks.json'));
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('creates tasks and restores them from disk', () async {
    final created = await repository.create(title: '  Finish reviewer  ', notes: 'AP');
    final restored = await TaskRepository(File('${directory.path}/tasks.json')).getAll();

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

  test('rejects corrupted save files instead of overwriting them', () async {
    await File('${directory.path}/tasks.json').writeAsString('not json');
    await expectLater(repository.getAll(), throwsFormatException);
  });
}
