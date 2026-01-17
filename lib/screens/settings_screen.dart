import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import '../db/database_helper.dart';
import '../services/icloud_service.dart';
import 'security/password_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onDatabaseRestored;

  const SettingsScreen({Key? key, this.onDatabaseRestored}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isExporting = false;
  bool _isRestoring = false;
  bool _autoSync = false;

  @override
  void dispose() {
    // Clear any active SnackBars/MaterialBanners when leaving the screen
    ScaffoldMessenger.of(context).clearMaterialBanners();
    ScaffoldMessenger.of(context).clearSnackBars();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _autoSync = prefs.getBool('icloud_auto_sync') ?? false;
    });
  }

  Future<void> _toggleAutoSync(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('icloud_auto_sync', value);
    setState(() {
      _autoSync = value;
    });
    
    if (value) {
      // If enabled, try to sync immediately
      _backupToICloud(context);
    }
  }

  Future<void> _checkConnection(BuildContext context) async {
    try {
      final files = await ICloudService.instance.listFiles();
      if (!mounted) return;
      
      showDialog(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('iCloud 连接测试'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('连接成功！', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('容器ID: iCloud.com.business.app.spiritmind'),
                const SizedBox(height: 16),
                Text('云端文件列表 (${files.length}个):'),
                const Divider(),
                if (files.isEmpty)
                  const Text('暂无文件', style: TextStyle(color: Colors.grey))
                else
                  ...files.map((f) => Text(f, style: const TextStyle(fontSize: 12))),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('确定')),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      
      showDialog(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('iCloud 连接失败'),
          content: Text('错误信息:\n$e'),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('确定')),
          ],
        ),
      );
    }
  }

  Future<void> _backupToICloud(BuildContext context) async {
    setState(() {
      _isExporting = true;
    });

    try {
      final error = await ICloudService.instance.uploadDatabase();
      
      if (!mounted) return;

      setState(() {
        _isExporting = false;
      });

      if (error == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showMaterialBanner(
          MaterialBanner(
            content: const Text('已成功备份到 iCloud'),
            leading: const Icon(Icons.check_circle, color: Colors.green),
            backgroundColor: Theme.of(context).cardColor,
            actions: [
              TextButton(
                onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showMaterialBanner(
          MaterialBanner(
            content: Text('备份失败: $error'),
            leading: const Icon(Icons.error, color: Colors.red),
            backgroundColor: Theme.of(context).cardColor,
            actions: [
              TextButton(
                onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      }
      
      Future.delayed(const Duration(seconds: 3), () {
         if (mounted) {
           ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
         }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('备份异常: $e')),
      );
    }
  }

  Future<void> _restoreFromICloud(BuildContext context) async {
    setState(() {
      _isRestoring = true;
    });

    try {
      await ICloudService.instance.downloadDatabase();
      
      if (!mounted) return;

      setState(() {
        _isRestoring = false;
      });

      ScaffoldMessenger.of(context).showMaterialBanner(
        MaterialBanner(
          content: const Text('数据恢复成功'),
          leading: const Icon(Icons.check_circle, color: Colors.green),
          backgroundColor: Theme.of(context).cardColor,
          actions: [
            TextButton(
              onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      
      // Trigger callback to refresh other screens
      widget.onDatabaseRestored?.call();
      
      Future.delayed(const Duration(seconds: 3), () {
         if (mounted) {
           ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
         }
      });
    } catch (e) {
      print('恢复失败: $e');
      if (!mounted) return;
      
      setState(() {
        _isRestoring = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('恢复失败: $e')),
      );
    }
  }

  Future<void> _importFromFile(BuildContext context) async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );

      if (result != null && result.files.single.path != null) {
        final zipFile = File(result.files.single.path!);
        
        if (!mounted) return;
        setState(() {
          _isRestoring = true;
        });

        // 1. Unzip to temp dir
        final tempDir = await getTemporaryDirectory();
        final extractDir = Directory(p.join(tempDir.path, 'import_temp'));
        if (await extractDir.exists()) {
          await extractDir.delete(recursive: true);
        }
        await extractDir.create();

        final bytes = await zipFile.readAsBytes();
        final archive = ZipDecoder().decodeBytes(bytes);

        for (final file in archive) {
          final filename = file.name;
          if (file.isFile) {
            final data = file.content as List<int>;
            File(p.join(extractDir.path, filename))
              ..createSync(recursive: true)
              ..writeAsBytesSync(data);
          } else {
            Directory(p.join(extractDir.path, filename)).create(recursive: true);
          }
        }
        
        // 2. Prepare target directory
        await DatabaseHelper.instance.close();
        
        // Give some time for the database connection to fully close
        await Future.delayed(const Duration(milliseconds: 500));
        
        final targetPath = await DatabaseHelper.instance.getDatabaseDir();
        final targetDir = Directory(targetPath);
        
        if (await targetDir.exists()) {
           // Instead of deleting the directory (which might fail if locked), 
           // try to delete content files individually
           try {
             final entities = targetDir.listSync();
             for (var entity in entities) {
               try {
                 entity.deleteSync(recursive: true);
               } catch (e) {
                 print('Warning: Could not delete ${entity.path}: $e');
               }
             }
           } catch (e) {
             print('Warning: Could not clear directory: $e');
           }
        } else {
           await targetDir.create(recursive: true);
        }

        // 3. Identify source root and copy files
        final extractedEntities = extractDir.listSync();
        Directory? sourceRoot;
        // If the zip contains a single folder (e.g. "SpiritMindDB"), use it as root
        if (extractedEntities.length == 1 && extractedEntities.first is Directory) {
            sourceRoot = extractedEntities.first as Directory;
        } else {
            sourceRoot = extractDir;
        }

        await _copyDirectory(sourceRoot, targetDir);

        if (!mounted) return;
        setState(() {
          _isRestoring = false;
        });
        
        ScaffoldMessenger.of(context).showMaterialBanner(
             MaterialBanner(
              content: const Text('从文件导入成功'),
              leading: const Icon(Icons.check_circle, color: Colors.green),
              backgroundColor: Theme.of(context).cardColor,
              actions: [
                TextButton(
                  onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
                  child: const Text('关闭'),
                ),
              ],
             ),
        );
        
        widget.onDatabaseRestored?.call();

        Future.delayed(const Duration(seconds: 3), () {
           if (mounted) {
             ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
           }
        });

      } 
    } catch (e) {
      print('导入失败: $e');
      if (!mounted) return;
      setState(() {
        _isRestoring = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败: $e')),
      );
    }
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    await for (var entity in source.list(recursive: false)) {
      if (entity is Directory) {
        var newDirectory = Directory(p.join(destination.path, p.basename(entity.path)));
        await newDirectory.create();
        await _copyDirectory(entity.absolute, newDirectory);
      } else if (entity is File) {
        await entity.copy(p.join(destination.path, p.basename(entity.path)));
      }
    }
  }

  Future<void> _exportDatabase(BuildContext context) async {
    setState(() {
      _isExporting = true;
    });

    try {
      // 1. 获取数据库目录
      final dbDirPath = await DatabaseHelper.instance.getDatabaseDir();
      final dbDir = Directory(dbDirPath);
      
      print('正在导出数据库，源目录: $dbDirPath');

      if (!await dbDir.exists()) {
        throw Exception('Database directory not found');
      }

      // 打印目录下的文件列表
      final files = dbDir.listSync(recursive: true);
      print('发现 ${files.length} 个文件:');
      for (var file in files) {
        print('- ${file.path}');
      }

      // 2. 创建临时压缩文件路径
      final tempDir = await getTemporaryDirectory();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final zipFileName = 'spirit_mind_backup_$timestamp.zip';
      final zipPath = p.join(tempDir.path, zipFileName);
      print('目标压缩文件路径: $zipPath');

      // 3. 压缩整个数据库目录
      final encoder = ZipFileEncoder();
      encoder.create(zipPath);
      
      // 遍历目录下所有文件并添加到压缩包
      await encoder.addDirectory(dbDir);
      
      encoder.close();
      print('压缩完成，文件大小: ${await File(zipPath).length()} bytes');

      // 4. 分享压缩文件
      final file = XFile(zipPath);
      
      // 在分享前关闭 loading，因为分享是弹出一个新窗口
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }

      final result = await Share.shareXFiles(
        [file],
        text: 'Spirit Mind 完整数据备份',
      );

      if (result.status == ShareResultStatus.success) {
        if (!mounted) return;
        
        // 使用 ScaffoldMessenger 显示在顶部的 Material Banner (Flutter 2.5+)
        ScaffoldMessenger.of(context).showMaterialBanner(
           MaterialBanner(
            content: const Text('导出成功'),
            leading: const Icon(Icons.check_circle, color: Colors.green),
            backgroundColor: Theme.of(context).cardColor,
            actions: [
              TextButton(
                onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
        
        // 2秒后自动关闭
        Future.delayed(const Duration(seconds: 2), () {
           if (mounted) {
             ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
           }
        });
      }
    } catch (e) {
      print('导出出错: $e');
      if (!mounted) return;
      
      setState(() {
        _isExporting = false;
      });
      
       ScaffoldMessenger.of(context).showMaterialBanner(
           MaterialBanner(
            content: Text('导出失败: $e'),
            leading: const Icon(Icons.error, color: Colors.red),
            backgroundColor: Theme.of(context).cardColor,
            actions: [
              TextButton(
                onPressed: () => ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
                child: const Text('关闭'),
              ),
            ],
          ),
        );

         // 3秒后自动关闭
        Future.delayed(const Duration(seconds: 3), () {
           if (mounted) {
             ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
           }
        });
    }
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: Colors.grey[600],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
      ),
      body: Stack(
        alignment: Alignment.topCenter,
        children: [
          ListView(
            children: [
              _buildSectionHeader('数据管理'),
              ListTile(
                leading: const Icon(Icons.import_export),
                title: const Text('导出数据'),
                subtitle: const Text('备份所有数据库文件 (ZIP压缩包)'),
                onTap: _isExporting ? null : () => _exportDatabase(context),
              ),
              ListTile(
                leading: const Icon(Icons.file_upload),
                title: const Text('从文件导入'),
                subtitle: const Text('选择本地备份文件 (ZIP) 进行恢复'),
                onTap: (_isExporting || _isRestoring) ? null : () => _importFromFile(context),
              ),
              const Divider(),
              _buildSectionHeader('安全'),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('设置数据库密码'),
                subtitle: const Text('加密本地数据库文件'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const PasswordSettingsScreen()),
                ),
              ),
              const Divider(),
              _buildSectionHeader('iCloud 同步'),
              SwitchListTile(
                secondary: const Icon(Icons.sync),
                title: const Text('自动同步'),
                subtitle: const Text('数据变更时自动备份到 iCloud'),
                value: _autoSync,
                onChanged: _toggleAutoSync,
              ),
              ListTile(
                leading: const Icon(Icons.cloud_upload),
                title: const Text('立即备份到 iCloud'),
                subtitle: const Text('手动上传当前数据'),
                onTap: (_isExporting || _isRestoring) ? null : () => _backupToICloud(context),
              ),
              ListTile(
                leading: const Icon(Icons.cloud_download),
                title: const Text('从 iCloud 恢复'),
                subtitle: const Text('覆盖当前数据，恢复云端备份'),
                onTap: (_isExporting || _isRestoring) ? null : () => _restoreFromICloud(context),
              ),
              ListTile(
                leading: const Icon(Icons.cloud_sync),
                title: const Text('测试 iCloud 连接'),
                subtitle: const Text('检查容器访问权限和文件列表'),
                onTap: () => _checkConnection(context),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('关于'),
                subtitle: const Text('Spirit Mind v1.0.0'),
              ),
            ],
          ),
          if (_isExporting || _isRestoring)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 16),
                    Text(
                      _isExporting ? '正在打包导出...' : '正在从 iCloud 恢复...',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
