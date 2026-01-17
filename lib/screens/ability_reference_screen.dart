import 'package:flutter/material.dart';

class AbilityReferenceScreen extends StatelessWidget {
  const AbilityReferenceScreen({Key? key}) : super(key: key);

  final List<String> _abilities = const [
    '时间 (Time) - 是否有足够的时间？',
    '金钱 (Money) - 是否有足够的资金？',
    '体力 (Physical Effort) - 是否需要消耗大量体力？',
    '脑力 (Mental Effort) - 是否需要高度集中注意力？',
    '日程 (Routine) - 是否符合现有的生活规律？',
    '技能 (Skill) - 是否具备必要的技能？',
    '情绪 (Emotion) - 是否需要克服负面情绪？',
    '环境 (Environment) - 环境是否支持？',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('常见能力维度参考'),
      ),
      body: ListView.builder(
        itemCount: _abilities.length,
        itemBuilder: (context, index) {
          final ability = _abilities[index];
          return ListTile(
            title: Text(ability),
            onTap: () {
              // Extract the name part before the dash for the input
              final name = ability.split(' - ').first;
              Navigator.of(context).pop(name);
            },
          );
        },
      ),
    );
  }
}
