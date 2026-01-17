import 'package:flutter/material.dart';
import 'diary/diary_folder_list_screen.dart';
import 'mood_calming_screen.dart';
import 'toolbox/reminders/reminders_home_screen.dart';
import 'toolbox/bookkeeping/bookkeeping_home_screen.dart';

class ToolboxScreen extends StatelessWidget {
  const ToolboxScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> tools = [
      {
        'title': '备忘录',
        'icon': Icons.article,
        'color': Theme.of(context).colorScheme.primary,
        'route': const DiaryFolderListScreen(),
      },
      {
        'title': '心情平复',
        'icon': Icons.water_drop,
        'color': Theme.of(context).colorScheme.secondary,
        'route': const MoodCalmingScreen(),
      },
      {
        'title': '提醒事项',
        'icon': Icons.checklist_rtl,
        'color': Theme.of(context).colorScheme.primary,
        'route': const RemindersHomeScreen(),
      },
      {
        'title': '记账',
        'icon': Icons.account_balance_wallet,
        'color': Theme.of(context).colorScheme.tertiary,
        'route': const BookkeepingHomeScreen(),
      },
    ];

    return GridView.builder(
      padding: const EdgeInsets.all(16.0),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 1.5,
      ),
      itemCount: tools.length,
      itemBuilder: (context, index) {
        final tool = tools[index];
        return Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => tool['route'] as Widget,
                  ),
                );
              },
              borderRadius: BorderRadius.circular(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    tool['icon'] as IconData,
                    size: 48,
                    color: tool['color'] as Color,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tool['title'] as String,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
    );
  }
}
