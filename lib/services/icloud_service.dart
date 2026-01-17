import 'dart:async';
import 'dart:io';
import 'package:icloud_storage/icloud_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive_io.dart';
import '../db/database_helper.dart';

class ICloudService {
  static final ICloudService instance = ICloudService._init();
  static const String _containerId = 'iCloud.com.business.app.spiritmind';
  static const String _backupFileName = 'spirit_mind_backup.zip';

  ICloudService._init();

  Future<String?> uploadDatabase() async {
    try {
      if (!Platform.isIOS && !Platform.isMacOS) {
        return 'iCloud sync is only supported on iOS and macOS';
      }

      print('Starting iCloud backup...');
      
      // 1. Get database directory
      final dbDirPath = await DatabaseHelper.instance.getDatabaseDir();
      final dbDir = Directory(dbDirPath);
      
      if (!await dbDir.exists()) {
        return 'Database directory not found';
      }

      // 2. Create zip file
      final tempDir = await getTemporaryDirectory();
      final zipPath = p.join(tempDir.path, _backupFileName);
      
      final encoder = ZipFileEncoder();
      encoder.create(zipPath);
      
      // Add files individually to flatten the structure
      final files = dbDir.listSync(recursive: true);
      for (var file in files) {
        if (file is File) {
          final filename = p.relative(file.path, from: dbDir.path);
          await encoder.addFile(file, filename);
        }
      }
      
      encoder.close();
      
      print('Database zipped to: $zipPath');

      // 3. Upload to iCloud
      await ICloudStorage.upload(
        containerId: _containerId,
        filePath: zipPath,
        destinationRelativePath: _backupFileName,
        onProgress: (stream) {
          stream.listen(
            (progress) => print('Upload progress: $progress%'),
            onDone: () => print('Upload completed'),
            onError: (err) => print('Upload error: $err'),
          );
        },
      );
      
      print('iCloud backup request sent');
      return null; // Success
    } catch (e) {
      print('Error backing up to iCloud: $e');
      return e.toString();
    }
  }

  Future<void> downloadDatabase() async {
    try {
      if (!Platform.isIOS && !Platform.isMacOS) {
        throw Exception('iCloud sync is only supported on iOS and macOS');
      }
      
      final tempDir = await getTemporaryDirectory();
      final downloadPath = p.join(tempDir.path, 'downloaded_backup.zip');
      
      // Delete existing file if any
      final file = File(downloadPath);
      if (await file.exists()) {
        await file.delete();
      }

      print('Starting download to: $downloadPath');
      final completer = Completer<void>();

      await ICloudStorage.download(
        containerId: _containerId,
        relativePath: _backupFileName,
        destinationFilePath: downloadPath,
        onProgress: (stream) {
          stream.listen(
            (progress) => print('Download progress: ${progress * 100}%'),
            onDone: () {
              print('Download stream completed');
              if (!completer.isCompleted) completer.complete();
            },
            onError: (err) {
              print('Download stream error: $err');
              if (!completer.isCompleted) completer.completeError(err);
            },
            cancelOnError: true,
          );
        },
      );
      
      // Wait for the download to actually finish
      await completer.future;
      
      // Verify file exists
      if (!await File(downloadPath).exists()) {
        throw Exception('Downloaded file not found at $downloadPath');
      }
      
      // Unzip and restore
      await _restoreDatabase(downloadPath);
      
    } catch (e) {
      print('Error downloading from iCloud: $e');
      rethrow; // Re-throw to let UI handle it
    }
  }

  Future<List<String>> listFiles() async {
    try {
      if (!Platform.isIOS && !Platform.isMacOS) {
        return [];
      }
      
      print('Listing files in iCloud container...');
      final files = await ICloudStorage.gather(containerId: _containerId);
      
      print('Found ${files.length} files:');
      final names = <String>[];
      for (var file in files) {
        print('- ${file.relativePath} (Size: ${file.sizeInBytes} bytes, Date: ${file.contentChangeDate})');
        names.add(file.relativePath);
      }
      return names;
    } catch (e) {
      print('Error listing files: $e');
      throw e;
    }
  }

  Future<void> _restoreDatabase(String zipPath) async {
    try {
      print('Restoring database from $zipPath');
      
      // 1. Close current database connection
      await DatabaseHelper.instance.close();
      
      // 2. Get database directory
      final dbDirPath = await DatabaseHelper.instance.getDatabaseDir();
      final dbDir = Directory(dbDirPath);
      
      // 3. Clear existing database files (backup first if needed, but here we overwrite)
      if (await dbDir.exists()) {
        await dbDir.delete(recursive: true);
      }
      await dbDir.create(recursive: true);

      // 4. Unzip
      extractFileToDisk(zipPath, dbDirPath);
      
      print('Database restored successfully');
      
      // 5. Re-open database to verify
      await DatabaseHelper.instance.database;
      
    } catch (e) {
      print('Error restoring database: $e');
    }
  }
}
