import 'package:flutter/material.dart';
import '../../db/database_helper.dart';

enum SecurityMode {
  manual,
  automatic,
}

class PasswordSettingsScreen extends StatefulWidget {
  const PasswordSettingsScreen({Key? key}) : super(key: key);

  @override
  State<PasswordSettingsScreen> createState() => _PasswordSettingsScreenState();
}

class _PasswordSettingsScreenState extends State<PasswordSettingsScreen> {
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  
  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  SecurityMode _currentMode = SecurityMode.manual;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final autoUnlock = await DatabaseHelper.instance.isAutoUnlockEnabled();
    setState(() {
      _currentMode = autoUnlock ? SecurityMode.automatic : SecurityMode.manual;
    });
  }

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleModeChange(SecurityMode? newMode) async {
    if (newMode == null) return;
    
    setState(() => _isLoading = true);
    try {
      if (newMode == SecurityMode.automatic) {
        // Switch to Auto Unlock
        await DatabaseHelper.instance.setAutoUnlock(true);
        if (mounted) {
           ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已设置为不使用密码（自动解锁）')),
          );
        }
      } else {
        // Switch to Manual
        await DatabaseHelper.instance.setAutoUnlock(false);
        if (mounted) {
           ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已设置为使用密码（手动输入）')),
          );
        }
      }
      setState(() {
        _currentMode = newMode;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('设置失败: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _changePassword() async {
    final oldPwd = _oldPasswordController.text.isEmpty ? null : _oldPasswordController.text;
    final newPwd = _newPasswordController.text.isEmpty ? null : _newPasswordController.text;
    final confirmPwd = _confirmPasswordController.text.isEmpty ? null : _confirmPasswordController.text;

    if (newPwd != confirmPwd) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('两次输入的新密码不一致')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      await DatabaseHelper.instance.changePassword(oldPwd, newPwd);
      
      // If password changed successfully, ensure we are in manual mode (user requirement implication)
      // Or stay in current mode? "Use Password" mode allows changing.
      // If we change password, we should probably update the auto-unlock storage if it was enabled.
      // But here we are in "Use Password" mode, so auto-unlock is likely disabled.
      
      // If user clears password (newPwd is null), we must force manual mode (as auto unlock implies a password exists)
      if (newPwd == null || newPwd.isEmpty) {
        await DatabaseHelper.instance.setAutoUnlock(false);
        setState(() {
           _currentMode = SecurityMode.manual; // Or stay manual
        });
      }

      if (!mounted) return;
      
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('密码修改成功')),
      );
      
      // Clear fields
      _oldPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('修改失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('数据库密码设置'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Mode Selection
            Card(
              child: Column(
                children: [
                  RadioListTile<SecurityMode>(
                    title: const Text('使用密码'),
                    subtitle: const Text('每次打开 App 时需要手动输入密码'),
                    value: SecurityMode.manual,
                    groupValue: _currentMode,
                    onChanged: _isLoading ? null : _handleModeChange,
                  ),
                  RadioListTile<SecurityMode>(
                    title: const Text('不使用密码'),
                    subtitle: const Text('自动解锁，但保留已设置的密码'),
                    value: SecurityMode.automatic,
                    groupValue: _currentMode,
                    onChanged: _isLoading ? null : _handleModeChange,
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),

            // Change Password Section (Only visible in Manual Mode)
            if (_currentMode == SecurityMode.manual) ...[
              const Text(
                '修改密码',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _oldPasswordController,
                decoration: InputDecoration(
                  labelText: '旧密码',
                  helperText: '首次设置请留空',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.lock_open),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureOld ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureOld = !_obscureOld),
                  ),
                ),
                obscureText: _obscureOld,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _newPasswordController,
                decoration: InputDecoration(
                  labelText: '新密码',
                  helperText: '留空则移除密码',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.key),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureNew ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                ),
                obscureText: _obscureNew,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _confirmPasswordController,
                decoration: InputDecoration(
                  labelText: '确认新密码',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.check_circle_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
                obscureText: _obscureConfirm,
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _changePassword,
                  child: _isLoading 
                      ? const SizedBox(
                          width: 24, 
                          height: 24, 
                          child: CircularProgressIndicator(strokeWidth: 2)
                        )
                      : const Text('确认修改', style: TextStyle(fontSize: 16)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
