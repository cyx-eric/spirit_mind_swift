import '../db/database_helper.dart';
import 'notification_service.dart';

/// Service to manage app badge count based on incomplete reminders
class BadgeService {
  static final BadgeService _instance = BadgeService._internal();
  factory BadgeService() => _instance;
  BadgeService._internal();

  /// Update badge count based on overdue and today's incomplete reminders
  Future<void> updateBadge() async {
    try {
      final count = await DatabaseHelper.instance.getOverdueAndTodayIncompleteCount();
      print('🔴 Badge Service: Updating badge with count: $count');
      await NotificationService().updateBadgeCount(count);
      print('✅ Badge Service: Badge updated successfully');
    } catch (e) {
      print('❌ Badge Service Error: $e');
    }
  }

  /// Clear the app badge
  Future<void> clearBadge() async {
    await NotificationService().clearBadge();
  }
}
