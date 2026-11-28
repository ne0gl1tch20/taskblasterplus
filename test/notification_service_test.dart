import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/services/notification_service.dart';

void main() {
  test('calculates weekday alarm occurrences in local calendar time', () {
    final now = DateTime(2026, 11, 27, 8);
    final result = AppNotificationService.calculateOccurrences(
      now: now,
      time: '09:15',
      repeat: 'weekdays',
      days: 7,
    );
    expect(result.map((date) => date.weekday).toList(), [5, 1, 2, 3, 4]);
    expect(result.first, DateTime(2026, 11, 27, 9, 15));
  });

  test('calculates daily alarms and next one-time alarm', () {
    final now = DateTime(2026, 11, 28, 20);
    final daily = AppNotificationService.calculateOccurrences(
      now: now,
      time: '07:30',
      repeat: 'daily',
      days: 3,
    );
    expect(daily, [
      DateTime(2026, 11, 29, 7, 30),
      DateTime(2026, 11, 30, 7, 30),
      DateTime(2026, 12, 1, 7, 30),
    ]);
    final once = AppNotificationService.calculateOccurrences(
      now: now,
      time: '07:30',
      repeat: 'once',
    );
    expect(once.single, DateTime(2026, 11, 29, 7, 30));
  });

  test('rejects invalid time and repeat values', () {
    expect(
      () => AppNotificationService.calculateOccurrences(
        now: DateTime(2026),
        time: '25:99',
        repeat: 'daily',
      ),
      throwsFormatException,
    );
    expect(
      () => AppNotificationService.calculateOccurrences(
        now: DateTime(2026),
        time: '12:00',
        repeat: 'monthly',
      ),
      throwsFormatException,
    );
  });
}
