import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/habit_record.dart';
import '../db/database_helper.dart';
import '../widgets/auto_resizing_text_field.dart';
import 'ability_reference_screen.dart';
import 'cue_reference_screen.dart';

class HabitInputScreen extends StatefulWidget {
  final HabitRecord? record;

  const HabitInputScreen({Key? key, this.record}) : super(key: key);

  @override
  _HabitInputScreenState createState() => _HabitInputScreenState();
}

class _HabitInputScreenState extends State<HabitInputScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _descriptionController;
  late TextEditingController _benefitsController;
  late TextEditingController _cueController;
  HabitStatus _status = HabitStatus.planned;

  // Dynamic list for Abilities
  final List<AbilityItemController> _abilityControllers = [];
  // Dynamic list for Specific Plans
  final List<HabitPlanItemController> _planControllers = [];

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController(text: widget.record?.description ?? '');
    _benefitsController = TextEditingController(text: widget.record?.benefits ?? '');
    _cueController = TextEditingController(text: widget.record?.cue ?? '');
    _status = widget.record?.status ?? HabitStatus.planned;

    _initAbilities();
    _initPlans();
  }

  void _initAbilities() {
    if (widget.record == null) {
      _abilityControllers.add(AbilityItemController());
    } else {
      List<AbilityItem> abilities = widget.record!.abilityList;
      if (abilities.isEmpty) {
        _abilityControllers.add(AbilityItemController());
      } else {
        for (var item in abilities) {
          _abilityControllers.add(AbilityItemController.fromItem(item));
        }
      }
    }
  }

  void _initPlans() {
    if (widget.record == null) {
      _planControllers.add(HabitPlanItemController());
    } else {
      List<HabitPlanItem> plans = widget.record!.planList;
      if (plans.isEmpty) {
        _planControllers.add(HabitPlanItemController());
      } else {
        for (var item in plans) {
          _planControllers.add(HabitPlanItemController.fromItem(item));
        }
      }
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _benefitsController.dispose();
    _cueController.dispose();
    for (var controller in _abilityControllers) {
      controller.dispose();
    }
    for (var controller in _planControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addAbility() {
    setState(() {
      _abilityControllers.add(AbilityItemController());
    });
  }

  void _removeAbility(int index) {
    if (_abilityControllers.length > 1) {
      setState(() {
        _abilityControllers[index].dispose();
        _abilityControllers.removeAt(index);
      });
    }
  }

  void _addPlan() {
    setState(() {
      _planControllers.add(HabitPlanItemController());
    });
  }

  void _removePlan(int index) {
    if (_planControllers.length > 1) {
      setState(() {
        _planControllers[index].dispose();
        _planControllers.removeAt(index);
      });
    }
  }

  Future<void> _selectCue() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CueReferenceScreen()),
    );
    if (result != null && result is String) {
      setState(() {
        _cueController.text = result;
      });
    }
  }

  Future<void> _selectAbilityDescription(AbilityItemController controller) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const AbilityReferenceScreen()),
    );
    if (result != null && result is String) {
      setState(() {
        controller.descriptionController.text = result;
      });
    }
  }

  Future<void> _saveRecord() async {
    if (_formKey.currentState!.validate()) {
      final abilitiesList = _abilityControllers.map((c) => c.toItem()).toList();
      final plansList = _planControllers.map((c) => c.toItem()).toList();

      final record = HabitRecord(
        id: widget.record?.id,
        timestamp: DateTime.now(),
        description: _descriptionController.text,
        benefits: _benefitsController.text,
        cue: _cueController.text,
        abilities: jsonEncode(abilitiesList.map((e) => e.toMap()).toList()),
        specificPlans: jsonEncode(plansList.map((e) => e.toMap()).toList()),
        status: _status,
      );

      try {
        if (widget.record == null) {
          await DatabaseHelper.instance.createHabit(record);
        } else {
          await DatabaseHelper.instance.updateHabit(record);
        }

        if (mounted) {
          Navigator.of(context).pop(true);
        }
      } catch (e) {
        debugPrint('Error saving habit: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('保存失败: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.record == null ? '新建习惯' : '编辑习惯'),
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
                const Text('A. 要养成的习惯描述', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                AutoResizingTextField(
                  controller: _descriptionController,
                  minLines: 2,
                  hintText: '描述你想养成的习惯...',
                  validator: (value) => (value == null || value.isEmpty) ? '请输入习惯描述' : null,
                ),
                const SizedBox(height: 24),

                const Text('状态', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                DropdownButtonFormField<HabitStatus>(
                  value: _status,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  items: HabitStatus.values.map((status) {
                    return DropdownMenuItem(
                      value: status,
                      child: Row(
                        children: [
                          Icon(status.icon, color: status.color, size: 20),
                          const SizedBox(width: 8),
                          Text(status.label),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _status = value;
                      });
                    }
                  },
                ),
                const SizedBox(height: 24),

                const Text('B. 能够给自己带来的好处', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                AutoResizingTextField(
                  controller: _benefitsController,
                  minLines: 3,
                  hintText: '这个习惯能带来什么好处...',
                ),
                const SizedBox(height: 24),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('C. 提示 (Cue)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    TextButton.icon(
                      onPressed: _selectCue,
                      icon: const Icon(Icons.list_alt, size: 18),
                      label: const Text('常见提示'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AutoResizingTextField(
                  controller: _cueController,
                  minLines: 1,
                  hintText: '如: 闹钟、固定时间...',
                ),
                const SizedBox(height: 24),

                const Text('D. 具体计划 (Specific Plans)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('制定明确的执行意图：如果...那么...', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                
                ..._planControllers.asMap().entries.map((entry) {
                  final index = entry.key;
                  final controller = entry.value;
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
                              Text('计划项 #${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                              if (_planControllers.length > 1)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: () => _removePlan(index),
                                ),
                            ],
                          ),
                          AutoResizingTextField(
                            controller: controller.timeController,
                            minLines: 1,
                            labelText: '时间 / 触发条件',
                            hintText: '如: 早上起床后、每晚8点...',
                          ),
                          const SizedBox(height: 12),
                          AutoResizingTextField(
                            controller: controller.actionController,
                            minLines: 1,
                            labelText: '执行动作',
                            hintText: '如: 喝一杯水、阅读10分钟...',
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
                
                Center(
                  child: TextButton.icon(
                    onPressed: _addPlan,
                    icon: const Icon(Icons.add),
                    label: const Text('添加计划项'),
                  ),
                ),
                const SizedBox(height: 24),

                const Text('E. 能力 (Abilities)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('评估执行能力，分析现状和阻碍。', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                
                ..._abilityControllers.asMap().entries.map((entry) {
                  final index = entry.key;
                  final controller = entry.value;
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
                              Text('能力点 #${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _selectAbilityDescription(controller),
                                    icon: const Icon(Icons.list_alt, size: 18),
                                    label: const Text('选择能力'),
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  ),
                                  if (_abilityControllers.length > 1)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      onPressed: () => _removeAbility(index),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          AutoResizingTextField(
                            controller: controller.descriptionController,
                            minLines: 1,
                            labelText: '能力描述',
                            hintText: '如: 时间、金钱、体力...',
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              const Text('打分 (0-100): '),
                              SizedBox(
                                width: 80,
                                child: TextFormField(
                                  controller: controller.scoreController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          AutoResizingTextField(
                            controller: controller.statusController,
                            minLines: 1,
                            labelText: '现状',
                            hintText: '目前的情况...',
                          ),
                          const SizedBox(height: 12),
                          AutoResizingTextField(
                            controller: controller.obstacleController,
                            minLines: 1,
                            labelText: '阻碍',
                            hintText: '有什么困难...',
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
                
                Center(
                  child: TextButton.icon(
                    onPressed: _addAbility,
                    icon: const Icon(Icons.add),
                    label: const Text('添加能力分析'),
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

class AbilityItemController {
  final TextEditingController descriptionController;
  final TextEditingController scoreController;
  final TextEditingController statusController;
  final TextEditingController obstacleController;

  AbilityItemController({
    String description = '',
    String score = '0',
    String status = '',
    String obstacle = '',
  })  : descriptionController = TextEditingController(text: description),
        scoreController = TextEditingController(text: score),
        statusController = TextEditingController(text: status),
        obstacleController = TextEditingController(text: obstacle);

  factory AbilityItemController.fromItem(AbilityItem item) {
    return AbilityItemController(
      description: item.description,
      score: item.score.toString(),
      status: item.status,
      obstacle: item.obstacle,
    );
  }

  AbilityItem toItem() {
    return AbilityItem(
      description: descriptionController.text,
      score: int.tryParse(scoreController.text) ?? 0,
      status: statusController.text,
      obstacle: obstacleController.text,
    );
  }

  void dispose() {
    descriptionController.dispose();
    scoreController.dispose();
    statusController.dispose();
    obstacleController.dispose();
  }
}

class HabitPlanItemController {
  final TextEditingController timeController;
  final TextEditingController actionController;

  HabitPlanItemController({
    String time = '',
    String action = '',
  })  : timeController = TextEditingController(text: time),
        actionController = TextEditingController(text: action);

  factory HabitPlanItemController.fromItem(HabitPlanItem item) {
    return HabitPlanItemController(
      time: item.time,
      action: item.action,
    );
  }

  HabitPlanItem toItem() {
    return HabitPlanItem(
      time: timeController.text,
      action: actionController.text,
    );
  }

  void dispose() {
    timeController.dispose();
    actionController.dispose();
  }
}
