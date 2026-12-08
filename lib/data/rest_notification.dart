import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'test_env.dart';

const _restNotificationId = 1001;

final FlutterLocalNotificationsPlugin _plugin =
    FlutterLocalNotificationsPlugin();
bool _initialized = false;

Future<void> _ensureInit() async {
  if (_initialized) return;
  tzdata.initializeTimeZones();
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await _plugin.initialize(settings: settings);
  final android = _plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await android?.requestNotificationsPermission();
  await android?.requestExactAlarmsPermission();
  _initialized = true;
}

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'rest_timer',
    'Таймер отдыха',
    channelDescription: 'Уведомление об окончании отдыха между подходами',
    importance: Importance.high,
    priority: Priority.high,
  ),
  iOS: DarwinNotificationDetails(),
);

/// Планирует уведомление «Отдых окончен» на момент [when].
/// Работает в фоне и при выключенном экране (AlarmManager на Android).
Future<void> scheduleRestEnd(DateTime when) async {
  if (isFlutterTest) return;
  try {
    await _ensureInit();
    await _plugin.cancel(id: _restNotificationId);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: _restNotificationId,
        title: 'Отдых окончен',
        body: 'Пора выполнять следующий подход',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } on PlatformException {
      // нет права на точные будильники — неточный, но работающий в doze
      await _plugin.zonedSchedule(
        id: _restNotificationId,
        title: 'Отдых окончен',
        body: 'Пора выполнять следующий подход',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  } catch (e) {
    debugPrint('rest notification schedule: $e');
  }
}

Future<void> cancelRestEnd() async {
  if (isFlutterTest) return;
  try {
    await _ensureInit();
    await _plugin.cancel(id: _restNotificationId);
  } catch (e) {
    debugPrint('rest notification cancel: $e');
  }
}

const _planDetails = NotificationDetails(
  android: AndroidNotificationDetails(
    'workout_plan',
    'План тренировок',
    channelDescription: 'Напоминания о запланированных тренировках',
    importance: Importance.high,
    priority: Priority.high,
  ),
  iOS: DarwinNotificationDetails(),
);

/// Напоминание о запланированной тренировке в назначенные дату и время.
Future<void> schedulePlanNotification(
    int planId, DateTime when, String title, String body) async {
  if (isFlutterTest) return;
  try {
    await _ensureInit();
    final id = 2000 + planId;
    await _plugin.cancel(id: id);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: _planDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } on PlatformException {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: _planDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  } catch (e) {
    debugPrint('plan notification schedule: $e');
  }
}

Future<void> cancelPlanNotification(int planId) async {
  if (isFlutterTest) return;
  try {
    await _ensureInit();
    await _plugin.cancel(id: 2000 + planId);
  } catch (e) {
    debugPrint('plan notification cancel: $e');
  }
}
