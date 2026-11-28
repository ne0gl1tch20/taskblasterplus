import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/modules/quiz/quiz_validator.dart';

void main() {
  test('accepts a valid version 1 quiz with supported question types', () {
    final quiz = validateQuiz({
      'schemaVersion': 1,
      'title': 'Science review',
      'questions': [
        {
          'id': 'q1',
          'type': 'single',
          'prompt': 'Which particle has a negative charge?',
          'options': ['Proton', 'Neutron', 'Electron'],
          'answer': 'Electron',
        },
        {
          'id': 'q2',
          'type': 'multiple',
          'prompt': 'Select two states of matter.',
          'options': ['Solid', 'Liquid', 'Blue'],
          'answer': ['Solid', 'Liquid'],
        },
        {
          'id': 'q3',
          'type': 'true_false',
          'prompt': 'Atoms contain a nucleus.',
          'answer': true,
        },
        {
          'id': 'q4',
          'type': 'short_answer',
          'prompt': 'What is the center of an atom called?',
          'acceptedAnswers': ['nucleus'],
        },
      ],
    });

    expect(quiz['title'], 'Science review');
    expect((quiz['questions'] as List), hasLength(4));
  });

  test('rejects unsupported versions and missing questions', () {
    expect(
      () => validateQuiz({'schemaVersion': 2, 'title': 'Bad', 'questions': []}),
      throwsFormatException,
    );
    expect(
      () => validateQuiz({'schemaVersion': 1, 'title': 'Empty', 'questions': []}),
      throwsFormatException,
    );
  });

  test('rejects duplicate IDs and invalid answer references', () {
    expect(
      () => validateQuiz({
        'schemaVersion': 1,
        'title': 'Bad answers',
        'questions': [
          {
            'id': 'same',
            'type': 'single',
            'prompt': 'Pick one',
            'options': ['A', 'B'],
            'answer': 'C',
          },
        ],
      }),
      throwsFormatException,
    );
    expect(
      () => validateQuiz({
        'schemaVersion': 1,
        'title': 'Duplicate IDs',
        'questions': [
          {'id': 'same', 'type': 'true_false', 'prompt': 'First', 'answer': true},
          {'id': 'same', 'type': 'true_false', 'prompt': 'Second', 'answer': false},
        ],
      }),
      throwsFormatException,
    );
  });
}
