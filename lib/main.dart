import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'screens/home_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/toolbox/reminders/reminder_edit_screen.dart';
import 'screens/diary/diary_folder_list_screen.dart';
import 'screens/toolbox/bookkeeping/bookkeeping_transaction_edit_screen.dart';
import 'db/database_helper.dart';
import 'services/notification_service.dart';
import 'services/badge_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  
  // Initialize notification service
  await NotificationService().initialize();
  await NotificationService().requestPermissions();
  
  // Check encryption status from preferences
  bool isEncrypted = await DatabaseHelper.instance.isDatabaseEncrypted();
  bool autoUnlocked = false;

  if (isEncrypted) {
    // Case 1: Known encrypted. Try auto-unlock if available.
    final securePwd = await DatabaseHelper.instance.getSecurePassword();
    if (securePwd != null) {
      try {
        await DatabaseHelper.instance.setPassword(securePwd);
        // Verify with a lightweight query
        final db = await DatabaseHelper.instance.database;
        await db.rawQuery('SELECT 1');
        autoUnlocked = true;
      } catch (e) {
        // Auto-unlock failed (e.g. password changed externally or corrupted), fall back to login
        await DatabaseHelper.instance.setPassword(null);
      }
    }
  } else {
    // Case 2: Not marked as encrypted. 
    // However, the file might be encrypted (e.g. restored backup, cleared data).
    // We must verify we can actually open it.
    try {
       // Ensure we are using no password
       await DatabaseHelper.instance.setPassword(null);
       final db = await DatabaseHelper.instance.database;
       await db.rawQuery('SELECT 1');
    } catch (e) {
       // Failed to open as plaintext. Assume it's encrypted.
       // "If database cannot be opened... remind user it might be encrypted" -> Go to Login
       isEncrypted = true;
       // autoUnlocked is already false
    }
  }
  
  // Update badge count if database is accessible
  if (!isEncrypted || autoUnlocked) {
    try {
      await BadgeService().updateBadge();
    } catch (e) {
      print('Error initializing badge: $e');
    }
  }
  
  runApp(MyApp(isEncrypted: isEncrypted && !autoUnlocked));
}

class MyApp extends StatefulWidget {
  final bool isEncrypted;
  
  const MyApp({Key? key, required this.isEncrypted}) : super(key: key);

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  static const platform = MethodChannel('com.spirit_mind/quick_actions');
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupQuickActionsHandler();
  }

  void _setupQuickActionsHandler() {
    platform.setMethodCallHandler((call) async {
      if (call.method == 'handleQuickAction') {
        final String action = call.arguments as String;
        _handleQuickAction(action);
      }
    });
  }

  void _handleQuickAction(String action) {
    // Wait for the app to be fully initialized
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigatorKey.currentContext;
      if (context == null) return;

      if (action == 'com.business.app.spiritmind.addReminder') {
        // Navigate to add reminder screen
        showCupertinoModalBottomSheet(
          context: context,
          backgroundColor: Colors.transparent,
          expand: true,
          builder: (context) => const ReminderEditScreen(
            isFromToday: true,
          ),
        );
      } else if (action == 'com.business.app.spiritmind.addNote') {
        // Navigate to diary folder list
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const DiaryFolderListScreen(),
          ),
        );
      } else if (action == 'com.business.app.spiritmind.addTransaction') {
        // Navigate to bookkeeping transaction edit screen
        showCupertinoModalBottomSheet(
          context: context,
          backgroundColor: Colors.transparent,
          expand: true,
          builder: (context) => const BookkeepingTransactionEditScreen(),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // When app comes to foreground from background, update badge
    if (state == AppLifecycleState.resumed) {
      print('📱 App resumed from background, updating badge...');
      _updateBadgeOnResume();
    }
  }

  Future<void> _updateBadgeOnResume() async {
    // Only update badge if database is accessible (not encrypted or already unlocked)
    if (!widget.isEncrypted) {
      try {
        await BadgeService().updateBadge();
      } catch (e) {
        print('Error updating badge on resume: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Color Palette Definition
    // Primary (Deep Sky Blue) - Matches reference image icon more accurately
    const primary300 = Color(0xFF29B6F6); 
    
    // Secondary (Light Blue) - Complementary
    const secondary500 = Color(0xFF81D4FA);

    // Neutral (Grays)
    const neutral50 = Color(0xFF000000); // Pure Black Background
    const neutral100 = Color(0xFF1C1C1E); // Dark Gray Card Surface
    const neutral200 = Color(0xFF2C2C2E); // Dialog/Elevated Surface
    const neutral500 = Color(0xFF8E8E93); // Unselected items (iOS Grey)
    const neutral900 = Color(0xFFFFFFFF); // Primary Text (Pure White)

    // Semantic
    const errorColor = Color(0xFFF87171);

    return MaterialApp(
      navigatorKey: navigatorKey,
      title: '认知日记',
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en', 'US'),
        Locale('zh', 'CN'),
      ],
      themeMode: ThemeMode.dark,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: neutral50,
        primaryColor: primary300,
        colorScheme: const ColorScheme.dark(
          primary: primary300,
          secondary: secondary500,
          surface: neutral100,
          onSurface: neutral900,
          background: neutral50,
          onBackground: neutral900,
          error: errorColor,
          onPrimary: neutral50, // Dark text on vibrant primary for better contrast
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: neutral50,
          elevation: 0,
          scrolledUnderElevation: 0, // Prevent color change on scroll
          surfaceTintColor: Colors.transparent, // Remove surface tint
          centerTitle: true,
          titleTextStyle: TextStyle(
            color: neutral900,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: neutral900),
        ),
        cardTheme: const CardThemeData(
           color: neutral100,
           elevation: 0,
           margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
           shape: RoundedRectangleBorder(
             borderRadius: BorderRadius.all(Radius.circular(12)),
           ),
         ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: neutral50, // Pure Black background
          selectedItemColor: primary300,
          unselectedItemColor: neutral500,
          type: BottomNavigationBarType.fixed,
          elevation: 0, // Flat design to match reference
          showUnselectedLabels: true,
        ),
        navigationRailTheme: const NavigationRailThemeData(
          backgroundColor: neutral50,
          selectedIconTheme: IconThemeData(color: primary300),
          unselectedIconTheme: IconThemeData(color: neutral500),
          selectedLabelTextStyle: TextStyle(color: primary300),
          unselectedLabelTextStyle: TextStyle(color: neutral500),
          useIndicator: false,
        ),
        tabBarTheme: const TabBarThemeData(
          labelColor: primary300,
          unselectedLabelColor: neutral500,
          indicatorColor: primary300,
          dividerColor: Colors.transparent, // Remove divider line
          indicatorSize: TabBarIndicatorSize.label,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: primary300,
          foregroundColor: neutral50,
        ),
        dialogTheme: const DialogThemeData(
           backgroundColor: neutral200,
           titleTextStyle: TextStyle(color: neutral900, fontSize: 20, fontWeight: FontWeight.bold),
           contentTextStyle: TextStyle(color: neutral900, fontSize: 16),
         ),
        dividerColor: neutral200,
        inputDecorationTheme: const InputDecorationTheme(
          hintStyle: TextStyle(color: neutral500),
          border: InputBorder.none,
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: neutral900, // White cursor
          selectionColor: const Color(0xFF1E3A55).withOpacity(0.5), // Deep Navy Blue with opacity
          selectionHandleColor: const Color(0xFF1E3A55),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: primary300,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: primary300,
            foregroundColor: neutral50,
          ),
        ),
      ),
      home: widget.isEncrypted ? const LoginScreen() : const HomeScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
