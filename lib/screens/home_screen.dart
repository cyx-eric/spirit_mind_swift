import 'package:flutter/material.dart';
import 'settings_screen.dart';
import 'cognitive_diary_list_screen.dart';
import 'behavior_analysis_list_screen.dart';
import 'habit_list_screen.dart';
import 'personnel/person_list_screen.dart';
import 'toolbox_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 2; // Default to 'Toolbox' (index 2 - middle position)
  Key _refreshKey = UniqueKey();
  final GlobalKey<PersonListScreenState> _personListKey = GlobalKey<PersonListScreenState>();

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  void _onDatabaseRestored() {
    setState(() {
      _refreshKey = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 640) {
          return _buildMobileLayout();
        } else {
          return _buildDesktopLayout();
        }
      },
    );
  }

  Widget _buildMobileLayout() {
    return Scaffold(
      appBar: _buildAppBar(),
      body: _buildBody(),
      bottomNavigationBar: BottomNavigationBar(
        items: _navItems,
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
      ),
    );
  }

  Widget _buildDesktopLayout() {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: _onItemTapped,
            labelType: NavigationRailLabelType.all,
            destinations: _navItems.map((item) {
              return NavigationRailDestination(
                icon: item.icon,
                selectedIcon: item.activeIcon,
                label: Text(item.label!),
              );
            }).toList(),
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24.0),
              child: CircleAvatar(
                backgroundColor: Theme.of(context).primaryColor,
                radius: 20,
                child: const Icon(Icons.psychology, color: Colors.white),
              ),
            ),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: Scaffold(
              appBar: _buildAppBar(),
              body: _buildBody(),
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text(_selectedIndex == 0 ? '认知日记' : 
                 (_selectedIndex == 1 ? '行为分析' : 
                 (_selectedIndex == 2 ? '工具箱' : 
                 (_selectedIndex == 3 ? '习惯养成' : '人员档案')))),
      centerTitle: true,
      actions: [
        if (_selectedIndex == 4) // Show search button only on Person List screen
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {
              _personListKey.currentState?.toggleSearch();
            },
          ),
        IconButton(
          icon: const Icon(Icons.settings),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => SettingsScreen(
                  onDatabaseRestored: _onDatabaseRestored,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildBody() {
    return IndexedStack(
      key: _refreshKey,
      index: _selectedIndex,
      children: [
        const CognitiveDiaryListScreen(),
        const BehaviorAnalysisListScreen(),
        const ToolboxScreen(),
        const HabitListScreen(),
        PersonListScreen(key: _personListKey),
      ],
    );
  }

  static const List<BottomNavigationBarItem> _navItems = [
    BottomNavigationBarItem(
      icon: Icon(Icons.auto_stories_outlined),
      activeIcon: Icon(Icons.auto_stories),
      label: '认知',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.layers_outlined),
      activeIcon: Icon(Icons.layers),
      label: '行为',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.science_outlined),
      activeIcon: Icon(Icons.science),
      label: '工具箱',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.check_circle_outline),
      activeIcon: Icon(Icons.check_circle),
      label: '习惯',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.perm_identity_outlined),
      activeIcon: Icon(Icons.perm_identity),
      label: '人员',
    ),
  ];
}
