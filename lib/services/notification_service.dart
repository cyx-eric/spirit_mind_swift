import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../models/reminder.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// Initialize the notification service
  Future<void> initialize() async {
    if (_initialized) return;

    // Initialize timezone database
    tz.initializeTimeZones();
    // Set local timezone (you might want to detect this dynamically)
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));

    // Android initialization settings
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS initialization settings
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    // macOS initialization settings
    const macOSSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
      macOS: macOSSettings,
    );

    await _notificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    _initialized = true;
  }

  /// Request notification permissions (especially important for iOS 10+)
  Future<bool> requestPermissions() async {
    if (!_initialized) await initialize();

    // For iOS
    final iosPermissions = await _notificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );

    // For macOS
    final macOSPermissions = await _notificationsPlugin
        .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );

    return iosPermissions ?? macOSPermissions ?? true;
  }

  /// Schedule a notification for a reminder
  Future<void> scheduleReminderNotification(Reminder reminder) async {
    if (!_initialized) await initialize();
    if (reminder.dueDate == null) return;

    final dueDateTime = DateTime.parse(reminder.dueDate!);
    final notifyBeforeMinutes = reminder.notifyBeforeMinutes ?? 0;
    final notificationTime = dueDateTime.subtract(Duration(minutes: notifyBeforeMinutes));

    // Don't schedule notifications for past dates
    if (notificationTime.isBefore(DateTime.now())) return;

    final tzNotificationTime = tz.TZDateTime.from(notificationTime, tz.local);

    // Android notification details with sound and vibration
    final androidDetails = AndroidNotificationDetails(
      'reminder_channel',
      '提醒事项',
      channelDescription: '提醒事项通知',
      importance: Importance.high,
      priority: Priority.high,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
      playSound: true,
      sound: const RawResourceAndroidNotificationSound('notification'),
      styleInformation: const DefaultStyleInformation(true, true),
    );

    // iOS/macOS notification details with sound
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'default',
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      macOS: iosDetails,
    );

    // 修复：不使用 matchDateTimeComponents，让通知在精确的日期和时间触发
    await _notificationsPlugin.zonedSchedule(
      reminder.id ?? 0, // Use reminder ID as notification ID
      '提醒事项',
      reminder.title,
      tzNotificationTime,
      notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  /// Cancel a specific notification
  Future<void> cancelNotification(int reminderId) async {
    if (!_initialized) await initialize();
    await _notificationsPlugin.cancel(reminderId);
  }

  /// Cancel all notifications
  Future<void> cancelAllNotifications() async {
    if (!_initialized) await initialize();
    await _notificationsPlugin.cancelAll();
  }

  /// Update notification for a reminder
  Future<void> updateReminderNotification(Reminder reminder) async {
    // Cancel existing notification
    if (reminder.id != null) {
      await cancelNotification(reminder.id!);
    }
    // Schedule new notification if reminder is not completed
    if (!reminder.isCompleted) {
      await scheduleReminderNotification(reminder);
    }
  }

  /// Show immediate notification (for testing or instant alerts)
  Future<void> showImmediateNotification(
    String title,
    String body, {
    int id = 0,
  }) async {
    if (!_initialized) await initialize();

    final androidDetails = AndroidNotificationDetails(
      'instant_channel',
      '即时通知',
      channelDescription: '即时通知',
      importance: Importance.high,
      priority: Priority.high,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
      playSound: true,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'default',
    );

    final notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      macOS: iosDetails,
    );

    await _notificationsPlugin.show(
      id,
      title,
      body,
      notificationDetails,
    );
  }

  /// Handle notification tap
  void _onNotificationTapped(NotificationResponse response) {
    // Handle what happens when user taps on notification
    // You can navigate to specific screen or perform actions here
    print('Notification tapped: ${response.payload}');
  }

  /// Get pending notifications count
  Future<int> getPendingNotificationsCount() async {
    if (!_initialized) await initialize();
    final pendingNotifications =
        await _notificationsPlugin.pendingNotificationRequests();
    return pendingNotifications.length;
  }

  /// Get all pending notifications
  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    if (!_initialized) await initialize();
    return await _notificationsPlugin.pendingNotificationRequests();
  }

  /// Reschedule all active reminders (useful after app restart or device reboot)
  Future<void> rescheduleAllReminders(List<Reminder> reminders) async {
    if (!_initialized) await initialize();
    
    for (final reminder in reminders) {
      // Only schedule for incomplete reminders with due dates
      if (!reminder.isCompleted && reminder.dueDate != null) {
        await scheduleReminderNotification(reminder);
      }
    }
  }

  /// Update app badge count with overdue/today incomplete reminders
  Future<void> updateBadgeCount(int count) async {
    if (!_initialized) await initialize();

    try {
      if (Platform.isIOS || Platform.isMacOS) {
        // For iOS/macOS, use platform channel to set badge directly
        const platform = MethodChannel('com.spirit_mind/badge');
        await platform.invokeMethod('setBadgeCount', {'count': count});
      }
    } catch (e) {
      print('Error updating badge count: $e');
      // Fallback: Try using notification badge (less reliable)
      try {
        if (count > 0) {
          final iosDetails = DarwinNotificationDetails(
            presentAlert: false,
            presentBadge: true,
            presentSound: false,
            badgeNumber: count,
          );
          
          final notificationDetails = NotificationDetails(
            iOS: iosDetails,
            macOS: iosDetails,
          );
          
          await _notificationsPlugin.show(
            999999,
            '',
            '',
            notificationDetails,
          );
        } else {
          await _notificationsPlugin.cancel(999999);
        }
      } catch (fallbackError) {
        print('Fallback badge update also failed: $fallbackError');
      }
    }
  }

  /// Clear app badge
  Future<void> clearBadge() async {
    try {
      if (Platform.isIOS || Platform.isMacOS) {
        const platform = MethodChannel('com.spirit_mind/badge');
        await platform.invokeMethod('setBadgeCount', {'count': 0});
      }
    } catch (e) {
      print('Error clearing badge: $e');
      try {
        await _notificationsPlugin.cancel(999999);
      } catch (_) {}
    }
  }
}
