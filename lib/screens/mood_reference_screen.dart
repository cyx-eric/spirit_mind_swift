import 'package:flutter/material.dart';

class MoodReferenceScreen extends StatelessWidget {
  const MoodReferenceScreen({Key? key}) : super(key: key);

  final Map<String, List<String>> _moodCategories = const {
    '快乐/平静 (Happy/Calm)': [
      '兴奋', '愉快', '满足', '欣慰', '轻松', '平静', '安详', '充满希望', '自豪', '感激'
    ],
    '悲伤/抑郁 (Sad/Depressed)': [
      '悲伤', '失落', '沮丧', '绝望', '无助', '孤独', '内疚', '羞愧', '遗憾', '心碎'
    ],
    '愤怒/烦躁 (Angry/Irritated)': [
      '愤怒', '生气', '烦躁', '恼火', '敌意', '怨恨', '不满', '暴躁', '嫉妒', '受到冒犯'
    ],
    '恐惧/焦虑 (Fear/Anxious)': [
      '恐惧', '害怕', '焦虑', '紧张', '惊慌', '担忧', '不安', '多疑', '受惊', '压力'
    ],
    '困惑/茫然 (Confused)': [
      '困惑', '犹豫', '迷茫', '不知所措', '矛盾', '怀疑'
    ],
    '身体感觉 (Physical)': [
      '疲惫', '紧绷', '颤抖', '心跳加速', '头痛', '胸闷', '无力', '燥热'
    ],
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('情绪词汇参考'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16.0),
        itemCount: _moodCategories.length,
        itemBuilder: (context, index) {
          final category = _moodCategories.keys.elementAt(index);
          final moods = _moodCategories[category]!;

          return Card(
            margin: const EdgeInsets.only(bottom: 16.0),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.blueAccent,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 8.0,
                    children: moods.map((mood) {
                      return ActionChip(
                        label: Text(mood),
                        onPressed: () {
                          Navigator.of(context).pop(mood);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
