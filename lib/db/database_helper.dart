import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/abcde_record.dart';
import '../models/behavior_analysis_record.dart';
import '../models/habit_record.dart';
import '../models/person_profile.dart';
  import '../models/diary_folder.dart';
  import '../models/diary_note.dart';
  import '../models/reminder_list.dart';
  import '../models/reminder.dart';
import '../models/bookkeeping/bk_account.dart';
import '../models/bookkeeping/bk_balance_sheet.dart';
import '../models/bookkeeping/bk_category.dart';
import '../models/bookkeeping/bk_transaction.dart';
  import '../services/icloud_service.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static const String _dbName = 'abcde_records.db';
  static Database? _bookkeepingDatabase;
  static const String _bkDbName = 'bookkeeping.db';
  String? _password;

  static const String _isEncryptedKey = 'is_database_encrypted';
  static const String _secureStorageKey = 'db_password_auto_unlock';
  
  // Use a secure storage instance with default options
  final _secureStorage = const FlutterSecureStorage();

  DatabaseHelper._init();

  /// Check if the database is marked as encrypted in preferences
  Future<bool> isDatabaseEncrypted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_isEncryptedKey) ?? false;
  }
  
  /// Check if auto-unlock is enabled and password is saved securely
  Future<bool> isAutoUnlockEnabled() async {
    final password = await _secureStorage.read(key: _secureStorageKey);
    return password != null;
  }
  
  /// Enable/Disable auto-unlock
  Future<void> setAutoUnlock(bool enabled) async {
    if (enabled && _password != null) {
      await _secureStorage.write(key: _secureStorageKey, value: _password);
    } else {
      await _secureStorage.delete(key: _secureStorageKey);
    }
  }
  
  /// Try to retrieve the password from secure storage
  Future<String?> getSecurePassword() async {
    return await _secureStorage.read(key: _secureStorageKey);
  }

  /// Set the database password for the current session
  Future<void> setPassword(String? password) async {
    _password = password;
    // Force re-open with new password if database is already initialized
    if (_database != null || _bookkeepingDatabase != null) {
      await close();
    }
  }

  /// Change database password (rekey)
  /// If oldPassword is null, it assumes the database is currently unencrypted.
  /// If newPassword is null, it decrypts the database (removes encryption).
  Future<void> changePassword(String? oldPassword, String? newPassword) async {
    final dbPath = await getDatabaseDir();
    final path = join(dbPath, _dbName);
    final tempPath = join(dbPath, 'temp_$_dbName');

    // 1. Close existing global connection
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
    
    // Clean up any previous temp file
    final tempFile = File(tempPath);
    if (await tempFile.exists()) {
      await tempFile.delete();
    }

    // 2. Open current database
    // Treat empty string as null (plaintext) for opening
    final openPwd = (oldPassword == null || oldPassword.isEmpty) ? null : oldPassword;
    var db = await openDatabase(path, password: openPwd);
    
    try {
      final newKey = newPassword ?? '';
      // Escape single quotes to prevent SQL syntax errors
      final escapedKey = newKey.replaceAll("'", "''");
      
      // 3. Attach new database (temp)
      // KEY '' creates a plaintext database
      // KEY 'password' creates an encrypted database
      await db.execute("ATTACH DATABASE '$tempPath' AS new_db KEY '$escapedKey'");
      
      // 4. Export content
      // sqlcipher_export() copies the entire database schema and data
      await db.execute("SELECT sqlcipher_export('new_db')");
      
      // 5. Detach
      await db.execute("DETACH DATABASE new_db");
      
    } finally {
      await db.close();
      // Ensure the _database reference is cleared so it forces a re-open next time
      _database = null;
    }
    
    // 6. Replace original file with the new one
    final originalFile = File(path);
    if (await originalFile.exists()) {
      await originalFile.delete();
    }
    await tempFile.rename(path);
    
    // 7. Update local password state
    // Treat empty string as null for internal state to be consistent
    _password = (newPassword == null || newPassword.isEmpty) ? null : newPassword;
    
    // Update encryption flag in SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    if (_password != null) {
      await prefs.setBool(_isEncryptedKey, true);
      // Note: We don't automatically enable auto-unlock here; user must opt-in.
      // But if user clears password, we must clear secure storage.
    } else {
      await prefs.remove(_isEncryptedKey);
      await _secureStorage.delete(key: _secureStorageKey);
    }
    
    // If password changed and auto-unlock was previously enabled (or if we decide to enable it by default),
    // we should update secure storage. For now, let's just clear it if password changes to force re-login/re-enable,
    // OR we could update it if it exists. Let's update it if it exists.
    final existingSecurePwd = await _secureStorage.read(key: _secureStorageKey);
    if (existingSecurePwd != null && _password != null) {
       await _secureStorage.write(key: _secureStorageKey, value: _password);
    }
    
    // 8. Re-initialize database immediately to verify and ready for use
    // This is crucial to prevent "Database is closed" or schema errors on next access
    await _initDB(_dbName);
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(_dbName);
    return _database!;
  }

  Future<Database> get bookkeepingDatabase async {
    if (_bookkeepingDatabase != null) return _bookkeepingDatabase!;
    _bookkeepingDatabase = await _initBookkeepingDB(_bkDbName);
    return _bookkeepingDatabase!;
  }

  // Diary CRUD

  // DiaryFolder
  Future<int> createDiaryFolder(DiaryFolder folder) async {
    final db = await instance.database;
    final id = await db.insert('diary_folders', folder.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<DiaryFolder>> readAllDiaryFolders() async {
    final db = await instance.database;
    final result = await db.query('diary_folders', orderBy: 'is_pinned DESC, updated_at DESC');
    return result.map((json) => DiaryFolder.fromMap(json)).toList();
  }

  Future<int> updateDiaryFolder(DiaryFolder folder) async {
    final db = await instance.database;
    final result = await db.update(
      'diary_folders',
      folder.toMap(),
      where: 'id = ?',
      whereArgs: [folder.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteDiaryFolder(int id) async {
    final db = await instance.database;
    // Cascade delete notes
    await db.delete('diary_notes', where: 'folder_id = ?', whereArgs: [id]);
    
    final result = await db.delete(
      'diary_folders',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  // DiaryNote
  Future<int> createDiaryNote(DiaryNote note) async {
    final db = await instance.database;
    // Get max sort_order
    var result = await db.rawQuery('SELECT MAX(sort_order) as max_order FROM diary_notes WHERE folder_id = ?', [note.folderId]);
    int maxOrder = (result.first['max_order'] as int?) ?? 0;
    
    final map = note.toMap();
    map['sort_order'] = maxOrder + 1;
    
    final id = await db.insert('diary_notes', map);
    
    // Update folder updated_at
    await db.update(
      'diary_folders',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [note.folderId],
    );
    
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<DiaryNote>> readDiaryNotes(int folderId) async {
    final db = await instance.database;
    final result = await db.query(
      'diary_notes',
      where: 'folder_id = ?',
      whereArgs: [folderId],
      orderBy: 'is_pinned DESC, sort_order ASC, updated_at DESC',
    );
    return result.map((json) => DiaryNote.fromMap(json)).toList();
  }

  Future<void> updateDiaryNotesOrder(List<DiaryNote> notes) async {
    final db = await instance.database;
    final batch = db.batch();
    
    for (int i = 0; i < notes.length; i++) {
      batch.update(
        'diary_notes',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [notes[i].id],
      );
    }
    
    await batch.commit(noResult: true);
    _checkAutoSyncAndUpload();
  }

  Future<int> updateDiaryNote(DiaryNote note) async {
    final db = await instance.database;
    final result = await db.update(
      'diary_notes',
      note.toMap(),
      where: 'id = ?',
      whereArgs: [note.id],
    );
    
    // Update folder updated_at
    await db.update(
      'diary_folders',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [note.folderId],
    );

    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteDiaryNote(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'diary_notes',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

    // Person Profile CRUD

  // PersonProfile
  Future<int> createPersonProfile(PersonProfile profile) async {
    final db = await database;
    // Get max sort_order
    var result = await db.rawQuery('SELECT MAX(sort_order) as max_order FROM person_profiles');
    int maxOrder = (result.first['max_order'] as int?) ?? 0;
    
    final map = profile.toMap();
    map['sort_order'] = maxOrder + 1;
    
    final id = await db.insert('person_profiles', map);
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<void> updatePersonProfilesOrder(List<PersonProfile> profiles) async {
    final db = await instance.database;
    final batch = db.batch();
    
    for (int i = 0; i < profiles.length; i++) {
      batch.update(
        'person_profiles',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [profiles[i].id],
      );
    }
    
    await batch.commit(noResult: true);
    _checkAutoSyncAndUpload();
  }

  Future<PersonProfile> readPersonProfile(int id) async {
    final db = await instance.database;
    final maps = await db.query(
      'person_profiles',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return PersonProfile.fromMap(maps.first);
    } else {
      throw Exception('ID $id not found');
    }
  }

  Future<List<PersonProfile>> readAllPersonProfiles({String orderBy = 'updated_at DESC'}) async {
    final db = await instance.database;
    final result = await db.query('person_profiles', orderBy: orderBy);
    return result.map((json) => PersonProfile.fromMap(json)).toList();
  }

  Future<int> updatePersonProfile(PersonProfile profile) async {
    final db = await instance.database;
    final result = await db.update(
      'person_profiles',
      profile.toMap(),
      where: 'id = ?',
      whereArgs: [profile.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deletePersonProfile(int id) async {
    final db = await instance.database;
    // Cascade delete is not enabled by default in sqflite, so we manually delete related records
    await db.delete('person_traits', where: 'person_id = ?', whereArgs: [id]);
    await db.delete('person_perceptions', where: 'person_id = ?', whereArgs: [id]);
    await db.delete('person_events', where: 'person_id = ?', whereArgs: [id]);
    
    final result = await db.delete(
      'person_profiles',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  // PersonTrait
  Future<int> createPersonTrait(PersonTrait trait) async {
    final db = await instance.database;
    final id = await db.insert('person_traits', trait.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<PersonTrait>> readPersonTraits(int personId) async {
    final db = await instance.database;
    final result = await db.query(
      'person_traits',
      where: 'person_id = ?',
      whereArgs: [personId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => PersonTrait.fromMap(json)).toList();
  }

  Future<int> updatePersonTrait(PersonTrait trait) async {
    final db = await instance.database;
    final result = await db.update(
      'person_traits',
      trait.toMap(),
      where: 'id = ?',
      whereArgs: [trait.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deletePersonTrait(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'person_traits',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  // PersonPerception
  Future<int> createPersonPerception(PersonPerception perception) async {
    final db = await instance.database;
    final id = await db.insert('person_perceptions', perception.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<PersonPerception>> readPersonPerceptions(int personId) async {
    final db = await instance.database;
    final result = await db.query(
      'person_perceptions',
      where: 'person_id = ?',
      whereArgs: [personId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => PersonPerception.fromMap(json)).toList();
  }

  Future<int> updatePersonPerception(PersonPerception perception) async {
    final db = await instance.database;
    final result = await db.update(
      'person_perceptions',
      perception.toMap(),
      where: 'id = ?',
      whereArgs: [perception.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deletePersonPerception(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'person_perceptions',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  // PersonEvent
  Future<int> createPersonEvent(PersonEvent event) async {
    final db = await instance.database;
    final id = await db.insert('person_events', event.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<PersonEvent>> readPersonEvents(int personId) async {
    final db = await instance.database;
    final result = await db.query(
      'person_events',
      where: 'person_id = ?',
      whereArgs: [personId],
      orderBy: 'event_date DESC',
    );
    return result.map((json) => PersonEvent.fromMap(json)).toList();
  }

  Future<int> updatePersonEvent(PersonEvent event) async {
    final db = await instance.database;
    final result = await db.update(
      'person_events',
      event.toMap(),
      where: 'id = ?',
      whereArgs: [event.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deletePersonEvent(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'person_events',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  /// Get the directory path where databases are stored
  /// 
  /// Unified storage: Uses `getApplicationDocumentsDirectory()/SpiritMindDB` for ALL platforms.
  /// This ensures all data is in one place, making backup/export easier.
  Future<String> getDatabaseDir() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final dbDir = Directory(join(docsDir.path, 'SpiritMindDB'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }
    return dbDir.path;
  }

  Future<Database> _initDB(String filePath) async {
    final dbDir = await getDatabaseDir();
    final path = join(dbDir, filePath);

    // Check and migrate data from old locations if necessary
    await _migrateOldDatabase(filePath, path);

    return await openDatabase(
      path,
      version: 19,
      password: _password, // Apply password if set
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await _createMoodWordsTable(db);
        await _createBehaviorAnalysisTable(db);
        await _createHabitsTable(db);
        await _createPersonProfileTables(db);
        await _createDiaryTables(db);
        await _createSoothingTables(db);
      },
    );
  }

  Future<Database> _initBookkeepingDB(String filePath) async {
    final dbDir = await getDatabaseDir();
    final path = join(dbDir, filePath);
    return await openDatabase(
      path,
      version: 2,
      password: _password,
      onCreate: (db, version) async {
        await _createBookkeepingTables(db);
        await _seedBookkeepingDefaults(db);
      },
      onOpen: (db) async {
        await _createBookkeepingTables(db);
        await _seedBookkeepingDefaults(db);
      },
    );
  }

  Future<void> _createBookkeepingTables(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_books (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  is_default INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');

    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_categories (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  book_id INTEGER NOT NULL,
  type TEXT NOT NULL,
  name TEXT NOT NULL,
  icon_key TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_categories_book_type ON bk_categories(book_id, type)');

    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_accounts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  book_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  icon_key TEXT,
  currency TEXT NOT NULL DEFAULT 'CNY',
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_accounts_book_id ON bk_accounts(book_id)');

    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  book_id INTEGER NOT NULL,
  type TEXT NOT NULL,
  amount REAL NOT NULL,
  category_id INTEGER NOT NULL,
  account_id INTEGER NOT NULL,
  occurred_at TEXT NOT NULL,
  note TEXT,
  deleted_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_transactions_book_id ON bk_transactions(book_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_transactions_occurred_at ON bk_transactions(occurred_at DESC)');
    
    // Add new columns if they don't exist (migration)
    try {
      await db.execute('ALTER TABLE bk_transactions ADD COLUMN is_large_expense INTEGER NOT NULL DEFAULT 0');
    } catch (e) {
      // Column already exists
    }
    try {
      await db.execute('ALTER TABLE bk_transactions ADD COLUMN is_frequent INTEGER NOT NULL DEFAULT 1');
    } catch (e) {
      // Column already exists
    }

    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_balance_sheets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  book_id INTEGER NOT NULL,
  as_of_date TEXT NOT NULL,
  currency TEXT NOT NULL DEFAULT 'CNY',
  created_at TEXT NOT NULL
)
''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_balance_sheets_book_date ON bk_balance_sheets(book_id, as_of_date DESC)');

    await db.execute('''
CREATE TABLE IF NOT EXISTS bk_balance_sheet_lines (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  book_id INTEGER NOT NULL,
  balance_sheet_id INTEGER NOT NULL,
  side TEXT NOT NULL,
  group_name TEXT NOT NULL,
  item_key TEXT NOT NULL,
  item_name TEXT NOT NULL,
  amount REAL NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
)
''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_bk_bs_lines_sheet_id ON bk_balance_sheet_lines(balance_sheet_id)');
  }

  Future<void> _seedBookkeepingDefaults(Database db) async {
    final books = await db.rawQuery('SELECT id FROM bk_books LIMIT 1');
    if (books.isEmpty) {
      final now = DateTime.now().toIso8601String();
      await db.insert('bk_books', {
        'name': '默认账本',
        'is_default': 1,
        'created_at': now,
        'updated_at': now,
      });
    }
    final bookId = await _bkGetDefaultBookIdFromDb(db);

    final cats = await db.rawQuery('SELECT id FROM bk_categories WHERE book_id = ? LIMIT 1', [bookId]);
    if (cats.isEmpty) {
      final now = DateTime.now().toIso8601String();
      final expense = [
        '餐饮',
        '交通',
        '购物',
        '居住',
        '医疗',
        '教育',
        '娱乐',
        '其他',
      ];
      final income = ['工资', '奖金', '理财收益', '其他'];

      var order = 0;
      for (final name in expense) {
        await db.insert('bk_categories', {
          'book_id': bookId,
          'type': 'expense',
          'name': name,
          'icon_key': null,
          'sort_order': order++,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      }

      order = 0;
      for (final name in income) {
        await db.insert('bk_categories', {
          'book_id': bookId,
          'type': 'income',
          'name': name,
          'icon_key': null,
          'sort_order': order++,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      }
    }

    final accs = await db.rawQuery('SELECT id FROM bk_accounts WHERE book_id = ? LIMIT 1', [bookId]);
    if (accs.isEmpty) {
      final now = DateTime.now().toIso8601String();
      final accounts = ['现金', '银行卡', '支付宝', '微信'];
      var order = 0;
      for (final name in accounts) {
        await db.insert('bk_accounts', {
          'book_id': bookId,
          'name': name,
          'icon_key': null,
          'currency': 'CNY',
          'sort_order': order++,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      }
    }
  }

  Future<int> bkGetDefaultBookId() async {
    final db = await instance.bookkeepingDatabase;
    return await _bkGetDefaultBookIdFromDb(db);
  }

  Future<int> _bkGetDefaultBookIdFromDb(Database db) async {
    final rows = await db.rawQuery('SELECT id FROM bk_books WHERE is_default = 1 LIMIT 1');
    if (rows.isNotEmpty) return rows.first['id'] as int;
    final any = await db.rawQuery('SELECT id FROM bk_books LIMIT 1');
    if (any.isNotEmpty) return any.first['id'] as int;
    final now = DateTime.now().toIso8601String();
    return await db.insert('bk_books', {
      'name': '默认账本',
      'is_default': 1,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<List<BkCategory>> readBkCategories({
    required String type,
    bool includeInactive = false,
  }) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final where = <String>['book_id = ?', 'type = ?'];
    final args = <Object>[bookId, type];
    if (!includeInactive) {
      where.add('is_active = 1');
    }
    final rows = await db.query(
      'bk_categories',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map((m) => BkCategory.fromMap(m)).toList();
  }

  Future<int> createBkCategory(BkCategory category) async {
    final db = await instance.bookkeepingDatabase;
    final id = await db.insert('bk_categories', category.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<int> updateBkCategory(BkCategory category) async {
    final db = await instance.bookkeepingDatabase;
    final result = await db.update(
      'bk_categories',
      category.toMap(),
      where: 'id = ?',
      whereArgs: [category.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<List<BkAccount>> readBkAccounts({bool includeInactive = false}) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final where = <String>['book_id = ?'];
    final args = <Object>[bookId];
    if (!includeInactive) {
      where.add('is_active = 1');
    }
    final rows = await db.query(
      'bk_accounts',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map((m) => BkAccount.fromMap(m)).toList();
  }

  Future<int> createBkAccount(BkAccount account) async {
    final db = await instance.bookkeepingDatabase;
    final id = await db.insert('bk_accounts', account.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<int> updateBkAccount(BkAccount account) async {
    final db = await instance.bookkeepingDatabase;
    final result = await db.update(
      'bk_accounts',
      account.toMap(),
      where: 'id = ?',
      whereArgs: [account.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> createBkTransaction(BkTransaction tx) async {
    final db = await instance.bookkeepingDatabase;
    final id = await db.insert('bk_transactions', tx.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<int> updateBkTransaction(BkTransaction tx) async {
    final db = await instance.bookkeepingDatabase;
    final result = await db.update(
      'bk_transactions',
      tx.toMap(),
      where: 'id = ?',
      whereArgs: [tx.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> softDeleteBkTransaction(int id) async {
    final db = await instance.bookkeepingDatabase;
    final now = DateTime.now().toIso8601String();
    final result = await db.update(
      'bk_transactions',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<BkTransaction?> readBkTransaction(int id) async {
    final db = await instance.bookkeepingDatabase;
    final rows = await db.rawQuery(
      '''
SELECT t.*, c.name AS category_name, a.name AS account_name
FROM bk_transactions t
LEFT JOIN bk_categories c ON c.id = t.category_id
LEFT JOIN bk_accounts a ON a.id = t.account_id
WHERE t.id = ?
LIMIT 1
''',
      [id],
    );
    if (rows.isEmpty) return null;
    return BkTransaction.fromMap(rows.first);
  }

  Future<List<BkTransaction>> readBkTransactions({
    DateTime? start,
    DateTime? end,
    String? type,
    int? categoryId,
    int? accountId,
    String? keyword,
    int limit = 200,
  }) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final where = <String>['t.book_id = ?', 't.deleted_at IS NULL'];
    final args = <Object>[bookId];
    if (type != null && type.isNotEmpty) {
      where.add('t.type = ?');
      args.add(type);
    }
    if (categoryId != null) {
      where.add('t.category_id = ?');
      args.add(categoryId);
    }
    if (accountId != null) {
      where.add('t.account_id = ?');
      args.add(accountId);
    }
    if (start != null) {
      where.add('t.occurred_at >= ?');
      args.add(start.toIso8601String());
    }
    if (end != null) {
      where.add('t.occurred_at < ?');
      args.add(end.toIso8601String());
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      where.add('(t.note LIKE ?)');
      args.add('%${keyword.trim()}%');
    }

    final rows = await db.rawQuery(
      '''
SELECT t.*, c.name AS category_name, a.name AS account_name
FROM bk_transactions t
LEFT JOIN bk_categories c ON c.id = t.category_id
LEFT JOIN bk_accounts a ON a.id = t.account_id
WHERE ${where.join(' AND ')}
ORDER BY t.occurred_at DESC, t.id DESC
LIMIT $limit
''',
      args,
    );
    return rows.map((m) => BkTransaction.fromMap(m)).toList();
  }

  Future<Map<String, double>> readBkMonthSummary(DateTime month) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);
    final rows = await db.rawQuery(
      '''
SELECT type, SUM(amount) AS total
FROM bk_transactions
WHERE book_id = ? AND deleted_at IS NULL AND occurred_at >= ? AND occurred_at < ?
GROUP BY type
''',
      [bookId, start.toIso8601String(), end.toIso8601String()],
    );
    double expense = 0;
    double income = 0;
    for (final r in rows) {
      final t = r['type'] as String;
      final total = (r['total'] as num?)?.toDouble() ?? 0;
      if (t == 'expense') expense = total;
      if (t == 'income') income = total;
    }
    return {
      'expense': expense,
      'income': income,
      'balance': income - expense,
    };
  }

  Future<List<BkBalanceSheetSnapshot>> listBkBalanceSheetSnapshots({int limit = 30}) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final rows = await db.query(
      'bk_balance_sheets',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'as_of_date DESC, id DESC',
      limit: limit,
    );
    return rows.map((m) => BkBalanceSheetSnapshot.fromMap(m)).toList();
  }

  Future<BkBalanceSheetSnapshot?> readLatestBkBalanceSheetSnapshot() async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final rows = await db.query(
      'bk_balance_sheets',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'as_of_date DESC, id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return BkBalanceSheetSnapshot.fromMap(rows.first);
  }

  Future<List<BkBalanceSheetLine>> readBkBalanceSheetLines(int balanceSheetId) async {
    final db = await instance.bookkeepingDatabase;
    final rows = await db.query(
      'bk_balance_sheet_lines',
      where: 'balance_sheet_id = ?',
      whereArgs: [balanceSheetId],
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map((m) => BkBalanceSheetLine.fromMap(m)).toList();
  }

  Future<BkBalanceSheetSnapshot?> readBkBalanceSheetSnapshotByDate(DateTime date) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final day = DateTime(date.year, date.month, date.day);
    final next = day.add(const Duration(days: 1));
    final rows = await db.query(
      'bk_balance_sheets',
      where: 'book_id = ? AND as_of_date >= ? AND as_of_date < ?',
      whereArgs: [bookId, day.toIso8601String(), next.toIso8601String()],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return BkBalanceSheetSnapshot.fromMap(rows.first);
  }

  Future<int> createBkBalanceSheetSnapshot({
    required DateTime asOfDate,
    required String currency,
    required List<BkBalanceSheetLine> lines,
  }) async {
    final db = await instance.bookkeepingDatabase;
    final bookId = await _bkGetDefaultBookIdFromDb(db);
    final now = DateTime.now();
    final snapshotId = await db.insert('bk_balance_sheets', {
      'book_id': bookId,
      'as_of_date': DateTime(asOfDate.year, asOfDate.month, asOfDate.day).toIso8601String(),
      'currency': currency,
      'created_at': now.toIso8601String(),
    });
    for (final line in lines) {
      final map = Map<String, dynamic>.from(line.toMap());
      map.remove('id');
      map['book_id'] = bookId;
      map['balance_sheet_id'] = snapshotId;
      await db.insert('bk_balance_sheet_lines', map);
    }
    _checkAutoSyncAndUpload();
    return snapshotId;
  }

  /// Migrate existing database from old default locations to the new SpiritMindDB folder
  Future<void> _migrateOldDatabase(String fileName, String newPath) async {
    final newFile = File(newPath);
    // If new database already exists, no need to migrate
    if (await newFile.exists()) return;

    String? oldPath;

    if (Platform.isAndroid || Platform.isIOS) {
      // Previous Android/iOS location: getDatabasesPath()
      final oldDbDir = await getDatabasesPath();
      oldPath = join(oldDbDir, fileName);
    } else {
      // Previous Desktop location: getApplicationDocumentsDirectory() root
      final oldDocsDir = await getApplicationDocumentsDirectory();
      oldPath = join(oldDocsDir.path, fileName);
    }

    final oldFile = File(oldPath);
    if (await oldFile.exists()) {
      try {
        debugPrint('Migrating database from $oldPath to $newPath');
        await oldFile.copy(newPath);
        // Optional: delete old file after successful copy
        // await oldFile.delete(); 
      } catch (e) {
        debugPrint('Error migrating database: $e');
      }
    }
  }

  Future _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';

    // Check if table exists before creating
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='records'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE records ( 
  id $idType, 
  timestamp $textType,
  adversity $textType,
  beliefs $textType,
  consequences $textType,
  disputation $textType,
  newEffect $textType,
  is_pinned INTEGER DEFAULT 0
  )
''');
    } else {
      var columns = await db.rawQuery("PRAGMA table_info(records)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE records ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
    }

    await _createMoodWordsTable(db);
    await _createBehaviorAnalysisTable(db);
    await _createHabitsTable(db);
    await _createPersonProfileTables(db);
    await _createDiaryTables(db);
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createMoodWordsTable(db);
    }
    if (oldVersion < 3) {
      await _createBehaviorAnalysisTable(db);
    }
    if (oldVersion < 4) {
      await _createHabitsTable(db);
    }
    if (oldVersion < 9) {
      // Add specific_plans column to habits table
      var columns = await db.rawQuery("PRAGMA table_info(habits)");
      bool hasSpecificPlans = columns.any((c) => c['name'] == 'specific_plans');
      if (!hasSpecificPlans) {
         debugPrint('Adding specific_plans column to habits table');
         await db.execute('ALTER TABLE habits ADD COLUMN specific_plans TEXT');
      }
    }
    if (oldVersion < 11) {
      await _createDiaryTables(db);
    }
    if (oldVersion < 12) {
      // Add is_pinned column to person_profiles table
      var columns = await db.rawQuery("PRAGMA table_info(person_profiles)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         debugPrint('Adding is_pinned column to person_profiles table');
         await db.execute('ALTER TABLE person_profiles ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
    }
    if (oldVersion < 13) {
      // Add is_pinned column to other tables
      
      // records
      var columns = await db.rawQuery("PRAGMA table_info(records)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE records ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }

      // behavior_analysis
      columns = await db.rawQuery("PRAGMA table_info(behavior_analysis)");
      hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE behavior_analysis ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }

      // habits
      columns = await db.rawQuery("PRAGMA table_info(habits)");
      hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE habits ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }

      // diary_folders
      columns = await db.rawQuery("PRAGMA table_info(diary_folders)");
      hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE diary_folders ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
    }
    if (oldVersion < 14) {
      // Add tag_color to person_profiles
      var columns = await db.rawQuery("PRAGMA table_info(person_profiles)");
      bool hasTagColor = columns.any((c) => c['name'] == 'tag_color');
      if (!hasTagColor) {
         await db.execute('ALTER TABLE person_profiles ADD COLUMN tag_color INTEGER');
      }
    }
    if (oldVersion < 15) {
      await _createSoothingTables(db);
    }
    if (oldVersion < 16) {
      await _createReminderTables(db);
    }
    if (oldVersion < 17) {
      // Add sort_order column to diary_notes and soothing_items
      var columns = await db.rawQuery("PRAGMA table_info(diary_notes)");
      bool hasSortOrder = columns.any((c) => c['name'] == 'sort_order');
      if (!hasSortOrder) {
         debugPrint('Adding sort_order column to diary_notes table');
         await db.execute('ALTER TABLE diary_notes ADD COLUMN sort_order INTEGER DEFAULT 0');
      }

      columns = await db.rawQuery("PRAGMA table_info(soothing_items)");
      hasSortOrder = columns.any((c) => c['name'] == 'sort_order');
      if (!hasSortOrder) {
         debugPrint('Adding sort_order column to soothing_items table');
         await db.execute('ALTER TABLE soothing_items ADD COLUMN sort_order INTEGER DEFAULT 0');
      }
    }
    if (oldVersion < 18) {
      // Add notify_before_minutes column to reminders table
      var columns = await db.rawQuery("PRAGMA table_info(reminders)");
      bool hasNotifyBeforeMinutes = columns.any((c) => c['name'] == 'notify_before_minutes');
      if (!hasNotifyBeforeMinutes) {
         debugPrint('Adding notify_before_minutes column to reminders table');
         await db.execute('ALTER TABLE reminders ADD COLUMN notify_before_minutes INTEGER');
      }
    }
    if (oldVersion < 19) {
      // Add completed_at column to reminders table
      var columns = await db.rawQuery("PRAGMA table_info(reminders)");
      bool hasCompletedAt = columns.any((c) => c['name'] == 'completed_at');
      if (!hasCompletedAt) {
         debugPrint('Adding completed_at column to reminders table');
         await db.execute('ALTER TABLE reminders ADD COLUMN completed_at TEXT');
      }
    }
  }

  Future _createMoodWordsTable(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';

    // Check if table exists before creating
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='mood_words'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE mood_words (
  id $idType,
  category $textType,
  word $textType
)
''');
    }
  }

  Future _createBehaviorAnalysisTable(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';

    // Check if table exists before creating
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='behavior_analysis'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE behavior_analysis (
  id $idType,
  timestamp $textType,
  description $textType,
  motivations $textType,
  motivation_analyses $textType,
  constraints $textType,
  refutations $textType,
  is_pinned INTEGER DEFAULT 0
)
''');
    } else {
      var columns = await db.rawQuery("PRAGMA table_info(behavior_analysis)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE behavior_analysis ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
      bool hasMotivationAnalyses = columns.any((c) => c['name'] == 'motivation_analyses');
      if (!hasMotivationAnalyses) {
         debugPrint('Adding motivation_analyses column to behavior_analysis table');
         await db.execute('ALTER TABLE behavior_analysis ADD COLUMN motivation_analyses TEXT DEFAULT "[]"');
      }
    }
  }

  Future _createHabitsTable(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';

    // Check if table exists before creating
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='habits'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE habits (
  id $idType,
  timestamp $textType,
  description $textType,
  benefits $textType,
  cue $textType,
  abilities $textType,
  status $textType,
  specific_plans $textType,
  is_pinned INTEGER DEFAULT 0
)
''');
    } else {
      // Check if status column exists, if not add it
      var columns = await db.rawQuery("PRAGMA table_info(habits)");
      bool hasStatus = columns.any((c) => c['name'] == 'status');
      if (!hasStatus) {
         debugPrint('Adding missing status column to habits table');
         await db.execute('ALTER TABLE habits ADD COLUMN status TEXT');
      }
      
      bool hasSpecificPlans = columns.any((c) => c['name'] == 'specific_plans');
      if (!hasSpecificPlans) {
         debugPrint('Adding missing specific_plans column to habits table');
         await db.execute('ALTER TABLE habits ADD COLUMN specific_plans TEXT');
      }

      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         debugPrint('Adding is_pinned column to habits table');
         await db.execute('ALTER TABLE habits ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
    }
  }

  Future<void> _checkAutoSyncAndUpload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final autoSync = prefs.getBool('icloud_auto_sync') ?? false; // Default to false
      if (autoSync) {
        debugPrint('Auto-sync enabled, uploading to iCloud...');
        await ICloudService.instance.uploadDatabase();
      } else {
        debugPrint('Auto-sync disabled, skipping upload.');
      }
    } catch (e) {
      debugPrint('Error checking auto-sync preference: $e');
    }
  }

  Future<void> _createPersonProfileTables(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const nullableTextType = 'TEXT';
    const integerType = 'INTEGER NOT NULL';

    // person_profiles
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='person_profiles'");
    if (tableExist.isEmpty) {
      await db.execute('''
      CREATE TABLE person_profiles (
        id $idType,
        name $textType,
        self_expectations $nullableTextType,
        created_at $textType,
        updated_at $textType,
        sort_order INTEGER DEFAULT 0,
        is_pinned INTEGER DEFAULT 0,
        tag_color INTEGER
      )
    ''');
    } else {
      // Check if sort_order column exists, if not add it
      var columns = await db.rawQuery("PRAGMA table_info(person_profiles)");
      bool hasSortOrder = columns.any((c) => c['name'] == 'sort_order');
      if (!hasSortOrder) {
         debugPrint('Adding sort_order column to person_profiles table');
         await db.execute('ALTER TABLE person_profiles ADD COLUMN sort_order INTEGER DEFAULT 0');
      }
      
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         debugPrint('Adding is_pinned column to person_profiles table');
         await db.execute('ALTER TABLE person_profiles ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }

      bool hasTagColor = columns.any((c) => c['name'] == 'tag_color');
      if (!hasTagColor) {
         debugPrint('Adding tag_color column to person_profiles table');
         await db.execute('ALTER TABLE person_profiles ADD COLUMN tag_color INTEGER');
      }
    }

    // person_traits
    tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='person_traits'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE person_traits (
  id $idType,
  person_id $integerType,
  category $textType,
  dimension $textType,
  type $textType,
  content $textType,
  created_at $textType,
  FOREIGN KEY (person_id) REFERENCES person_profiles (id) ON DELETE CASCADE
)
''');
    }

    // person_perceptions
    tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='person_perceptions'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE person_perceptions (
  id $idType,
  person_id $integerType,
  type $textType,
  polarity $textType,
  content $textType,
  coping_remark $nullableTextType,
  created_at $textType,
  FOREIGN KEY (person_id) REFERENCES person_profiles (id) ON DELETE CASCADE
)
''');
    }

    // person_events
    tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='person_events'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE person_events (
  id $idType,
  person_id $integerType,
  content $textType,
  event_date $textType,
  created_at $textType,
  FOREIGN KEY (person_id) REFERENCES person_profiles (id) ON DELETE CASCADE
)
''');
    }
  }

  Future _createDiaryTables(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const integerType = 'INTEGER NOT NULL';

    // diary_folders
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='diary_folders'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE diary_folders (
  id $idType,
  name $textType,
  created_at $textType,
  updated_at $textType,
  is_pinned INTEGER DEFAULT 0
)
''');
    } else {
      var columns = await db.rawQuery("PRAGMA table_info(diary_folders)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         await db.execute('ALTER TABLE diary_folders ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
    }

    // diary_notes
    tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='diary_notes'");
    if (tableExist.isEmpty) {
      await db.execute('''
CREATE TABLE diary_notes (
  id $idType,
  folder_id $integerType,
  title $textType,
  content $textType,
  created_at $textType,
  updated_at $textType,
  is_pinned INTEGER DEFAULT 0,
  sort_order INTEGER DEFAULT 0,
  FOREIGN KEY (folder_id) REFERENCES diary_folders (id) ON DELETE CASCADE
)
''');
    } else {
      // Check if is_pinned column exists, if not add it
      var columns = await db.rawQuery("PRAGMA table_info(diary_notes)");
      bool hasIsPinned = columns.any((c) => c['name'] == 'is_pinned');
      if (!hasIsPinned) {
         debugPrint('Adding is_pinned column to diary_notes table');
         await db.execute('ALTER TABLE diary_notes ADD COLUMN is_pinned INTEGER DEFAULT 0');
      }
      
      bool hasSortOrder = columns.any((c) => c['name'] == 'sort_order');
      if (!hasSortOrder) {
         debugPrint('Adding sort_order column to diary_notes table');
         await db.execute('ALTER TABLE diary_notes ADD COLUMN sort_order INTEGER DEFAULT 0');
      }
    }
  }

  Future _createSoothingTables(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const nullableTextType = 'TEXT';

    // soothing_items
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='soothing_items'");
    if (tableExist.isEmpty) {
      await db.execute('''
      CREATE TABLE soothing_items (
        id $idType,
        type $textType,
        content $textType,
        image_path $nullableTextType,
        created_at $textType,
        is_pinned INTEGER DEFAULT 0,
        sort_order INTEGER DEFAULT 0
      )
    ''');
    } else {
      var columns = await db.rawQuery("PRAGMA table_info(soothing_items)");
      bool hasSortOrder = columns.any((c) => c['name'] == 'sort_order');
      if (!hasSortOrder) {
         debugPrint('Adding sort_order column to soothing_items table');
         await db.execute('ALTER TABLE soothing_items ADD COLUMN sort_order INTEGER DEFAULT 0');
      }
    }
  }

  Future _createReminderTables(Database db) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const nullableTextType = 'TEXT';
    const integerType = 'INTEGER NOT NULL';
    const booleanType = 'INTEGER DEFAULT 0'; // 0 or 1

    // reminder_lists
    var tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='reminder_lists'");
    if (tableExist.isEmpty) {
      await db.execute('''
      CREATE TABLE reminder_lists (
        id $idType,
        name $textType,
        color $integerType,
        icon $integerType,
        created_at $textType,
        sort_order $integerType
      )
    ''');
    }

    // reminders
    tableExist = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='reminders'");
    if (tableExist.isEmpty) {
      await db.execute('''
      CREATE TABLE reminders (
        id $idType,
        list_id $integerType,
        title $textType,
        notes $nullableTextType,
        is_completed $booleanType,
        due_date $nullableTextType,
        is_flagged $booleanType,
        priority $integerType,
        recurrence_rule $nullableTextType,
        notify_before_minutes INTEGER,
        created_at $textType,
        updated_at $textType,
        completed_at $nullableTextType,
        FOREIGN KEY (list_id) REFERENCES reminder_lists (id) ON DELETE CASCADE
      )
    ''');
    }
  }

  // Reminder Lists CRUD
  Future<int> createReminderList(ReminderList list) async {
    final db = await instance.database;
    // Get max sort_order
    var result = await db.rawQuery('SELECT MAX(sort_order) as max_order FROM reminder_lists');
    int maxOrder = (result.first['max_order'] as int?) ?? 0;
    
    final map = list.toMap();
    map['sort_order'] = maxOrder + 1;
    
    final id = await db.insert('reminder_lists', map);
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<ReminderList>> readAllReminderLists() async {
    final db = await instance.database;
    final result = await db.query('reminder_lists', orderBy: 'sort_order ASC');
    return result.map((json) => ReminderList.fromMap(json)).toList();
  }

  Future<int> updateReminderList(ReminderList list) async {
    final db = await instance.database;
    final result = await db.update(
      'reminder_lists',
      list.toMap(),
      where: 'id = ?',
      whereArgs: [list.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteReminderList(int id) async {
    final db = await instance.database;
    // Cascade delete reminders
    await db.delete('reminders', where: 'list_id = ?', whereArgs: [id]);
    
    final result = await db.delete(
      'reminder_lists',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }
  
  Future<void> updateReminderListsOrder(List<ReminderList> lists) async {
    final db = await instance.database;
    final batch = db.batch();
    
    for (int i = 0; i < lists.length; i++) {
      batch.update(
        'reminder_lists',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [lists[i].id],
      );
    }
    
    await batch.commit(noResult: true);
    _checkAutoSyncAndUpload();
  }

  // Reminders CRUD
  Future<int> createReminder(Reminder reminder) async {
    final db = await instance.database;
    final id = await db.insert('reminders', reminder.toMap());
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<Reminder>> readReminders({int? listId, bool? isCompleted, bool? isFlagged, DateTime? dueBefore, DateTime? dueAfter}) async {
    final db = await instance.database;
    
    String whereClause = '1=1';
    List<dynamic> whereArgs = [];
    
    if (listId != null) {
      whereClause += ' AND list_id = ?';
      whereArgs.add(listId);
    }
    
    if (isCompleted != null) {
      whereClause += ' AND is_completed = ?';
      whereArgs.add(isCompleted ? 1 : 0);
    }
    
    if (isFlagged != null) {
      whereClause += ' AND is_flagged = ?';
      whereArgs.add(isFlagged ? 1 : 0);
    }
    
    if (dueBefore != null) {
      whereClause += ' AND due_date <= ?';
      whereArgs.add(dueBefore.toIso8601String());
    }

    final result = await db.query(
      'reminders',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'is_completed ASC, due_date ASC, priority DESC, created_at DESC',
    );
    return result.map((json) => Reminder.fromMap(json)).toList();
  }
  
  Future<List<Reminder>> readAllReminders() async {
    final db = await instance.database;
    final result = await db.query('reminders', orderBy: 'is_completed ASC, due_date ASC, priority DESC');
    return result.map((json) => Reminder.fromMap(json)).toList();
  }

  Future<int> updateReminder(Reminder reminder) async {
    final db = await instance.database;
    final result = await db.update(
      'reminders',
      reminder.toMap(),
      where: 'id = ?',
      whereArgs: [reminder.id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteReminder(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'reminders',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  /// Get count of incomplete reminders due today or before
  Future<int> getOverdueAndTodayIncompleteCount() async {
    final db = await instance.database;
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    
    print('📌 Database: Querying incomplete reminders before: ${endOfToday.toIso8601String()}');
    
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM reminders WHERE is_completed = 0 AND due_date IS NOT NULL AND due_date <= ?',
      [endOfToday.toIso8601String()],
    );
    
    final count = Sqflite.firstIntValue(result) ?? 0;
    print('📊 Database: Found $count incomplete reminders');
    
    return count;
  }
  
  /// Get incomplete reminders due today or before
  Future<List<Reminder>> getOverdueAndTodayIncompleteReminders() async {
    final db = await instance.database;
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    
    final result = await db.query(
      'reminders',
      where: 'is_completed = 0 AND due_date IS NOT NULL AND due_date <= ?',
      whereArgs: [endOfToday.toIso8601String()],
      orderBy: 'due_date ASC, priority DESC',
    );
    
    return result.map((json) => Reminder.fromMap(json)).toList();
  }
  
  // Soothing Items CRUD
  Future<int> createSoothingItem(Map<String, dynamic> item) async {
    final db = await instance.database;
    
    // Set sort_order to 0 for new items, so they appear at the top
    final map = Map<String, dynamic>.from(item);
    map['sort_order'] = 0;
    
    final id = await db.insert('soothing_items', map);
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<List<Map<String, dynamic>>> readSoothingItems(String type) async {
    final db = await instance.database;
    return await db.query(
      'soothing_items',
      where: 'type = ?',
      whereArgs: [type],
      orderBy: 'created_at DESC, sort_order ASC', // Newest first, then manual sort order
    );
  }

  Future<void> updateSoothingItemsOrder(List<Map<String, dynamic>> items) async {
    final db = await instance.database;
    final batch = db.batch();
    
    for (int i = 0; i < items.length; i++) {
      batch.update(
        'soothing_items',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [items[i]['id']],
      );
    }
    
    await batch.commit(noResult: true);
    _checkAutoSyncAndUpload();
  }

  Future<int> updateSoothingItem(Map<String, dynamic> item) async {
    final db = await instance.database;
    final result = await db.update(
      'soothing_items',
      item,
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteSoothingItem(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'soothing_items',
      where: 'id = ?',
      whereArgs: [id],
    );
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> create(AbcdeRecord record) async {
    final db = await instance.database;
    final id = await db.insert('records', record.toMap());
    
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    
    return id;
  }

  Future<AbcdeRecord> readRecord(int id) async {
    final db = await instance.database;

    final maps = await db.query(
      'records',
      columns: ['id', 'timestamp', 'adversity', 'beliefs', 'consequences', 'disputation', 'newEffect'],
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return AbcdeRecord.fromMap(maps.first);
    } else {
      throw Exception('ID $id not found');
    }
  }

  Future<List<AbcdeRecord>> readAllRecords() async {
    final db = await instance.database;
    final orderBy = 'is_pinned DESC, timestamp DESC';
    final result = await db.query('records', orderBy: orderBy);

    return result.map((json) => AbcdeRecord.fromMap(json)).toList();
  }

  Future<int> update(AbcdeRecord record) async {
    final db = await instance.database;

    final result = await db.update(
      'records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
    
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    
    return result;
  }

  Future<int> delete(int id) async {
    final db = await instance.database;

    final result = await db.delete(
      'records',
      where: 'id = ?',
      whereArgs: [id],
    );
    
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    
    return result;
  }

  Future close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
    if (_bookkeepingDatabase != null) {
      await _bookkeepingDatabase!.close();
      _bookkeepingDatabase = null;
    }
  }

  Future<int> createMoodWord(String category, String word) async {
    final db = await instance.database;
    final id = await db.insert('mood_words', {
      'category': category,
      'word': word,
    });
    
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    
    return id;
  }

  Future<List<Map<String, dynamic>>> readMoodWords() async {
    final db = await instance.database;
    return await db.query('mood_words');
  }

  // Behavior Analysis CRUD

  Future<int> createBehaviorAnalysis(BehaviorAnalysisRecord record) async {
    final db = await instance.database;
    final id = await db.insert('behavior_analysis', record.toMap());
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<BehaviorAnalysisRecord> readBehaviorAnalysis(int id) async {
    final db = await instance.database;
    final maps = await db.query(
      'behavior_analysis',
      columns: ['id', 'timestamp', 'description', 'motivations', 'constraints', 'refutations'],
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return BehaviorAnalysisRecord.fromMap(maps.first);
    } else {
      throw Exception('ID $id not found');
    }
  }

  Future<List<BehaviorAnalysisRecord>> readAllBehaviorAnalysis() async {
    final db = await instance.database;
    final orderBy = 'is_pinned DESC, timestamp DESC';
    final result = await db.query('behavior_analysis', orderBy: orderBy);
    return result.map((json) => BehaviorAnalysisRecord.fromMap(json)).toList();
  }

  Future<int> updateBehaviorAnalysis(BehaviorAnalysisRecord record) async {
    final db = await instance.database;
    final result = await db.update(
      'behavior_analysis',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteBehaviorAnalysis(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'behavior_analysis',
      where: 'id = ?',
      whereArgs: [id],
    );
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return result;
  }

  // Habits CRUD

  Future<int> createHabit(HabitRecord record) async {
    final db = await instance.database;
    final id = await db.insert('habits', record.toMap());
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return id;
  }

  Future<HabitRecord> readHabit(int id) async {
    final db = await instance.database;
    final maps = await db.query(
      'habits',
      columns: ['id', 'timestamp', 'description', 'benefits', 'cue', 'abilities', 'status', 'specific_plans'],
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return HabitRecord.fromMap(maps.first);
    } else {
      throw Exception('ID $id not found');
    }
  }

  Future<List<HabitRecord>> readAllHabits() async {
    final db = await instance.database;
    final orderBy = 'is_pinned DESC, timestamp DESC';
    final result = await db.query('habits', orderBy: orderBy);
    return result.map((json) => HabitRecord.fromMap(json)).toList();
  }

  Future<int> updateHabit(HabitRecord record) async {
    final db = await instance.database;
    final result = await db.update(
      'habits',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return result;
  }

  Future<int> deleteHabit(int id) async {
    final db = await instance.database;
    final result = await db.delete(
      'habits',
      where: 'id = ?',
      whereArgs: [id],
    );
    // Auto-backup to iCloud if enabled
    _checkAutoSyncAndUpload();
    return result;
  }
}
