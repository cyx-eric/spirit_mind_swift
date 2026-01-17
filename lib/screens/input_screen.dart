import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/abcde_record.dart';
import '../db/database_helper.dart';
import 'mood_reference_screen.dart';
import '../widgets/auto_resizing_text_field.dart';

class BeliefDisputationPair {
  final TextEditingController beliefController;
  final TextEditingController disputationController;

  BeliefDisputationPair({String belief = '', String disputation = ''})
      : beliefController = TextEditingController(text: belief),
        disputationController = TextEditingController(text: disputation);

  void dispose() {
    beliefController.dispose();
    disputationController.dispose();
  }
}

class InputScreen extends StatefulWidget {
  final AbcdeRecord? record;

  const InputScreen({Key? key, this.record}) : super(key: key);

  @override
  _InputScreenState createState() => _InputScreenState();
}

class _InputScreenState extends State<InputScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _adversityController;
  late TextEditingController _consequencesController;
  late TextEditingController _newEffectController;
  
  final List<BeliefDisputationPair> _pairs = [];

  @override
  void initState() {
    super.initState();
    _adversityController = TextEditingController(text: widget.record?.adversity ?? '');
    _consequencesController = TextEditingController(text: widget.record?.consequences ?? '');
    _newEffectController = TextEditingController(text: widget.record?.newEffect ?? '');

    _initPairs();
  }

  void _initPairs() {
    if (widget.record == null) {
      _pairs.add(BeliefDisputationPair());
    } else {
      List<String> beliefs = _tryParseList(widget.record!.beliefs);
      List<String> disputations = _tryParseList(widget.record!.disputation);

      // Ensure at least one pair or match lengths
      int maxLen = beliefs.length > disputations.length ? beliefs.length : disputations.length;
      if (maxLen == 0) maxLen = 1;

      for (int i = 0; i < maxLen; i++) {
        String b = i < beliefs.length ? beliefs[i] : '';
        String d = i < disputations.length ? disputations[i] : '';
        _pairs.add(BeliefDisputationPair(belief: b, disputation: d));
      }
    }
  }

  List<String> _tryParseList(String jsonString) {
    if (jsonString.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonString);
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      // Not a JSON list, treat as single plain text
      return [jsonString];
    }
  }

  @override
  void dispose() {
    _adversityController.dispose();
    _consequencesController.dispose();
    _newEffectController.dispose();
    for (var pair in _pairs) {
      pair.dispose();
    }
    super.dispose();
  }

  void _addPair() {
    setState(() {
      _pairs.add(BeliefDisputationPair());
    });
  }

  void _removePair(int index) {
    if (_pairs.length > 1) {
      setState(() {
        final pair = _pairs.removeAt(index);
        pair.dispose();
      });
    }
  }

  Future<void> _saveRecord() async {
    if (_formKey.currentState!.validate()) {
      // Serialize pairs
      final beliefsList = _pairs.map((p) => p.beliefController.text).toList();
      final disputationsList = _pairs.map((p) => p.disputationController.text).toList();

      final record = AbcdeRecord(
        id: widget.record?.id,
        timestamp: DateTime.now(),
        adversity: _adversityController.text,
        beliefs: jsonEncode(beliefsList),
        consequences: _consequencesController.text,
        disputation: jsonEncode(disputationsList),
        newEffect: _newEffectController.text,
      );

      if (widget.record == null) {
        await DatabaseHelper.instance.create(record);
      } else {
        await DatabaseHelper.instance.update(record);
      }

      Navigator.of(context).pop(true);
    }
  }

  Future<void> _openMoodReference() async {
    final selectedMood = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const MoodReferenceScreen()),
    );

    if (selectedMood != null && selectedMood is String) {
      setState(() {
        if (_consequencesController.text.isNotEmpty) {
          _consequencesController.text += ' $selectedMood';
        } else {
          _consequencesController.text = selectedMood;
        }
      });
    }
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required String helpText,
    int minLines = 3,
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              if (action != null) action,
            ],
          ),
          const SizedBox(height: 4),
          Text(helpText, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
          const SizedBox(height: 8),
          AutoResizingTextField(
            controller: controller,
            minLines: minLines,
            hintText: hint,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Please enter $label';
              }
              return null;
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.record == null ? '新建记录' : '编辑记录'),
          actions: [
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: _saveRecord,
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                _buildTextField(
                  controller: _adversityController,
                  label: 'A (Adversity) - 逆境',
                  hint: '描述发生了什么不好的事情...',
                  helpText: '客观描述发生的事件，不要加入主观评价。',
                ),
              _buildTextField(
                controller: _consequencesController,
                label: 'C (Consequences) - 结果',
                hint: '你的情绪或行为反应是什么...',
                helpText: '记录下你的情绪感受（如愤怒、焦虑）和行为反应。',
                action: TextButton.icon(
                  onPressed: _openMoodReference,
                  icon: const Icon(Icons.list_alt, size: 18),
                  label: const Text('情绪参考'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              
              // Beliefs & Disputation Pairs
              const Text(
                'B & D (Beliefs & Disputation)', 
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)
              ),
              const SizedBox(height: 4),
              const Text(
                '逐条记录信念并进行驳斥。', 
                style: TextStyle(fontSize: 12, color: Colors.grey)
              ),
              const SizedBox(height: 8),
              
              ..._pairs.asMap().entries.map((entry) {
                final index = entry.key;
                final pair = entry.value;
                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('组合 #${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                            if (_pairs.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                onPressed: () => _removePair(index),
                                tooltip: '删除此组',
                              ),
                          ],
                        ),
                        AutoResizingTextField(
                          controller: pair.beliefController,
                          minLines: 2,
                          labelText: 'B - 信念',
                          hintText: '你对这件事有什么想法...',
                          prefixIcon: const Icon(Icons.psychology, color: Colors.orange),
                          validator: (value) => (value == null || value.isEmpty) ? '请输入信念' : null,
                        ),
                        const SizedBox(height: 12),
                        AutoResizingTextField(
                          controller: pair.disputationController,
                          minLines: 2,
                          labelText: 'D - 驳斥',
                          hintText: '反驳这个非理性信念...',
                          prefixIcon: const Icon(Icons.gavel, color: Colors.blue),
                          validator: (value) => (value == null || value.isEmpty) ? '请输入驳斥' : null,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
              
              Center(
                child: TextButton.icon(
                  onPressed: _addPair,
                  icon: const Icon(Icons.add),
                  label: const Text('添加一组 信念与驳斥'),
                ),
              ),
              const SizedBox(height: 16),

              _buildTextField(
                controller: _newEffectController,
                label: 'E (New Effect) - 新后果',
                hint: '现在的感受如何...',
                helpText: '通过驳斥非理性信念后，产生的新情绪和行为结果。',
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saveRecord,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: const Text('保存', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}
