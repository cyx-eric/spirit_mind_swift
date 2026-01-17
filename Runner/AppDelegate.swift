import Foundation
import Security
import PhotosUI
import UniformTypeIdentifiers
import SwiftUI
import UIKit
import UserNotifications
import zlib

extension Color {
  init(hex: Int, alpha: Double = 1.0) {
    let red = Double((hex >> 16) & 0xff) / 255.0
    let green = Double((hex >> 8) & 0xff) / 255.0
    let blue = Double(hex & 0xff) / 255.0
    self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
  }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  var window: UIWindow?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self

    window = UIWindow(frame: UIScreen.main.bounds)
    window?.rootViewController = UIHostingController(rootView: RootAppView())
    window?.makeKeyAndVisible()

    if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
      QuickActionRouter.shared.handle(type: shortcutItem.type)
      return false
    }

    return true
  }

  func application(
    _ application: UIApplication,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    QuickActionRouter.shared.handle(type: shortcutItem.type)
    completionHandler(true)
  }
}

final class RootHostingController: UIViewController {
  private var hostingController: UIHostingController<RootAppView>?

  override func viewDidLoad() {
    super.viewDidLoad()

    let rootView = RootAppView()
    let hosting = UIHostingController(rootView: rootView)
    hosting.view.backgroundColor = .clear
    addChild(hosting)
    view.addSubview(hosting.view)
    hosting.view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
      hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
    ])
    hosting.didMove(toParent: self)
    hostingController = hosting
  }
}

@MainActor
final class QuickActionRouter: ObservableObject {
  static let shared = QuickActionRouter()

  @Published private(set) var lastActionType: String?

  func handle(type: String) {
    lastActionType = type
  }
}

@MainActor
final class AppSession: ObservableObject {
  static let shared = AppSession()

  @Published var isUnlocked: Bool = false
  @Published var isChecking: Bool = true
  @Published var lastErrorMessage: String?

  private let db = DatabaseManager.shared
  private(set) var activePassphrase: String?

  private init() {
    Task { await bootstrap() }
  }

  func bootstrap() async {
    defer { isChecking = false }
    if let pass = KeychainStore.shared.readPassword() {
      if db.openOrCreateMainDatabase(passphrase: pass) {
        activePassphrase = pass
        isUnlocked = true
      }
    }
  }

  func unlock(passphrase: String, remember: Bool) async -> Bool {
    lastErrorMessage = nil
    let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      lastErrorMessage = "密码不能为空"
      return false
    }

    if db.openOrCreateMainDatabase(passphrase: trimmed) {
      activePassphrase = trimmed
      if remember {
        KeychainStore.shared.savePassword(trimmed)
      } else {
        KeychainStore.shared.deletePassword()
      }
      isUnlocked = true
      return true
    }

    lastErrorMessage = "密码不正确或数据库无法打开"
    return false
  }

  func lock() {
    isUnlocked = false
    activePassphrase = nil
  }

  func reopenAfterRestore() -> Bool {
    if let pass = activePassphrase, db.openOrCreateMainDatabase(passphrase: pass) {
      return true
    }
    if let pass = KeychainStore.shared.readPassword(), db.openOrCreateMainDatabase(passphrase: pass) {
      activePassphrase = pass
      return true
    }
    return false
  }

  func updateActivePassphrase(_ newValue: String) {
    activePassphrase = newValue
  }
}

final class KeychainStore {
  static let shared = KeychainStore()

  private let service = "com.business.app.spiritmind"
  private let account = "db_password_auto_unlock"

  func savePassword(_ value: String) {
    guard let data = value.data(using: .utf8) else { return }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account
    ]
    SecItemDelete(query as CFDictionary)
    let addQuery: [String: Any] = query.merging([
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
    ]) { _, new in new }
    SecItemAdd(addQuery as CFDictionary, nil)
  }

  func readPassword() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  func deletePassword() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account
    ]
    SecItemDelete(query as CFDictionary)
  }
}

final class DatabaseManager {
  static let shared = DatabaseManager()

  private var db: OpaquePointer?
  private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  private init() {}

  func close() {
    if db != nil {
      sqlite3_close(db)
      db = nil
    }
  }

  func databaseRootURL() -> URL? {
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
    return docs.appendingPathComponent("SpiritMindDB", isDirectory: true)
  }

  func mediaRootURL() -> URL? {
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
    return docs.appendingPathComponent("SpiritMindMedia", isDirectory: true)
  }

  func rekeyDatabase(newPassphrase: String) -> Bool {
    guard !newPassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    return exec("PRAGMA rekey = '\(escape(newPassphrase))';") == SQLITE_OK
  }

  func openOrCreateMainDatabase(passphrase: String) -> Bool {
    close()

    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return false }
    let rootDir = docs.appendingPathComponent("SpiritMindDB", isDirectory: true)
    if !fm.fileExists(atPath: rootDir.path) {
      do {
        try fm.createDirectory(at: rootDir, withIntermediateDirectories: true)
      } catch {
        return false
      }
    }

    let dbURL = rootDir.appendingPathComponent("abcde_records.db")
    if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
      sqlite3_close(db)
      db = nil
      return false
    }

    if exec("PRAGMA key = '\(escape(passphrase))';") != SQLITE_OK {
      sqlite3_close(db)
      db = nil
      return false
    }

    if exec("SELECT count(*) FROM sqlite_master;") != SQLITE_OK {
      sqlite3_close(db)
      db = nil
      return false
    }

    let schema = [
      "CREATE TABLE IF NOT EXISTS records (id INTEGER PRIMARY KEY AUTOINCREMENT, timestamp TEXT NOT NULL, adversity TEXT NOT NULL, beliefs TEXT NOT NULL, consequences TEXT NOT NULL, disputation TEXT NOT NULL, newEffect TEXT NOT NULL, is_pinned INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS mood_words (id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, word TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS behavior_analysis (id INTEGER PRIMARY KEY AUTOINCREMENT, timestamp TEXT NOT NULL, description TEXT NOT NULL, motivations TEXT NOT NULL, motivation_analyses TEXT NOT NULL, constraints TEXT NOT NULL, refutations TEXT NOT NULL, is_pinned INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS habits (id INTEGER PRIMARY KEY AUTOINCREMENT, timestamp TEXT NOT NULL, description TEXT NOT NULL, benefits TEXT NOT NULL, cue TEXT NOT NULL, abilities TEXT NOT NULL, status TEXT NOT NULL, specific_plans TEXT, is_pinned INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS person_profiles (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, self_expectations TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, sort_order INTEGER DEFAULT 0, is_pinned INTEGER DEFAULT 0, tag_color INTEGER);",
      "CREATE TABLE IF NOT EXISTS person_traits (id INTEGER PRIMARY KEY AUTOINCREMENT, person_id INTEGER NOT NULL, category TEXT NOT NULL, dimension TEXT NOT NULL, type TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS person_perceptions (id INTEGER PRIMARY KEY AUTOINCREMENT, person_id INTEGER NOT NULL, type TEXT NOT NULL, polarity TEXT NOT NULL, content TEXT NOT NULL, coping_remark TEXT, created_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS person_events (id INTEGER PRIMARY KEY AUTOINCREMENT, person_id INTEGER NOT NULL, content TEXT NOT NULL, event_date TEXT NOT NULL, created_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS diary_folders (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, is_pinned INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS diary_notes (id INTEGER PRIMARY KEY AUTOINCREMENT, folder_id INTEGER NOT NULL, title TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, is_pinned INTEGER DEFAULT 0, sort_order INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS soothing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, content TEXT NOT NULL, image_path TEXT, created_at TEXT NOT NULL, is_pinned INTEGER DEFAULT 0, sort_order INTEGER DEFAULT 0);",
      "CREATE TABLE IF NOT EXISTS reminder_lists (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, color INTEGER NOT NULL, icon INTEGER NOT NULL, created_at TEXT NOT NULL, sort_order INTEGER NOT NULL);",
      "CREATE TABLE IF NOT EXISTS reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, list_id INTEGER NOT NULL, title TEXT NOT NULL, notes TEXT, is_completed INTEGER DEFAULT 0, due_date TEXT, is_flagged INTEGER DEFAULT 0, priority INTEGER NOT NULL, recurrence_rule TEXT, notify_before_minutes INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, completed_at TEXT);",
      "CREATE TABLE IF NOT EXISTS bk_accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, name TEXT NOT NULL, currency TEXT NOT NULL, icon_key TEXT, sort_order INTEGER DEFAULT 0, is_active INTEGER DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS bk_categories (id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, type TEXT NOT NULL, name TEXT NOT NULL, icon_key TEXT, sort_order INTEGER DEFAULT 0, is_active INTEGER DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS bk_transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, type TEXT NOT NULL, amount REAL NOT NULL, category_id INTEGER NOT NULL, account_id INTEGER NOT NULL, occurred_at TEXT NOT NULL, note TEXT, is_large_expense INTEGER DEFAULT 0, is_frequent INTEGER DEFAULT 1, deleted_at TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS bk_balance_sheets (id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, as_of_date TEXT NOT NULL, currency TEXT NOT NULL, created_at TEXT NOT NULL);",
      "CREATE TABLE IF NOT EXISTS bk_balance_sheet_lines (id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, balance_sheet_id INTEGER NOT NULL, side TEXT NOT NULL, group_name TEXT NOT NULL, item_key TEXT NOT NULL, item_name TEXT NOT NULL, amount REAL NOT NULL, sort_order INTEGER DEFAULT 0, created_at TEXT NOT NULL);"
    ]

    for sql in schema {
      if exec(sql) != SQLITE_OK {
        sqlite3_close(db)
        db = nil
        return false
      }
    }

    return true
  }

  func readCognitiveDiaryRecords() -> [CognitiveDiaryRecord]? {
    guard let db else { return nil }
    let sql = "SELECT id, timestamp, adversity, beliefs, consequences, disputation, newEffect, is_pinned FROM records ORDER BY is_pinned DESC, datetime(timestamp) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }

    var items: [CognitiveDiaryRecord] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let tsStr = String(cString: sqlite3_column_text(stmt, 1))
      let adversity = String(cString: sqlite3_column_text(stmt, 2))
      let beliefs = String(cString: sqlite3_column_text(stmt, 3))
      let consequences = String(cString: sqlite3_column_text(stmt, 4))
      let disputation = String(cString: sqlite3_column_text(stmt, 5))
      let newEffect = String(cString: sqlite3_column_text(stmt, 6))
      let pinned = sqlite3_column_int(stmt, 7) == 1
      let date = ISO8601DateFormatter().date(from: tsStr) ?? Date(timeIntervalSince1970: 0)
      items.append(
        CognitiveDiaryRecord(
          id: id,
          timestamp: date,
          adversity: adversity,
          beliefsJSON: beliefs,
          consequences: consequences,
          disputationJSON: disputation,
          newEffect: newEffect,
          isPinned: pinned
        )
      )
    }
    return items
  }

  func createCognitiveDiaryRecord(_ record: CognitiveDiaryRecord) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO records (timestamp, adversity, beliefs, consequences, disputation, newEffect, is_pinned) VALUES (?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.adversity)
    bindText(stmt, 3, record.beliefsJSON)
    bindText(stmt, 4, record.consequences)
    bindText(stmt, 5, record.disputationJSON)
    bindText(stmt, 6, record.newEffect)
    sqlite3_bind_int(stmt, 7, record.isPinned ? 1 : 0)

    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateCognitiveDiaryRecord(_ record: CognitiveDiaryRecord) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE records SET timestamp = ?, adversity = ?, beliefs = ?, consequences = ?, disputation = ?, newEffect = ?, is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.adversity)
    bindText(stmt, 3, record.beliefsJSON)
    bindText(stmt, 4, record.consequences)
    bindText(stmt, 5, record.disputationJSON)
    bindText(stmt, 6, record.newEffect)
    sqlite3_bind_int(stmt, 7, record.isPinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 8, record.id)

    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteCognitiveDiaryRecord(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM records WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func setCognitiveDiaryPinned(id: Int64, pinned: Bool) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE records SET is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 2, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readBehaviorAnalysisRecords() -> [BehaviorAnalysisRecord]? {
    guard let db else { return nil }
    let sql = "SELECT id, timestamp, description, motivations, motivation_analyses, constraints, refutations, is_pinned FROM behavior_analysis ORDER BY is_pinned DESC, datetime(timestamp) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }

    var items: [BehaviorAnalysisRecord] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let tsStr = String(cString: sqlite3_column_text(stmt, 1))
      let desc = String(cString: sqlite3_column_text(stmt, 2))
      let motivations = String(cString: sqlite3_column_text(stmt, 3))
      let analyses = String(cString: sqlite3_column_text(stmt, 4))
      let constraints = String(cString: sqlite3_column_text(stmt, 5))
      let refutations = String(cString: sqlite3_column_text(stmt, 6))
      let pinned = sqlite3_column_int(stmt, 7) == 1
      let date = iso.date(from: tsStr) ?? Date(timeIntervalSince1970: 0)
      items.append(
        BehaviorAnalysisRecord(
          id: id,
          timestamp: date,
          description: desc,
          motivationsJSON: motivations,
          motivationAnalysesJSON: analyses,
          constraintsJSON: constraints,
          refutationsJSON: refutations,
          isPinned: pinned
        )
      )
    }
    return items
  }

  func createBehaviorAnalysisRecord(_ record: BehaviorAnalysisRecord) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO behavior_analysis (timestamp, description, motivations, motivation_analyses, constraints, refutations, is_pinned) VALUES (?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.description)
    bindText(stmt, 3, record.motivationsJSON)
    bindText(stmt, 4, record.motivationAnalysesJSON)
    bindText(stmt, 5, record.constraintsJSON)
    bindText(stmt, 6, record.refutationsJSON)
    sqlite3_bind_int(stmt, 7, record.isPinned ? 1 : 0)

    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateBehaviorAnalysisRecord(_ record: BehaviorAnalysisRecord) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE behavior_analysis SET timestamp = ?, description = ?, motivations = ?, motivation_analyses = ?, constraints = ?, refutations = ?, is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.description)
    bindText(stmt, 3, record.motivationsJSON)
    bindText(stmt, 4, record.motivationAnalysesJSON)
    bindText(stmt, 5, record.constraintsJSON)
    bindText(stmt, 6, record.refutationsJSON)
    sqlite3_bind_int(stmt, 7, record.isPinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 8, record.id)

    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteBehaviorAnalysisRecord(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM behavior_analysis WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func setBehaviorAnalysisPinned(id: Int64, pinned: Bool) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE behavior_analysis SET is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 2, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readHabitRecords() -> [HabitRecord]? {
    guard let db else { return nil }
    let sql = "SELECT id, timestamp, description, benefits, cue, abilities, specific_plans, status, is_pinned FROM habits ORDER BY is_pinned DESC, datetime(timestamp) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }

    var items: [HabitRecord] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let tsStr = String(cString: sqlite3_column_text(stmt, 1))
      let desc = String(cString: sqlite3_column_text(stmt, 2))
      let benefits = String(cString: sqlite3_column_text(stmt, 3))
      let cue = String(cString: sqlite3_column_text(stmt, 4))
      let abilities = String(cString: sqlite3_column_text(stmt, 5))
      let plans = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? "[]"
      let status = String(cString: sqlite3_column_text(stmt, 7))
      let pinned = sqlite3_column_int(stmt, 8) == 1
      let date = iso.date(from: tsStr) ?? Date(timeIntervalSince1970: 0)
      items.append(
        HabitRecord(
          id: id,
          timestamp: date,
          description: desc,
          benefits: benefits,
          cue: cue,
          abilitiesJSON: abilities,
          specificPlansJSON: plans,
          status: HabitStatus(rawValue: status) ?? .inProgress,
          isPinned: pinned
        )
      )
    }
    return items
  }

  func createHabitRecord(_ record: HabitRecord) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO habits (timestamp, description, benefits, cue, abilities, specific_plans, status, is_pinned) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.description)
    bindText(stmt, 3, record.benefits)
    bindText(stmt, 4, record.cue)
    bindText(stmt, 5, record.abilitiesJSON)
    bindText(stmt, 6, record.specificPlansJSON)
    bindText(stmt, 7, record.status.rawValue)
    sqlite3_bind_int(stmt, 8, record.isPinned ? 1 : 0)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateHabitRecord(_ record: HabitRecord) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE habits SET timestamp = ?, description = ?, benefits = ?, cue = ?, abilities = ?, specific_plans = ?, status = ?, is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let ts = ISO8601DateFormatter().string(from: record.timestamp)
    bindText(stmt, 1, ts)
    bindText(stmt, 2, record.description)
    bindText(stmt, 3, record.benefits)
    bindText(stmt, 4, record.cue)
    bindText(stmt, 5, record.abilitiesJSON)
    bindText(stmt, 6, record.specificPlansJSON)
    bindText(stmt, 7, record.status.rawValue)
    sqlite3_bind_int(stmt, 8, record.isPinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 9, record.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteHabitRecord(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM habits WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func setHabitPinned(id: Int64, pinned: Bool) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE habits SET is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 2, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readPersonProfiles() -> [PersonProfile]? {
    guard let db else { return nil }
    let sql = "SELECT id, name, self_expectations, created_at, updated_at, sort_order, is_pinned, tag_color FROM person_profiles ORDER BY is_pinned DESC, sort_order ASC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }

    var items: [PersonProfile] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let name = String(cString: sqlite3_column_text(stmt, 1))
      let expectations = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
      let createdAtStr = String(cString: sqlite3_column_text(stmt, 3))
      let updatedAtStr = String(cString: sqlite3_column_text(stmt, 4))
      let sortOrder = sqlite3_column_int64(stmt, 5)
      let pinned = sqlite3_column_int(stmt, 6) == 1
      let tagColor = sqlite3_column_type(stmt, 7) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 7))
      items.append(
        PersonProfile(
          id: id,
          name: name,
          selfExpectations: expectations,
          createdAt: iso.date(from: createdAtStr) ?? Date(timeIntervalSince1970: 0),
          updatedAt: iso.date(from: updatedAtStr) ?? Date(timeIntervalSince1970: 0),
          sortOrder: Int(sortOrder),
          isPinned: pinned,
          tagColor: tagColor
        )
      )
    }
    return items
  }

  func createPersonProfile(_ profile: PersonProfile) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO person_profiles (name, self_expectations, created_at, updated_at, sort_order, is_pinned, tag_color) VALUES (?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let nowStr = ISO8601DateFormatter().string(from: Date())
    let maxOrder = readMaxSortOrder(table: "person_profiles")
    bindText(stmt, 1, profile.name)
    bindText(stmt, 2, profile.selfExpectations ?? "")
    bindText(stmt, 3, nowStr)
    bindText(stmt, 4, nowStr)
    sqlite3_bind_int(stmt, 5, Int32(maxOrder + 1))
    sqlite3_bind_int(stmt, 6, profile.isPinned ? 1 : 0)
    if let color = profile.tagColor {
      sqlite3_bind_int(stmt, 7, Int32(color))
    } else {
      sqlite3_bind_null(stmt, 7)
    }
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updatePersonProfile(_ profile: PersonProfile) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE person_profiles SET name = ?, self_expectations = ?, updated_at = ?, sort_order = ?, is_pinned = ?, tag_color = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }

    let nowStr = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, profile.name)
    bindText(stmt, 2, profile.selfExpectations ?? "")
    bindText(stmt, 3, nowStr)
    sqlite3_bind_int(stmt, 4, Int32(profile.sortOrder))
    sqlite3_bind_int(stmt, 5, profile.isPinned ? 1 : 0)
    if let color = profile.tagColor {
      sqlite3_bind_int(stmt, 6, Int32(color))
    } else {
      sqlite3_bind_null(stmt, 6)
    }
    sqlite3_bind_int64(stmt, 7, profile.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updatePersonSortOrders(_ items: [PersonProfile]) {
    guard let db else { return }
    _ = exec("BEGIN;")
    for (idx, p) in items.enumerated() {
      let sql = "UPDATE person_profiles SET sort_order = ? WHERE id = ?;"
      var stmt: OpaquePointer?
      if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
        sqlite3_bind_int(stmt, 1, Int32(idx + 1))
        sqlite3_bind_int64(stmt, 2, p.id)
        _ = sqlite3_step(stmt)
      }
      sqlite3_finalize(stmt)
    }
    _ = exec("COMMIT;")
  }

  func deletePersonProfile(id: Int64) -> Bool {
    guard let db else { return false }
    _ = exec("BEGIN;")
    defer { _ = exec("COMMIT;") }

    for sql in [
      "DELETE FROM person_traits WHERE person_id = ?;",
      "DELETE FROM person_perceptions WHERE person_id = ?;",
      "DELETE FROM person_events WHERE person_id = ?;",
      "DELETE FROM person_profiles WHERE id = ?;"
    ] {
      var stmt: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { continue }
      sqlite3_bind_int64(stmt, 1, id)
      _ = sqlite3_step(stmt)
      sqlite3_finalize(stmt)
    }
    return true
  }

  func readPersonTraits(personId: Int64) -> [PersonTrait] {
    guard let db else { return [] }
    let sql = "SELECT id, person_id, category, dimension, type, content, created_at FROM person_traits WHERE person_id = ? ORDER BY datetime(created_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, personId)

    var items: [PersonTrait] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let pid = sqlite3_column_int64(stmt, 1)
      let category = String(cString: sqlite3_column_text(stmt, 2))
      let dimension = String(cString: sqlite3_column_text(stmt, 3))
      let type = String(cString: sqlite3_column_text(stmt, 4))
      let content = String(cString: sqlite3_column_text(stmt, 5))
      let createdAtStr = String(cString: sqlite3_column_text(stmt, 6))
      items.append(
        PersonTrait(
          id: id,
          personId: pid,
          category: category,
          dimension: dimension,
          type: type,
          content: content,
          createdAt: iso.date(from: createdAtStr) ?? Date(timeIntervalSince1970: 0)
        )
      )
    }
    return items
  }

  func createPersonTrait(_ trait: PersonTrait) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO person_traits (person_id, category, dimension, type, content, created_at) VALUES (?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, trait.personId)
    bindText(stmt, 2, trait.category)
    bindText(stmt, 3, trait.dimension)
    bindText(stmt, 4, trait.type)
    bindText(stmt, 5, trait.content)
    bindText(stmt, 6, ISO8601DateFormatter().string(from: Date()))
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deletePersonTrait(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM person_traits WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readPersonPerceptions(personId: Int64) -> [PersonPerception] {
    guard let db else { return [] }
    let sql = "SELECT id, person_id, type, polarity, content, coping_remark, created_at FROM person_perceptions WHERE person_id = ? ORDER BY datetime(created_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, personId)

    var items: [PersonPerception] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let pid = sqlite3_column_int64(stmt, 1)
      let type = String(cString: sqlite3_column_text(stmt, 2))
      let polarity = String(cString: sqlite3_column_text(stmt, 3))
      let content = String(cString: sqlite3_column_text(stmt, 4))
      let coping = sqlite3_column_text(stmt, 5).map { String(cString: $0) }
      let createdAtStr = String(cString: sqlite3_column_text(stmt, 6))
      items.append(
        PersonPerception(
          id: id,
          personId: pid,
          type: type,
          polarity: polarity,
          content: content,
          copingRemark: coping,
          createdAt: iso.date(from: createdAtStr) ?? Date(timeIntervalSince1970: 0)
        )
      )
    }
    return items
  }

  func createPersonPerception(_ p: PersonPerception) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO person_perceptions (person_id, type, polarity, content, coping_remark, created_at) VALUES (?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, p.personId)
    bindText(stmt, 2, p.type)
    bindText(stmt, 3, p.polarity)
    bindText(stmt, 4, p.content)
    bindText(stmt, 5, p.copingRemark ?? "")
    bindText(stmt, 6, ISO8601DateFormatter().string(from: Date()))
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deletePersonPerception(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM person_perceptions WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readPersonEvents(personId: Int64) -> [PersonEvent] {
    guard let db else { return [] }
    let sql = "SELECT id, person_id, content, event_date, created_at FROM person_events WHERE person_id = ? ORDER BY datetime(event_date) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, personId)

    var items: [PersonEvent] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let id = sqlite3_column_int64(stmt, 0)
      let pid = sqlite3_column_int64(stmt, 1)
      let content = String(cString: sqlite3_column_text(stmt, 2))
      let eventDateStr = String(cString: sqlite3_column_text(stmt, 3))
      let createdAtStr = String(cString: sqlite3_column_text(stmt, 4))
      items.append(
        PersonEvent(
          id: id,
          personId: pid,
          content: content,
          eventDate: iso.date(from: eventDateStr) ?? Date(timeIntervalSince1970: 0),
          createdAt: iso.date(from: createdAtStr) ?? Date(timeIntervalSince1970: 0)
        )
      )
    }
    return items
  }

  func createPersonEvent(_ e: PersonEvent) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO person_events (person_id, content, event_date, created_at) VALUES (?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, e.personId)
    bindText(stmt, 2, e.content)
    bindText(stmt, 3, ISO8601DateFormatter().string(from: e.eventDate))
    bindText(stmt, 4, ISO8601DateFormatter().string(from: Date()))
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deletePersonEvent(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM person_events WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  private func exec(_ sql: String) -> Int32 {
    guard let db else { return SQLITE_ERROR }
    return sqlite3_exec(db, sql, nil, nil, nil)
  }

  private func escape(_ value: String) -> String {
    value.replacingOccurrences(of: "'", with: "''")
  }

  private func readMaxSortOrder(table: String) -> Int {
    guard let db else { return 0 }
    let sql = "SELECT MAX(sort_order) FROM \(table);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
    defer { sqlite3_finalize(stmt) }
    if sqlite3_step(stmt) == SQLITE_ROW {
      return Int(sqlite3_column_int(stmt, 0))
    }
    return 0
  }

  private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
    sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, sqliteTransient)
  }
}

struct RootAppView: View {
  @StateObject private var session = AppSession.shared
  @StateObject private var quickActions = QuickActionRouter.shared

  var body: some View {
    ZStack {
      GlassBackgroundView()
      if session.isChecking {
        ProgressView()
          .tint(.white)
          .scaleEffect(1.2)
      } else if session.isUnlocked {
        TabView {
          GlassNavigationStack(title: "认知日记") {
            CognitiveDiaryListView()
          }
          .tabItem { Label("认知日记", systemImage: "brain") }

          GlassNavigationStack(title: "行为分析") {
            BehaviorAnalysisListView()
          }
          .tabItem { Label("行为分析", systemImage: "chart.xyaxis.line") }

          GlassNavigationStack(title: "工具箱", titleDisplayMode: .large, showsBackground: false) {
            ToolboxView()
          }
          .tabItem { Label("工具箱", systemImage: "square.grid.2x2") }

          GlassNavigationStack(title: "习惯养成") {
            HabitListView()
          }
          .tabItem { Label("习惯", systemImage: "flame") }

          GlassNavigationStack(title: "人员档案") {
            PersonListView()
          }
          .tabItem { Label("人员", systemImage: "person.2") }

          GlassNavigationStack(title: "设置") {
            SettingsHomeView()
          }
          .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(.white)
        .onChange(of: quickActions.lastActionType) { _, newValue in
          guard newValue != nil else { return }
        }
      } else {
        UnlockView()
      }
    }
  }
}

struct UnlockView: View {
  @StateObject private var session = AppSession.shared
  @State private var passphrase: String = ""
  @State private var remember: Bool = true
  @State private var submitting: Bool = false

  var body: some View {
    VStack(spacing: 16) {
      Spacer()
      GlassCard {
        VStack(alignment: .leading, spacing: 12) {
          Text("解锁")
            .font(.title2.weight(.semibold))
            .foregroundStyle(.white)

          SecureField("输入数据库密码", text: $passphrase)
            .textContentType(.password)
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }

          Toggle(isOn: $remember) {
            Text("记住密码（自动解锁）")
              .foregroundStyle(.white.opacity(0.9))
          }
          .tint(.white)

          if let msg = session.lastErrorMessage {
            Text(msg)
              .foregroundStyle(.red)
              .font(.footnote)
          }

          Button {
            submitting = true
            Task {
              _ = await session.unlock(passphrase: passphrase, remember: remember)
              submitting = false
            }
          } label: {
            HStack {
              Spacer()
              if submitting {
                ProgressView().tint(.white)
              } else {
                Text("进入")
                  .font(.headline)
              }
              Spacer()
            }
            .padding(.vertical, 12)
          }
          .buttonStyle(.plain)
          .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .stroke(Color.white.opacity(0.16), lineWidth: 1)
          }
          .disabled(submitting)
        }
      }
      .padding(.horizontal, 16)
      Spacer()
    }
  }
}

struct GlassNavigationStack<Content: View>: View {
  let title: String
  var titleDisplayMode: NavigationBarItem.TitleDisplayMode = .inline
  var showsBackground: Bool = true
  @ViewBuilder var content: Content

  var body: some View {
    NavigationStack {
      ZStack {
        if showsBackground {
          GlassBackgroundView()
        }
        content
          .navigationTitle(title)
          .navigationBarTitleDisplayMode(titleDisplayMode)
      }
    }
  }
}

struct GlassBackgroundView: View {
  var body: some View {
    LinearGradient(
      colors: [Color.black, Color(white: 0.08)],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
    .ignoresSafeArea()
    .overlay {
      Rectangle()
        .fill(.ultraThinMaterial)
        .ignoresSafeArea()
    }
  }
}

struct GlassCard<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    content
      .padding(14)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .stroke(Color.white.opacity(0.12), lineWidth: 1)
      }
  }
}

struct ToolboxBackgroundView: View {
  var body: some View {
    LinearGradient(
      colors: [
        Color(.systemGroupedBackground),
        Color(.secondarySystemGroupedBackground).opacity(0.9),
        Color(.systemGroupedBackground),
      ],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
    .ignoresSafeArea()
  }
}

struct ToolboxSectionHeader: View {
  let title: String
  let subtitle: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.headline)
        .foregroundStyle(Color(.label))
      if let subtitle, !subtitle.isEmpty {
        Text(subtitle)
          .font(.subheadline)
          .foregroundStyle(Color(.secondaryLabel))
      }
    }
  }
}

struct ToolboxTile<Destination: View>: View {
  let title: String
  let subtitle: String
  let systemImage: String
  let gradient: [Color]
  @ViewBuilder var destination: Destination

  var body: some View {
    NavigationLink {
      destination
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .top) {
          Image(systemName: systemImage)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white)
          Spacer(minLength: 0)
        }

        Spacer(minLength: 0)

        VStack(alignment: .leading, spacing: 3) {
          Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
        }
      }
      .padding(14)
      .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 130)
      .background(
        LinearGradient(
          colors: gradient,
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        ),
        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
      }
      .shadow(color: .black.opacity(0.15), radius: 14, x: 0, y: 10)
    }
    .buttonStyle(.plain)
  }
}

struct ToolboxView: View {
  var body: some View {
    ZStack {
      ToolboxBackgroundView()
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          VStack(alignment: .leading, spacing: 6) {
            Text("快捷入口")
              .font(.headline)
              .foregroundStyle(Color(.label))
            Text("像「快捷指令」一样，把常用功能放在一屏")
              .font(.subheadline)
              .foregroundStyle(Color(.secondaryLabel))
          }
          .padding(.horizontal, 16)
          .padding(.top, 8)

          LazyVGrid(columns: Self.columns, spacing: 14) {
            ToolboxTile(
              title: "备忘录",
              subtitle: "文件夹 · 笔记",
              systemImage: "doc.text.fill",
              gradient: [Color(red: 0.17, green: 0.49, blue: 0.98), Color(red: 0.52, green: 0.35, blue: 0.98)]
            ) {
              MemoHomeView()
            }
            .gridCellColumns(2)

            ToolboxTile(
              title: "记账",
              subtitle: "收支 · 统计",
              systemImage: "creditcard.fill",
              gradient: [Color(red: 0.16, green: 0.76, blue: 0.62), Color(red: 0.06, green: 0.52, blue: 0.78)]
            ) {
              BookkeepingHomeView()
            }

            ToolboxTile(
              title: "提醒事项",
              subtitle: "清单 · 到期提醒",
              systemImage: "checklist",
              gradient: [Color(red: 0.99, green: 0.41, blue: 0.25), Color(red: 0.98, green: 0.26, blue: 0.45)]
            ) {
              RemindersHomeView()
            }

            ToolboxTile(
              title: "心情平复",
              subtitle: "呼吸 · 放松",
              systemImage: "wind",
              gradient: [Color(red: 0.46, green: 0.38, blue: 0.99), Color(red: 0.20, green: 0.19, blue: 0.86)]
            ) {
              MoodCalmingView()
            }
            .gridCellColumns(2)
          }
          .padding(.horizontal, 16)

          ToolboxSectionHeader(title: "思维工具", subtitle: "快速进入几个核心模块")
            .padding(.horizontal, 16)
            .padding(.top, 8)

          LazyVGrid(columns: Self.columns, spacing: 14) {
            ToolboxTile(
              title: "认知日记",
              subtitle: "ABCDEF",
              systemImage: "brain.head.profile",
              gradient: [Color(red: 0.34, green: 0.87, blue: 0.62), Color(red: 0.20, green: 0.66, blue: 0.98)]
            ) {
              CognitiveDiaryListView()
            }

            ToolboxTile(
              title: "行为分析",
              subtitle: "动机 · 约束",
              systemImage: "chart.xyaxis.line",
              gradient: [Color(red: 0.19, green: 0.62, blue: 0.98), Color(red: 0.46, green: 0.33, blue: 0.98)]
            ) {
              BehaviorAnalysisListView()
            }

            ToolboxTile(
              title: "习惯养成",
              subtitle: "计划 · 打卡",
              systemImage: "flame.fill",
              gradient: [Color(red: 0.99, green: 0.58, blue: 0.22), Color(red: 0.98, green: 0.31, blue: 0.28)]
            ) {
              HabitListView()
            }

            ToolboxTile(
              title: "人员档案",
              subtitle: "事件 · 看法",
              systemImage: "person.2.fill",
              gradient: [Color(red: 0.62, green: 0.60, blue: 0.98), Color(red: 0.31, green: 0.78, blue: 0.98)]
            ) {
              PersonListView()
            }
          }
          .padding(.horizontal, 16)

          Color.clear.frame(height: 24)
        }
        .padding(.bottom, 16)
      }
    }
    .preferredColorScheme(.light)
    .tint(Color(.systemBlue))
  }

  private static let columns: [GridItem] = [
    GridItem(.flexible(), spacing: 14),
    GridItem(.flexible(), spacing: 14),
  ]
}

struct PlaceholderListView: View {
  let title: String

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        GlassCard {
          HStack {
            Text("\(title)（Swift 重写中）")
              .font(.headline)
              .foregroundStyle(.white)
            Spacer()
          }
        }
      }
      .padding(16)
    }
  }
}

struct CognitiveDiaryRecord: Identifiable, Hashable {
  var id: Int64
  var timestamp: Date
  var adversity: String
  var beliefsJSON: String
  var consequences: String
  var disputationJSON: String
  var newEffect: String
  var isPinned: Bool

  var beliefList: [String] {
    Self.decodeList(from: beliefsJSON)
  }

  var disputationList: [String] {
    Self.decodeList(from: disputationJSON)
  }

  static func decodeList(from value: String) -> [String] {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    if let data = trimmed.data(using: .utf8),
       let list = try? JSONDecoder().decode([String].self, from: data) {
      return list
    }
    return [value]
  }

  static func encodeList(_ list: [String]) -> String {
    let normalized = list
    if let data = try? JSONEncoder().encode(normalized),
       let s = String(data: data, encoding: .utf8) {
      return s
    }
    return "[]"
  }
}

@MainActor
final class CognitiveDiaryStore: ObservableObject {
  static let shared = CognitiveDiaryStore()

  @Published var loading: Bool = false
  @Published var records: [CognitiveDiaryRecord] = []

  private let db = DatabaseManager.shared

  private init() {}

  func reload() {
    loading = true
    defer { loading = false }
    guard let items = db.readCognitiveDiaryRecords() else {
      records = []
      return
    }
    records = items
  }

  func save(record: CognitiveDiaryRecord, isNew: Bool) -> Bool {
    if isNew {
      return db.createCognitiveDiaryRecord(record)
    }
    return db.updateCognitiveDiaryRecord(record)
  }

  func delete(id: Int64) {
    _ = db.deleteCognitiveDiaryRecord(id: id)
    reload()
  }

  func togglePin(id: Int64, value: Bool) {
    _ = db.setCognitiveDiaryPinned(id: id, pinned: value)
    reload()
  }
}

struct CognitiveDiaryListView: View {
  @StateObject private var store = CognitiveDiaryStore.shared
  @State private var showingNew: Bool = false
  @State private var editingRecord: CognitiveDiaryRecord?
  @State private var deletingId: Int64?

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        if store.loading {
          ProgressView().tint(.white)
        } else if store.records.isEmpty {
          GlassCard {
            HStack {
              Text("还没有记录")
                .foregroundStyle(.white.opacity(0.9))
              Spacer()
              Button("新建") { showingNew = true }
                .foregroundStyle(.white)
            }
          }
        } else {
          ForEach(store.records) { r in
            GlassCard {
              VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                  if r.isPinned {
                    Image(systemName: "pin.fill")
                      .font(.footnote)
                      .foregroundStyle(.yellow)
                  }
                  Text(Self.dateFormatter.string(from: r.timestamp))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                  Spacer()
                  Menu {
                    Button(r.isPinned ? "取消置顶" : "置顶") {
                      store.togglePin(id: r.id, value: !r.isPinned)
                    }
                    Button("编辑") {
                      editingRecord = r
                    }
                    Button(role: .destructive) {
                      deletingId = r.id
                    } label: {
                      Text("删除")
                    }
                  } label: {
                    Image(systemName: "ellipsis")
                      .foregroundStyle(.white.opacity(0.85))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 4)
                  }
                }
                Text(r.adversity)
                  .font(.headline)
                  .foregroundStyle(.white)
                  .lineLimit(1)
                Text(r.consequences)
                  .font(.subheadline)
                  .foregroundStyle(.white.opacity(0.7))
                  .lineLimit(2)
              }
              .contentShape(Rectangle())
              .onTapGesture {
                editingRecord = r
              }
            }
          }
        }
      }
      .padding(16)
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showingNew = true
        } label: {
          Image(systemName: "plus")
        }
        .foregroundStyle(.white)
      }
    }
    .onAppear { store.reload() }
    .sheet(isPresented: $showingNew) {
      CognitiveDiaryEditView(record: nil)
    }
    .sheet(item: $editingRecord) { r in
      CognitiveDiaryDetailView(recordId: r.id)
    }
    .confirmationDialog("删除这条记录？", isPresented: Binding(get: { deletingId != nil }, set: { if !$0 { deletingId = nil } })) {
      Button("删除", role: .destructive) {
        if let id = deletingId {
          store.delete(id: id)
        }
        deletingId = nil
      }
      Button("取消", role: .cancel) {
        deletingId = nil
      }
    }
  }

  private static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd HH:mm"
    return df
  }()
}

struct CognitiveDiaryDetailView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = CognitiveDiaryStore.shared
  let recordId: Int64

  @State private var editing: Bool = false

  private var record: CognitiveDiaryRecord? {
    store.records.first(where: { $0.id == recordId })
  }

  var body: some View {
    if let r = record {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 20) {
            // Header
            Text(Self.dateFormatter.string(from: r.timestamp))
              .font(.subheadline)
              .foregroundStyle(.white.opacity(0.6))
              .frame(maxWidth: .infinity, alignment: .center)
              .padding(.top, 8)

            GlassCard {
              VStack(alignment: .leading, spacing: 24) {
                // A
                sectionView(label: "A 逆境", icon: "cloud.rain.fill", content: r.adversity, color: .red)
                Divider().background(Color.white.opacity(0.2))
                // B
                listView(label: "B 信念", icon: "brain.head.profile", items: r.beliefList, color: .orange)
                Divider().background(Color.white.opacity(0.2))
                // C
                sectionView(label: "C 情绪/结果", icon: "heart.fill", content: r.consequences, color: .yellow)
                Divider().background(Color.white.opacity(0.2))
                // D
                listView(label: "D 反驳", icon: "shield.fill", items: r.disputationList, color: .green)
                Divider().background(Color.white.opacity(0.2))
                // E
                sectionView(label: "E 新效果", icon: "sparkles", content: r.newEffect, color: .blue)
              }
              .padding(8)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("认知日记")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("编辑") { editing = true }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarLeading) {
          Button("关闭") { dismiss() }
            .foregroundStyle(.white)
        }
      }
      .sheet(isPresented: $editing) {
        CognitiveDiaryEditView(record: r)
      }
    } else {
      ProgressView().tint(.white)
        .onAppear { store.reload() }
    }
  }

  func sectionView(label: String, icon: String, content: String, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(label, systemImage: icon)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(color)
      Text(content.isEmpty ? "（无内容）" : content)
        .font(.body)
        .foregroundStyle(.white.opacity(content.isEmpty ? 0.5 : 1.0))
        .lineSpacing(6)
    }
  }

  func listView(label: String, icon: String, items: [String], color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(label, systemImage: icon)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(color)
      if items.isEmpty || (items.count == 1 && items[0].isEmpty) {
        Text("（无内容）")
          .foregroundStyle(.white.opacity(0.5))
      } else {
        ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
          HStack(alignment: .top, spacing: 10) {
            Text("\(idx + 1).")
              .font(.callout.monospacedDigit())
              .foregroundStyle(.white.opacity(0.6))
              .padding(.top, 2)
            Text(item)
              .font(.body)
              .foregroundStyle(.white)
              .lineSpacing(6)
          }
        }
      }
    }
  }

  static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateStyle = .long
    df.timeStyle = .short
    df.locale = Locale(identifier: "zh_CN")
    return df
  }()
}

struct CognitiveDiaryEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = CognitiveDiaryStore.shared

  let record: CognitiveDiaryRecord?

  @State private var adversity: String = ""
  @State private var consequences: String = ""
  @State private var newEffect: String = ""
  @State private var beliefList: [String] = [""]
  @State private var disputationList: [String] = [""]

  @State private var saving: Bool = false

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            section(title: "A 逆境") {
              multiline(text: $adversity, placeholder: "发生了什么？")
            }
            section(title: "B 信念") {
              pairEditor(list: $beliefList, placeholder: "我当时的想法…")
            }
            section(title: "C 情绪/结果") {
              multiline(text: $consequences, placeholder: "我的感受和行为…")
            }
            section(title: "D 反驳") {
              pairEditor(list: $disputationList, placeholder: "更合理的解释…")
            }
            section(title: "E 新效果") {
              multiline(text: $newEffect, placeholder: "我现在更愿意怎么想/做…")
            }
            Color.clear.frame(height: 20)
          }
          .padding(16)
        }
      }
      .navigationTitle(record == nil ? "新建" : "编辑")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(saving ? "保存中" : "保存") {
            guard !saving else { return }
            saving = true
            let now = Date()
            let newRecord = CognitiveDiaryRecord(
              id: record?.id ?? 0,
              timestamp: now,
              adversity: adversity,
              beliefsJSON: CognitiveDiaryRecord.encodeList(beliefList),
              consequences: consequences,
              disputationJSON: CognitiveDiaryRecord.encodeList(disputationList),
              newEffect: newEffect,
              isPinned: record?.isPinned ?? false
            )
            let ok = store.save(record: newRecord, isNew: record == nil)
            store.reload()
            saving = false
            if ok {
              dismiss()
            }
          }
          .foregroundStyle(.white)
        }
      }
      .onAppear {
        if let r = record {
          adversity = r.adversity
          consequences = r.consequences
          newEffect = r.newEffect
          let b = r.beliefList
          let d = r.disputationList
          let maxLen = max(max(b.count, d.count), 1)
          beliefList = (0..<maxLen).map { idx in idx < b.count ? b[idx] : "" }
          disputationList = (0..<maxLen).map { idx in idx < d.count ? d[idx] : "" }
        } else {
          beliefList = [""]
          disputationList = [""]
        }
      }
    }
  }

  private func section(title: String, @ViewBuilder content: () -> some View) -> some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.white.opacity(0.8))
        content()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func multiline(text: Binding<String>, placeholder: String) -> some View {
    TextEditor(text: text)
      .frame(minHeight: 120)
      .scrollContentBackground(.hidden)
      .padding(12)
      .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(Color.white.opacity(0.12), lineWidth: 1)
      }
      .overlay(alignment: .topLeading) {
        if text.wrappedValue.isEmpty {
          Text(placeholder)
            .foregroundStyle(.white.opacity(0.35))
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
      }
      .foregroundStyle(.white)
  }

  private func pairEditor(list: Binding<[String]>, placeholder: String) -> some View {
    VStack(spacing: 10) {
      ForEach(Array(list.wrappedValue.enumerated()), id: \.offset) { idx, _ in
        HStack(spacing: 10) {
          TextField(placeholder, text: Binding(
            get: { list.wrappedValue[idx] },
            set: { list.wrappedValue[idx] = $0 }
          ))
          .textFieldStyle(.plain)
          .padding(12)
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .stroke(Color.white.opacity(0.12), lineWidth: 1)
          }
          .foregroundStyle(.white)

          Button {
            if list.wrappedValue.count > 1 {
              list.wrappedValue.remove(at: idx)
            }
          } label: {
            Image(systemName: "minus.circle.fill")
              .foregroundStyle(list.wrappedValue.count > 1 ? .red : .white.opacity(0.2))
          }
          .disabled(list.wrappedValue.count <= 1)
        }
      }
      Button {
        list.wrappedValue.append("")
      } label: {
        HStack {
          Image(systemName: "plus.circle")
          Text("新增一条")
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
      }
      .buttonStyle(.plain)
    }
  }
}

struct BehaviorAnalysisRecord: Identifiable, Hashable {
  var id: Int64
  var timestamp: Date
  var description: String
  var motivationsJSON: String
  var motivationAnalysesJSON: String
  var constraintsJSON: String
  var refutationsJSON: String
  var isPinned: Bool

  var motivations: [String] { CognitiveDiaryRecord.decodeList(from: motivationsJSON) }
  var motivationAnalyses: [String] { CognitiveDiaryRecord.decodeList(from: motivationAnalysesJSON) }
  var constraints: [String] { CognitiveDiaryRecord.decodeList(from: constraintsJSON) }
  var refutations: [String] { CognitiveDiaryRecord.decodeList(from: refutationsJSON) }
}

@MainActor
final class BehaviorAnalysisStore: ObservableObject {
  static let shared = BehaviorAnalysisStore()

  @Published var loading: Bool = false
  @Published var records: [BehaviorAnalysisRecord] = []

  private let db = DatabaseManager.shared

  private init() {}

  func reload() {
    loading = true
    defer { loading = false }
    records = db.readBehaviorAnalysisRecords() ?? []
  }

  func save(record: BehaviorAnalysisRecord, isNew: Bool) -> Bool {
    if isNew { return db.createBehaviorAnalysisRecord(record) }
    return db.updateBehaviorAnalysisRecord(record)
  }

  func delete(id: Int64) {
    _ = db.deleteBehaviorAnalysisRecord(id: id)
    reload()
  }

  func togglePin(id: Int64, value: Bool) {
    _ = db.setBehaviorAnalysisPinned(id: id, pinned: value)
    reload()
  }
}

struct BehaviorAnalysisListView: View {
  @StateObject private var store = BehaviorAnalysisStore.shared
  @State private var showingNew: Bool = false
  @State private var selected: BehaviorAnalysisRecord?
  @State private var deletingId: Int64?

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        if store.loading {
          ProgressView().tint(.white)
        } else if store.records.isEmpty {
          GlassCard {
            HStack {
              Text("还没有记录")
                .foregroundStyle(.white.opacity(0.9))
              Spacer()
              Button("新建") { showingNew = true }
                .foregroundStyle(.white)
            }
          }
        } else {
          ForEach(store.records) { r in
            GlassCard {
              VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                  if r.isPinned {
                    Image(systemName: "pin.fill")
                      .font(.footnote)
                      .foregroundStyle(.yellow)
                  }
                  Text(Self.dateFormatter.string(from: r.timestamp))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                  Spacer()
                  Menu {
                    Button(r.isPinned ? "取消置顶" : "置顶") {
                      store.togglePin(id: r.id, value: !r.isPinned)
                    }
                    Button("编辑") {
                      selected = r
                    }
                    Button(role: .destructive) {
                      deletingId = r.id
                    } label: {
                      Text("删除")
                    }
                  } label: {
                    Image(systemName: "ellipsis")
                      .foregroundStyle(.white.opacity(0.85))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 4)
                  }
                }
                Text(r.description)
                  .font(.headline)
                  .foregroundStyle(.white)
                  .lineLimit(1)
                Text("动机 \(max(r.motivations.count, 0)) · 约束 \(max(r.constraints.count, 0))")
                  .font(.subheadline)
                  .foregroundStyle(.white.opacity(0.65))
              }
              .contentShape(Rectangle())
              .onTapGesture { selected = r }
            }
          }
        }
      }
      .padding(16)
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showingNew = true
        } label: {
          Image(systemName: "plus")
        }
        .foregroundStyle(.white)
      }
    }
    .onAppear { store.reload() }
    .sheet(isPresented: $showingNew) {
      BehaviorAnalysisEditView(record: nil)
    }
    .sheet(item: $selected) { r in
      BehaviorAnalysisDetailView(recordId: r.id)
    }
    .confirmationDialog("删除这条记录？", isPresented: Binding(get: { deletingId != nil }, set: { if !$0 { deletingId = nil } })) {
      Button("删除", role: .destructive) {
        if let id = deletingId {
          store.delete(id: id)
        }
        deletingId = nil
      }
      Button("取消", role: .cancel) {
        deletingId = nil
      }
    }
  }

  private static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd HH:mm"
    return df
  }()
}

struct BehaviorAnalysisDetailView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BehaviorAnalysisStore.shared
  let recordId: Int64

  @State private var editing: Bool = false

  private var record: BehaviorAnalysisRecord? {
    store.records.first(where: { $0.id == recordId })
  }

  var body: some View {
    if let r = record {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 20) {
            Text(Self.dateFormatter.string(from: r.timestamp))
              .font(.subheadline)
              .foregroundStyle(.white.opacity(0.6))
              .frame(maxWidth: .infinity, alignment: .center)
              .padding(.top, 8)
              
            GlassCard {
              VStack(alignment: .leading, spacing: 24) {
                // Description
                sectionView(label: "事情描述", icon: "doc.text.fill", content: r.description, color: .purple)
                Divider().background(Color.white.opacity(0.2))
                // Motivations
                listView(label: "动机", icon: "arrow.up.forward.circle.fill", items: r.motivations, color: .orange)
                Divider().background(Color.white.opacity(0.2))
                // Analysis
                listView(label: "动机分析", icon: "magnifyingglass.circle.fill", items: r.motivationAnalyses, color: .blue)
                Divider().background(Color.white.opacity(0.2))
                // Constraints
                listView(label: "约束", icon: "lock.fill", items: r.constraints, color: .red)
                Divider().background(Color.white.opacity(0.2))
                // Refutations
                listView(label: "反驳", icon: "checkmark.shield.fill", items: r.refutations, color: .green)
              }
              .padding(8)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("行为分析")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("编辑") { editing = true }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarLeading) {
          Button("关闭") { dismiss() }
            .foregroundStyle(.white)
        }
      }
      .sheet(isPresented: $editing) {
        BehaviorAnalysisEditView(record: r)
      }
    } else {
      ProgressView().tint(.white)
        .onAppear { store.reload() }
    }
  }

  func sectionView(label: String, icon: String, content: String, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(label, systemImage: icon)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(color)
      Text(content.isEmpty ? "（无内容）" : content)
        .font(.body)
        .foregroundStyle(.white.opacity(content.isEmpty ? 0.5 : 1.0))
        .lineSpacing(6)
    }
  }

  func listView(label: String, icon: String, items: [String], color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(label, systemImage: icon)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(color)
      if items.isEmpty || (items.count == 1 && items[0].isEmpty) {
        Text("（无内容）")
          .foregroundStyle(.white.opacity(0.5))
      } else {
        ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
          HStack(alignment: .top, spacing: 10) {
            Text("\(idx + 1).")
              .font(.callout.monospacedDigit())
              .foregroundStyle(.white.opacity(0.6))
              .padding(.top, 2)
            Text(item)
              .font(.body)
              .foregroundStyle(.white)
              .lineSpacing(6)
          }
        }
      }
    }
  }
  
  static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateStyle = .long
    df.timeStyle = .short
    df.locale = Locale(identifier: "zh_CN")
    return df
  }()
}

struct BehaviorAnalysisEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BehaviorAnalysisStore.shared

  let record: BehaviorAnalysisRecord?

  @State private var descriptionText: String = ""
  @State private var motivations: [String] = [""]
  @State private var motivationAnalyses: [String] = [""]
  @State private var constraints: [String] = [""]
  @State private var refutations: [String] = [""]

  @State private var saving: Bool = false

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            section(title: "事情描述") {
              multiline(text: $descriptionText, placeholder: "这件事是什么？")
            }
            section(title: "动机") {
              listEditor(list: $motivations, placeholder: "我为什么会这样做…")
            }
            section(title: "动机分析") {
              listEditor(list: $motivationAnalyses, placeholder: "动机背后的原因…")
            }
            section(title: "约束") {
              listEditor(list: $constraints, placeholder: "阻碍/限制是什么…")
            }
            section(title: "反驳") {
              listEditor(list: $refutations, placeholder: "对这些约束的反驳…")
            }
            Color.clear.frame(height: 20)
          }
          .padding(16)
        }
      }
      .navigationTitle(record == nil ? "新建" : "编辑")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(saving ? "保存中" : "保存") {
            guard !saving else { return }
            saving = true
            let now = Date()
            let r = BehaviorAnalysisRecord(
              id: record?.id ?? 0,
              timestamp: now,
              description: descriptionText,
              motivationsJSON: CognitiveDiaryRecord.encodeList(motivations),
              motivationAnalysesJSON: CognitiveDiaryRecord.encodeList(motivationAnalyses),
              constraintsJSON: CognitiveDiaryRecord.encodeList(constraints),
              refutationsJSON: CognitiveDiaryRecord.encodeList(refutations),
              isPinned: record?.isPinned ?? false
            )
            let ok = store.save(record: r, isNew: record == nil)
            store.reload()
            saving = false
            if ok { dismiss() }
          }
          .foregroundStyle(.white)
        }
      }
      .onAppear {
        if let r = record {
          descriptionText = r.description
          motivations = r.motivations
          motivationAnalyses = r.motivationAnalyses
          constraints = r.constraints
          refutations = r.refutations
          if motivations.isEmpty { motivations = [""] }
          if motivationAnalyses.isEmpty { motivationAnalyses = [""] }
          if constraints.isEmpty { constraints = [""] }
          if refutations.isEmpty { refutations = [""] }
        }
      }
    }
  }

  private func section(title: String, @ViewBuilder content: () -> some View) -> some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.white.opacity(0.8))
        content()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func multiline(text: Binding<String>, placeholder: String) -> some View {
    TextEditor(text: text)
      .frame(minHeight: 120)
      .scrollContentBackground(.hidden)
      .padding(12)
      .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(Color.white.opacity(0.12), lineWidth: 1)
      }
      .overlay(alignment: .topLeading) {
        if text.wrappedValue.isEmpty {
          Text(placeholder)
            .foregroundStyle(.white.opacity(0.35))
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
      }
      .foregroundStyle(.white)
  }

  private func listEditor(list: Binding<[String]>, placeholder: String) -> some View {
    VStack(spacing: 10) {
      ForEach(Array(list.wrappedValue.enumerated()), id: \.offset) { idx, _ in
        HStack(spacing: 10) {
          TextField(placeholder, text: Binding(
            get: { list.wrappedValue[idx] },
            set: { list.wrappedValue[idx] = $0 }
          ))
          .textFieldStyle(.plain)
          .padding(12)
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .stroke(Color.white.opacity(0.12), lineWidth: 1)
          }
          .foregroundStyle(.white)

          Button {
            if list.wrappedValue.count > 1 {
              list.wrappedValue.remove(at: idx)
            }
          } label: {
            Image(systemName: "minus.circle.fill")
              .foregroundStyle(list.wrappedValue.count > 1 ? .red : .white.opacity(0.2))
          }
          .disabled(list.wrappedValue.count <= 1)
        }
      }
      Button {
        list.wrappedValue.append("")
      } label: {
        HStack {
          Image(systemName: "plus.circle")
          Text("新增一条")
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
      }
      .buttonStyle(.plain)
    }
  }
}

enum HabitStatus: String, CaseIterable, Identifiable {
  case planned
  case inProgress
  case established

  var id: String { rawValue }

  var label: String {
    switch self {
    case .planned: return "计划养成"
    case .inProgress: return "养成中"
    case .established: return "已养成"
    }
  }

  var tint: Color {
    switch self {
    case .planned: return Color.white.opacity(0.55)
    case .inProgress: return Color.orange
    case .established: return Color.green
    }
  }
}

struct HabitAbilityItem: Codable, Hashable {
  var description: String
  var score: Int
  var status: String
  var obstacle: String
}

struct HabitPlanItem: Codable, Hashable {
  var time: String
  var action: String
}

struct HabitRecord: Identifiable, Hashable {
  var id: Int64
  var timestamp: Date
  var description: String
  var benefits: String
  var cue: String
  var abilitiesJSON: String
  var specificPlansJSON: String
  var status: HabitStatus
  var isPinned: Bool

  var abilities: [HabitAbilityItem] {
    guard let data = abilitiesJSON.data(using: .utf8),
          let list = try? JSONDecoder().decode([HabitAbilityItem].self, from: data) else { return [] }
    return list
  }

  var plans: [HabitPlanItem] {
    guard let data = specificPlansJSON.data(using: .utf8),
          let list = try? JSONDecoder().decode([HabitPlanItem].self, from: data) else { return [] }
    return list
  }

  static func encodeAbilities(_ list: [HabitAbilityItem]) -> String {
    (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
  }

  static func encodePlans(_ list: [HabitPlanItem]) -> String {
    (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
  }
}

@MainActor
final class HabitStore: ObservableObject {
  static let shared = HabitStore()

  @Published var loading: Bool = false
  @Published var records: [HabitRecord] = []

  private let db = DatabaseManager.shared

  private init() {}

  func reload() {
    loading = true
    defer { loading = false }
    records = db.readHabitRecords() ?? []
  }

  func save(record: HabitRecord, isNew: Bool) -> Bool {
    if isNew { return db.createHabitRecord(record) }
    return db.updateHabitRecord(record)
  }

  func delete(id: Int64) {
    _ = db.deleteHabitRecord(id: id)
    reload()
  }

  func togglePin(id: Int64, value: Bool) {
    _ = db.setHabitPinned(id: id, pinned: value)
    reload()
  }
}

struct HabitListView: View {
  @StateObject private var store = HabitStore.shared
  @State private var showingNew: Bool = false
  @State private var selected: HabitRecord?
  @State private var deletingId: Int64?

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        if store.loading {
          ProgressView().tint(.white)
        } else if store.records.isEmpty {
          GlassCard {
            HStack {
              Text("还没有习惯")
                .foregroundStyle(.white.opacity(0.9))
              Spacer()
              Button("新建") { showingNew = true }
                .foregroundStyle(.white)
            }
          }
        } else {
          ForEach(store.records) { r in
            GlassCard {
              VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                  if r.isPinned {
                    Image(systemName: "pin.fill")
                      .font(.footnote)
                      .foregroundStyle(.yellow)
                  }
                  Text(r.status.label)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(r.status.tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(.white)
                  Spacer()
                  Menu {
                    Button(r.isPinned ? "取消置顶" : "置顶") {
                      store.togglePin(id: r.id, value: !r.isPinned)
                    }
                    Button("编辑") { selected = r }
                    Button(role: .destructive) {
                      deletingId = r.id
                    } label: {
                      Text("删除")
                    }
                  } label: {
                    Image(systemName: "ellipsis")
                      .foregroundStyle(.white.opacity(0.85))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 4)
                  }
                }
                Text(r.description)
                  .font(.headline)
                  .foregroundStyle(.white)
                  .lineLimit(1)
                Text(r.benefits)
                  .font(.subheadline)
                  .foregroundStyle(.white.opacity(0.7))
                  .lineLimit(2)
              }
              .contentShape(Rectangle())
              .onTapGesture { selected = r }
            }
          }
        }
      }
      .padding(16)
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showingNew = true
        } label: {
          Image(systemName: "plus")
        }
        .foregroundStyle(.white)
      }
    }
    .onAppear { store.reload() }
    .sheet(isPresented: $showingNew) {
      HabitEditView(record: nil)
    }
    .sheet(item: $selected) { r in
      HabitDetailView(recordId: r.id)
    }
    .confirmationDialog("删除这个习惯？", isPresented: Binding(get: { deletingId != nil }, set: { if !$0 { deletingId = nil } })) {
      Button("删除", role: .destructive) {
        if let id = deletingId {
          store.delete(id: id)
        }
        deletingId = nil
      }
      Button("取消", role: .cancel) {
        deletingId = nil
      }
    }
  }
}

struct HabitDetailView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = HabitStore.shared
  let recordId: Int64

  @State private var editing: Bool = false

  private var record: HabitRecord? {
    store.records.first(where: { $0.id == recordId })
  }

  var body: some View {
    if let r = record {
      ScrollView {
        VStack(spacing: 12) {
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("A 习惯")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              Text(r.description)
                .foregroundStyle(.white)
            }
          }
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("B 好处")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              Text(r.benefits)
                .foregroundStyle(.white)
            }
          }
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("C 提示")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              Text(r.cue)
                .foregroundStyle(.white)
            }
          }
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("D 能力")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              if r.abilities.isEmpty {
                Text("（空）")
                  .foregroundStyle(.white.opacity(0.35))
              } else {
                ForEach(Array(r.abilities.enumerated()), id: \.offset) { idx, a in
                  VStack(alignment: .leading, spacing: 6) {
                    Text("\(idx + 1). \(a.description)")
                      .foregroundStyle(.white)
                    Text("评分 \(a.score)/100")
                      .foregroundStyle(.white.opacity(0.7))
                      .font(.footnote)
                    if !a.status.isEmpty {
                      Text("现状：\(a.status)")
                        .foregroundStyle(.white.opacity(0.7))
                        .font(.footnote)
                    }
                    if !a.obstacle.isEmpty {
                      Text("障碍：\(a.obstacle)")
                        .foregroundStyle(.white.opacity(0.7))
                        .font(.footnote)
                    }
                  }
                  .padding(.vertical, 6)
                }
              }
            }
          }
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("E 具体计划")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              if r.plans.isEmpty {
                Text("（空）")
                  .foregroundStyle(.white.opacity(0.35))
              } else {
                ForEach(Array(r.plans.enumerated()), id: \.offset) { idx, p in
                  Text("\(idx + 1). \(p.time) · \(p.action)")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }
          }
          Color.clear.frame(height: 20)
        }
        .padding(16)
      }
      .navigationTitle("习惯")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("编辑") { editing = true }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarLeading) {
          Button("关闭") { dismiss() }
            .foregroundStyle(.white)
        }
      }
      .sheet(isPresented: $editing) {
        HabitEditView(record: r)
      }
    } else {
      ProgressView().tint(.white)
        .onAppear { store.reload() }
    }
  }
}

struct HabitEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = HabitStore.shared

  let record: HabitRecord?

  @State private var descriptionText: String = ""
  @State private var benefits: String = ""
  @State private var cue: String = ""
  @State private var status: HabitStatus = .inProgress
  @State private var abilities: [HabitAbilityItem] = [HabitAbilityItem(description: "", score: 0, status: "", obstacle: "")]
  @State private var plans: [HabitPlanItem] = [HabitPlanItem(time: "", action: "")]
  @State private var saving: Bool = false

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Text("状态")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.white.opacity(0.8))
                Picker("状态", selection: $status) {
                  ForEach(HabitStatus.allCases) { s in
                    Text(s.label).tag(s)
                  }
                }
                .pickerStyle(.segmented)
              }
            }

            section(title: "A 习惯") { multiline(text: $descriptionText, placeholder: "要养成的习惯是什么？") }
            section(title: "B 好处") { multiline(text: $benefits, placeholder: "它能带来什么好处？") }
            section(title: "C 提示") { multiline(text: $cue, placeholder: "提示/触发因素是什么？") }
            section(title: "D 能力") { abilitiesEditor() }
            section(title: "E 具体计划") { plansEditor() }
            Color.clear.frame(height: 20)
          }
          .padding(16)
        }
      }
      .navigationTitle(record == nil ? "新建" : "编辑")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(saving ? "保存中" : "保存") {
            guard !saving else { return }
            saving = true
            let now = Date()
            let r = HabitRecord(
              id: record?.id ?? 0,
              timestamp: now,
              description: descriptionText,
              benefits: benefits,
              cue: cue,
              abilitiesJSON: HabitRecord.encodeAbilities(abilities),
              specificPlansJSON: HabitRecord.encodePlans(plans),
              status: status,
              isPinned: record?.isPinned ?? false
            )
            let ok = store.save(record: r, isNew: record == nil)
            store.reload()
            saving = false
            if ok { dismiss() }
          }
          .foregroundStyle(.white)
        }
      }
      .onAppear {
        if let r = record {
          descriptionText = r.description
          benefits = r.benefits
          cue = r.cue
          status = r.status
          abilities = r.abilities
          plans = r.plans
          if abilities.isEmpty { abilities = [HabitAbilityItem(description: "", score: 0, status: "", obstacle: "")] }
          if plans.isEmpty { plans = [HabitPlanItem(time: "", action: "")] }
        }
      }
    }
  }

  private func section(title: String, @ViewBuilder content: () -> some View) -> some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.white.opacity(0.8))
        content()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func multiline(text: Binding<String>, placeholder: String) -> some View {
    TextEditor(text: text)
      .frame(minHeight: 120)
      .scrollContentBackground(.hidden)
      .padding(12)
      .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(Color.white.opacity(0.12), lineWidth: 1)
      }
      .overlay(alignment: .topLeading) {
        if text.wrappedValue.isEmpty {
          Text(placeholder)
            .foregroundStyle(.white.opacity(0.35))
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
      }
      .foregroundStyle(.white)
  }

  private func abilitiesEditor() -> some View {
    VStack(spacing: 12) {
      ForEach(Array(abilities.enumerated()), id: \.offset) { idx, _ in
        GlassCard {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Text("能力 \(idx + 1)")
                .foregroundStyle(.white.opacity(0.8))
              Spacer()
              Button {
                if abilities.count > 1 {
                  abilities.remove(at: idx)
                }
              } label: {
                Image(systemName: "minus.circle.fill")
                  .foregroundStyle(abilities.count > 1 ? .red : .white.opacity(0.2))
              }
              .disabled(abilities.count <= 1)
            }
            TextField("能力描述", text: Binding(
              get: { abilities[idx].description },
              set: { abilities[idx].description = $0 }
            ))
            .textFieldStyle(.plain)
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            .foregroundStyle(.white)

            HStack {
              Text("评分 \(abilities[idx].score)")
                .foregroundStyle(.white.opacity(0.8))
              Slider(value: Binding(
                get: { Double(abilities[idx].score) },
                set: { abilities[idx].score = Int($0.rounded()) }
              ), in: 0...100, step: 1)
            }

            TextField("现状", text: Binding(
              get: { abilities[idx].status },
              set: { abilities[idx].status = $0 }
            ))
            .textFieldStyle(.plain)
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            .foregroundStyle(.white)

            TextField("障碍", text: Binding(
              get: { abilities[idx].obstacle },
              set: { abilities[idx].obstacle = $0 }
            ))
            .textFieldStyle(.plain)
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            .foregroundStyle(.white)
          }
        }
      }

      Button {
        abilities.append(HabitAbilityItem(description: "", score: 0, status: "", obstacle: ""))
      } label: {
        HStack {
          Image(systemName: "plus.circle")
          Text("新增能力")
        }
        .foregroundStyle(.white)
      }
      .buttonStyle(.plain)
    }
  }

  private func plansEditor() -> some View {
    VStack(spacing: 10) {
      ForEach(Array(plans.enumerated()), id: \.offset) { idx, _ in
        HStack(spacing: 10) {
          TextField("时间", text: Binding(
            get: { plans[idx].time },
            set: { plans[idx].time = $0 }
          ))
          .textFieldStyle(.plain)
          .padding(12)
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .stroke(Color.white.opacity(0.12), lineWidth: 1)
          }
          .foregroundStyle(.white)

          TextField("动作", text: Binding(
            get: { plans[idx].action },
            set: { plans[idx].action = $0 }
          ))
          .textFieldStyle(.plain)
          .padding(12)
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .stroke(Color.white.opacity(0.12), lineWidth: 1)
          }
          .foregroundStyle(.white)

          Button {
            if plans.count > 1 {
              plans.remove(at: idx)
            }
          } label: {
            Image(systemName: "minus.circle.fill")
              .foregroundStyle(plans.count > 1 ? .red : .white.opacity(0.2))
          }
          .disabled(plans.count <= 1)
        }
      }

      Button {
        plans.append(HabitPlanItem(time: "", action: ""))
      } label: {
        HStack {
          Image(systemName: "plus.circle")
          Text("新增计划")
        }
        .foregroundStyle(.white)
      }
      .buttonStyle(.plain)
    }
  }
}

struct PersonProfile: Identifiable, Hashable {
  var id: Int64
  var name: String
  var selfExpectations: String?
  var createdAt: Date
  var updatedAt: Date
  var sortOrder: Int
  var isPinned: Bool
  var tagColor: Int?
}

struct PersonTrait: Identifiable, Hashable {
  var id: Int64
  var personId: Int64
  var category: String
  var dimension: String
  var type: String
  var content: String
  var createdAt: Date
}

struct PersonPerception: Identifiable, Hashable {
  var id: Int64
  var personId: Int64
  var type: String
  var polarity: String
  var content: String
  var copingRemark: String?
  var createdAt: Date
}

struct PersonEvent: Identifiable, Hashable {
  var id: Int64
  var personId: Int64
  var content: String
  var eventDate: Date
  var createdAt: Date
}

@MainActor
final class PersonStore: ObservableObject {
  static let shared = PersonStore()
  @Published var loading: Bool = false
  @Published var people: [PersonProfile] = []

  private let db = DatabaseManager.shared
  private init() {}

  func reload() {
    loading = true
    defer { loading = false }
    people = db.readPersonProfiles() ?? []
  }

  func save(profile: PersonProfile, isNew: Bool) -> Bool {
    if isNew { return db.createPersonProfile(profile) }
    return db.updatePersonProfile(profile)
  }

  func delete(id: Int64) {
    _ = db.deletePersonProfile(id: id)
    reload()
  }

  func move(from source: IndexSet, to destination: Int) {
    var copy = people
    copy.move(fromOffsets: source, toOffset: destination)
    db.updatePersonSortOrders(copy)
    reload()
  }

  func togglePin(id: Int64, value: Bool) {
    guard var p = people.first(where: { $0.id == id }) else { return }
    p.isPinned = value
    _ = db.updatePersonProfile(p)
    reload()
  }
}

struct PersonListView: View {
  @StateObject private var store = PersonStore.shared
  @State private var searchText: String = ""
  @State private var showingNew: Bool = false
  @State private var selected: PersonProfile?
  @State private var deletingId: Int64?
  @State private var editMode: EditMode = .inactive

  var body: some View {
    ZStack {
      List {
        ForEach(filteredPeople) { p in
          HStack(spacing: 12) {
            Circle()
              .fill(colorForTag(p.tagColor).opacity(0.9))
              .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                if p.isPinned {
                  Image(systemName: "pin.fill")
                    .font(.footnote)
                    .foregroundStyle(.yellow)
                }
                Text(p.name)
                  .foregroundStyle(.white)
                  .font(.headline)
                  .lineLimit(1)
              }
              if let exp = p.selfExpectations, !exp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(exp)
                  .foregroundStyle(.white.opacity(0.6))
                  .font(.subheadline)
                  .lineLimit(2)
              }
            }
            Spacer()
          }
          .listRowBackground(Color.clear)
          .contentShape(Rectangle())
          .onTapGesture { selected = p }
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
              deletingId = p.id
            } label: {
              Label("删除", systemImage: "trash")
            }
            Button {
              selected = p
            } label: {
              Label("编辑", systemImage: "pencil")
            }
            .tint(.white.opacity(0.2))
          }
          .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
              store.togglePin(id: p.id, value: !p.isPinned)
            } label: {
              Label(p.isPinned ? "取消置顶" : "置顶", systemImage: "pin")
            }
            .tint(.orange)
          }
        }
        .onMove(perform: store.move)
      }
      .scrollContentBackground(.hidden)
      .background(Color.clear)
      .environment(\.editMode, $editMode)
    }
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button {
          editMode = (editMode == .active) ? .inactive : .active
        } label: {
          Image(systemName: editMode == .active ? "checkmark" : "arrow.up.arrow.down")
        }
        .foregroundStyle(.white)

        Button {
          showingNew = true
        } label: {
          Image(systemName: "plus")
        }
        .foregroundStyle(.white)
      }
    }
    .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索")
    .onAppear { store.reload() }
    .sheet(isPresented: $showingNew) {
      PersonEditView(profile: nil)
    }
    .sheet(item: $selected) { p in
      PersonDetailView(personId: p.id)
    }
    .confirmationDialog("删除这个人？", isPresented: Binding(get: { deletingId != nil }, set: { if !$0 { deletingId = nil } })) {
      Button("删除", role: .destructive) {
        if let id = deletingId { store.delete(id: id) }
        deletingId = nil
      }
      Button("取消", role: .cancel) { deletingId = nil }
    }
  }

  private var filteredPeople: [PersonProfile] {
    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return store.people
    }
    let q = searchText.lowercased()
    return store.people.filter { $0.name.lowercased().contains(q) || ($0.selfExpectations ?? "").lowercased().contains(q) }
  }

  private func colorForTag(_ value: Int?) -> Color {
    guard let v = value else { return .white.opacity(0.35) }
    return Color(
      red: Double((v >> 16) & 0xFF) / 255.0,
      green: Double((v >> 8) & 0xFF) / 255.0,
      blue: Double(v & 0xFF) / 255.0
    )
  }
}

struct PersonEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = PersonStore.shared

  let profile: PersonProfile?

  @State private var name: String = ""
  @State private var expectations: String = ""
  @State private var pinned: Bool = false
  @State private var tagColor: Color = .white.opacity(0.35)
  @State private var saving: Bool = false

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Text("姓名")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.white.opacity(0.8))
                TextField("输入姓名", text: $name)
                  .textFieldStyle(.plain)
                  .padding(12)
                  .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                  .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                      .stroke(Color.white.opacity(0.12), lineWidth: 1)
                  }
                  .foregroundStyle(.white)
              }
            }

            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Text("自我期待")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.white.opacity(0.8))
                TextEditor(text: $expectations)
                  .frame(minHeight: 120)
                  .scrollContentBackground(.hidden)
                  .padding(12)
                  .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                  .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                      .stroke(Color.white.opacity(0.12), lineWidth: 1)
                  }
                  .foregroundStyle(.white)
              }
            }

            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $pinned) {
                  Text("置顶")
                    .foregroundStyle(.white.opacity(0.9))
                }
                .tint(.white)

                ColorPicker("标签颜色", selection: $tagColor, supportsOpacity: false)
                  .foregroundStyle(.white.opacity(0.9))
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(profile == nil ? "新建" : "编辑")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(saving ? "保存中" : "保存") {
            guard !saving else { return }
            saving = true
            let now = Date()
            let p = PersonProfile(
              id: profile?.id ?? 0,
              name: name,
              selfExpectations: expectations.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : expectations,
              createdAt: profile?.createdAt ?? now,
              updatedAt: now,
              sortOrder: profile?.sortOrder ?? 0,
              isPinned: pinned,
              tagColor: encodeRGB(tagColor)
            )
            let ok = store.save(profile: p, isNew: profile == nil)
            store.reload()
            saving = false
            if ok { dismiss() }
          }
          .foregroundStyle(.white)
        }
      }
      .onAppear {
        if let p = profile {
          name = p.name
          expectations = p.selfExpectations ?? ""
          pinned = p.isPinned
          tagColor = decodeRGB(p.tagColor)
        }
      }
    }
  }

  private func encodeRGB(_ color: Color) -> Int? {
    let ui = UIColor(color)
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    return (Int(r * 255) << 16) | (Int(g * 255) << 8) | Int(b * 255)
  }

  private func decodeRGB(_ value: Int?) -> Color {
    guard let v = value else { return .white.opacity(0.35) }
    return Color(
      red: Double((v >> 16) & 0xFF) / 255.0,
      green: Double((v >> 8) & 0xFF) / 255.0,
      blue: Double(v & 0xFF) / 255.0
    )
  }
}

@MainActor
final class PersonDetailStore: ObservableObject {
  @Published var traits: [PersonTrait] = []
  @Published var perceptions: [PersonPerception] = []
  @Published var events: [PersonEvent] = []

  private let db = DatabaseManager.shared
  let personId: Int64

  init(personId: Int64) {
    self.personId = personId
    reloadAll()
  }

  func reloadAll() {
    traits = db.readPersonTraits(personId: personId)
    perceptions = db.readPersonPerceptions(personId: personId)
    events = db.readPersonEvents(personId: personId)
  }

  func addTrait(category: String, dimension: String, type: String, content: String) {
    let t = PersonTrait(id: 0, personId: personId, category: category, dimension: dimension, type: type, content: content, createdAt: Date())
    _ = db.createPersonTrait(t)
    reloadAll()
  }

  func deleteTrait(id: Int64) {
    _ = db.deletePersonTrait(id: id)
    reloadAll()
  }

  func addPerception(type: String, polarity: String, content: String, copingRemark: String?) {
    let p = PersonPerception(id: 0, personId: personId, type: type, polarity: polarity, content: content, copingRemark: copingRemark, createdAt: Date())
    _ = db.createPersonPerception(p)
    reloadAll()
  }

  func deletePerception(id: Int64) {
    _ = db.deletePersonPerception(id: id)
    reloadAll()
  }

  func addEvent(content: String, eventDate: Date) {
    let e = PersonEvent(id: 0, personId: personId, content: content, eventDate: eventDate, createdAt: Date())
    _ = db.createPersonEvent(e)
    reloadAll()
  }

  func deleteEvent(id: Int64) {
    _ = db.deletePersonEvent(id: id)
    reloadAll()
  }
}

struct PersonDetailView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var people = PersonStore.shared
  @StateObject private var detailStore: PersonDetailStore
  let personId: Int64

  @State private var tab: Int = 0
  @State private var showingEdit: Bool = false
  @State private var showingAddTrait: Bool = false
  @State private var showingAddPerception: Bool = false
  @State private var showingAddEvent: Bool = false

  init(personId: Int64) {
    self.personId = personId
    _detailStore = StateObject(wrappedValue: PersonDetailStore(personId: personId))
  }

  private var profile: PersonProfile? {
    people.people.first(where: { $0.id == personId })
  }

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        VStack(spacing: 0) {
          // Header
          if let p = profile {
            VStack(spacing: 12) {
              Circle()
                .fill(Color(hex: p.tagColor ?? 0x0A84FF))
                .frame(width: 80, height: 80)
                .overlay {
                  Text(p.name.prefix(1))
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.white)
                }
                .shadow(radius: 10)
              
              Text(p.name)
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
            }
            .padding(.top, 20)
            .padding(.bottom, 20)
          }

          Picker("", selection: $tab) {
            Text("注意").tag(0)
            Text("事件").tag(1)
            Text("性格").tag(2)
            Text("看法").tag(3)
            Text("期待").tag(4)
          }
          .pickerStyle(.segmented)
          .padding(.horizontal, 16)
          .padding(.bottom, 16)

          ScrollView {
            VStack(spacing: 16) {
              switch tab {
              case 0: notesTab
              case 1: eventsTab
              case 2: traitsTab
              case 3: perceptionsTab
              case 4: expectationsTab
              default: notesTab
              }
              Color.clear.frame(height: 80)
            }
            .padding(16)
          }
        }
      }
      .navigationTitle(profile?.name ?? "人员")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("关闭") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button("编辑") { showingEdit = true }
            .foregroundStyle(.white)
          if tab == 1 {
            Button { showingAddEvent = true } label: { Image(systemName: "plus") }
              .foregroundStyle(.white)
          } else if tab == 2 {
            Button { showingAddTrait = true } label: { Image(systemName: "plus") }
              .foregroundStyle(.white)
          } else if tab == 3 {
            Button { showingAddPerception = true } label: { Image(systemName: "plus") }
              .foregroundStyle(.white)
          }
        }
      }
      .onAppear {
        people.reload()
        detailStore.reloadAll()
      }
      .sheet(isPresented: $showingEdit) {
        PersonEditView(profile: profile)
      }
      .sheet(isPresented: $showingAddTrait) {
        AddTraitView(onSave: { category, dimension, type, content in
          detailStore.addTrait(category: category, dimension: dimension, type: type, content: content)
        })
      }
      .sheet(isPresented: $showingAddPerception) {
        AddPerceptionView(onSave: { type, polarity, content, coping in
          detailStore.addPerception(type: type, polarity: polarity, content: content, copingRemark: coping)
        })
      }
      .sheet(isPresented: $showingAddEvent) {
        AddEventView(onSave: { content, date in
          detailStore.addEvent(content: content, eventDate: date)
        })
      }
    }
  }

  private var notesTab: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Label("注意事项", systemImage: "exclamationmark.triangle.fill")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(.yellow)
        Text("（该页将汇总你的注意事项、重要提醒等）")
          .foregroundStyle(.white.opacity(0.7))
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(8)
    }
  }

  private var eventsTab: some View {
    VStack(spacing: 0) {
      if detailStore.events.isEmpty {
        Text("还没有事件")
          .foregroundStyle(.white.opacity(0.35))
          .padding(.top, 40)
      } else {
        ForEach(detailStore.events) { e in
          HStack(alignment: .top, spacing: 16) {
            // Timeline line
            VStack(spacing: 0) {
              Circle().fill(Color.blue).frame(width: 10, height: 10)
              Rectangle().fill(Color.white.opacity(0.2)).frame(width: 2)
            }
            .padding(.top, 6)
            
            // Content
            VStack(alignment: .leading, spacing: 6) {
              Text(Self.eventFormatter.string(from: e.eventDate))
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.6))
              
              Text(e.content)
                .font(.body)
                .foregroundStyle(.white)
                .padding(12)
                .background(Color.white.opacity(0.1))
                .cornerRadius(12)
                .contextMenu {
                  Button(role: .destructive) {
                    detailStore.deleteEvent(id: e.id)
                  } label: { Label("删除", systemImage: "trash") }
                }
            }
            .padding(.bottom, 24)
            
            Spacer()
          }
        }
      }
    }
  }

  private var traitsTab: some View {
    VStack(spacing: 12) {
      if detailStore.traits.isEmpty {
        Text("还没有条目")
          .foregroundStyle(.white.opacity(0.35))
          .padding(.top, 40)
      } else {
        ForEach(detailStore.traits) { t in
          GlassCard {
            HStack(alignment: .top) {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                  Text(t.category)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.6))
                    .cornerRadius(6)
                    .foregroundStyle(.white)
                  Text(t.dimension)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                  Spacer()
                  Text(t.type)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
                }
                Text(t.content)
                  .font(.body)
                  .foregroundStyle(.white)
              }
              Spacer()
            }
            .padding(4)
          }
          .contextMenu {
            Button(role: .destructive) {
              detailStore.deleteTrait(id: t.id)
            } label: { Label("删除", systemImage: "trash") }
          }
        }
      }
    }
  }

  private var perceptionsTab: some View {
    VStack(spacing: 12) {
      if detailStore.perceptions.isEmpty {
        Text("还没有条目")
          .foregroundStyle(.white.opacity(0.35))
          .padding(.top, 40)
      } else {
        ForEach(detailStore.perceptions) { p in
          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Text(p.type)
                  .font(.caption.weight(.bold))
                  .padding(.horizontal, 8)
                  .padding(.vertical, 4)
                  .background(Color.purple.opacity(0.6))
                  .cornerRadius(6)
                  .foregroundStyle(.white)
                Spacer()
                Image(systemName: p.polarity == "positive" ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                  .foregroundStyle(p.polarity == "positive" ? .green : .red)
              }
              
              Text(p.content)
                .font(.body)
                .foregroundStyle(.white)
              
              if let coping = p.copingRemark, !coping.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Divider().background(Color.white.opacity(0.2))
                HStack(alignment: .top, spacing: 6) {
                  Image(systemName: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 2)
                  Text(coping)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
                }
              }
            }
            .padding(4)
          }
          .contextMenu {
            Button(role: .destructive) {
              detailStore.deletePerception(id: p.id)
            } label: { Label("删除", systemImage: "trash") }
          }
        }
      }
    }
  }
  
  private var expectationsTab: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Label("期待管理", systemImage: "star.fill")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(.orange)
        Text("（该页将管理你对该人员的期待与调整）")
          .foregroundStyle(.white.opacity(0.7))
      }
      .padding(8)
    }
  }
  
  static let eventFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateStyle = .long
    df.timeStyle = .none
    return df
  }()
}

struct AddTraitView: View {
  @Environment(\.dismiss) private var dismiss
  var onSave: (String, String, String, String) -> Void

  @State private var category: String = "性格"
  @State private var dimension: String = ""
  @State private var type: String = ""
  @State private var content: String = ""

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                TextField("分类（例如：性格/能力）", text: $category)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                TextField("维度（例如：外向/执行力）", text: $dimension)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                TextField("类型（例如：优点/缺点）", text: $type)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
              }
            }
            GlassCard {
              TextEditor(text: $content)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("新增条目")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            onSave(category, dimension, type, content)
            dismiss()
          }
          .foregroundStyle(.white)
        }
      }
    }
  }
}

struct AddPerceptionView: View {
  @Environment(\.dismiss) private var dismiss
  var onSave: (String, String, String, String?) -> Void

  @State private var type: String = "评价"
  @State private var polarity: String = "中性"
  @State private var content: String = ""
  @State private var coping: String = ""

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                TextField("类型（例如：看法/评价）", text: $type)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                TextField("极性（正面/负面/中性）", text: $polarity)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
              }
            }
            GlassCard {
              TextEditor(text: $content)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
            }
            GlassCard {
              TextEditor(text: $coping)
                .frame(minHeight: 120)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
                .overlay(alignment: .topLeading) {
                  if coping.isEmpty {
                    Text("应对备注（可选）")
                      .foregroundStyle(.white.opacity(0.35))
                      .padding(18)
                  }
                }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("新增看法")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            onSave(type, polarity, content, coping.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : coping)
            dismiss()
          }
          .foregroundStyle(.white)
        }
      }
    }
  }
}

struct AddEventView: View {
  @Environment(\.dismiss) private var dismiss
  var onSave: (String, Date) -> Void

  @State private var content: String = ""
  @State private var date: Date = Date()

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              DatePicker("日期", selection: $date, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .tint(.white)
            }
            GlassCard {
              TextEditor(text: $content)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("新增事件")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            onSave(content, date)
            dismiss()
          }
          .foregroundStyle(.white)
        }
      }
    }
  }
}

// MARK: - Bookkeeping Models

struct BkAccount: Identifiable, Hashable {
  var id: Int64
  var bookId: Int64
  var name: String
  var currency: String
  var iconKey: String?
  var sortOrder: Int
  var isActive: Bool
  var createdAt: Date
  var updatedAt: Date
}

struct BkCategory: Identifiable, Hashable {
  var id: Int64
  var bookId: Int64
  var type: String // "income" or "expense"
  var name: String
  var iconKey: String?
  var sortOrder: Int
  var isActive: Bool
  var createdAt: Date
  var updatedAt: Date
}

struct BkTransaction: Identifiable, Hashable {
  var id: Int64
  var bookId: Int64
  var type: String
  var amount: Double
  var categoryId: Int64
  var accountId: Int64
  var occurredAt: Date
  var note: String?
  var isLargeExpense: Bool
  var isFrequent: Bool
  var deletedAt: Date?
  var createdAt: Date
  var updatedAt: Date
}

// MARK: - DatabaseManager Extension for Bookkeeping

extension DatabaseManager {
  func readBkAccounts() -> [BkAccount] {
    guard let db else { return [] }
    let sql = "SELECT id, book_id, name, currency, icon_key, sort_order, is_active, created_at, updated_at FROM bk_accounts ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    
    var items: [BkAccount] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BkAccount(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        name: String(cString: sqlite3_column_text(stmt, 2)),
        currency: String(cString: sqlite3_column_text(stmt, 3)),
        iconKey: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
        sortOrder: Int(sqlite3_column_int(stmt, 5)),
        isActive: sqlite3_column_int(stmt, 6) == 1,
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 7))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 8))) ?? Date()
      ))
    }
    return items
  }
  
  func createBkAccount(_ item: BkAccount) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO bk_accounts (book_id, name, currency, icon_key, sort_order, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    sqlite3_bind_int64(stmt, 1, item.bookId)
    bindText(stmt, 2, item.name)
    bindText(stmt, 3, item.currency)
    bindText(stmt, 4, item.iconKey ?? "")
    sqlite3_bind_int(stmt, 5, Int32(item.sortOrder))
    sqlite3_bind_int(stmt, 6, item.isActive ? 1 : 0)
    bindText(stmt, 7, now)
    bindText(stmt, 8, now)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func readBkCategories() -> [BkCategory] {
    guard let db else { return [] }
    let sql = "SELECT id, book_id, type, name, icon_key, sort_order, is_active, created_at, updated_at FROM bk_categories ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    
    var items: [BkCategory] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BkCategory(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        type: String(cString: sqlite3_column_text(stmt, 2)),
        name: String(cString: sqlite3_column_text(stmt, 3)),
        iconKey: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
        sortOrder: Int(sqlite3_column_int(stmt, 5)),
        isActive: sqlite3_column_int(stmt, 6) == 1,
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 7))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 8))) ?? Date()
      ))
    }
    return items
  }
  
  func createBkCategory(_ item: BkCategory) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO bk_categories (book_id, type, name, icon_key, sort_order, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    sqlite3_bind_int64(stmt, 1, item.bookId)
    bindText(stmt, 2, item.type)
    bindText(stmt, 3, item.name)
    bindText(stmt, 4, item.iconKey ?? "")
    sqlite3_bind_int(stmt, 5, Int32(item.sortOrder))
    sqlite3_bind_int(stmt, 6, item.isActive ? 1 : 0)
    bindText(stmt, 7, now)
    bindText(stmt, 8, now)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func readBkTransactions() -> [BkTransaction] {
    guard let db else { return [] }
    let sql = "SELECT id, book_id, type, amount, category_id, account_id, occurred_at, note, is_large_expense, is_frequent, deleted_at, created_at, updated_at FROM bk_transactions WHERE deleted_at IS NULL ORDER BY datetime(occurred_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    
    var items: [BkTransaction] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let delStr = sqlite3_column_text(stmt, 10).map { String(cString: $0) }
      items.append(BkTransaction(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        type: String(cString: sqlite3_column_text(stmt, 2)),
        amount: sqlite3_column_double(stmt, 3),
        categoryId: sqlite3_column_int64(stmt, 4),
        accountId: sqlite3_column_int64(stmt, 5),
        occurredAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 6))) ?? Date(),
        note: sqlite3_column_text(stmt, 7).map { String(cString: $0) },
        isLargeExpense: sqlite3_column_int(stmt, 8) == 1,
        isFrequent: sqlite3_column_int(stmt, 9) == 1,
        deletedAt: delStr != nil ? iso.date(from: delStr!) : nil,
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 11))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 12))) ?? Date()
      ))
    }
    return items
  }
  
  func createBkTransaction(_ item: BkTransaction) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO bk_transactions (book_id, type, amount, category_id, account_id, occurred_at, note, is_large_expense, is_frequent, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    sqlite3_bind_int64(stmt, 1, item.bookId)
    bindText(stmt, 2, item.type)
    sqlite3_bind_double(stmt, 3, item.amount)
    sqlite3_bind_int64(stmt, 4, item.categoryId)
    sqlite3_bind_int64(stmt, 5, item.accountId)
    bindText(stmt, 6, ISO8601DateFormatter().string(from: item.occurredAt))
    bindText(stmt, 7, item.note ?? "")
    sqlite3_bind_int(stmt, 8, item.isLargeExpense ? 1 : 0)
    sqlite3_bind_int(stmt, 9, item.isFrequent ? 1 : 0)
    bindText(stmt, 10, now)
    bindText(stmt, 11, now)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func deleteBkTransaction(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE bk_transactions SET deleted_at = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    bindText(stmt, 1, ISO8601DateFormatter().string(from: Date()))
    sqlite3_bind_int64(stmt, 2, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
}

// MARK: - Bookkeeping Store & Views

@MainActor
final class BookkeepingStore: ObservableObject {
  static let shared = BookkeepingStore()
  @Published var transactions: [BkTransaction] = []
  @Published var categories: [BkCategory] = []
  @Published var accounts: [BkAccount] = []
  @Published var loading: Bool = false
  
  private let db = DatabaseManager.shared
  
  private init() {
    Task { reloadAll() }
  }
  
  func reloadAll() {
    loading = true
    defer { loading = false }
    transactions = db.readBkTransactions()
    categories = db.readBkCategories()
    accounts = db.readBkAccounts()
    
    // Seed defaults if empty
    if categories.isEmpty { seedCategories() }
    if accounts.isEmpty { seedAccounts() }
  }
  
  func seedCategories() {
    let defaults = [
      ("expense", "餐饮"), ("expense", "交通"), ("expense", "购物"), ("expense", "居住"),
      ("income", "工资"), ("income", "奖金"), ("income", "投资")
    ]
    for (type, name) in defaults {
      _ = db.createBkCategory(BkCategory(id: 0, bookId: 1, type: type, name: name, iconKey: nil, sortOrder: 0, isActive: true, createdAt: Date(), updatedAt: Date()))
    }
    categories = db.readBkCategories()
  }
  
  func seedAccounts() {
    let defaults = ["现金", "银行卡", "微信", "支付宝"]
    for name in defaults {
      _ = db.createBkAccount(BkAccount(id: 0, bookId: 1, name: name, currency: "CNY", iconKey: nil, sortOrder: 0, isActive: true, createdAt: Date(), updatedAt: Date()))
    }
    accounts = db.readBkAccounts()
  }
  
  func addTransaction(_ t: BkTransaction) {
    _ = db.createBkTransaction(t)
    reloadAll()
  }

  func updateTransaction(_ t: BkTransaction) {
    _ = db.updateBkTransaction(t)
    reloadAll()
  }
  
  func deleteTransaction(id: Int64) {
    _ = db.deleteBkTransaction(id: id)
    reloadAll()
  }

  func updateCategory(_ c: BkCategory) {
    _ = db.updateBkCategory(c)
    categories = db.readBkCategories()
  }

  func updateAccount(_ a: BkAccount) {
    _ = db.updateBkAccount(a)
    accounts = db.readBkAccounts()
  }
  
  func categoryName(id: Int64) -> String {
    categories.first(where: { $0.id == id })?.name ?? "未知分类"
  }
  
  func accountName(id: Int64) -> String {
    accounts.first(where: { $0.id == id })?.name ?? "未知账户"
  }
}

@MainActor
struct BookkeepingHomeView: View {
  @StateObject private var store = BookkeepingStore.shared
  @State private var showingAdd: Bool = false
  @State private var editing: BkTransaction?
  
  var body: some View {
    ZStack {
      GlassBackgroundView()
      ScrollView {
        VStack(spacing: 12) {
          // Balance Card
          GlassCard {
            VStack(alignment: .leading, spacing: 8) {
              Text("本月收支")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
              HStack {
                VStack(alignment: .leading) {
                  Text("收入")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                  Text(String(format: "%.2f", monthIncome))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.green)
                }
                Spacer()
                VStack(alignment: .trailing) {
                  Text("支出")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                  Text(String(format: "%.2f", monthExpense))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                }
              }
            }
          }
          
          GlassCard {
            HStack(spacing: 14) {
              NavigationLink {
                BookkeepingTransactionsView()
              } label: {
                Label("流水", systemImage: "list.bullet")
                  .foregroundStyle(.white)
              }
              Spacer()
              NavigationLink {
                BookkeepingBalanceSheetView()
              } label: {
                Label("资产负债表", systemImage: "tablecells")
                  .foregroundStyle(.white)
              }
            }
          }

          // Transaction List
          if store.transactions.isEmpty {
            GlassCard {
              Text("暂无记录")
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding()
            }
          } else {
            ForEach(store.transactions.prefix(20)) { t in
              GlassCard {
                HStack {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(store.categoryName(id: t.categoryId))
                      .font(.headline)
                      .foregroundStyle(.white)
                    Text("\(Self.dateFormatter.string(from: t.occurredAt)) · \(store.accountName(id: t.accountId))")
                      .font(.caption)
                      .foregroundStyle(.white.opacity(0.6))
                  }
                  Spacer()
                  Text(String(format: "%.2f", t.amount))
                    .font(.headline)
                    .foregroundStyle(t.type == "income" ? .green : .white)
                }
                .contentShape(Rectangle())
                .onTapGesture { editing = t }
              }
            }
          }
        }
        .padding(16)
      }
    }
    .navigationTitle("记账")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        NavigationLink {
          BookkeepingSettingsView()
        } label: {
          Image(systemName: "gearshape")
        }
        .foregroundStyle(.white)
        Button { showingAdd = true } label: { Image(systemName: "plus") }
          .foregroundStyle(.white)
      }
    }
    .sheet(isPresented: $showingAdd) {
      BookkeepingTransactionEditView(transaction: nil)
    }
    .sheet(item: $editing) { tx in
      BookkeepingTransactionEditView(transaction: tx)
    }
  }
  
  var monthIncome: Double {
    store.transactions.filter { $0.type == "income" }.reduce(0) { $0 + $1.amount }
  }
  
  var monthExpense: Double {
    store.transactions.filter { $0.type == "expense" }.reduce(0) { $0 + $1.amount }
  }
  
  static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "MM-dd HH:mm"
    return df
  }()
}

struct BookkeepingAddView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BookkeepingStore.shared
  
  @State private var type: String = "expense"
  @State private var amount: String = ""
  @State private var selectedCategory: Int64?
  @State private var selectedAccount: Int64?
  @State private var date: Date = Date()
  @State private var note: String = ""
  @FocusState private var amountFocused: Bool
  
  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 16) {
            Picker("类型", selection: $type) {
              Text("支出").tag("expense")
              Text("收入").tag("income")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            
            GlassCard {
              TextField("0.00", text: $amount)
                .keyboardType(.decimalPad)
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .focused($amountFocused)
            }
            
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Text("分类")
                  .font(.caption)
                  .foregroundStyle(.white.opacity(0.7))
                ScrollView(.horizontal, showsIndicators: false) {
                  HStack {
                    ForEach(store.categories.filter { $0.type == type }) { c in
                      Button {
                        selectedCategory = c.id
                      } label: {
                        Text(c.name)
                          .padding(.horizontal, 12)
                          .padding(.vertical, 8)
                          .background(selectedCategory == c.id ? Color.blue : Color.white.opacity(0.1))
                          .cornerRadius(8)
                          .foregroundStyle(.white)
                      }
                    }
                  }
                }
              }
            }
            
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                Text("账户")
                  .font(.caption)
                  .foregroundStyle(.white.opacity(0.7))
                ScrollView(.horizontal, showsIndicators: false) {
                  HStack {
                    ForEach(store.accounts) { a in
                      Button {
                        selectedAccount = a.id
                      } label: {
                        Text(a.name)
                          .padding(.horizontal, 12)
                          .padding(.vertical, 8)
                          .background(selectedAccount == a.id ? Color.blue : Color.white.opacity(0.1))
                          .cornerRadius(8)
                          .foregroundStyle(.white)
                      }
                    }
                  }
                }
              }
            }
            
            GlassCard {
              DatePicker("日期", selection: $date)
                .foregroundStyle(.white)
                .tint(.white)
            }
            
            GlassCard {
              TextField("备注", text: $note)
                .foregroundStyle(.white)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("记一笔")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            save()
          }
          .foregroundStyle(.white)
          .disabled(amount.isEmpty || selectedCategory == nil || selectedAccount == nil)
        }
      }
      .onAppear {
        amountFocused = true
        if let firstCat = store.categories.first(where: { $0.type == type }) {
          selectedCategory = firstCat.id
        }
        if let firstAcc = store.accounts.first {
          selectedAccount = firstAcc.id
        }
      }
      .onChange(of: type) { _, newType in
        if let firstCat = store.categories.first(where: { $0.type == newType }) {
          selectedCategory = firstCat.id
        }
      }
    }
  }
  
  func save() {
    guard let amt = Double(amount), let catId = selectedCategory, let accId = selectedAccount else { return }
    let t = BkTransaction(
      id: 0,
      bookId: 1,
      type: type,
      amount: amt,
      categoryId: catId,
      accountId: accId,
      occurredAt: date,
      note: note,
      isLargeExpense: false,
      isFrequent: true,
      deletedAt: nil,
      createdAt: Date(),
      updatedAt: Date()
    )
    store.addTransaction(t)
    dismiss()
  }
}

// MARK: - Memo Models

struct MemoFolder: Identifiable, Hashable {
  var id: Int64
  var name: String
  var createdAt: Date
  var updatedAt: Date
  var isPinned: Bool
}

struct MemoNote: Identifiable, Hashable {
  var id: Int64
  var folderId: Int64
  var title: String
  var content: String
  var createdAt: Date
  var updatedAt: Date
  var isPinned: Bool
  var sortOrder: Int
}

// MARK: - DatabaseManager Extension for Memo

extension DatabaseManager {
  func readMemoFolders() -> [MemoFolder] {
    guard let db else { return [] }
    let sql = "SELECT id, name, created_at, updated_at, is_pinned FROM diary_folders ORDER BY is_pinned DESC, datetime(updated_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    
    var items: [MemoFolder] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(MemoFolder(
        id: sqlite3_column_int64(stmt, 0),
        name: String(cString: sqlite3_column_text(stmt, 1)),
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 2))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 3))) ?? Date(),
        isPinned: sqlite3_column_int(stmt, 4) == 1
      ))
    }
    return items
  }
  
  func createMemoFolder(name: String) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO diary_folders (name, created_at, updated_at, is_pinned) VALUES (?, ?, ?, 0);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, name)
    bindText(stmt, 2, now)
    bindText(stmt, 3, now)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func updateMemoFolder(_ folder: MemoFolder) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE diary_folders SET name = ?, updated_at = ?, is_pinned = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, folder.name)
    bindText(stmt, 2, now)
    sqlite3_bind_int(stmt, 3, folder.isPinned ? 1 : 0)
    sqlite3_bind_int64(stmt, 4, folder.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func deleteMemoFolder(id: Int64) -> Bool {
    guard let db else { return false }
    _ = exec("BEGIN;")
    // Delete notes first
    let delNotes = "DELETE FROM diary_notes WHERE folder_id = ?;"
    var stmt1: OpaquePointer?
    if sqlite3_prepare_v2(db, delNotes, -1, &stmt1, nil) == SQLITE_OK {
      sqlite3_bind_int64(stmt1, 1, id)
      sqlite3_step(stmt1)
      sqlite3_finalize(stmt1)
    }
    
    let delFolder = "DELETE FROM diary_folders WHERE id = ?;"
    var stmt2: OpaquePointer?
    var success = false
    if sqlite3_prepare_v2(db, delFolder, -1, &stmt2, nil) == SQLITE_OK {
      sqlite3_bind_int64(stmt2, 1, id)
      success = sqlite3_step(stmt2) == SQLITE_DONE
      sqlite3_finalize(stmt2)
    }
    
    if success {
      _ = exec("COMMIT;")
    } else {
      _ = exec("ROLLBACK;")
    }
    return success
  }
  
  func readMemoNotes(folderId: Int64) -> [MemoNote] {
    guard let db else { return [] }
    let sql = "SELECT id, folder_id, title, content, created_at, updated_at, is_pinned, sort_order FROM diary_notes WHERE folder_id = ? ORDER BY is_pinned DESC, sort_order ASC, datetime(updated_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, folderId)
    
    var items: [MemoNote] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(MemoNote(
        id: sqlite3_column_int64(stmt, 0),
        folderId: sqlite3_column_int64(stmt, 1),
        title: String(cString: sqlite3_column_text(stmt, 2)),
        content: String(cString: sqlite3_column_text(stmt, 3)),
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 4))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 5))) ?? Date(),
        isPinned: sqlite3_column_int(stmt, 6) == 1,
        sortOrder: Int(sqlite3_column_int(stmt, 7))
      ))
    }
    return items
  }
  
  func createMemoNote(_ note: MemoNote) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO diary_notes (folder_id, title, content, created_at, updated_at, is_pinned, sort_order) VALUES (?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    sqlite3_bind_int64(stmt, 1, note.folderId)
    bindText(stmt, 2, note.title)
    bindText(stmt, 3, note.content)
    bindText(stmt, 4, now)
    bindText(stmt, 5, now)
    sqlite3_bind_int(stmt, 6, note.isPinned ? 1 : 0)
    sqlite3_bind_int(stmt, 7, Int32(note.sortOrder))
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func updateMemoNote(_ note: MemoNote) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE diary_notes SET title = ?, content = ?, updated_at = ?, is_pinned = ?, sort_order = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, note.title)
    bindText(stmt, 2, note.content)
    bindText(stmt, 3, now)
    sqlite3_bind_int(stmt, 4, note.isPinned ? 1 : 0)
    sqlite3_bind_int(stmt, 5, Int32(note.sortOrder))
    sqlite3_bind_int64(stmt, 6, note.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
  
  func deleteMemoNote(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM diary_notes WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
}

// MARK: - Memo Store & Views

@MainActor
final class MemoStore: ObservableObject {
  static let shared = MemoStore()
  @Published var folders: [MemoFolder] = []
  @Published var loading: Bool = false
  
  private let db = DatabaseManager.shared
  
  private init() {
    reloadFolders()
  }
  
  func reloadFolders() {
    loading = true
    defer { loading = false }
    folders = db.readMemoFolders()
  }
  
  func createFolder(name: String) {
    _ = db.createMemoFolder(name: name)
    reloadFolders()
  }
  
  func updateFolder(_ folder: MemoFolder) {
    _ = db.updateMemoFolder(folder)
    reloadFolders()
  }
  
  func deleteFolder(id: Int64) {
    _ = db.deleteMemoFolder(id: id)
    reloadFolders()
  }
}

@MainActor
final class MemoDetailStore: ObservableObject {
  @Published var notes: [MemoNote] = []
  @Published var loading: Bool = false
  let folderId: Int64
  private let db = DatabaseManager.shared
  
  init(folderId: Int64) {
    self.folderId = folderId
    reloadNotes()
  }
  
  func reloadNotes() {
    loading = true
    defer { loading = false }
    notes = db.readMemoNotes(folderId: folderId)
  }
  
  func createNote(title: String, content: String) {
    let note = MemoNote(id: 0, folderId: folderId, title: title, content: content, createdAt: Date(), updatedAt: Date(), isPinned: false, sortOrder: 0)
    _ = db.createMemoNote(note)
    reloadNotes()
  }
  
  func updateNote(_ note: MemoNote) {
    _ = db.updateMemoNote(note)
    reloadNotes()
  }
  
  func deleteNote(id: Int64) {
    _ = db.deleteMemoNote(id: id)
    reloadNotes()
  }
  
  func togglePin(note: MemoNote) {
    var n = note
    n.isPinned.toggle()
    updateNote(n)
  }
}

struct MemoHomeView: View {
  @StateObject private var store = MemoStore.shared
  @State private var showingAdd: Bool = false
  @State private var newFolderName: String = ""
  @State private var editingFolder: MemoFolder?
  
  var body: some View {
    ZStack {
      GlassBackgroundView()
      
      if store.folders.isEmpty {
        VStack {
          Image(systemName: "folder")
            .font(.largeTitle)
            .foregroundStyle(.white.opacity(0.3))
          Text("没有文件夹")
            .foregroundStyle(.white.opacity(0.5))
        }
      } else {
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
            ForEach(store.folders) { folder in
              NavigationLink {
                MemoFolderDetailView(folder: folder)
              } label: {
                GlassCard {
                  VStack(alignment: .leading, spacing: 12) {
                    HStack {
                      Image(systemName: "folder.fill")
                        .foregroundStyle(.yellow)
                      Spacer()
                      if folder.isPinned {
                        Image(systemName: "pin.fill")
                          .font(.caption)
                          .foregroundStyle(.white.opacity(0.5))
                      }
                    }
                    Text(folder.name)
                      .font(.headline)
                      .foregroundStyle(.white)
                      .lineLimit(1)
                    Text(Self.dateFormatter.string(from: folder.updatedAt))
                      .font(.caption2)
                      .foregroundStyle(.white.opacity(0.5))
                  }
                  .frame(height: 100)
                }
              }
              .contextMenu {
                Button("重命名") {
                  newFolderName = folder.name
                  editingFolder = folder
                }
                Button(folder.isPinned ? "取消置顶" : "置顶") {
                  var f = folder
                  f.isPinned.toggle()
                  store.updateFolder(f)
                }
                Button(role: .destructive) {
                  store.deleteFolder(id: folder.id)
                } label: {
                  Label("删除", systemImage: "trash")
                }
              }
            }
          }
          .padding(16)
          Color.clear.frame(height: 80) // Spacing for FAB
        }
      }
      
      // Bottom FAB
      VStack {
        Spacer()
        HStack {
          Spacer()
          Button {
            editingFolder = nil
            newFolderName = ""
            showingAdd = true
          } label: {
            Image(systemName: "folder.badge.plus")
              .font(.title2.weight(.semibold))
              .foregroundStyle(.white)
              .frame(width: 56, height: 56)
              .background(Color.blue, in: Circle())
              .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
          }
          .padding(24)
        }
      }
    }
    .navigationTitle("备忘录")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { store.reloadFolders() }
    .alert(editingFolder == nil ? "新建文件夹" : "重命名", isPresented: Binding(get: { showingAdd || editingFolder != nil }, set: { if !$0 { showingAdd = false; editingFolder = nil } })) {
      TextField("名称", text: $newFolderName)
      Button("取消", role: .cancel) { }
      Button("保存") {
        if let f = editingFolder {
          var newF = f
          newF.name = newFolderName
          store.updateFolder(newF)
        } else {
          store.createFolder(name: newFolderName)
        }
      }
    }
  }
  
  static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd"
    return df
  }()
}

struct MemoFolderDetailView: View {
  let folder: MemoFolder
  @StateObject private var store: MemoDetailStore
  
  init(folder: MemoFolder) {
    self.folder = folder
    _store = StateObject(wrappedValue: MemoDetailStore(folderId: folder.id))
  }
  
  var body: some View {
    ZStack {
      GlassBackgroundView()
      
      if store.notes.isEmpty {
        VStack {
          Image(systemName: "note.text")
            .font(.largeTitle)
            .foregroundStyle(.white.opacity(0.3))
          Text("没有笔记")
            .foregroundStyle(.white.opacity(0.5))
        }
      } else {
        ScrollView {
          VStack(spacing: 12) {
            ForEach(store.notes) { note in
              NavigationLink {
                MemoNoteEditView(store: store, note: note)
              } label: {
                GlassCard {
                  HStack {
                    VStack(alignment: .leading, spacing: 6) {
                      Text(note.title.isEmpty ? "无标题" : note.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                      Text(note.content.isEmpty ? "无内容" : note.content)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                      Text(MemoHomeView.dateFormatter.string(from: note.updatedAt))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    if note.isPinned {
                      Image(systemName: "pin.fill")
                        .foregroundStyle(.yellow)
                    }
                  }
                }
              }
              .contextMenu {
                Button(note.isPinned ? "取消置顶" : "置顶") {
                  store.togglePin(note: note)
                }
                Button(role: .destructive) {
                  store.deleteNote(id: note.id)
                } label: {
                  Label("删除", systemImage: "trash")
                }
              }
            }
          }
          .padding(16)
          Color.clear.frame(height: 80) // Spacing for FAB
        }
      }
      
      // Bottom FAB
      VStack {
        Spacer()
        HStack {
          Spacer()
          NavigationLink {
            MemoNoteEditView(store: store, note: nil)
          } label: {
            Image(systemName: "square.and.pencil")
              .font(.title2.weight(.semibold))
              .foregroundStyle(.white)
              .frame(width: 56, height: 56)
              .background(Color.blue, in: Circle())
              .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
          }
          .padding(24)
        }
      }
    }
    .navigationTitle(folder.name)
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { store.reloadNotes() }
  }
}

struct MemoNoteEditView: View {
  @Environment(\.dismiss) private var dismiss
  var store: MemoDetailStore
  let note: MemoNote?
  
  @State private var title: String = ""
  @State private var content: String = ""
  
  var body: some View {
    ZStack {
      GlassBackgroundView()
      VStack(spacing: 0) {
        TextField("标题", text: $title)
          .font(.title2.weight(.bold))
          .foregroundStyle(.white)
          .padding()
          .background(.ultraThinMaterial)
        
        Divider().background(Color.white.opacity(0.1))
        
        TextEditor(text: $content)
          .scrollContentBackground(.hidden)
          .foregroundStyle(.white)
          .padding()
          .background(Color.clear)
      }
    }
    .navigationTitle(note == nil ? "新建笔记" : "编辑笔记")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("保存") {
          save()
        }
        .foregroundStyle(.white)
      }
    }
    .onAppear {
      if let n = note {
        title = n.title
        content = n.content
      }
    }
  }
  
  func save() {
    if let n = note {
      var newN = n
      newN.title = title
      newN.content = content
      store.updateNote(newN)
    } else {
      store.createNote(title: title, content: content)
    }
    dismiss()
  }
}

struct SoothingItem: Identifiable, Hashable {
  var id: Int64
  var type: String
  var content: String
  var imagePath: String?
  var createdAt: Date
  var isPinned: Bool
  var sortOrder: Int

  var imagePaths: [String] {
    let raw = (imagePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else { return [] }
    return raw.split(separator: "|").map { String($0) }
  }
}

extension DatabaseManager {
  func readSoothingItems(type: String) -> [SoothingItem] {
    guard let db else { return [] }
    let sql = "SELECT id, type, content, image_path, created_at, is_pinned, sort_order FROM soothing_items WHERE type = ? ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, type)

    var items: [SoothingItem] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(
        SoothingItem(
          id: sqlite3_column_int64(stmt, 0),
          type: String(cString: sqlite3_column_text(stmt, 1)),
          content: String(cString: sqlite3_column_text(stmt, 2)),
          imagePath: sqlite3_column_text(stmt, 3).map { String(cString: $0) },
          createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 4))) ?? Date(),
          isPinned: sqlite3_column_int(stmt, 5) == 1,
          sortOrder: Int(sqlite3_column_int(stmt, 6))
        )
      )
    }
    return items
  }

  func createSoothingItem(type: String, content: String, imagePath: String?, sortOrder: Int) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO soothing_items (type, content, image_path, created_at, is_pinned, sort_order) VALUES (?, ?, ?, ?, 0, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, type)
    bindText(stmt, 2, content)
    bindText(stmt, 3, imagePath ?? "")
    bindText(stmt, 4, now)
    sqlite3_bind_int(stmt, 5, Int32(sortOrder))
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateSoothingItem(id: Int64, content: String, imagePath: String?, isPinned: Bool, sortOrder: Int) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE soothing_items SET content = ?, image_path = ?, is_pinned = ?, sort_order = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, content)
    bindText(stmt, 2, imagePath ?? "")
    sqlite3_bind_int(stmt, 3, isPinned ? 1 : 0)
    sqlite3_bind_int(stmt, 4, Int32(sortOrder))
    sqlite3_bind_int64(stmt, 5, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteSoothingItem(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM soothing_items WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
}

@MainActor
final class SoothingStore: ObservableObject {
  static let shared = SoothingStore()
  @Published var loading: Bool = false
  @Published var beliefs: [SoothingItem] = []
  @Published var behaviors: [SoothingItem] = []
  private let db = DatabaseManager.shared

  private init() {}

  func reload() {
    loading = true
    defer { loading = false }
    beliefs = db.readSoothingItems(type: "belief")
    behaviors = db.readSoothingItems(type: "behavior")
  }

  func add(type: String, content: String, imagePath: String?) {
    let sortOrder = nextSortOrder(type: type)
    _ = db.createSoothingItem(type: type, content: content, imagePath: imagePath, sortOrder: sortOrder)
    reload()
  }

  func update(item: SoothingItem) {
    _ = db.updateSoothingItem(
      id: item.id,
      content: item.content,
      imagePath: item.imagePath,
      isPinned: item.isPinned,
      sortOrder: item.sortOrder
    )
    reload()
  }

  func delete(id: Int64) {
    _ = db.deleteSoothingItem(id: id)
    reload()
  }

  func move(type: String, from source: IndexSet, to destination: Int) {
    if type == "belief" {
      beliefs.move(fromOffsets: source, toOffset: destination)
      persistSortOrder(items: beliefs)
    } else {
      behaviors.move(fromOffsets: source, toOffset: destination)
      persistSortOrder(items: behaviors)
    }
    reload()
  }

  private func nextSortOrder(type: String) -> Int {
    let list = type == "belief" ? beliefs : behaviors
    return (list.map(\.sortOrder).max() ?? 0) + 1
  }

  private func persistSortOrder(items: [SoothingItem]) {
    for (idx, it) in items.enumerated() {
      _ = db.updateSoothingItem(id: it.id, content: it.content, imagePath: it.imagePath, isPinned: it.isPinned, sortOrder: idx)
    }
  }
}

struct MoodCalmingView: View {
  @StateObject private var store = SoothingStore.shared
  @State private var tab: Int = 0
  @State private var editing: SoothingItem?
  @State private var adding: Bool = false

  var body: some View {
    ZStack {
      GlassBackgroundView()
      VStack(spacing: 12) {
        Picker("", selection: $tab) {
          Text("信念").tag(0)
          Text("行为").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 8)

        if store.loading {
          Spacer()
          ProgressView().tint(.white)
          Spacer()
        } else {
          List {
            ForEach(items) { item in
              GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                  if !item.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(item.content)
                      .foregroundStyle(.white)
                      .lineLimit(4)
                      .frame(maxWidth: .infinity, alignment: .leading)
                  }

                  if !item.imagePaths.isEmpty {
                    SoothingImageGrid(imagePaths: item.imagePaths)
                  }

                  Text(Self.dateFormatter.string(from: item.createdAt))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                }
                .contentShape(Rectangle())
                .onTapGesture { editing = item }
              }
              .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
              .listRowBackground(Color.clear)
              .listRowSeparator(.hidden)
              .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button(role: .destructive) {
                  store.delete(id: item.id)
                } label: {
                  Label("删除", systemImage: "trash")
                }
              }
            }
            .onMove { src, dst in
              store.move(type: tab == 0 ? "belief" : "behavior", from: src, to: dst)
            }
          }
          .listStyle(.plain)
          .scrollContentBackground(.hidden)
          .background(Color.clear)
        }
      }
    }
    .navigationTitle("心情平复")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        EditButton()
          .foregroundStyle(.white)
        Button { adding = true } label: { Image(systemName: "plus") }
          .foregroundStyle(.white)
      }
    }
    .onAppear { store.reload() }
    .sheet(isPresented: $adding) {
      SoothingItemEditView(
        title: tab == 0 ? "新增信念" : "新增行为",
        initialContent: "",
        initialImagePaths: [],
        onSave: { content, imagePaths in
          store.add(type: tab == 0 ? "belief" : "behavior", content: content, imagePath: imagePaths.joined(separator: "|"))
        }
      )
    }
    .sheet(item: $editing) { item in
      SoothingItemEditView(
        title: "编辑",
        initialContent: item.content,
        initialImagePaths: item.imagePaths,
        onSave: { content, imagePaths in
          var newItem = item
          newItem.content = content
          newItem.imagePath = imagePaths.isEmpty ? nil : imagePaths.joined(separator: "|")
          store.update(item: newItem)
        }
      )
    }
  }

  private var items: [SoothingItem] {
    tab == 0 ? store.beliefs : store.behaviors
  }

  static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd HH:mm"
    return df
  }()
}

struct SoothingImageGrid: View {
  let imagePaths: [String]
  @State private var showing: Bool = false
  @State private var initialIndex: Int = 0

  var body: some View {
    let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    LazyVGrid(columns: columns, spacing: 6) {
      ForEach(Array(imagePaths.enumerated()), id: \.offset) { idx, path in
        if let ui = UIImage(contentsOfFile: path) {
          Button {
            initialIndex = idx
            showing = true
          } label: {
            Image(uiImage: ui)
              .resizable()
              .scaledToFill()
              .frame(height: 76)
              .clipped()
              .cornerRadius(8)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .sheet(isPresented: $showing) {
      SoothingImageViewer(imagePaths: imagePaths, initialIndex: initialIndex)
    }
  }
}

struct SoothingImageViewer: View {
  @Environment(\.dismiss) private var dismiss
  let imagePaths: [String]
  let initialIndex: Int
  @State private var selection: Int = 0

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      TabView(selection: $selection) {
        ForEach(Array(imagePaths.enumerated()), id: \.offset) { idx, path in
          if let ui = UIImage(contentsOfFile: path) {
            Image(uiImage: ui)
              .resizable()
              .scaledToFit()
              .tag(idx)
          }
        }
      }
      .tabViewStyle(.page(indexDisplayMode: .automatic))
      .onAppear { selection = initialIndex }
    }
    .overlay(alignment: .topLeading) {
      Button("关闭") { dismiss() }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
  }
}

struct SoothingItemEditView: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  let initialContent: String
  let initialImagePaths: [String]
  let onSave: (String, [String]) -> Void

  @State private var content: String = ""
  @State private var imagePaths: [String] = []
  @State private var photoItems: [PhotosPickerItem] = []
  @State private var saving: Bool = false

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              TextEditor(text: $content)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
                .overlay(alignment: .topLeading) {
                  if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("写点能让你平复下来的内容…")
                      .foregroundStyle(.white.opacity(0.35))
                      .padding(18)
                  }
                }
            }

            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                HStack {
                  Text("图片")
                    .foregroundStyle(.white.opacity(0.8))
                    .font(.caption.weight(.semibold))
                  Spacer()
                  PhotosPicker(selection: $photoItems, maxSelectionCount: 9, matching: .images) {
                    Text("添加")
                      .foregroundStyle(.white)
                  }
                }

                if imagePaths.isEmpty {
                  Text("（可选）")
                    .foregroundStyle(.white.opacity(0.35))
                } else {
                  let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                  LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Array(imagePaths.enumerated()), id: \.offset) { idx, path in
                      if let ui = UIImage(contentsOfFile: path) {
                        ZStack(alignment: .topTrailing) {
                          Image(uiImage: ui)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 84)
                            .clipped()
                            .cornerRadius(10)
                          Button {
                            imagePaths.remove(at: idx)
                          } label: {
                            Image(systemName: "xmark.circle.fill")
                              .foregroundStyle(.white)
                              .shadow(radius: 4)
                          }
                          .buttonStyle(.plain)
                          .padding(6)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(saving ? "保存中" : "保存") {
            guard !saving else { return }
            saving = true
            onSave(content, imagePaths)
            saving = false
            dismiss()
          }
          .foregroundStyle(.white)
        }
      }
      .onAppear {
        content = initialContent
        imagePaths = initialImagePaths
      }
      .onChange(of: photoItems) { _, newItems in
        guard !newItems.isEmpty else { return }
        Task {
          let newPaths = await SoothingMediaStore.shared.importPhotos(newItems)
          await MainActor.run {
            imagePaths.append(contentsOf: newPaths)
            photoItems = []
          }
        }
      }
    }
  }
}

final class SoothingMediaStore {
  static let shared = SoothingMediaStore()
  private init() {}

  func importPhotos(_ items: [PhotosPickerItem]) async -> [String] {
    var paths: [String] = []
    for item in items {
      if let data = try? await item.loadTransferable(type: Data.self),
         let path = writeImageDataToDisk(data) {
        paths.append(path)
      }
    }
    return paths
  }

  private func writeImageDataToDisk(_ data: Data) -> String? {
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
    let dir = docs.appendingPathComponent("SpiritMindMedia/soothing", isDirectory: true)
    if !fm.fileExists(atPath: dir.path) {
      try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    let file = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
    do {
      try data.write(to: file, options: .atomic)
      return file.path
    } catch {
      return nil
    }
  }
}

struct ReminderListItem: Identifiable, Hashable {
  var id: Int64
  var name: String
  var color: Int
  var icon: Int
  var createdAt: Date
  var sortOrder: Int
}

struct ReminderItem: Identifiable, Hashable {
  var id: Int64
  var listId: Int64
  var title: String
  var notes: String?
  var isCompleted: Bool
  var dueDate: Date?
  var isFlagged: Bool
  var priority: Int
  var recurrenceRule: String?
  var notifyBeforeMinutes: Int?
  var createdAt: Date
  var updatedAt: Date
  var completedAt: Date?
}

extension DatabaseManager {
  func readReminderLists() -> [ReminderListItem] {
    guard let db else { return [] }
    let sql = "SELECT id, name, color, icon, created_at, sort_order FROM reminder_lists ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    var items: [ReminderListItem] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(
        ReminderListItem(
          id: sqlite3_column_int64(stmt, 0),
          name: String(cString: sqlite3_column_text(stmt, 1)),
          color: Int(sqlite3_column_int(stmt, 2)),
          icon: Int(sqlite3_column_int(stmt, 3)),
          createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 4))) ?? Date(),
          sortOrder: Int(sqlite3_column_int(stmt, 5))
        )
      )
    }
    return items
  }

  func createReminderList(name: String, color: Int, icon: Int, sortOrder: Int) -> Bool {
    guard let db else { return false }
    let sql = "INSERT INTO reminder_lists (name, color, icon, created_at, sort_order) VALUES (?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, name)
    sqlite3_bind_int(stmt, 2, Int32(color))
    sqlite3_bind_int(stmt, 3, Int32(icon))
    bindText(stmt, 4, now)
    sqlite3_bind_int(stmt, 5, Int32(sortOrder))
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateReminderList(id: Int64, name: String, color: Int, icon: Int, sortOrder: Int) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE reminder_lists SET name = ?, color = ?, icon = ?, sort_order = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, name)
    sqlite3_bind_int(stmt, 2, Int32(color))
    sqlite3_bind_int(stmt, 3, Int32(icon))
    sqlite3_bind_int(stmt, 4, Int32(sortOrder))
    sqlite3_bind_int64(stmt, 5, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteReminderList(id: Int64) -> Bool {
    guard let db else { return false }
    _ = exec("BEGIN;")
    let delReminders = "DELETE FROM reminders WHERE list_id = ?;"
    var stmt1: OpaquePointer?
    if sqlite3_prepare_v2(db, delReminders, -1, &stmt1, nil) == SQLITE_OK {
      sqlite3_bind_int64(stmt1, 1, id)
      sqlite3_step(stmt1)
      sqlite3_finalize(stmt1)
    }
    let delList = "DELETE FROM reminder_lists WHERE id = ?;"
    var stmt2: OpaquePointer?
    var ok = false
    if sqlite3_prepare_v2(db, delList, -1, &stmt2, nil) == SQLITE_OK {
      sqlite3_bind_int64(stmt2, 1, id)
      ok = sqlite3_step(stmt2) == SQLITE_DONE
      sqlite3_finalize(stmt2)
    }
    _ = exec(ok ? "COMMIT;" : "ROLLBACK;")
    return ok
  }

  func readReminders(listId: Int64?) -> [ReminderItem] {
    guard let db else { return [] }
    let sql: String
    if listId == nil {
      sql = "SELECT id, list_id, title, notes, is_completed, due_date, is_flagged, priority, recurrence_rule, notify_before_minutes, created_at, updated_at, completed_at FROM reminders ORDER BY is_completed ASC, datetime(due_date) ASC, datetime(updated_at) DESC, id DESC;"
    } else {
      sql = "SELECT id, list_id, title, notes, is_completed, due_date, is_flagged, priority, recurrence_rule, notify_before_minutes, created_at, updated_at, completed_at FROM reminders WHERE list_id = ? ORDER BY is_completed ASC, datetime(due_date) ASC, datetime(updated_at) DESC, id DESC;"
    }
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    if let listId {
      sqlite3_bind_int64(stmt, 1, listId)
    }

    var items: [ReminderItem] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      let dueStr = sqlite3_column_text(stmt, 5).map { String(cString: $0) }
      let completedAtStr = sqlite3_column_text(stmt, 12).map { String(cString: $0) }
      items.append(
        ReminderItem(
          id: sqlite3_column_int64(stmt, 0),
          listId: sqlite3_column_int64(stmt, 1),
          title: String(cString: sqlite3_column_text(stmt, 2)),
          notes: sqlite3_column_text(stmt, 3).map { String(cString: $0) },
          isCompleted: sqlite3_column_int(stmt, 4) == 1,
          dueDate: dueStr.flatMap { iso.date(from: $0) },
          isFlagged: sqlite3_column_int(stmt, 6) == 1,
          priority: Int(sqlite3_column_int(stmt, 7)),
          recurrenceRule: sqlite3_column_text(stmt, 8).map { String(cString: $0) },
          notifyBeforeMinutes: sqlite3_column_type(stmt, 9) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 9)),
          createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 10))) ?? Date(),
          updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 11))) ?? Date(),
          completedAt: completedAtStr.flatMap { iso.date(from: $0) }
        )
      )
    }
    return items
  }

  func createReminder(_ item: ReminderItem) -> Int64? {
    guard let db else { return nil }
    let sql = "INSERT INTO reminders (list_id, title, notes, is_completed, due_date, is_flagged, priority, recurrence_rule, notify_before_minutes, created_at, updated_at, completed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }
    let iso = ISO8601DateFormatter()
    sqlite3_bind_int64(stmt, 1, item.listId)
    bindText(stmt, 2, item.title)
    bindText(stmt, 3, item.notes ?? "")
    sqlite3_bind_int(stmt, 4, item.isCompleted ? 1 : 0)
    bindText(stmt, 5, item.dueDate.map { iso.string(from: $0) } ?? "")
    sqlite3_bind_int(stmt, 6, item.isFlagged ? 1 : 0)
    sqlite3_bind_int(stmt, 7, Int32(item.priority))
    bindText(stmt, 8, item.recurrenceRule ?? "")
    if let m = item.notifyBeforeMinutes {
      sqlite3_bind_int(stmt, 9, Int32(m))
    } else {
      sqlite3_bind_null(stmt, 9)
    }
    bindText(stmt, 10, iso.string(from: item.createdAt))
    bindText(stmt, 11, iso.string(from: item.updatedAt))
    bindText(stmt, 12, item.completedAt.map { iso.string(from: $0) } ?? "")
    guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
    return sqlite3_last_insert_rowid(db)
  }

  func updateReminder(_ item: ReminderItem) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE reminders SET list_id = ?, title = ?, notes = ?, is_completed = ?, due_date = ?, is_flagged = ?, priority = ?, recurrence_rule = ?, notify_before_minutes = ?, updated_at = ?, completed_at = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let iso = ISO8601DateFormatter()
    sqlite3_bind_int64(stmt, 1, item.listId)
    bindText(stmt, 2, item.title)
    bindText(stmt, 3, item.notes ?? "")
    sqlite3_bind_int(stmt, 4, item.isCompleted ? 1 : 0)
    bindText(stmt, 5, item.dueDate.map { iso.string(from: $0) } ?? "")
    sqlite3_bind_int(stmt, 6, item.isFlagged ? 1 : 0)
    sqlite3_bind_int(stmt, 7, Int32(item.priority))
    bindText(stmt, 8, item.recurrenceRule ?? "")
    if let m = item.notifyBeforeMinutes {
      sqlite3_bind_int(stmt, 9, Int32(m))
    } else {
      sqlite3_bind_null(stmt, 9)
    }
    bindText(stmt, 10, iso.string(from: item.updatedAt))
    bindText(stmt, 11, item.completedAt.map { iso.string(from: $0) } ?? "")
    sqlite3_bind_int64(stmt, 12, item.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func deleteReminder(id: Int64) -> Bool {
    guard let db else { return false }
    let sql = "DELETE FROM reminders WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }
}

final class ReminderScheduler {
  static let shared = ReminderScheduler()
  private init() {}

  func requestPermissionIfNeeded() async {
    let center = UNUserNotificationCenter.current()
    let settings = await center.notificationSettings()
    if settings.authorizationStatus == .notDetermined {
      _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
  }

  func cancel(reminderId: Int64) {
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: reminderId)])
  }

  func schedule(reminder: ReminderItem) async {
    await requestPermissionIfNeeded()
    cancel(reminderId: reminder.id)
    guard !reminder.isCompleted else { return }
    guard let due = reminder.dueDate else { return }

    let fire = fireDate(for: reminder, dueDate: due)
    guard fire > Date() else { return }

    let content = UNMutableNotificationContent()
    content.title = reminder.title
    if let notes = reminder.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      content.body = notes
    }
    content.sound = .default

    let trigger = makeTrigger(for: reminder, fireDate: fire)
    let request = UNNotificationRequest(identifier: identifier(for: reminder.id), content: content, trigger: trigger)
    try? await UNUserNotificationCenter.current().add(request)
  }

  private func identifier(for id: Int64) -> String {
    "reminder_\(id)"
  }

  private func fireDate(for reminder: ReminderItem, dueDate: Date) -> Date {
    if let m = reminder.notifyBeforeMinutes, m > 0 {
      return Calendar.current.date(byAdding: .minute, value: -m, to: dueDate) ?? dueDate
    }
    return dueDate
  }

  private func makeTrigger(for reminder: ReminderItem, fireDate: Date) -> UNNotificationTrigger {
    guard let rule = reminder.recurrenceRule, !rule.isEmpty else {
      return UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate), repeats: false)
    }
    let cal = Calendar.current
    if rule == "daily" {
      let comps = cal.dateComponents([.hour, .minute], from: fireDate)
      return UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
    }
    if rule == "weekly" {
      let comps = cal.dateComponents([.weekday, .hour, .minute], from: fireDate)
      return UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
    }
    if rule == "monthly" {
      let comps = cal.dateComponents([.day, .hour, .minute], from: fireDate)
      return UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
    }
    if rule == "yearly" {
      let comps = cal.dateComponents([.month, .day, .hour, .minute], from: fireDate)
      return UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
    }
    return UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate), repeats: false)
  }
}

@MainActor
final class RemindersStore: ObservableObject {
  static let shared = RemindersStore()
  @Published var lists: [ReminderListItem] = []
  @Published var reminders: [ReminderItem] = []
  @Published var loading: Bool = false
  private let db = DatabaseManager.shared

  private init() {}

  func reloadAll() {
    loading = true
    defer { loading = false }
    lists = db.readReminderLists()
    if lists.isEmpty {
      _ = db.createReminderList(name: "提醒事项", color: 0x0A84FF, icon: 0, sortOrder: 0)
      lists = db.readReminderLists()
    }
    reminders = db.readReminders(listId: nil)
    updateBadge()
  }

  func reloadList(_ listId: Int64) {
    loading = true
    defer { loading = false }
    reminders = db.readReminders(listId: listId)
    updateBadge()
  }

  func addList(name: String, color: Int) {
    _ = db.createReminderList(name: name, color: color, icon: 0, sortOrder: (lists.map(\.sortOrder).max() ?? 0) + 1)
    reloadAll()
  }

  func updateList(_ list: ReminderListItem) {
    _ = db.updateReminderList(id: list.id, name: list.name, color: list.color, icon: list.icon, sortOrder: list.sortOrder)
    reloadAll()
  }

  func deleteList(id: Int64) {
    _ = db.deleteReminderList(id: id)
    reloadAll()
  }

  func moveLists(from source: IndexSet, to destination: Int) {
    lists.move(fromOffsets: source, toOffset: destination)
    for (idx, l) in lists.enumerated() {
      _ = db.updateReminderList(id: l.id, name: l.name, color: l.color, icon: l.icon, sortOrder: idx)
    }
    reloadAll()
  }

  func createReminder(listId: Int64, title: String, notes: String?, dueDate: Date?, flagged: Bool, priority: Int, recurrenceRule: String?, notifyBeforeMinutes: Int?) async {
    let now = Date()
    let item = ReminderItem(
      id: 0,
      listId: listId,
      title: title,
      notes: notes,
      isCompleted: false,
      dueDate: dueDate,
      isFlagged: flagged,
      priority: priority,
      recurrenceRule: recurrenceRule,
      notifyBeforeMinutes: notifyBeforeMinutes,
      createdAt: now,
      updatedAt: now,
      completedAt: nil
    )
    if let id = db.createReminder(item) {
      let saved = ReminderItem(
        id: id,
        listId: item.listId,
        title: item.title,
        notes: item.notes,
        isCompleted: item.isCompleted,
        dueDate: item.dueDate,
        isFlagged: item.isFlagged,
        priority: item.priority,
        recurrenceRule: item.recurrenceRule,
        notifyBeforeMinutes: item.notifyBeforeMinutes,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
        completedAt: item.completedAt
      )
      await ReminderScheduler.shared.schedule(reminder: saved)
    }
    reloadAll()
  }

  func saveReminder(_ reminder: ReminderItem) async {
    var r = reminder
    r.updatedAt = Date()
    if r.isCompleted {
      r.completedAt = Date()
      ReminderScheduler.shared.cancel(reminderId: r.id)
    } else {
      r.completedAt = nil
    }
    _ = db.updateReminder(r)
    await ReminderScheduler.shared.schedule(reminder: r)
    reloadAll()
  }

  func deleteReminder(id: Int64) {
    ReminderScheduler.shared.cancel(reminderId: id)
    _ = db.deleteReminder(id: id)
    reloadAll()
  }

  func toggleComplete(_ reminder: ReminderItem) async {
    var r = reminder
    r.isCompleted.toggle()
    await saveReminder(r)
  }

  func toggleFlag(_ reminder: ReminderItem) async {
    var r = reminder
    r.isFlagged.toggle()
    await saveReminder(r)
  }

  private func updateBadge() {
    let now = Date()
    let endOfToday = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now
    let count = reminders.filter { !$0.isCompleted && ($0.dueDate == nil || ($0.dueDate ?? now) <= endOfToday) }.count
    UIApplication.shared.applicationIconBadgeNumber = count
  }
}

struct RemindersHomeView: View {
  @StateObject private var store = RemindersStore.shared
  @State private var showingAddReminder: Bool = false
  @State private var showingAddList: Bool = false

  var body: some View {
    ZStack {
      GlassBackgroundView()
      ScrollView {
        VStack(spacing: 16) {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            smartTile(title: "今天", systemImage: "calendar", color: .blue, count: todayCount) {
              RemindersSmartListView(kind: .today)
            }
            smartTile(title: "计划", systemImage: "calendar.badge.clock", color: .orange, count: scheduledCount) {
              RemindersSmartListView(kind: .scheduled)
            }
            smartTile(title: "全部", systemImage: "tray.fill", color: .gray, count: allCount) {
              RemindersSmartListView(kind: .all)
            }
            smartTile(title: "已标旗标", systemImage: "flag.fill", color: .red, count: flaggedCount) {
              RemindersSmartListView(kind: .flagged)
            }
          }
          .padding(.horizontal, 16)
          .padding(.top, 8)

          HStack {
            Text("我的列表")
              .font(.title2.weight(.bold))
              .foregroundStyle(.white)
            Spacer()
          }
          .padding(.horizontal, 16)

          List {
            ForEach(store.lists) { list in
              NavigationLink {
                ReminderListView(list: list)
              } label: {
                HStack {
                  Circle()
                    .fill(Color(hex: list.color))
                    .frame(width: 10, height: 10)
                  Text(list.name)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                  Spacer()
                  Text("\(countForList(list.id))")
                    .foregroundStyle(.white.opacity(0.6))
                }
              }
              .listRowBackground(Color.clear)
              .listRowSeparator(.hidden)
            }
            .onMove(perform: store.moveLists)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
            }
          }
          .frame(minHeight: CGFloat(max(store.lists.count, 1)) * 52)
          .listStyle(.plain)
          .scrollContentBackground(.hidden)
          .background(Color.clear)
          .padding(.horizontal, 0)

          Color.clear.frame(height: 24)
        }
      }
    }
    .navigationTitle("提醒事项")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        EditButton()
          .foregroundStyle(.white)
        Button { showingAddReminder = true } label: { Image(systemName: "plus") }
          .foregroundStyle(.white)
      }
      ToolbarItem(placement: .bottomBar) {
        Button("新增列表") { showingAddList = true }
          .foregroundStyle(.white)
      }
    }
    .onAppear { store.reloadAll() }
    .sheet(isPresented: $showingAddReminder) {
      ReminderEditView(reminder: nil, initialListId: store.lists.first?.id)
    }
    .sheet(isPresented: $showingAddList) {
      ReminderListEditView(list: nil)
    }
  }

  private func countForList(_ listId: Int64) -> Int {
    store.reminders.filter { $0.listId == listId && !$0.isCompleted }.count
  }

  private var todayCount: Int {
    let now = Date()
    let endOfToday = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now
    return store.reminders.filter { !$0.isCompleted && ($0.dueDate ?? endOfToday) <= endOfToday }.count
  }

  private var scheduledCount: Int {
    store.reminders.filter { !$0.isCompleted && $0.dueDate != nil }.count
  }

  private var allCount: Int {
    store.reminders.count
  }

  private var flaggedCount: Int {
    store.reminders.filter { !$0.isCompleted && $0.isFlagged }.count
  }

  private func smartTile<Destination: View>(title: String, systemImage: String, color: Color, count: Int, @ViewBuilder destination: @escaping () -> Destination) -> some View {
    NavigationLink {
      destination()
    } label: {
      GlassCard {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Image(systemName: systemImage)
              .foregroundStyle(color)
            Spacer()
            Text("\(count)")
              .font(.title2.weight(.bold))
              .foregroundStyle(.white)
          }
          Text(title)
            .font(.headline)
            .foregroundStyle(.white.opacity(0.9))
        }
      }
    }
    .buttonStyle(.plain)
  }
}

enum RemindersSmartListKind: String, Hashable {
  case today
  case scheduled
  case all
  case flagged
}

struct RemindersSmartListView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = RemindersStore.shared
  let kind: RemindersSmartListKind

  var body: some View {
    ZStack {
      GlassBackgroundView()
      List {
        ForEach(filtered) { r in
          ReminderRow(reminder: r)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Color.clear)
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("关闭") { dismiss() }
          .foregroundStyle(.white)
      }
    }
    .onAppear { store.reloadAll() }
  }

  private var title: String {
    switch kind {
    case .today: "今天"
    case .scheduled: "计划"
    case .all: "全部"
    case .flagged: "旗标"
    }
  }

  private var filtered: [ReminderItem] {
    let now = Date()
    let endOfToday = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now
    switch kind {
    case .today:
      return store.reminders.filter { !$0.isCompleted && ($0.dueDate ?? endOfToday) <= endOfToday }
    case .scheduled:
      return store.reminders.filter { !$0.isCompleted && $0.dueDate != nil }
    case .all:
      return store.reminders
    case .flagged:
      return store.reminders.filter { !$0.isCompleted && $0.isFlagged }
    }
  }
}

struct ReminderListView: View {
  @StateObject private var store = RemindersStore.shared
  let list: ReminderListItem
  @State private var showingAdd: Bool = false
  @State private var editingReminder: ReminderItem?
  @State private var deletingId: Int64?

  var body: some View {
    ZStack {
      GlassBackgroundView()
      List {
        Section {
          ForEach(activeReminders) { r in
            ReminderRow(reminder: r)
              .contentShape(Rectangle())
              .onTapGesture { editingReminder = r }
              .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button {
                  Task { await store.toggleFlag(r) }
                } label: {
                  Label(r.isFlagged ? "取消旗标" : "旗标", systemImage: "flag")
                }
                .tint(.orange)
                Button(role: .destructive) {
                  deletingId = r.id
                } label: {
                  Label("删除", systemImage: "trash")
                }
              }
          }
        }
        if !completedReminders.isEmpty {
          Section("已完成") {
            ForEach(completedReminders) { r in
              ReminderRow(reminder: r)
                .contentShape(Rectangle())
                .onTapGesture { editingReminder = r }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                  Button(role: .destructive) {
                    deletingId = r.id
                  } label: {
                    Label("删除", systemImage: "trash")
                  }
                }
            }
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Color.clear)
    }
    .navigationTitle(list.name)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button { showingAdd = true } label: { Image(systemName: "plus") }
          .foregroundStyle(.white)
      }
    }
    .onAppear { store.reloadAll() }
    .sheet(isPresented: $showingAdd) {
      ReminderEditView(reminder: nil, initialListId: list.id)
    }
    .sheet(item: $editingReminder) { r in
      ReminderEditView(reminder: r, initialListId: r.listId)
    }
    .confirmationDialog("删除这个提醒？", isPresented: Binding(get: { deletingId != nil }, set: { if !$0 { deletingId = nil } })) {
      Button("删除", role: .destructive) {
        if let id = deletingId { store.deleteReminder(id: id) }
        deletingId = nil
      }
      Button("取消", role: .cancel) { deletingId = nil }
    }
  }

  private var activeReminders: [ReminderItem] {
    store.reminders.filter { $0.listId == list.id && !$0.isCompleted }
  }

  private var completedReminders: [ReminderItem] {
    store.reminders.filter { $0.listId == list.id && $0.isCompleted }
  }
}

struct ReminderRow: View {
  @StateObject private var store = RemindersStore.shared
  let reminder: ReminderItem

  var body: some View {
    HStack(spacing: 10) {
      Button {
        Task { await store.toggleComplete(reminder) }
      } label: {
        Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(reminder.isCompleted ? .green : .white.opacity(0.7))
          .font(.title3)
      }
      .buttonStyle(.plain)

      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(reminder.title)
            .foregroundStyle(reminder.isCompleted ? .white.opacity(0.45) : .white)
            .strikethrough(reminder.isCompleted, color: .white.opacity(0.45))
            .lineLimit(1)
          if reminder.isFlagged {
            Image(systemName: "flag.fill")
              .font(.caption)
              .foregroundStyle(.red)
          }
          Spacer()
        }
        if let due = reminder.dueDate {
          Text(Self.dueFormatter.string(from: due))
            .font(.caption)
            .foregroundStyle(.white.opacity(0.6))
        }
      }
      Spacer()
    }
    .listRowBackground(Color.clear)
    .listRowSeparator(.hidden)
  }

  static let dueFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd HH:mm"
    return df
  }()
}

struct ReminderEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = RemindersStore.shared
  let reminder: ReminderItem?
  let initialListId: Int64?

  @State private var listId: Int64 = 0
  @State private var title: String = ""
  @State private var notes: String = ""
  @State private var hasDueDate: Bool = false
  @State private var dueDate: Date = Date()
  @State private var isFlagged: Bool = false
  @State private var priority: Int = 0
  @State private var recurrence: String = ""
  @State private var notifyMinutes: Int? = nil

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                TextField("标题", text: $title)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                TextEditor(text: $notes)
                  .frame(minHeight: 120)
                  .scrollContentBackground(.hidden)
                  .foregroundStyle(.white)
                  .overlay(alignment: .topLeading) {
                    if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                      Text("备注（可选）")
                        .foregroundStyle(.white.opacity(0.35))
                        .padding(18)
                    }
                  }
              }
            }

            GlassCard {
              VStack(alignment: .leading, spacing: 12) {
                Picker("列表", selection: $listId) {
                  ForEach(store.lists) { l in
                    Text(l.name).tag(l.id)
                  }
                }
                .pickerStyle(.menu)
                .tint(.white)

                Toggle(isOn: $isFlagged) {
                  Text("旗标")
                    .foregroundStyle(.white.opacity(0.9))
                }
                .tint(.orange)

                Picker("优先级", selection: $priority) {
                  Text("无").tag(0)
                  Text("低").tag(1)
                  Text("中").tag(2)
                  Text("高").tag(3)
                }
                .pickerStyle(.segmented)

                Toggle(isOn: $hasDueDate) {
                  Text("到期时间")
                    .foregroundStyle(.white.opacity(0.9))
                }
                .tint(.white)

                if hasDueDate {
                  DatePicker("时间", selection: $dueDate)
                    .tint(.white)
                    .foregroundStyle(.white)

                  Picker("提前提醒", selection: Binding(get: { notifyMinutes ?? -1 }, set: { v in notifyMinutes = (v == -1 ? nil : v) })) {
                    Text("不提醒").tag(-1)
                    Text("准时").tag(0)
                    Text("5 分钟").tag(5)
                    Text("15 分钟").tag(15)
                    Text("30 分钟").tag(30)
                    Text("1 小时").tag(60)
                    Text("1 天").tag(1440)
                  }
                  .pickerStyle(.menu)
                  .tint(.white)

                  Picker("重复", selection: $recurrence) {
                    Text("不重复").tag("")
                    Text("每天").tag("daily")
                    Text("每周").tag("weekly")
                    Text("每月").tag("monthly")
                    Text("每年").tag("yearly")
                  }
                  .pickerStyle(.menu)
                  .tint(.white)
                }
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(reminder == nil ? "新建提醒" : "编辑提醒")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            Task { await save() }
          }
          .foregroundStyle(.white)
          .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .onAppear {
        store.reloadAll()
        if let r = reminder {
          listId = r.listId
          title = r.title
          notes = r.notes ?? ""
          hasDueDate = r.dueDate != nil
          dueDate = r.dueDate ?? Date()
          isFlagged = r.isFlagged
          priority = r.priority
          recurrence = r.recurrenceRule ?? ""
          notifyMinutes = r.notifyBeforeMinutes
        } else {
          listId = initialListId ?? store.lists.first?.id ?? 0
        }
      }
    }
  }

  private func save() async {
    let normalizedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    let due = hasDueDate ? dueDate : nil
    let recur = recurrence.isEmpty ? nil : recurrence
    if let r = reminder {
      var updated = r
      updated.listId = listId
      updated.title = title
      updated.notes = normalizedNotes.isEmpty ? nil : normalizedNotes
      updated.dueDate = due
      updated.isFlagged = isFlagged
      updated.priority = priority
      updated.recurrenceRule = recur
      updated.notifyBeforeMinutes = notifyMinutes
      await store.saveReminder(updated)
    } else {
      await store.createReminder(
        listId: listId,
        title: title,
        notes: normalizedNotes.isEmpty ? nil : normalizedNotes,
        dueDate: due,
        flagged: isFlagged,
        priority: priority,
        recurrenceRule: recur,
        notifyBeforeMinutes: notifyMinutes
      )
    }
    dismiss()
  }
}

struct ReminderListEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = RemindersStore.shared
  let list: ReminderListItem?

  @State private var name: String = ""
  @State private var color: Int = 0x0A84FF

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                TextField("列表名称", text: $name)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                Picker("颜色", selection: $color) {
                  Text("蓝").tag(0x0A84FF)
                  Text("红").tag(0xFF3B30)
                  Text("橙").tag(0xFF9500)
                  Text("绿").tag(0x34C759)
                  Text("紫").tag(0xAF52DE)
                }
                .pickerStyle(.menu)
                .tint(.white)
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(list == nil ? "新增列表" : "编辑列表")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            save()
          }
          .foregroundStyle(.white)
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .onAppear {
        store.reloadAll()
        if let l = list {
          name = l.name
          color = l.color
        }
      }
    }
  }

  private func save() {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty else { return }
    if var l = list {
      l.name = n
      l.color = color
      store.updateList(l)
    } else {
      store.addList(name: n, color: color)
    }
    dismiss()
  }
}

struct BkBalanceSheetSnapshot: Identifiable, Hashable {
  var id: Int64
  var bookId: Int64
  var asOfDate: Date
  var currency: String
  var createdAt: Date
}

struct BkBalanceSheetLine: Identifiable, Hashable {
  var id: Int64
  var bookId: Int64
  var balanceSheetId: Int64
  var side: String
  var groupName: String
  var itemKey: String
  var itemName: String
  var amount: Double
  var sortOrder: Int
  var createdAt: Date
}

extension DatabaseManager {
  func readBkCategories(type: String?, includeInactive: Bool) -> [BkCategory] {
    guard let db else { return [] }
    var sql = "SELECT id, book_id, type, name, icon_key, sort_order, is_active, created_at, updated_at FROM bk_categories"
    var whereParts: [String] = []
    if let type { whereParts.append("type = '\(escape(type))'") }
    if !includeInactive { whereParts.append("is_active = 1") }
    if !whereParts.isEmpty { sql += " WHERE " + whereParts.joined(separator: " AND ") }
    sql += " ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    var items: [BkCategory] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BkCategory(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        type: String(cString: sqlite3_column_text(stmt, 2)),
        name: String(cString: sqlite3_column_text(stmt, 3)),
        iconKey: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
        sortOrder: Int(sqlite3_column_int(stmt, 5)),
        isActive: sqlite3_column_int(stmt, 6) == 1,
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 7))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 8))) ?? Date()
      ))
    }
    return items
  }

  func readBkAccounts(includeInactive: Bool) -> [BkAccount] {
    guard let db else { return [] }
    let sql = includeInactive
      ? "SELECT id, book_id, name, currency, icon_key, sort_order, is_active, created_at, updated_at FROM bk_accounts ORDER BY sort_order ASC, id ASC;"
      : "SELECT id, book_id, name, currency, icon_key, sort_order, is_active, created_at, updated_at FROM bk_accounts WHERE is_active = 1 ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    var items: [BkAccount] = []
    let iso = ISO8601DateFormatter()
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BkAccount(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        name: String(cString: sqlite3_column_text(stmt, 2)),
        currency: String(cString: sqlite3_column_text(stmt, 3)),
        iconKey: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
        sortOrder: Int(sqlite3_column_int(stmt, 5)),
        isActive: sqlite3_column_int(stmt, 6) == 1,
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 7))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 8))) ?? Date()
      ))
    }
    return items
  }

  func updateBkCategory(_ item: BkCategory) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE bk_categories SET name = ?, icon_key = ?, sort_order = ?, is_active = ?, updated_at = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, item.name)
    bindText(stmt, 2, item.iconKey ?? "")
    sqlite3_bind_int(stmt, 3, Int32(item.sortOrder))
    sqlite3_bind_int(stmt, 4, item.isActive ? 1 : 0)
    bindText(stmt, 5, now)
    sqlite3_bind_int64(stmt, 6, item.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func updateBkAccount(_ item: BkAccount) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE bk_accounts SET name = ?, currency = ?, icon_key = ?, sort_order = ?, is_active = ?, updated_at = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, item.name)
    bindText(stmt, 2, item.currency)
    bindText(stmt, 3, item.iconKey ?? "")
    sqlite3_bind_int(stmt, 4, Int32(item.sortOrder))
    sqlite3_bind_int(stmt, 5, item.isActive ? 1 : 0)
    bindText(stmt, 6, now)
    sqlite3_bind_int64(stmt, 7, item.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readBkTransactions(start: Date, end: Date, type: String?, keyword: String?) -> [BkTransaction] {
    guard let db else { return [] }
    var sql = "SELECT id, book_id, type, amount, category_id, account_id, occurred_at, note, is_large_expense, is_frequent, deleted_at, created_at, updated_at FROM bk_transactions WHERE deleted_at IS NULL AND datetime(occurred_at) >= datetime(?) AND datetime(occurred_at) <= datetime(?)"
    if let type { sql += " AND type = '\(escape(type))'" }
    if let keyword, !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      sql += " AND note LIKE ?"
    }
    sql += " ORDER BY datetime(occurred_at) DESC, id DESC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    let iso = ISO8601DateFormatter()
    bindText(stmt, 1, iso.string(from: start))
    bindText(stmt, 2, iso.string(from: end))
    if let keyword, !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      bindText(stmt, 3, "%\(keyword)%")
    }
    var items: [BkTransaction] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      let delStr = sqlite3_column_text(stmt, 10).map { String(cString: $0) }
      items.append(BkTransaction(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        type: String(cString: sqlite3_column_text(stmt, 2)),
        amount: sqlite3_column_double(stmt, 3),
        categoryId: sqlite3_column_int64(stmt, 4),
        accountId: sqlite3_column_int64(stmt, 5),
        occurredAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 6))) ?? Date(),
        note: sqlite3_column_text(stmt, 7).map { String(cString: $0) },
        isLargeExpense: sqlite3_column_int(stmt, 8) == 1,
        isFrequent: sqlite3_column_int(stmt, 9) == 1,
        deletedAt: delStr.flatMap { iso.date(from: $0) },
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 11))) ?? Date(),
        updatedAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 12))) ?? Date()
      ))
    }
    return items
  }

  func updateBkTransaction(_ item: BkTransaction) -> Bool {
    guard let db else { return false }
    let sql = "UPDATE bk_transactions SET type = ?, amount = ?, category_id = ?, account_id = ?, occurred_at = ?, note = ?, is_large_expense = ?, is_frequent = ?, updated_at = ? WHERE id = ?;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: Date())
    bindText(stmt, 1, item.type)
    sqlite3_bind_double(stmt, 2, item.amount)
    sqlite3_bind_int64(stmt, 3, item.categoryId)
    sqlite3_bind_int64(stmt, 4, item.accountId)
    bindText(stmt, 5, ISO8601DateFormatter().string(from: item.occurredAt))
    bindText(stmt, 6, item.note ?? "")
    sqlite3_bind_int(stmt, 7, item.isLargeExpense ? 1 : 0)
    sqlite3_bind_int(stmt, 8, item.isFrequent ? 1 : 0)
    bindText(stmt, 9, now)
    sqlite3_bind_int64(stmt, 10, item.id)
    return sqlite3_step(stmt) == SQLITE_DONE
  }

  func readLatestBkBalanceSheetSnapshot() -> BkBalanceSheetSnapshot? {
    guard let db else { return nil }
    let sql = "SELECT id, book_id, as_of_date, currency, created_at FROM bk_balance_sheets ORDER BY datetime(as_of_date) DESC, id DESC LIMIT 1;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }
    let iso = ISO8601DateFormatter()
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    let asOfStr = String(cString: sqlite3_column_text(stmt, 2))
    let createdStr = String(cString: sqlite3_column_text(stmt, 4))
    return BkBalanceSheetSnapshot(
      id: sqlite3_column_int64(stmt, 0),
      bookId: sqlite3_column_int64(stmt, 1),
      asOfDate: iso.date(from: asOfStr) ?? Date(),
      currency: String(cString: sqlite3_column_text(stmt, 3)),
      createdAt: iso.date(from: createdStr) ?? Date()
    )
  }

  func readBkBalanceSheetSnapshotByDate(_ date: Date) -> BkBalanceSheetSnapshot? {
    guard let db else { return nil }
    let iso = ISO8601DateFormatter()
    let day = Calendar.current.startOfDay(for: date)
    let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? date
    let sql = "SELECT id, book_id, as_of_date, currency, created_at FROM bk_balance_sheets WHERE datetime(as_of_date) >= datetime(?) AND datetime(as_of_date) < datetime(?) ORDER BY id DESC LIMIT 1;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, iso.string(from: day))
    bindText(stmt, 2, iso.string(from: next))
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    let asOfStr = String(cString: sqlite3_column_text(stmt, 2))
    let createdStr = String(cString: sqlite3_column_text(stmt, 4))
    return BkBalanceSheetSnapshot(
      id: sqlite3_column_int64(stmt, 0),
      bookId: sqlite3_column_int64(stmt, 1),
      asOfDate: iso.date(from: asOfStr) ?? Date(),
      currency: String(cString: sqlite3_column_text(stmt, 3)),
      createdAt: iso.date(from: createdStr) ?? Date()
    )
  }

  func readBkBalanceSheetLines(_ balanceSheetId: Int64) -> [BkBalanceSheetLine] {
    guard let db else { return [] }
    let sql = "SELECT id, book_id, balance_sheet_id, side, group_name, item_key, item_name, amount, sort_order, created_at FROM bk_balance_sheet_lines WHERE balance_sheet_id = ? ORDER BY sort_order ASC, id ASC;"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, balanceSheetId)
    let iso = ISO8601DateFormatter()
    var items: [BkBalanceSheetLine] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BkBalanceSheetLine(
        id: sqlite3_column_int64(stmt, 0),
        bookId: sqlite3_column_int64(stmt, 1),
        balanceSheetId: sqlite3_column_int64(stmt, 2),
        side: String(cString: sqlite3_column_text(stmt, 3)),
        groupName: String(cString: sqlite3_column_text(stmt, 4)),
        itemKey: String(cString: sqlite3_column_text(stmt, 5)),
        itemName: String(cString: sqlite3_column_text(stmt, 6)),
        amount: sqlite3_column_double(stmt, 7),
        sortOrder: Int(sqlite3_column_int(stmt, 8)),
        createdAt: iso.date(from: String(cString: sqlite3_column_text(stmt, 9))) ?? Date()
      ))
    }
    return items
  }

  func createBkBalanceSheetSnapshot(bookId: Int64, asOfDate: Date, currency: String, lines: [BkBalanceSheetLine]) -> Int64? {
    guard let db else { return nil }
    let iso = ISO8601DateFormatter()
    _ = exec("BEGIN;")
    let insertSnap = "INSERT INTO bk_balance_sheets (book_id, as_of_date, currency, created_at) VALUES (?, ?, ?, ?);"
    var stmt1: OpaquePointer?
    guard sqlite3_prepare_v2(db, insertSnap, -1, &stmt1, nil) == SQLITE_OK else {
      _ = exec("ROLLBACK;")
      return nil
    }
    sqlite3_bind_int64(stmt1, 1, bookId)
    bindText(stmt1, 2, iso.string(from: asOfDate))
    bindText(stmt1, 3, currency)
    bindText(stmt1, 4, iso.string(from: Date()))
    guard sqlite3_step(stmt1) == SQLITE_DONE else {
      sqlite3_finalize(stmt1)
      _ = exec("ROLLBACK;")
      return nil
    }
    sqlite3_finalize(stmt1)
    let snapId = sqlite3_last_insert_rowid(db)

    let insertLine = "INSERT INTO bk_balance_sheet_lines (book_id, balance_sheet_id, side, group_name, item_key, item_name, amount, sort_order, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
    for l in lines {
      var stmt2: OpaquePointer?
      if sqlite3_prepare_v2(db, insertLine, -1, &stmt2, nil) != SQLITE_OK {
        _ = exec("ROLLBACK;")
        return nil
      }
      sqlite3_bind_int64(stmt2, 1, l.bookId)
      sqlite3_bind_int64(stmt2, 2, snapId)
      bindText(stmt2, 3, l.side)
      bindText(stmt2, 4, l.groupName)
      bindText(stmt2, 5, l.itemKey)
      bindText(stmt2, 6, l.itemName)
      sqlite3_bind_double(stmt2, 7, l.amount)
      sqlite3_bind_int(stmt2, 8, Int32(l.sortOrder))
      bindText(stmt2, 9, iso.string(from: Date()))
      if sqlite3_step(stmt2) != SQLITE_DONE {
        sqlite3_finalize(stmt2)
        _ = exec("ROLLBACK;")
        return nil
      }
      sqlite3_finalize(stmt2)
    }
    _ = exec("COMMIT;")
    return snapId
  }
}

@MainActor
struct BookkeepingTransactionsView: View {
  @StateObject private var store = BookkeepingStore.shared
  @State private var month: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
  @State private var type: String = "all"
  @State private var keyword: String = ""
  @State private var transactions: [BkTransaction] = []
  @State private var loading: Bool = false
  @State private var editing: BkTransaction?

  var body: some View {
    ZStack {
      GlassBackgroundView()
      List {
        GlassCard {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text(Self.monthFormatter.string(from: month))
                .font(.headline)
                .foregroundStyle(.white)
              Spacer()
              DatePicker("", selection: $month, displayedComponents: [.date])
                .labelsHidden()
                .tint(.white)
                .onChange(of: month) { _, _ in
                  refresh()
                }
            }
            TextField("搜索备注", text: $keyword)
              .textFieldStyle(.plain)
              .foregroundStyle(.white)
              .onSubmit { refresh() }
            Picker("", selection: $type) {
              Text("全部").tag("all")
              Text("支出").tag("expense")
              Text("收入").tag("income")
            }
            .pickerStyle(.segmented)
            .onChange(of: type) { _, _ in refresh() }
          }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)

        if loading {
          ProgressView().tint(.white)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } else if transactions.isEmpty {
          Text("没有找到流水记录")
            .foregroundStyle(.white.opacity(0.5))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } else {
          ForEach(transactions) { tx in
            GlassCard {
              HStack {
                VStack(alignment: .leading, spacing: 6) {
                  Text(store.categoryName(id: tx.categoryId))
                    .foregroundStyle(.white)
                    .font(.headline)
                    .lineLimit(1)
                  Text("\(Self.dayFormatter.string(from: tx.occurredAt)) \(Self.timeFormatter.string(from: tx.occurredAt)) · \(store.accountName(id: tx.accountId))")
                    .foregroundStyle(.white.opacity(0.6))
                    .font(.caption)
                    .lineLimit(1)
                }
                Spacer()
                Text(String(format: "%.2f", tx.amount))
                  .foregroundStyle(tx.type == "income" ? .green : .white)
                  .font(.headline)
              }
              .contentShape(Rectangle())
              .onTapGesture { editing = tx }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
              Button(role: .destructive) {
                store.deleteTransaction(id: tx.id)
                refresh()
              } label: {
                Label("删除", systemImage: "trash")
              }
            }
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Color.clear)
    }
    .navigationTitle("流水明细")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      store.reloadAll()
      refresh()
    }
    .sheet(item: $editing) { tx in
      BookkeepingTransactionEditView(transaction: tx)
    }
  }

  private func refresh() {
    loading = true
    defer { loading = false }
    let cal = Calendar.current
    let start = cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
    let end = cal.date(byAdding: DateComponents(month: 1, day: -1, hour: 23, minute: 59, second: 59), to: start) ?? month
    let t = (type == "all") ? nil : type
    let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    transactions = DatabaseManager.shared.readBkTransactions(start: start, end: end, type: t, keyword: k)
  }

  static let monthFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "yyyy年M月"
    return df
  }()
  static let dayFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "M月d日"
    return df
  }()
  static let timeFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateFormat = "HH:mm"
    return df
  }()
}

@MainActor
struct BookkeepingSettingsView: View {
  @StateObject private var store = BookkeepingStore.shared
  @State private var tab: Int = 0
  @State private var catType: String = "expense"
  @State private var showingAdd: Bool = false
  @State private var editingCategory: BkCategory?
  @State private var editingAccount: BkAccount?
  @State private var exporting: Bool = false

  var body: some View {
    ZStack {
      GlassBackgroundView()
      VStack(spacing: 12) {
        Picker("", selection: $tab) {
          Text("分类").tag(0)
          Text("账户").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 8)

        if tab == 0 {
          Picker("", selection: $catType) {
            Text("支出").tag("expense")
            Text("收入").tag("income")
          }
          .pickerStyle(.segmented)
          .padding(.horizontal, 16)
        }

        List {
          if tab == 0 {
            ForEach(categories) { c in
              GlassCard {
                HStack {
                  Text(c.name)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                  Spacer()
                  Toggle("", isOn: Binding(get: { c.isActive }, set: { v in
                    var n = c
                    n.isActive = v
                    store.updateCategory(n)
                  }))
                  .labelsHidden()
                  .tint(.white)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingCategory = c }
              }
              .listRowBackground(Color.clear)
              .listRowSeparator(.hidden)
            }
            .onMove { src, dst in
              var list = categories
              list.move(fromOffsets: src, toOffset: dst)
              for (idx, item) in list.enumerated() {
                var n = item
                n.sortOrder = idx
                store.updateCategory(n)
              }
            }
          } else {
            ForEach(accounts) { a in
              GlassCard {
                HStack {
                  Text(a.name)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                  Spacer()
                  Toggle("", isOn: Binding(get: { a.isActive }, set: { v in
                    var n = a
                    n.isActive = v
                    store.updateAccount(n)
                  }))
                  .labelsHidden()
                  .tint(.white)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingAccount = a }
              }
              .listRowBackground(Color.clear)
              .listRowSeparator(.hidden)
            }
            .onMove { src, dst in
              var list = accounts
              list.move(fromOffsets: src, toOffset: dst)
              for (idx, item) in list.enumerated() {
                var n = item
                n.sortOrder = idx
                store.updateAccount(n)
              }
            }
          }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
      }
    }
    .navigationTitle("记账设置")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        EditButton().foregroundStyle(.white)
        Button { showingAdd = true } label: { Image(systemName: "plus") }
          .foregroundStyle(.white)
      }
      ToolbarItem(placement: .bottomBar) {
        Button(exporting ? "导出中…" : "导出本月 CSV") {
          exportMonthCsv()
        }
        .foregroundStyle(.white)
        .disabled(exporting)
      }
    }
    .onAppear { store.reloadAll() }
    .sheet(isPresented: $showingAdd) {
      if tab == 0 {
        BookkeepingCategoryEditView(category: nil, type: catType)
      } else {
        BookkeepingAccountEditView(account: nil)
      }
    }
    .sheet(item: $editingCategory) { c in
      BookkeepingCategoryEditView(category: c, type: c.type)
    }
    .sheet(item: $editingAccount) { a in
      BookkeepingAccountEditView(account: a)
    }
  }

  private var categories: [BkCategory] {
    DatabaseManager.shared.readBkCategories(type: catType, includeInactive: true)
  }

  private var accounts: [BkAccount] {
    DatabaseManager.shared.readBkAccounts(includeInactive: true)
  }

  private func exportMonthCsv() {
    exporting = true
    defer { exporting = false }
    let cal = Calendar.current
    let start = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
    let end = cal.date(byAdding: DateComponents(month: 1, day: -1, hour: 23, minute: 59, second: 59), to: start) ?? Date()
    let txs = DatabaseManager.shared.readBkTransactions(start: start, end: end, type: nil, keyword: nil)
    let categoryNames = Dictionary(uniqueKeysWithValues: store.categories.map { ($0.id, $0.name) })
    let accountNames = Dictionary(uniqueKeysWithValues: store.accounts.map { ($0.id, $0.name) })
    if let url = BookkeepingExporter.exportCsv(transactions: txs, categoryNames: categoryNames, accountNames: accountNames) {
      ShareSheet.present(url: url)
    }
  }
}

struct BookkeepingCategoryEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BookkeepingStore.shared
  let category: BkCategory?
  let type: String
  @State private var name: String = ""

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              TextField("名称", text: $name)
                .foregroundStyle(.white)
                .textFieldStyle(.plain)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(category == nil ? "新增分类" : "编辑分类")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            save()
          }
          .foregroundStyle(.white)
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .onAppear {
        name = category?.name ?? ""
      }
    }
  }

  private func save() {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty else { return }
    if var c = category {
      c.name = n
      store.updateCategory(c)
    } else {
      _ = DatabaseManager.shared.createBkCategory(BkCategory(id: 0, bookId: 1, type: type, name: n, iconKey: nil, sortOrder: 0, isActive: true, createdAt: Date(), updatedAt: Date()))
      store.reloadAll()
    }
    dismiss()
  }
}

struct BookkeepingAccountEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BookkeepingStore.shared
  let account: BkAccount?
  @State private var name: String = ""
  @State private var currency: String = "CNY"

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                TextField("名称", text: $name)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                TextField("币种", text: $currency)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(account == nil ? "新增账户" : "编辑账户")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            save()
          }
          .foregroundStyle(.white)
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .onAppear {
        name = account?.name ?? ""
        currency = account?.currency ?? "CNY"
      }
    }
  }

  private func save() {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty else { return }
    if var a = account {
      a.name = n
      a.currency = currency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "CNY" : currency.trimmingCharacters(in: .whitespacesAndNewlines)
      store.updateAccount(a)
    } else {
      _ = DatabaseManager.shared.createBkAccount(BkAccount(id: 0, bookId: 1, name: n, currency: currency, iconKey: nil, sortOrder: 0, isActive: true, createdAt: Date(), updatedAt: Date()))
      store.reloadAll()
    }
    dismiss()
  }
}

@MainActor
struct BookkeepingTransactionEditView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store = BookkeepingStore.shared
  let transaction: BkTransaction?

  @State private var type: String = "expense"
  @State private var amount: String = ""
  @State private var selectedCategory: Int64?
  @State private var selectedAccount: Int64?
  @State private var date: Date = Date()
  @State private var note: String = ""
  @State private var isLargeExpense: Bool = false
  @State private var isFrequent: Bool = true
  @FocusState private var amountFocused: Bool

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 16) {
            Picker("类型", selection: $type) {
              Text("支出").tag("expense")
              Text("收入").tag("income")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            GlassCard {
              TextField("0.00", text: $amount)
                .keyboardType(.decimalPad)
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .focused($amountFocused)
            }

            categoryPicker
            accountPicker

            GlassCard {
              DatePicker("日期", selection: $date)
                .foregroundStyle(.white)
                .tint(.white)
            }

            GlassCard {
              TextField("备注", text: $note)
                .foregroundStyle(.white)
            }

            GlassCard {
              VStack(spacing: 12) {
                Toggle(isOn: $isLargeExpense) {
                  Text("大额支出")
                    .foregroundStyle(.white.opacity(0.9))
                }
                .tint(.white)
                Toggle(isOn: $isFrequent) {
                  Text("是否高频")
                    .foregroundStyle(.white.opacity(0.9))
                }
                .tint(.white)
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(transaction == nil ? "记一笔" : "编辑流水")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") { save() }
            .foregroundStyle(.white)
            .disabled(amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedCategory == nil || selectedAccount == nil)
        }
      }
      .onAppear {
        store.reloadAll()
        if let tx = transaction {
          type = tx.type
          amount = String(format: "%.2f", tx.amount)
          selectedCategory = tx.categoryId
          selectedAccount = tx.accountId
          date = tx.occurredAt
          note = tx.note ?? ""
          isLargeExpense = tx.isLargeExpense
          isFrequent = tx.isFrequent
        } else {
          amountFocused = true
          if let firstCat = store.categories.first(where: { $0.type == type && $0.isActive }) {
            selectedCategory = firstCat.id
          }
          if let firstAcc = store.accounts.first(where: { $0.isActive }) {
            selectedAccount = firstAcc.id
          }
        }
      }
      .onChange(of: type) { _, newType in
        if let firstCat = store.categories.first(where: { $0.type == newType && $0.isActive }) {
          selectedCategory = firstCat.id
        }
      }
    }
  }

  private var categoryPicker: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text("分类")
          .font(.caption)
          .foregroundStyle(.white.opacity(0.7))
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(store.categories.filter { $0.type == type && $0.isActive }) { c in
              Button {
                selectedCategory = c.id
              } label: {
                Text(c.name)
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  .background(selectedCategory == c.id ? Color.blue : Color.white.opacity(0.1))
                  .cornerRadius(8)
                  .foregroundStyle(.white)
              }
            }
          }
        }
      }
    }
  }

  private var accountPicker: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text("账户")
          .font(.caption)
          .foregroundStyle(.white.opacity(0.7))
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(store.accounts.filter(\.isActive)) { a in
              Button {
                selectedAccount = a.id
              } label: {
                Text(a.name)
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  .background(selectedAccount == a.id ? Color.blue : Color.white.opacity(0.1))
                  .cornerRadius(8)
                  .foregroundStyle(.white)
              }
            }
          }
        }
      }
    }
  }

  private func save() {
    guard let amt = Double(amount), let catId = selectedCategory, let accId = selectedAccount else { return }
    let t = BkTransaction(
      id: transaction?.id ?? 0,
      bookId: 1,
      type: type,
      amount: amt,
      categoryId: catId,
      accountId: accId,
      occurredAt: date,
      note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
      isLargeExpense: isLargeExpense,
      isFrequent: isFrequent,
      deletedAt: nil,
      createdAt: transaction?.createdAt ?? Date(),
      updatedAt: Date()
    )
    if transaction == nil {
      store.addTransaction(t)
    } else {
      store.updateTransaction(t)
    }
    dismiss()
  }
}

@MainActor
struct BookkeepingBalanceSheetView: View {
  @State private var loading: Bool = true
  @State private var asOfDate: Date = Calendar.current.startOfDay(for: Date())
  @State private var latestSnapshotId: Int64?
  @State private var values: [String: String] = [:]

  var body: some View {
    ZStack {
      GlassBackgroundView()
      if loading {
        ProgressView().tint(.white)
      } else {
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              HStack {
                Text("快照日期")
                  .foregroundStyle(.white)
                Spacer()
                DatePicker("", selection: $asOfDate, displayedComponents: [.date])
                  .labelsHidden()
                  .tint(.white)
                  .onChange(of: asOfDate) { _, newValue in
                    loadForDate(newValue)
                  }
              }
            }

            if horizontalLayout {
              HStack(alignment: .top, spacing: 12) {
                sideView(side: "asset", title: "资产", defs: defs.filter { $0.side == "asset" })
                sideView(side: "liability", title: "负债", defs: defs.filter { $0.side == "liability" })
              }
            } else {
              sideView(side: "asset", title: "资产", defs: defs.filter { $0.side == "asset" })
              sideView(side: "liability", title: "负债", defs: defs.filter { $0.side == "liability" })
            }

            metricsView
          }
          .padding(16)
        }
      }
    }
    .navigationTitle("资产负债表")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("保存") { save() }
          .foregroundStyle(.white)
      }
    }
    .onAppear {
      loadLatest()
    }
  }

  private var horizontalLayout: Bool {
    UIScreen.main.bounds.width >= 960
  }

  private func loadLatest() {
    loading = true
    defer { loading = false }
    if let snap = DatabaseManager.shared.readLatestBkBalanceSheetSnapshot() {
      loadForDate(snap.asOfDate, snapshotId: snap.id)
      return
    }
    ensureDefaults()
  }

  private func loadForDate(_ date: Date, snapshotId: Int64? = nil) {
    loading = true
    defer { loading = false }
    let day = Calendar.current.startOfDay(for: date)
    if let snap = snapshotId.flatMap({ _ in DatabaseManager.shared.readBkBalanceSheetSnapshotByDate(day) }) ?? DatabaseManager.shared.readBkBalanceSheetSnapshotByDate(day) {
      ensureDefaults()
      let lines = DatabaseManager.shared.readBkBalanceSheetLines(snap.id)
      for l in lines {
        values[l.itemKey] = String(format: "%.2f", l.amount)
      }
      asOfDate = day
      latestSnapshotId = snap.id
    } else {
      ensureDefaults()
      asOfDate = day
      latestSnapshotId = nil
    }
  }

  private func ensureDefaults() {
    for def in defs {
      if values[def.itemKey] == nil {
        values[def.itemKey] = "0.00"
      }
    }
  }

  private func sideView(side: String, title: String, defs: [BalanceDef]) -> some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 12) {
        Text(title)
          .font(.headline)
          .foregroundStyle(.white)
        ForEach(groupNames(in: defs), id: \.self) { group in
          VStack(alignment: .leading, spacing: 8) {
            Text(group)
              .font(.caption.weight(.semibold))
              .foregroundStyle(.white.opacity(0.7))
            ForEach(defs.filter { $0.groupName == group }) { def in
              HStack {
                Text(def.itemName)
                  .foregroundStyle(.white)
                  .lineLimit(1)
                Spacer()
                TextField("", text: Binding(get: { values[def.itemKey] ?? "0.00" }, set: { values[def.itemKey] = $0 }))
                  .keyboardType(.decimalPad)
                  .multilineTextAlignment(.trailing)
                  .foregroundStyle(.white)
                  .frame(width: 120)
              }
              Divider().background(Color.white.opacity(0.12))
            }
          }
        }
      }
      .padding(6)
    }
  }

  private var metricsView: some View {
    let assetTotal = sum(keys: defs.filter { $0.side == "asset" }.map(\.itemKey))
    let liabilityTotal = sum(keys: defs.filter { $0.side == "liability" }.map(\.itemKey))
    let netWorth = assetTotal - liabilityTotal
    return GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        Text("关键指标")
          .font(.headline)
          .foregroundStyle(.white)
        metricRow("资产合计", assetTotal)
        metricRow("负债合计", liabilityTotal)
        metricRow("净资产", netWorth)
        if let id = latestSnapshotId {
          Text("已加载快照：\(id)")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.5))
        } else {
          Text("当前日期无快照")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.5))
        }
      }
      .padding(6)
    }
  }

  private func metricRow(_ title: String, _ value: Double) -> some View {
    HStack {
      Text(title)
        .foregroundStyle(.white.opacity(0.8))
      Spacer()
      Text(String(format: "%.2f", value))
        .foregroundStyle(.white)
        .font(.headline.monospacedDigit())
    }
  }

  private func sum(keys: [String]) -> Double {
    keys.reduce(0) { acc, k in
      acc + (Double(values[k]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0)
    }
  }

  private func groupNames(in defs: [BalanceDef]) -> [String] {
    Array(Set(defs.map(\.groupName))).sorted()
  }

  private func save() {
    ensureDefaults()
    let now = Date()
    let lines: [BkBalanceSheetLine] = defs.enumerated().map { idx, def in
      let amount = Double(values[def.itemKey]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
      return BkBalanceSheetLine(
        id: 0,
        bookId: 1,
        balanceSheetId: 0,
        side: def.side,
        groupName: def.groupName,
        itemKey: def.itemKey,
        itemName: def.itemName,
        amount: max(amount, 0),
        sortOrder: idx,
        createdAt: now
      )
    }
    latestSnapshotId = DatabaseManager.shared.createBkBalanceSheetSnapshot(bookId: 1, asOfDate: asOfDate, currency: "CNY", lines: lines)
  }

  struct BalanceDef: Identifiable, Hashable {
    var id: String { itemKey }
    let side: String
    let groupName: String
    let itemKey: String
    let itemName: String
  }

  private var defs: [BalanceDef] {
    [
      BalanceDef(side: "asset", groupName: "资产", itemKey: "cash", itemName: "现金"),
      BalanceDef(side: "asset", groupName: "资产", itemKey: "demand_deposit", itemName: "活存"),
      BalanceDef(side: "asset", groupName: "投资性资产", itemKey: "stocks", itemName: "股票/基金"),
      BalanceDef(side: "asset", groupName: "自用资产", itemKey: "home", itemName: "自住房产"),
      BalanceDef(side: "asset", groupName: "自用资产", itemKey: "car", itemName: "汽车"),
      BalanceDef(side: "liability", groupName: "负债", itemKey: "credit_card", itemName: "信用卡"),
      BalanceDef(side: "liability", groupName: "自用性负债", itemKey: "mortgage", itemName: "房贷"),
      BalanceDef(side: "liability", groupName: "自用性负债", itemKey: "car_loan", itemName: "车贷"),
    ]
  }
}

enum ShareSheet {
  static func present(url: URL) {
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
          let root = scene.windows.first?.rootViewController else { return }
    let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    root.present(vc, animated: true)
  }
}

enum BookkeepingExporter {
  static func exportCsv(transactions: [BkTransaction], categoryNames: [Int64: String], accountNames: [Int64: String]) -> URL? {
    let header = "id,type,amount,category,account,occurred_at,note\n"
    let rows = transactions.map { tx in
      let note = (tx.note ?? "").replacingOccurrences(of: "\"", with: "\"\"")
      let cat = (categoryNames[tx.categoryId] ?? "未知分类").replacingOccurrences(of: "\"", with: "\"\"")
      let acc = (accountNames[tx.accountId] ?? "未知账户").replacingOccurrences(of: "\"", with: "\"\"")
      let occurred = ISO8601DateFormatter().string(from: tx.occurredAt)
      return "\(tx.id),\(tx.type),\(String(format: "%.2f", tx.amount)),\"\(cat)\",\"\(acc)\",\(occurred),\"\(note)\""
    }.joined(separator: "\n")
    let csv = header + rows + "\n"
    guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
    let url = docs.appendingPathComponent("bk_export_\(Int(Date().timeIntervalSince1970)).csv")
    do {
      try csv.data(using: .utf8)?.write(to: url, options: .atomic)
      return url
    } catch {
      return nil
    }
  }
}

struct SettingsAlert: Identifiable {
  let id = UUID()
  let title: String
  let message: String
}

@MainActor
final class SettingsStore: ObservableObject {
  static let shared = SettingsStore()
  @Published var autoICloudSync: Bool = false
  @Published var busy: Bool = false

  private init() {}

  func load() {
    autoICloudSync = UserDefaults.standard.bool(forKey: "icloud_auto_sync")
  }

  func setAutoICloudSync(_ value: Bool) {
    UserDefaults.standard.set(value, forKey: "icloud_auto_sync")
    autoICloudSync = value
  }
}

enum SettingsBackupManager {
  enum BackupError: LocalizedError {
    case noDocumentsDir
    case missingBackupPayload
    case iCloudUnavailable
    case iCloudBackupMissing
    case reopenFailed
    case sourceZipMissing

    var errorDescription: String? {
      switch self {
      case .noDocumentsDir: "无法访问 Documents 目录"
      case .missingBackupPayload: "备份包中缺少 SpiritMindDB（或 abcde_records.db）；SpiritMindMedia 可选"
      case .iCloudUnavailable: "iCloud 不可用（未登录或未开启 iCloud Drive）"
      case .iCloudBackupMissing: "iCloud 中未找到备份文件"
      case .reopenFailed: "恢复后重新打开数据库失败"
      case .sourceZipMissing: "找不到导入文件（文件可能已被系统清理或权限失效）"
      }
    }
  }

  enum ZipError: LocalizedError {
    case invalidZip
    case pathTraversal
    case ioFailed
    case compressionFailed

    var errorDescription: String? {
      switch self {
      case .invalidZip: "ZIP 文件格式不正确"
      case .pathTraversal: "ZIP 内包含非法路径"
      case .ioFailed: "文件读写失败"
      case .compressionFailed: "压缩/解压失败"
      }
    }
  }

  enum ZipUtilities {
    struct CentralEntry {
      let name: Data
      let method: UInt16
      let modTime: UInt16
      let modDate: UInt16
      let crc32: UInt32
      let compressedSize: UInt32
      let uncompressedSize: UInt32
      let localHeaderOffset: UInt32
      let externalAttributes: UInt32
    }

    static func createZip(fromDirectory directoryURL: URL, to zipURL: URL) throws {
      let fm = FileManager.default
      let root = directoryURL.standardizedFileURL
      let urls = (fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [.skipsHiddenFiles])?.allObjects as? [URL]) ?? []
      let sorted = urls.sorted { $0.path < $1.path }

      var out = Data()
      out.reserveCapacity(1024 * 128)
      var central: [CentralEntry] = []

      func relativePath(for url: URL, isDirectory: Bool) throws -> String {
        let rel = url.path.replacingOccurrences(of: root.path, with: "")
        let trimmed = rel.hasPrefix("/") ? String(rel.dropFirst()) : rel
        var s = trimmed.replacingOccurrences(of: "\\", with: "/")
        let comps = s.split(separator: "/").map(String.init)
        if comps.contains("..") { throw ZipError.pathTraversal }
        s = comps.filter { !$0.isEmpty && $0 != "." }.joined(separator: "/")
        if isDirectory, !s.hasSuffix("/") { s.append("/") }
        return s
      }

      func dosDateTime(from date: Date) -> (UInt16, UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, c.year ?? 1980))
        let month = max(1, min(12, c.month ?? 1))
        let day = max(1, min(31, c.day ?? 1))
        let hour = max(0, min(23, c.hour ?? 0))
        let minute = max(0, min(59, c.minute ?? 0))
        let second = max(0, min(59, c.second ?? 0))
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
      }

      func crc32(of data: Data) -> UInt32 {
        data.withUnsafeBytes { buf in
          guard let base = buf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
          return UInt32(zlib.crc32(0, base, uInt(data.count)))
        }
      }

      func deflateRaw(_ data: Data) throws -> Data {
        var stream = z_stream()
        let initStatus = deflateInit2_(
          &stream,
          Z_DEFAULT_COMPRESSION,
          Z_DEFLATED,
          -MAX_WBITS,
          8,
          Z_DEFAULT_STRATEGY,
          ZLIB_VERSION,
          Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw ZipError.compressionFailed }
        defer { deflateEnd(&stream) }

        return try data.withUnsafeBytes { srcBuf in
          guard let src = srcBuf.bindMemory(to: Bytef.self).baseAddress else { return Data() }
          stream.next_in = UnsafeMutablePointer<Bytef>(mutating: src)
          stream.avail_in = uInt(data.count)

          var outData = Data()
          let chunkSize = max(32 * 1024, data.count / 4)
          var buffer = Data(count: chunkSize)

          while true {
            var status: Int32 = Z_OK
            let produced: Int = buffer.withUnsafeMutableBytes { outBuf in
              guard let dst = outBuf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
              stream.next_out = dst
              stream.avail_out = uInt(outBuf.count)
              status = deflate(&stream, stream.avail_in == 0 ? Z_FINISH : Z_NO_FLUSH)
              return outBuf.count - Int(stream.avail_out)
            }
            if produced > 0 {
              outData.append(buffer.prefix(produced))
            }
            if status == Z_STREAM_END { break }
            if status != Z_OK && status != Z_BUF_ERROR { throw ZipError.compressionFailed }
            if stream.avail_in == 0 && status == Z_BUF_ERROR { break }
          }
          return outData
        }
      }

      func inflateRaw(_ data: Data, uncompressedSize: Int) throws -> Data {
        var stream = z_stream()
        let initStatus = inflateInit2_(
          &stream,
          -MAX_WBITS,
          ZLIB_VERSION,
          Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw ZipError.compressionFailed }
        defer { inflateEnd(&stream) }

        var out = Data(count: max(0, uncompressedSize))
        let outCount = out.count
        return try data.withUnsafeBytes { srcBuf in
          guard let src = srcBuf.bindMemory(to: Bytef.self).baseAddress else { return Data() }
          return try out.withUnsafeMutableBytes { dstBuf in
            guard let dst = dstBuf.bindMemory(to: Bytef.self).baseAddress else { return Data() }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: src)
            stream.avail_in = uInt(data.count)
            stream.next_out = dst
            stream.avail_out = uInt(outCount)
            let status = inflate(&stream, Z_FINISH)
            guard status == Z_STREAM_END else { throw ZipError.compressionFailed }
            let produced = outCount - Int(stream.avail_out)
            return Data(bytes: dst, count: max(0, produced))
          }
        }
      }

      func writeUInt16(_ v: UInt16) { out.append(contentsOf: withUnsafeBytes(of: v.littleEndian, Array.init)) }
      func writeUInt32(_ v: UInt32) { out.append(contentsOf: withUnsafeBytes(of: v.littleEndian, Array.init)) }

      func writeLocalHeader(name: Data, method: UInt16, modTime: UInt16, modDate: UInt16, crc: UInt32, comp: UInt32, uncomp: UInt32) {
        writeUInt32(0x04034b50)
        writeUInt16(20)
        writeUInt16(0)
        writeUInt16(method)
        writeUInt16(modTime)
        writeUInt16(modDate)
        writeUInt32(crc)
        writeUInt32(comp)
        writeUInt32(uncomp)
        writeUInt16(UInt16(name.count))
        writeUInt16(0)
        out.append(name)
      }

      func writeCentralHeader(_ e: CentralEntry) {
        writeUInt32(0x02014b50)
        writeUInt16(20)
        writeUInt16(20)
        writeUInt16(0)
        writeUInt16(e.method)
        writeUInt16(e.modTime)
        writeUInt16(e.modDate)
        writeUInt32(e.crc32)
        writeUInt32(e.compressedSize)
        writeUInt32(e.uncompressedSize)
        writeUInt16(UInt16(e.name.count))
        writeUInt16(0)
        writeUInt16(0)
        writeUInt16(0)
        writeUInt16(0)
        writeUInt32(e.externalAttributes)
        writeUInt32(e.localHeaderOffset)
        out.append(e.name)
      }

      for url in sorted {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
        let isDir = values.isDirectory ?? false
        let rel = try relativePath(for: url, isDirectory: isDir)
        if rel.isEmpty { continue }
        let nameData = Data(rel.utf8)
        let localOffset = UInt32(out.count)
        let date = values.contentModificationDate ?? Date()
        let (dosTime, dosDate) = dosDateTime(from: date)

        if isDir {
          writeLocalHeader(name: nameData, method: 0, modTime: dosTime, modDate: dosDate, crc: 0, comp: 0, uncomp: 0)
          central.append(CentralEntry(
            name: nameData,
            method: 0,
            modTime: dosTime,
            modDate: dosDate,
            crc32: 0,
            compressedSize: 0,
            uncompressedSize: 0,
            localHeaderOffset: localOffset,
            externalAttributes: 0x10
          ))
          continue
        }

        let plain = try Data(contentsOf: url)
        let plainCrc = crc32(of: plain)
        var compressed = try deflateRaw(plain)
        var method: UInt16 = 8
        if compressed.count >= plain.count {
          compressed = plain
          method = 0
        }

        writeLocalHeader(
          name: nameData,
          method: method,
          modTime: dosTime,
          modDate: dosDate,
          crc: plainCrc,
          comp: UInt32(compressed.count),
          uncomp: UInt32(plain.count)
        )
        out.append(compressed)

        central.append(CentralEntry(
          name: nameData,
          method: method,
          modTime: dosTime,
          modDate: dosDate,
          crc32: plainCrc,
          compressedSize: UInt32(compressed.count),
          uncompressedSize: UInt32(plain.count),
          localHeaderOffset: localOffset,
          externalAttributes: 0
        ))
      }

      let centralOffset = UInt32(out.count)
      for e in central { writeCentralHeader(e) }
      let centralSize = UInt32(out.count) - centralOffset

      writeUInt32(0x06054b50)
      writeUInt16(0)
      writeUInt16(0)
      writeUInt16(UInt16(central.count))
      writeUInt16(UInt16(central.count))
      writeUInt32(centralSize)
      writeUInt32(centralOffset)
      writeUInt16(0)

      do {
        try out.write(to: zipURL, options: .atomic)
      } catch {
        throw ZipError.ioFailed
      }
    }

    static func unzip(zipFile zipURL: URL, to destinationURL: URL) throws {
      let fm = FileManager.default
      let data: Data
      do {
        data = try Data(contentsOf: zipURL)
      } catch {
        throw ZipError.ioFailed
      }

      func readUInt16(at offset: Int) throws -> UInt16 {
        guard offset + 2 <= data.count else { throw ZipError.invalidZip }
        var value: UInt16 = 0
        withUnsafeMutableBytes(of: &value) { dst in
          data.copyBytes(to: dst, from: offset..<(offset + 2))
        }
        return UInt16(littleEndian: value)
      }

      func readUInt32(at offset: Int) throws -> UInt32 {
        guard offset + 4 <= data.count else { throw ZipError.invalidZip }
        var value: UInt32 = 0
        withUnsafeMutableBytes(of: &value) { dst in
          data.copyBytes(to: dst, from: offset..<(offset + 4))
        }
        return UInt32(littleEndian: value)
      }

      func slice(at offset: Int, length: Int) throws -> Data {
        guard offset + length <= data.count else { throw ZipError.invalidZip }
        return data.subdata(in: offset..<(offset + length))
      }

      func locateEOCD() -> Int? {
        let sig: UInt32 = 0x06054b50
        let maxLen = min(data.count, 22 + 0xffff)
        if maxLen < 22 { return nil }
        let start = data.count - maxLen
        for i in stride(from: data.count - 22, through: start, by: -1) {
          if i >= 0, i + 4 <= data.count {
            if (try? readUInt32(at: i)) == sig { return i }
          }
        }
        return nil
      }

      guard let eocd = locateEOCD() else { throw ZipError.invalidZip }
      let totalEntries = Int(try readUInt16(at: eocd + 10))
      let centralSize = Int(try readUInt32(at: eocd + 12))
      let centralOffset = Int(try readUInt32(at: eocd + 16))
      guard centralOffset + centralSize <= data.count else { throw ZipError.invalidZip }

      func sanitize(path: String) throws -> String {
        var p = path.replacingOccurrences(of: "\\", with: "/")
        let comps = p.split(separator: "/").map(String.init)
        if comps.contains("..") { throw ZipError.pathTraversal }
        p = comps.filter { !$0.isEmpty && $0 != "." }.joined(separator: "/")
        return p
      }

      func inflateRaw(_ data: Data, uncompressedSize: Int) throws -> Data {
        var stream = z_stream()
        let initStatus = inflateInit2_(
          &stream,
          -MAX_WBITS,
          ZLIB_VERSION,
          Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw ZipError.compressionFailed }
        defer { inflateEnd(&stream) }

        var out = Data(count: max(0, uncompressedSize))
        let outCount = out.count
        return try data.withUnsafeBytes { srcBuf in
          guard let src = srcBuf.bindMemory(to: Bytef.self).baseAddress else { return Data() }
          return try out.withUnsafeMutableBytes { dstBuf in
            guard let dst = dstBuf.bindMemory(to: Bytef.self).baseAddress else { return Data() }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: src)
            stream.avail_in = uInt(data.count)
            stream.next_out = dst
            stream.avail_out = uInt(outCount)
            let status = inflate(&stream, Z_FINISH)
            guard status == Z_STREAM_END else { throw ZipError.compressionFailed }
            let produced = outCount - Int(stream.avail_out)
            return Data(bytes: dst, count: max(0, produced))
          }
        }
      }

      var cursor = centralOffset
      for _ in 0..<totalEntries {
        let sig = try readUInt32(at: cursor)
        guard sig == 0x02014b50 else { throw ZipError.invalidZip }
        let method = try readUInt16(at: cursor + 10)
        let compSize = Int(try readUInt32(at: cursor + 20))
        let uncompSize = Int(try readUInt32(at: cursor + 24))
        let nameLen = Int(try readUInt16(at: cursor + 28))
        let extraLen = Int(try readUInt16(at: cursor + 30))
        let commentLen = Int(try readUInt16(at: cursor + 32))
        let localOffset = Int(try readUInt32(at: cursor + 42))
        let nameData = try slice(at: cursor + 46, length: nameLen)
        let rawName = String(data: nameData, encoding: .utf8) ?? ""
        let name = try sanitize(path: rawName)

        cursor += 46 + nameLen + extraLen + commentLen

        if name.isEmpty { continue }
        if name.hasSuffix("/") {
          let dirURL = destinationURL.appendingPathComponent(name, isDirectory: true)
          try? fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
          continue
        }

        let localSig = try readUInt32(at: localOffset)
        guard localSig == 0x04034b50 else { throw ZipError.invalidZip }
        let localNameLen = Int(try readUInt16(at: localOffset + 26))
        let localExtraLen = Int(try readUInt16(at: localOffset + 28))
        let dataStart = localOffset + 30 + localNameLen + localExtraLen
        let compData = try slice(at: dataStart, length: compSize)

        let outData: Data
        if method == 0 {
          outData = compData
        } else if method == 8 {
          outData = try inflateRaw(compData, uncompressedSize: uncompSize)
        } else {
          throw ZipError.invalidZip
        }

        let fileURL = destinationURL.appendingPathComponent(name, isDirectory: false)
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
          try outData.write(to: fileURL, options: .atomic)
        } catch {
          throw ZipError.ioFailed
        }
      }
    }
  }

  static func exportLocalZip() async throws -> URL {
    try await Task.detached(priority: .userInitiated) {
      let fm = FileManager.default
      guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else {
        throw BackupError.noDocumentsDir
      }
      let timestamp = Int(Date().timeIntervalSince1970)
      let workDir = caches.appendingPathComponent("spiritmind_export_\(timestamp)", isDirectory: true)
      let zipURL = caches.appendingPathComponent("spiritmind_backup_\(timestamp).zip")

      if fm.fileExists(atPath: workDir.path) { try? fm.removeItem(at: workDir) }
      if fm.fileExists(atPath: zipURL.path) { try? fm.removeItem(at: zipURL) }
      try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

      if let dbRoot = DatabaseManager.shared.databaseRootURL(), fm.fileExists(atPath: dbRoot.path) {
        try fm.copyItem(at: dbRoot, to: workDir.appendingPathComponent("SpiritMindDB", isDirectory: true))
      }
      if let mediaRoot = DatabaseManager.shared.mediaRootURL(), fm.fileExists(atPath: mediaRoot.path) {
        try fm.copyItem(at: mediaRoot, to: workDir.appendingPathComponent("SpiritMindMedia", isDirectory: true))
      }

      try ZipUtilities.createZip(fromDirectory: workDir, to: zipURL)
      return zipURL
    }.value
  }

  static func importFromZip(_ zipURL: URL) async throws {
    try await Task.detached(priority: .userInitiated) {
      let fm = FileManager.default
      guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else {
        throw BackupError.noDocumentsDir
      }
      let timestamp = Int(Date().timeIntervalSince1970)
      guard fm.fileExists(atPath: zipURL.path) else {
        throw BackupError.sourceZipMissing
      }

      let unzipDir = caches.appendingPathComponent("spiritmind_unzip_\(timestamp)", isDirectory: true)
      if fm.fileExists(atPath: unzipDir.path) { try? fm.removeItem(at: unzipDir) }
      try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
      try ZipUtilities.unzip(zipFile: zipURL, to: unzipDir)

      let root = resolvePayloadRoot(unzipDir: unzipDir)
      let payloadDBDir = findFirstDirectory(named: "SpiritMindDB", under: root)
      let payloadMediaDir = findFirstDirectory(named: "SpiritMindMedia", under: root)
      let payloadDBFiles = findDatabaseFileSet(under: root, baseName: "abcde_records.db")
      let hasDB = (payloadDBDir != nil) || !payloadDBFiles.isEmpty
      let hasMedia = payloadMediaDir != nil
      guard hasDB || hasMedia else { throw BackupError.missingBackupPayload }

      await MainActor.run {
        DatabaseManager.shared.close()
      }

      if let dbRoot = DatabaseManager.shared.databaseRootURL(), hasDB {
        if fm.fileExists(atPath: dbRoot.path) { try? fm.removeItem(at: dbRoot) }
        if let payloadDBDir {
          if fm.fileExists(atPath: dbRoot.path) { try? fm.removeItem(at: dbRoot) }
          try fm.copyItem(at: payloadDBDir, to: dbRoot)
        } else {
          try fm.createDirectory(at: dbRoot, withIntermediateDirectories: true)
          for src in payloadDBFiles {
            let dest = dbRoot.appendingPathComponent(src.lastPathComponent, isDirectory: false)
            if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
            try fm.copyItem(at: src, to: dest)
          }
        }
      }
      if let mediaRoot = DatabaseManager.shared.mediaRootURL(), let payloadMediaDir {
        if fm.fileExists(atPath: mediaRoot.path) { try? fm.removeItem(at: mediaRoot) }
        try fm.copyItem(at: payloadMediaDir, to: mediaRoot)
      }
    }.value
  }

  static func backupToICloud() async throws {
    let zipURL = try await exportLocalZip()
    try await Task.detached(priority: .userInitiated) {
      let fm = FileManager.default
      guard let base = fm.url(forUbiquityContainerIdentifier: nil) else { throw BackupError.iCloudUnavailable }
      let docs = base.appendingPathComponent("Documents", isDirectory: true)
      let dir = docs.appendingPathComponent("SpiritMindBackups", isDirectory: true)
      if !fm.fileExists(atPath: dir.path) {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      }
      let target = dir.appendingPathComponent("spiritmind_backup.zip")
      if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
      try fm.copyItem(at: zipURL, to: target)
    }.value
  }

  static func restoreFromICloud() async throws {
    let localZip = try await Task.detached(priority: .userInitiated) {
      let fm = FileManager.default
      guard let base = fm.url(forUbiquityContainerIdentifier: nil) else { throw BackupError.iCloudUnavailable }
      let docs = base.appendingPathComponent("Documents", isDirectory: true)
      let dir = docs.appendingPathComponent("SpiritMindBackups", isDirectory: true)
      let source = dir.appendingPathComponent("spiritmind_backup.zip")
      guard fm.fileExists(atPath: source.path) else { throw BackupError.iCloudBackupMissing }

      guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else {
        throw BackupError.noDocumentsDir
      }
      let timestamp = Int(Date().timeIntervalSince1970)
      let copied = caches.appendingPathComponent("spiritmind_icloud_restore_\(timestamp).zip")
      if fm.fileExists(atPath: copied.path) { try? fm.removeItem(at: copied) }
      try fm.copyItem(at: source, to: copied)
      return copied
    }.value
    try await importFromZip(localZip)
  }

  static func listICloudFiles() async throws -> [String] {
    try await Task.detached(priority: .userInitiated) {
      let fm = FileManager.default
      guard let base = fm.url(forUbiquityContainerIdentifier: nil) else { throw BackupError.iCloudUnavailable }
      let docs = base.appendingPathComponent("Documents", isDirectory: true)
      let dir = docs.appendingPathComponent("SpiritMindBackups", isDirectory: true)
      let urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
      return urls.map { $0.lastPathComponent }.sorted()
    }.value
  }

  private static func resolvePayloadRoot(unzipDir: URL) -> URL {
    let fm = FileManager.default
    let children = (try? fm.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    if children.count == 1, let only = children.first {
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: only.path, isDirectory: &isDir), isDir.boolValue {
        return only
      }
    }
    return unzipDir
  }

  private static func findFirstDirectory(named name: String, under root: URL) -> URL? {
    let fm = FileManager.default
    if root.lastPathComponent == name {
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue {
        return root
      }
    }
    let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
    while let url = enumerator?.nextObject() as? URL {
      if url.lastPathComponent == name {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDir { return url }
      }
    }
    return nil
  }

  private static func findDatabaseFileSet(under root: URL, baseName: String) -> [URL] {
    let fm = FileManager.default
    let names: Set<String> = [baseName, "\(baseName)-wal", "\(baseName)-shm"]
    var results: [URL] = []
    let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
    while let url = enumerator?.nextObject() as? URL {
      let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
      if isDir { continue }
      if names.contains(url.lastPathComponent) {
        results.append(url)
      }
    }
    results.sort { $0.lastPathComponent < $1.lastPathComponent }
    return results
  }
}

struct ZipImportPicker: UIViewControllerRepresentable {
  let onPick: (URL) -> Void
  let onCancel: () -> Void
  let onError: (String) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(onPick: onPick, onCancel: onCancel, onError: onError)
  }

  func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.zip])
    picker.allowsMultipleSelection = false
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

  final class Coordinator: NSObject, UIDocumentPickerDelegate {
    let onPick: (URL) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void, onError: @escaping (String) -> Void) {
      self.onPick = onPick
      self.onCancel = onCancel
      self.onError = onError
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      onCancel()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      guard let url = urls.first else { return }
      let accessing = url.startAccessingSecurityScopedResource()
      defer { if accessing { url.stopAccessingSecurityScopedResource() } }

      let fm = FileManager.default
      guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else {
        DispatchQueue.main.async { self.onError("无法访问缓存目录") }
        return
      }
      let ts = Int(Date().timeIntervalSince1970)
      let dest = caches.appendingPathComponent("spiritmind_import_\(ts)_\(url.lastPathComponent)")
      if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }

      let coordinator = NSFileCoordinator()
      var coordinationError: NSError?
      var operationError: Error?
      coordinator.coordinate(readingItemAt: url, options: [.forUploading], error: &coordinationError) { readURL in
        do {
          if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
          try fm.copyItem(at: readURL, to: dest)
        } catch {
          operationError = error
        }
      }

      if let coordinationError {
        DispatchQueue.main.async {
          self.onError("无法读取所选 ZIP（文件未下载/权限失效/文件损坏）：\(coordinationError.localizedDescription)")
        }
        return
      }
      if let operationError {
        DispatchQueue.main.async {
          self.onError("无法读取所选 ZIP（复制失败）：\(operationError.localizedDescription)")
        }
        return
      }
      guard fm.fileExists(atPath: dest.path) else {
        DispatchQueue.main.async { self.onError("无法读取所选 ZIP（文件不存在）：\(dest.lastPathComponent)") }
        return
      }
      DispatchQueue.main.async { self.onPick(dest) }
    }
  }
}

@MainActor
struct SettingsHomeView: View {
  @StateObject private var store = SettingsStore.shared
  @StateObject private var session = AppSession.shared
  @State private var alertItem: SettingsAlert?
  @State private var showingImportPicker: Bool = false
  @State private var showingPasswordSettings: Bool = false

  var body: some View {
    ZStack {
      GlassBackgroundView()
      ScrollView {
        VStack(spacing: 12) {
          GlassCard {
            VStack(alignment: .leading, spacing: 12) {
              Text("数据")
                .font(.headline)
                .foregroundStyle(.white)
              Button(store.busy ? "处理中…" : "导出数据（ZIP）") {
                Task { await exportZip() }
              }
              .foregroundStyle(.white)
              .disabled(store.busy)
              Button(store.busy ? "处理中…" : "从 ZIP 导入数据") {
                showingImportPicker = true
              }
              .foregroundStyle(.white)
              .disabled(store.busy)
            }
          }

          GlassCard {
            VStack(alignment: .leading, spacing: 12) {
              Text("iCloud 同步")
                .font(.headline)
                .foregroundStyle(.white)
              Toggle(isOn: Binding(get: { store.autoICloudSync }, set: { v in
                store.setAutoICloudSync(v)
                if v {
                  Task { await backupToICloud() }
                }
              })) {
                Text("自动同步")
                  .foregroundStyle(.white.opacity(0.9))
              }
              .tint(.white)

              Button(store.busy ? "处理中…" : "立即备份到 iCloud") {
                Task { await backupToICloud() }
              }
              .foregroundStyle(.white)
              .disabled(store.busy)

              Button(store.busy ? "处理中…" : "从 iCloud 恢复") {
                Task { await restoreFromICloud() }
              }
              .foregroundStyle(.white)
              .disabled(store.busy)

              Button(store.busy ? "处理中…" : "测试 iCloud 连接") {
                Task { await testICloud() }
              }
              .foregroundStyle(.white)
              .disabled(store.busy)
            }
          }

          GlassCard {
            VStack(alignment: .leading, spacing: 12) {
              Text("安全")
                .font(.headline)
                .foregroundStyle(.white)
              Button("数据库密码设置") {
                showingPasswordSettings = true
              }
              .foregroundStyle(.white)
            }
          }

          GlassCard {
            VStack(alignment: .leading, spacing: 10) {
              Text("关于")
                .font(.headline)
                .foregroundStyle(.white)
              HStack {
                Text("版本")
                  .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(appVersionText)
                  .foregroundStyle(.white)
              }
            }
          }

          Color.clear.frame(height: 24)
        }
        .padding(16)
      }
    }
    .navigationTitle("设置")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { store.load() }
    .alert(item: $alertItem) { item in
      Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("确定")))
    }
    .sheet(isPresented: $showingImportPicker) {
      ZipImportPicker(
        onPick: { url in
          showingImportPicker = false
          Task { await importZip(url) }
        },
        onCancel: { showingImportPicker = false },
        onError: { message in
          showingImportPicker = false
          alertItem = SettingsAlert(title: "导入失败", message: message)
        }
      )
    }
    .sheet(isPresented: $showingPasswordSettings) {
      NavigationStack {
        PasswordSettingsView()
      }
    }
  }

  private var appVersionText: String {
    let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    return "\(v) (\(b))"
  }

  private func exportZip() async {
    store.busy = true
    defer { store.busy = false }
    do {
      let url = try await SettingsBackupManager.exportLocalZip()
      ShareSheet.present(url: url)
    } catch {
      alertItem = SettingsAlert(title: "导出失败", message: error.localizedDescription)
    }
  }

  private func importZip(_ url: URL) async {
    store.busy = true
    defer { store.busy = false }
    do {
      try await SettingsBackupManager.importFromZip(url)
      guard session.reopenAfterRestore() else {
        session.lock()
        throw SettingsBackupManager.BackupError.reopenFailed
      }
      alertItem = SettingsAlert(title: "导入成功", message: "数据已恢复并重新加载")
    } catch {
      alertItem = SettingsAlert(title: "导入失败", message: error.localizedDescription)
    }
  }

  private func backupToICloud() async {
    store.busy = true
    defer { store.busy = false }
    do {
      try await SettingsBackupManager.backupToICloud()
      alertItem = SettingsAlert(title: "备份完成", message: "已成功备份到 iCloud")
    } catch {
      alertItem = SettingsAlert(title: "备份失败", message: error.localizedDescription)
    }
  }

  private func restoreFromICloud() async {
    store.busy = true
    defer { store.busy = false }
    do {
      try await SettingsBackupManager.restoreFromICloud()
      guard session.reopenAfterRestore() else {
        session.lock()
        throw SettingsBackupManager.BackupError.reopenFailed
      }
      alertItem = SettingsAlert(title: "恢复成功", message: "已从 iCloud 恢复并重新加载")
    } catch {
      alertItem = SettingsAlert(title: "恢复失败", message: error.localizedDescription)
    }
  }

  private func testICloud() async {
    store.busy = true
    defer { store.busy = false }
    do {
      let files = try await SettingsBackupManager.listICloudFiles()
      let list = files.isEmpty ? "暂无文件" : files.joined(separator: "\n")
      alertItem = SettingsAlert(title: "iCloud 连接成功", message: list)
    } catch {
      alertItem = SettingsAlert(title: "iCloud 连接失败", message: error.localizedDescription)
    }
  }
}

@MainActor
struct PasswordSettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var session = AppSession.shared
  @State private var autoUnlock: Bool = KeychainStore.shared.readPassword() != nil
  @State private var showingChange: Bool = false
  @State private var alertItem: SettingsAlert?

  var body: some View {
    ZStack {
      GlassBackgroundView()
      ScrollView {
        VStack(spacing: 12) {
          GlassCard {
            VStack(alignment: .leading, spacing: 12) {
              Text("自动解锁")
                .font(.headline)
                .foregroundStyle(.white)
              Toggle(isOn: Binding(get: { autoUnlock }, set: { v in
                setAutoUnlock(v)
              })) {
                Text("记住密码（自动解锁）")
                  .foregroundStyle(.white.opacity(0.9))
              }
              .tint(.white)
            }
          }

          GlassCard {
            VStack(alignment: .leading, spacing: 12) {
              Text("密码")
                .font(.headline)
                .foregroundStyle(.white)
              Button("修改数据库密码") { showingChange = true }
                .foregroundStyle(.white)
            }
          }
        }
        .padding(16)
      }
    }
    .navigationTitle("数据库密码")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("关闭") { dismiss() }
          .foregroundStyle(.white)
      }
    }
    .alert(item: $alertItem) { item in
      Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("确定")))
    }
    .sheet(isPresented: $showingChange) {
      ChangePasswordSheet { current, newPass in
        Task { await changePassword(current: current, newPass: newPass) }
      }
    }
    .onAppear {
      autoUnlock = KeychainStore.shared.readPassword() != nil
    }
  }

  private func setAutoUnlock(_ value: Bool) {
    if value {
      guard let pass = session.activePassphrase else {
        alertItem = SettingsAlert(title: "无法开启", message: "当前未获取到密码，请重新解锁后再试")
        autoUnlock = false
        return
      }
      KeychainStore.shared.savePassword(pass)
      autoUnlock = true
    } else {
      KeychainStore.shared.deletePassword()
      autoUnlock = false
    }
  }

  private func changePassword(current: String, newPass: String) async {
    guard let active = session.activePassphrase, current == active else {
      alertItem = SettingsAlert(title: "修改失败", message: "当前密码不正确")
      return
    }
    let trimmed = newPass.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      alertItem = SettingsAlert(title: "修改失败", message: "新密码不能为空")
      return
    }
    if DatabaseManager.shared.rekeyDatabase(newPassphrase: trimmed) {
      session.updateActivePassphrase(trimmed)
      if autoUnlock {
        KeychainStore.shared.savePassword(trimmed)
      }
      alertItem = SettingsAlert(title: "修改成功", message: "数据库密码已更新")
      showingChange = false
    } else {
      alertItem = SettingsAlert(title: "修改失败", message: "数据库重加密失败")
    }
  }
}

struct ChangePasswordSheet: View {
  @Environment(\.dismiss) private var dismiss
  let onSave: (String, String) -> Void

  @State private var current: String = ""
  @State private var newPass: String = ""
  @State private var confirm: String = ""

  var body: some View {
    NavigationStack {
      ZStack {
        GlassBackgroundView()
        ScrollView {
          VStack(spacing: 12) {
            GlassCard {
              VStack(alignment: .leading, spacing: 10) {
                SecureField("当前密码", text: $current)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                SecureField("新密码", text: $newPass)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
                Divider().background(Color.white.opacity(0.1))
                SecureField("确认新密码", text: $confirm)
                  .foregroundStyle(.white)
                  .textFieldStyle(.plain)
              }
            }
          }
          .padding(16)
        }
      }
      .navigationTitle("修改密码")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("取消") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("保存") {
            onSave(current, newPass)
          }
          .foregroundStyle(.white)
          .disabled(!canSave)
        }
      }
    }
  }

  private var canSave: Bool {
    let n = newPass.trimmingCharacters(in: .whitespacesAndNewlines)
    return !current.isEmpty && !n.isEmpty && newPass == confirm
  }
}
