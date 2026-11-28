import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class AppNotificationService {
  AppNotificationService._();

  static final AppNotificationService instance = AppNotificationService._();
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    final windowsFamilyName = Platform.isWindows ? _windowsPackageFamilyName() : null;
    if (Platform.isWindows && windowsFamilyName == null) {
      _initialized = true;
      return;
    }
    tzdata.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    final settings = InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      windows: windowsFamilyName == null
          ? null
          : WindowsInitializationSettings(
              appName: 'TaskBlasterPlus',
              appUserModelId: '$windowsFamilyName!App',
              guid: '8d5f3b2a-6f18-4e91-9b37-2c85bdbd9f41',
            ),
    );
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (_) {},
    );
    _initialized = true;
  }

  Future<Map<String, Object?>> requestPermissions() async {
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      throw StateError('Install the signed Windows MSIX package to enable scheduled notifications. The ZIP debug build has no package identity.');
    }
    await initialize();
    var notificationsAllowed = true;
    var exactAllowed = false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      throw StateError('Install the signed Windows MSIX package to enable scheduled notifications. The ZIP debug build has no package identity.');
    }
    if (android != null) {
      notificationsAllowed = await android.requestNotificationsPermission() ?? false;
      exactAllowed = await android.canScheduleExactNotifications() ?? false;
      if (!exactAllowed) {
        exactAllowed = await android.requestExactAlarmsPermission() ?? false;
      }
    }
    return {
      'notificationsAllowed': notificationsAllowed,
      'exactAlarmsAllowed': exactAllowed,
      'platform': defaultTargetPlatform.name,
    };
  }

  Future<Map<String, Object?>> status() async {
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      return {
        'notificationsAllowed': false,
        'windowsPackaged': false,
        'exactAlarmsAllowed': null,
        'platform': defaultTargetPlatform.name,
      };
    }
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) {
      final packaged = defaultTargetPlatform == TargetPlatform.windows && _hasWindowsPackageIdentity();
      return {
        'notificationsAllowed': packaged,
        'windowsPackaged': packaged,
        'exactAlarmsAllowed': null,
        'platform': defaultTargetPlatform.name,
      };
    }
    return {
      'notificationsAllowed': await android.areNotificationsEnabled() ?? false,
      'exactAlarmsAllowed': await android.canScheduleExactNotifications() ?? false,
      'platform': defaultTargetPlatform.name,
    };
  }

  Future<void> scheduleAlarms(List<Map<String, dynamic>> alarms, {bool requestPermission = false}) async {
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      throw StateError('Install the signed Windows MSIX package to enable scheduled notifications. The ZIP debug build has no package identity.');
    }
    await initialize();
    var notificationsAllowed = true;
    var exactAllowed = false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      throw StateError('Install the signed Windows MSIX package to enable scheduled notifications. The ZIP debug build has no package identity.');
    }
    if (android != null) {
      if (requestPermission) {
        final permission = await this.requestPermissions();
        notificationsAllowed = permission['notificationsAllowed'] == true;
        exactAllowed = permission['exactAlarmsAllowed'] == true;
      } else {
        notificationsAllowed = await android.areNotificationsEnabled() ?? false;
        exactAllowed = await android.canScheduleExactNotifications() ?? false;
      }
    }
    if (!notificationsAllowed) {
      throw StateError('Notification permission is disabled. Enable notifications in system settings.');
    }
    for (final alarm in alarms) {
      await _scheduleAlarmOccurrences(alarm, exactAllowed: exactAllowed);
    }
  }

  Future<void> cancelAlarm(String alarmId) async {
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) return;
    await initialize();
    for (var offset = 0; offset < 15; offset++) {
      final date = DateTime.now().add(Duration(days: offset));
      await _plugin.cancel(id: idFor('$alarmId:${_dateKey(date)}'));
    }
    await _plugin.cancel(id: idFor('$alarmId:once'));
  }

  Future<void> scheduleTimer({
    required String id,
    required DateTime at,
    required String title,
    required String body,
  }) async {
    await initialize();
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) {
      throw StateError('Install the signed Windows MSIX package to enable scheduled timer notifications.');
    }
    await _plugin.cancel(id: idFor('timer:$id'));
    if (!at.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: idFor('timer:$id'),
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'taskblasterplus_timers',
          'Timers',
          channelDescription: 'Focus and countdown timer alerts',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
        ),
        windows: WindowsNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'timer:$id',
    );
  }

  Future<void> cancelTimer(String id) async {
    if (defaultTargetPlatform == TargetPlatform.windows && !_hasWindowsPackageIdentity()) return;
    await initialize();
    await _plugin.cancel(id: idFor('timer:$id'));
  }

  Future<void> _scheduleAlarmOccurrences(
    Map<String, dynamic> alarm, {
    required bool exactAllowed,
  }) async {
    final id = alarm['id'];
    final time = alarm['time'];
    final repeat = alarm['repeat'];
    final enabled = alarm['enabled'] == true;
    if (id is! String || id.isEmpty || time is! String || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
      throw const FormatException('Alarm data is invalid.');
    }
    await cancelAlarm(id);
    if (!enabled) return;
    if (!['once', 'daily', 'weekdays'].contains(repeat)) {
      throw const FormatException('Alarm repeat mode is invalid.');
    }

    final parts = time.split(':').map(int.parse).toList();
    final now = DateTime.now();
    final occurrences = <DateTime>[];
    if (repeat == 'once') {
      final savedFireAt = alarm['fireAt'];
      var next = savedFireAt is String ? DateTime.tryParse(savedFireAt) : null;
      next ??= DateTime(now.year, now.month, now.day, parts[0], parts[1]);
      if (savedFireAt == null && !next.isAfter(now)) next = next.add(const Duration(days: 1));
      if (next.isAfter(now)) occurrences.add(next);
    } else {
      for (var dayOffset = 0; dayOffset < 14; dayOffset++) {
        final date = DateTime(now.year, now.month, now.day).add(Duration(days: dayOffset));
        if (repeat == 'weekdays' && (date.weekday == DateTime.saturday || date.weekday == DateTime.sunday)) continue;
        final occurrence = DateTime(date.year, date.month, date.day, parts[0], parts[1]);
        if (occurrence.isAfter(now)) occurrences.add(occurrence);
      }
    }

    for (final date in occurrences) {
      final key = repeat == 'once' ? '$id:once' : '$id:${_dateKey(date)}';
      final notificationId = idFor(key);
      await _plugin.cancel(id: notificationId);
      await _plugin.zonedSchedule(
        id: notificationId,
        title: (alarm['label'] as String?)?.trim().isNotEmpty == true ? alarm['label'] as String : 'TaskBlasterPlus alarm',
        body: 'Scheduled for ${_timeLabel(date)}',
        scheduledDate: tz.TZDateTime.from(date, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'taskblasterplus_alarms',
            'Alarms',
            channelDescription: 'Scheduled alarm reminders',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
          ),
          windows: WindowsNotificationDetails(),
        ),
        androidScheduleMode: exactAllowed ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'alarm:$id',
      );
    }
  }


  static bool _hasWindowsPackageIdentity() => _windowsPackageFamilyName() != null;

  static String? _windowsPackageFamilyName() {
    if (!Platform.isWindows) return null;
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      final getPackageFamilyName = kernel32.lookupFunction<
          _GetCurrentPackageFamilyNameNative,
          _GetCurrentPackageFamilyNameDart>('GetCurrentPackageFamilyName');
      final length = calloc<ffi.Uint32>();
      try {
        length.value = 0;
        final firstResult = getPackageFamilyName(
          length,
          ffi.Pointer<ffi.Uint16>.fromAddress(0),
        );
        if (firstResult == 15700 || firstResult != 122 || length.value == 0) {
          return null;
        }
        final buffer = calloc<ffi.Uint16>(length.value);
        try {
          if (getPackageFamilyName(length, buffer) != 0) return null;
          final units = <int>[];
          for (var index = 0; index < length.value && buffer[index] != 0; index++) {
            units.add(buffer[index]);
          }
          return String.fromCharCodes(units);
        } finally {
          calloc.free(buffer);
        }
      } finally {
        calloc.free(length);
      }
    } catch (_) {
      return null;
    }
  }

  static List<DateTime> calculateOccurrences({
    required DateTime now,
    required String time,
    required String repeat,
    int days = 14,
  }) {
    if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
      throw const FormatException('Time must use HH:MM.');
    }
    if (!['once', 'daily', 'weekdays'].contains(repeat)) {
      throw const FormatException('Repeat mode is invalid.');
    }
    final parts = time.split(':').map(int.parse).toList();
    if (repeat == 'once') {
      var next = DateTime(now.year, now.month, now.day, parts[0], parts[1]);
      if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
      return [next];
    }
    return [
      for (var offset = 0; offset < days; offset++)
        if (repeat != 'weekdays' ||
            DateTime(now.year, now.month, now.day).add(Duration(days: offset)).weekday < DateTime.saturday)
          DateTime(
            now.year,
            now.month,
            now.day + offset,
            parts[0],
            parts[1],
          )
    ].where((date) => date.isAfter(now)).toList(growable: false);
  }

  static int idFor(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return max(1, hash);
  }

  static String _dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
  static String _timeLabel(DateTime date) => '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

typedef _GetCurrentPackageFamilyNameNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint32>,
  ffi.Pointer<ffi.Uint16>,
);
typedef _GetCurrentPackageFamilyNameDart = int Function(
  ffi.Pointer<ffi.Uint32>,
  ffi.Pointer<ffi.Uint16>,
);
