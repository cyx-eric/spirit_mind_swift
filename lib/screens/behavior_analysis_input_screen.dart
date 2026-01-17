import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/behavior_analysis_record.dart';
import '../db/database_helper.dart';
import '../widgets/auto_resizing_text_field.dart';

class MotivationAnalysisPair {
  final TextEditingController motivationController;
  final TextEditingController analysisController;

  MotivationAnalysisPair({String motivation = '', String analysis = ''})
      : motivationController = TextEditingController(text: motivation),
        analysisController = TextEditingController(text: analysis);

  void dispose() {
    motivationController.dispose();
    analysisController.dispose();
  }
}

class ConstraintRefutationPair {
  final TextEditingController constraintController;
  final TextEditingController refutationController;

  ConstraintRefutationPair({String constraint = '', String refutation = ''})
      : constraintController = TextEditingController(text: constraint),
        refutationController = TextEditingController(text: refutation);

  void dispose() {
    constraintController.dispose();
    refutationController.dispose();
  }
}

class BehaviorAnalysisInputScreen extends StatefulWidget {
  final BehaviorAnalysisRecord? record;

  const BehaviorAnalysisInputScreen({Key? key, this.record}) : super(key: key);

  @override
  _BehaviorAnalysisInputScreenState createState() => _BehaviorAnalysisInputScreenState();
}

class _BehaviorAnalysisInputScreenState extends State<BehaviorAnalysisInputScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _descriptionController;
  
  // Dynamic list for Motivations & Analyses
  final List<MotivationAnalysisPair> _motivationPairs = [];
  
  // Dynamic list for Constraints & Refutations
  final List<ConstraintRefutationPair> _constraintPairs = [];

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController(text: widget.record?.description ?? '');
    
    _initMotivationPairs();
    _initConstraintPairs();
  }
  
  void _initMotivationPairs() {
    if (widget.record == null) {
      _motivationPairs.add(MotivationAnalysisPair());
    } else {
      List<String> motivations = _tryParseList(widget.record!.motivations);
      List<String> analyses = _tryParseList(widget.record!.motivationAnalyses);

      int maxLen = motivations.length > analyses.length ? motivations.length : analyses.length;
      if (maxLen == 0) maxLen = 1;

      for (int i = 0; i < maxLen; i++) {
        String m = i < motivations.length ? motivations[i] : '';
        String a = i < analyses.length ? analyses[i] : '';
        _motivationPairs.add(MotivationAnalysisPair(motivation: m, analysis: a));
      }
    }
  }

  void _initConstraintPairs() {
    if (widget.record == null) {
      _constraintPairs.add(ConstraintRefutationPair());
    } else {
      List<String> constraints = _tryParseList(widget.record!.constraints);
      List<String> refutations = _tryParseList(widget.record!.refutations);

      int maxLen = constraints.length > refutations.length ? constraints.length : refutations.length;
      if (maxLen == 0) maxLen = 1;

      for (int i = 0; i < maxLen; i++) {
        String c = i < constraints.length ? constraints[i] : '';
        String r = i < refutations.length ? refutations[i] : '';
        _constraintPairs.add(ConstraintRefutationPair(constraint: c, refutation: r));
      }
    }
  }

  List<String> _tryParseList(String jsonString) {
    if (jsonString.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonString);
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      return [jsonString];
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    for (var pair in _motivationPairs) {
      pair.dispose();
    }
    for (var pair in _constraintPairs) {
      pair.dispose();
    }
    super.dispose();
  }

  void _addMotivationPair() {
    setState(() {
      _motivationPairs.add(MotivationAnalysisPair());
    });
  }

  void _removeMotivationPair(int index) {
    if (_motivationPairs.length > 1) {
      setState(() {
        _motivationPairs[index].dispose();
        _motivationPairs.removeAt(index);
      });
    }
  }

  void _addConstraintPair() {
    setState(() {
      _constraintPairs.add(ConstraintRefutationPair());
    });
  }

  void _removeConstraintPair(int index) {
    if (_constraintPairs.length > 1) {
      setState(() {
        _constraintPairs[index].dispose();
        _constraintPairs.removeAt(index);
      });
    }
  }

  Future<void> _saveRecord() async {
    if (_formKey.currentState!.validate()) {
      final motivationsList = _motivationPairs.map((p) => p.motivationController.text).toList();
      final analysesList = _motivationPairs.map((p) => p.analysisController.text).toList();
      final constraintsList = _constraintPairs.map((p) => p.constraintController.text).toList();
      final refutationsList = _constraintPairs.map((p) => p.refutationController.text).toList();

      final record = BehaviorAnalysisRecord(
        id: widget.record?.id,
        timestamp: DateTime.now(),
        description: _descriptionController.text,
        motivations: jsonEncode(motivationsList),
        motivationAnalyses: jsonEncode(analysesList),
        constraints: jsonEncode(constraintsList),
        refutations: jsonEncode(refutationsList),
      );

      if (widget.record == null) {
        await DatabaseHelper.instance.createBehaviorAnalysis(record);
      } else {
        await DatabaseHelper.instance.updateBehaviorAnalysis(record);
      }

      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.record == null ? '新建行为分析' : '编辑行为分析'),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('1. 事情描述', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                AutoResizingTextField(
                  controller: _descriptionController,
                  minLines: 3,
                  hintText: '描述发生了什么...',
                  validator: (value) => (value == null || value.isEmpty) ? '请输入事情描述' : null,
                ),
                const SizedBox(height: 24),

                const Text('2. 动机/动机分析', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('记录动机及其分析。', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                ..._motivationPairs.asMap().entries.map((entry) {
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
                              if (_motivationPairs.length > 1)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: () => _removeMotivationPair(index),
                                ),
                            ],
                          ),
                          AutoResizingTextField(
                            controller: pair.motivationController,
                            minLines: 2,
                            labelText: '动机',
                            hintText: '动机是什么...',
                            prefixIcon: const Icon(Icons.psychology_outlined, color: Colors.orange),
                            validator: (value) => (value == null || value.isEmpty) ? '请输入动机' : null,
                          ),
                          const SizedBox(height: 12),
                          AutoResizingTextField(
                            controller: pair.analysisController,
                            minLines: 2,
                            labelText: '动机分析',
                            hintText: '分析这个动机...',
                            prefixIcon: const Icon(Icons.analytics_outlined, color: Colors.blue),
                            validator: (value) => (value == null || value.isEmpty) ? '请输入动机分析' : null,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
                Center(
                  child: TextButton.icon(
                    onPressed: _addMotivationPair,
                    icon: const Icon(Icons.add),
                    label: const Text('添加动机/动机分析'),
                  ),
                ),
                const SizedBox(height: 24),

                const Text('3. 约束及反驳', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('记录约束条件并进行反驳。', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                ..._constraintPairs.asMap().entries.map((entry) {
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
                              if (_constraintPairs.length > 1)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: () => _removeConstraintPair(index),
                                ),
                            ],
                          ),
                          AutoResizingTextField(
                            controller: pair.constraintController,
                            minLines: 2,
                            labelText: '约束',
                            hintText: '有什么约束...',
                            prefixIcon: const Icon(Icons.lock_outline, color: Colors.brown),
                            validator: (value) => (value == null || value.isEmpty) ? '请输入约束' : null,
                          ),
                          const SizedBox(height: 12),
                          AutoResizingTextField(
                            controller: pair.refutationController,
                            minLines: 2,
                            labelText: '反驳',
                            hintText: '如何反驳这个约束...',
                            prefixIcon: const Icon(Icons.key, color: Colors.green),
                            validator: (value) => (value == null || value.isEmpty) ? '请输入反驳' : null,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
                Center(
                  child: TextButton.icon(
                    onPressed: _addConstraintPair,
                    icon: const Icon(Icons.add),
                    label: const Text('添加约束及反驳'),
                  ),
                ),
                
                const SizedBox(height: 32),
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
