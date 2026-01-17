import 'package:flutter/material.dart';

class CueReferenceScreen extends StatelessWidget {
  const CueReferenceScreen({Key? key}) : super(key: key);

  final List<String> _cues = const [
    '闹钟',
    '固定时间 (如: 每天早上8点)',
    '固定事件后 (如: 刷牙后)',
    '特定地点 (如: 到达办公室)',
    '特定情绪 (如: 感到焦虑时)',
    '特定人物 (如: 见到老板时)',
    '视觉提示 (如: 看到跑鞋)',
    '日历提醒',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('常见提示参考'),
      ),
      body: ListView.builder(
        itemCount: _cues.length,
        itemBuilder: (context, index) {
          final cue = _cues[index];
          return ListTile(
            title: Text(cue),
            onTap: () {
              Navigator.of(context).pop(cue);
            },
          );
        },
      ),
    );
  }
}
