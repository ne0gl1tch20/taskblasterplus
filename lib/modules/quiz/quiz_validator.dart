Map<String, dynamic> validateQuiz(Map<String, dynamic> input) {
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

