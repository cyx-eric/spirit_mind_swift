import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import '../../db/database_helper.dart';
import '../../models/person_profile.dart';
import '../generic_input_screen.dart';
import '../perception_input_screen.dart';

class PersonDetailScreen extends StatefulWidget {
  final PersonProfile person;

  const PersonDetailScreen({Key? key, required this.person}) : super(key: key);

  @override
  State<PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends State<PersonDetailScreen> with SingleTickerProviderStateMixin {
  late PersonProfile _person;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _person = widget.person;
    _tabController = TabController(length: 6, vsync: this);
  }
  
  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _refreshPerson() async {
    final updated = await DatabaseHelper.instance.readPersonProfile(_person.id!);
    setState(() {
      _person = updated;
    });
  }

  Future<void> _editName() async {
    final TextEditingController controller = TextEditingController(text: _person.name);
    
    final newName = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('修改姓名'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: CupertinoTextField(
            controller: controller,
            placeholder: '输入新的姓名',
            autofocus: true,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(context, name);
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && newName != _person.name) {
      final updatedPerson = PersonProfile(
        id: _person.id,
        name: newName,
        selfExpectations: _person.selfExpectations,
        createdAt: _person.createdAt,
        updatedAt: DateTime.now().toIso8601String(),
        sortOrder: _person.sortOrder,
        isPinned: _person.isPinned,
        tagColor: _person.tagColor,
      );

      await DatabaseHelper.instance.updatePersonProfile(updatedPerson);
      _refreshPerson();
    }
  }

  void _refresh() {
    _refreshPerson();
  }

  Future<void> _editEvent(PersonEvent event) async {
    DateTime selectedDate = DateTime.parse(event.eventDate);
    
    // First select date
    final date = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    
    if (date != null) {
      selectedDate = date;
      
      // Then input content
      if (!mounted) return;
      
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => GenericInputScreen(
            title: '修改关键事件',
            label: '事件内容',
            hint: '输入事件描述...',
            initialValue: event.content,
            onSave: (content) async {
              if (content.isNotEmpty) {
                final updatedEvent = PersonEvent(
                  id: event.id,
                  personId: event.personId,
                  content: content,
                  eventDate: selectedDate.toIso8601String(),
                  createdAt: event.createdAt,
                );
                await DatabaseHelper.instance.updatePersonEvent(updatedEvent);
                _refresh();
              }
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_person.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: _editName,
            tooltip: '修改姓名',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: '注意事项'),
            Tab(text: '关键事件'),
            Tab(text: '性格'),
            Tab(text: '能力'),
            Tab(text: '看法/评价'),
            Tab(text: '期待'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _NotesTab(person: _person, onJump: (index) => _tabController.animateTo(index)),
          _EventTimelineTab(person: _person),
          _PersonalityTab(person: _person),
          _AbilityTab(person: _person),
          _PerceptionTab(person: _person),
          _ExpectationTab(person: _person, onUpdate: _refreshPerson),
        ],
      ),
    );
  }
}

class _PersonalityTab extends StatelessWidget {
  final PersonProfile person;

  const _PersonalityTab({Key? key, required this.person}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: 'MBTI 角度'),
          _DimensionGroup(
            person: person,
            category: 'MBTI',
            dimensions: const [
              {'key': 'IE', 'label': 'I/E (内向/外向)', 'desc': '能量来源：独处 vs 社交'},
              {'key': 'SN', 'label': 'S/N (实感/直觉)', 'desc': '信息收集：五感细节 vs 抽象整体'},
              {'key': 'TF', 'label': 'T/F (理智/情感)', 'desc': '决策方式：逻辑客观 vs 价值主观'},
              {'key': 'JP', 'label': 'J/P (判断/感知)', 'desc': '生活态度：计划条理 vs 灵活随性'},
            ],
          ),
          const SizedBox(height: 24),
          _SectionHeader(title: '经验角度'),
          _DimensionGroup(
            person: person,
            category: 'EXPERIENCE',
            dimensions: const [
              {'key': 'SelfEsteem', 'label': '自尊心敏感度', 'desc': '对批评、忽视的反应程度'},
              {'key': 'Approve', 'label': '认可什么样的人', 'desc': '欣赏的特质和行为'},
              {'key': 'Disapprove', 'label': '不认可什么样的人', 'desc': '反感的特质和行为'},
            ],
          ),
        ],
      ),
    );
  }
}

class _AbilityTab extends StatelessWidget {
  final PersonProfile person;

  const _AbilityTab({Key? key, required this.person}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DimensionGroup(
            person: person,
            category: 'ABILITY',
            dimensions: const [
              {'key': 'STRENGTH', 'label': '优点', 'desc': '突出的正面特质'},
              {'key': 'WEAKNESS', 'label': '缺点', 'desc': '需要改进的方面'},
              {'key': 'GOOD_AT', 'label': '擅长', 'desc': '具体的技能或领域'},
              {'key': 'BAD_AT', 'label': '不擅长', 'desc': '薄弱的技能或领域'},
            ],
          ),
        ],
      ),
    );
  }
}

class _DimensionGroup extends StatelessWidget {
  final PersonProfile person;
  final String category;
  final List<Map<String, String>> dimensions;

  const _DimensionGroup({
    Key? key,
    required this.person,
    required this.category,
    required this.dimensions,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: dimensions.map((dim) {
        return ExpansionTile(
          title: Text(dim['label']!),
          subtitle: Text(dim['desc']!, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          children: [
            _DimensionContent(
              person: person,
              category: category,
              dimension: dim['key']!,
            ),
          ],
        );
      }).toList(),
    );
  }
}

class _DimensionContent extends StatefulWidget {
  final PersonProfile person;
  final String category;
  final String dimension;

  const _DimensionContent({
    Key? key,
    required this.person,
    required this.category,
    required this.dimension,
  }) : super(key: key);

  @override
  State<_DimensionContent> createState() => _DimensionContentState();
}

class _DimensionContentState extends State<_DimensionContent> {
  late Future<List<PersonTrait>> _traitsFuture;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _traitsFuture = DatabaseHelper.instance.readPersonTraits(widget.person.id!).then((list) {
        // Sort by id descending (newest first)
        list.sort((a, b) => b.id!.compareTo(a.id!));
        return list.where((t) => t.category == widget.category && t.dimension == widget.dimension).toList();
      });
    });
  }

  Future<void> _addTrait(String type) async {
    final typeLabel = type == 'EVALUATION' ? '评价' : (type == 'NOTE' ? '注意事项' : '支撑信念');
    
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GenericInputScreen(
          title: '添加$typeLabel',
          label: '内容',
          hint: '输入$typeLabel内容...',
          onSave: (content) async {
            if (content.isNotEmpty) {
              final trait = PersonTrait(
                personId: widget.person.id!,
                category: widget.category,
                dimension: widget.dimension,
                type: type,
                content: content,
                createdAt: DateTime.now().toIso8601String(),
              );
              await DatabaseHelper.instance.createPersonTrait(trait);
              _refresh();
            }
          },
        ),
      ),
    );
  }

  Future<void> _editTrait(PersonTrait trait) async {
    final typeLabel = trait.type == 'EVALUATION' ? '评价' : (trait.type == 'NOTE' ? '注意事项' : '支撑信念');
    
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GenericInputScreen(
          title: '修改$typeLabel',
          label: '内容',
          hint: '输入$typeLabel内容...',
          initialValue: trait.content,
          onSave: (content) async {
            if (content.isNotEmpty) {
              final updatedTrait = PersonTrait(
                id: trait.id,
                personId: trait.personId,
                category: trait.category,
                dimension: trait.dimension,
                type: trait.type,
                content: content,
                createdAt: trait.createdAt,
              );
              await DatabaseHelper.instance.updatePersonTrait(updatedTrait);
              _refresh();
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          _buildTraitList('EVALUATION', '评价'),
          const Divider(),
          _buildTraitList('NOTE', '注意事项'),
          const Divider(),
          _buildTraitList('BELIEF', '支撑信念'),
        ],
      ),
    );
  }

  Widget _buildTraitList(String type, String label) {
    return FutureBuilder<List<PersonTrait>>(
      future: _traitsFuture,
      builder: (context, snapshot) {
        final allTraits = snapshot.data ?? [];
        final traits = allTraits.where((t) => t.type == type).toList();
        
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, size: 20, color: Colors.blue),
                  onPressed: () => _addTrait(type),
                ),
              ],
            ),
            if (traits.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8.0),
                child: Text('暂无记录', style: TextStyle(color: Colors.grey, fontSize: 12)),
              ),
            ...traits.map((t) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(t.content),
              subtitle: Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse(t.createdAt))),
              onTap: () => _editTrait(t),
              trailing: IconButton(
                icon: const Icon(Icons.close, size: 16),
                onPressed: () async {
                  final confirm = await showCupertinoDialog<bool>(
                    context: context,
                    builder: (context) => CupertinoAlertDialog(
                      title: const Text('确认删除'),
                      content: const Text('确定要删除这条记录吗？'),
                      actions: [
                        CupertinoDialogAction(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消'),
                        ),
                        CupertinoDialogAction(
                          onPressed: () => Navigator.pop(context, true),
                          isDestructiveAction: true,
                          child: const Text('删除'),
                        ),
                      ],
                    ),
                  );

                  if (confirm == true) {
                    await DatabaseHelper.instance.deletePersonTrait(t.id!);
                    _refresh();
                  }
                },
              ),
            )),
          ],
        );
      },
    );
  }
}

class _PerceptionTab extends StatelessWidget {
  final PersonProfile person;

  const _PerceptionTab({Key? key, required this.person}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _SectionHeader(title: '对自己的看法 (Ta看我)'),
          _PerceptionList(person: person, type: 'THEIR_VIEW'),
          const SizedBox(height: 24),
          _SectionHeader(title: '自己对Ta的看法 (我看Ta)'),
          _PerceptionList(person: person, type: 'MY_VIEW'),
        ],
      ),
    );
  }
}

class _PerceptionList extends StatefulWidget {
  final PersonProfile person;
  final String type;

  const _PerceptionList({Key? key, required this.person, required this.type}) : super(key: key);

  @override
  State<_PerceptionList> createState() => _PerceptionListState();
}

class _PerceptionListState extends State<_PerceptionList> {
  late Future<List<PersonPerception>> _listFuture;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _listFuture = DatabaseHelper.instance.readPersonPerceptions(widget.person.id!).then((list) {
        // Sort by id descending (newest first)
        list.sort((a, b) => b.id!.compareTo(a.id!));
        return list.where((p) => p.type == widget.type).toList();
      });
    });
  }

  Future<void> _addPerception() async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PerceptionInputScreen(
          title: '添加看法',
          onSave: (polarity, content, remark) async {
            final p = PersonPerception(
              personId: widget.person.id!,
              type: widget.type,
              polarity: polarity,
              content: content,
              copingRemark: remark,
              createdAt: DateTime.now().toIso8601String(),
            );
            await DatabaseHelper.instance.createPersonPerception(p);
            _refresh();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _addPerception,
            icon: const Icon(Icons.add),
            label: const Text('添加记录'),
          ),
        ),
        FutureBuilder<List<PersonPerception>>(
          future: _listFuture,
          builder: (context, snapshot) {
            final list = snapshot.data ?? [];
            if (list.isEmpty) return const Text('暂无记录', style: TextStyle(color: Colors.grey));
            
            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: list.length,
              itemBuilder: (context, index) {
                final item = list[index];
                final isPositive = item.polarity == 'POSITIVE';
                return Card(
                  child: ListTile(
                    leading: Icon(
                      isPositive ? Icons.thumb_up : Icons.thumb_down,
                      color: isPositive ? Colors.green : Colors.red,
                    ),
                    title: Text(item.content),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (item.copingRemark != null && item.copingRemark!.isNotEmpty)
                          Text('应对: ${item.copingRemark}', style: const TextStyle(color: Colors.blueGrey)),
                        Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse(item.createdAt)),
                            style: const TextStyle(fontSize: 10, color: Colors.grey)),
                      ],
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final confirm = await showCupertinoDialog<bool>(
                          context: context,
                          builder: (context) => CupertinoAlertDialog(
                            title: const Text('确认删除'),
                            content: const Text('确定要删除这条记录吗？'),
                            actions: [
                              CupertinoDialogAction(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('取消'),
                              ),
                              CupertinoDialogAction(
                                onPressed: () => Navigator.pop(context, true),
                                isDestructiveAction: true,
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        );

                        if (confirm == true) {
                          await DatabaseHelper.instance.deletePersonPerception(item.id!);
                          _refresh();
                        }
                      },
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _ExpectationTab extends StatefulWidget {
  final PersonProfile person;
  final VoidCallback onUpdate;

  const _ExpectationTab({Key? key, required this.person, required this.onUpdate}) : super(key: key);

  @override
  State<_ExpectationTab> createState() => _ExpectationTabState();
}

class _ExpectationTabState extends State<_ExpectationTab> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = widget.person.selfExpectations ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _SectionHeader(title: '当前阶段'),
          _DimensionGroup(
            person: widget.person,
            category: 'EXPERIENCE', // Reusing EXPERIENCE category but specific dimensions
            dimensions: const [
              {'key': 'PainPoint', 'label': '当前阶段的痛点', 'desc': '面临的困难和压力'},
              {'key': 'Fear', 'label': '当前阶段的恐惧', 'desc': '害怕发生的事情'},
              {'key': 'Expectation', 'label': '当前阶段的期望', 'desc': '想要达成的目标'},
            ],
          ),
          const SizedBox(height: 24),
          _SectionHeader(title: '我对TA的期待'),
          _PerceptionList(person: widget.person, type: 'MY_EXPECTATION'),
          const SizedBox(height: 24),
          _SectionHeader(title: 'TA对我的期待'),
          _PerceptionList(person: widget.person, type: 'THEIR_EXPECTATION'),
        ],
      ),
    );
  }
}

class _EventTimelineTab extends StatefulWidget {
  final PersonProfile person;

  const _EventTimelineTab({Key? key, required this.person}) : super(key: key);

  @override
  State<_EventTimelineTab> createState() => _EventTimelineTabState();
}

class _EventTimelineTabState extends State<_EventTimelineTab> {
  late Future<List<PersonEvent>> _eventsFuture;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _eventsFuture = DatabaseHelper.instance.readPersonEvents(widget.person.id!).then((list) {
        // Sort by eventDate descending
        list.sort((a, b) => b.eventDate.compareTo(a.eventDate));
        return list;
      });
    });
  }

  Future<void> _editEvent(PersonEvent event) async {
    DateTime selectedDate = DateTime.parse(event.eventDate);
    
    // First select date
    final date = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    
    if (date != null) {
      selectedDate = date;
      
      // Then input content
      if (!mounted) return;
      
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => GenericInputScreen(
            title: '修改关键事件',
            label: '事件内容',
            hint: '输入事件描述...',
            initialValue: event.content,
            onSave: (content) async {
              if (content.isNotEmpty) {
                final updatedEvent = PersonEvent(
                  id: event.id,
                  personId: event.personId,
                  content: content,
                  eventDate: selectedDate.toIso8601String(),
                  createdAt: event.createdAt,
                );
                await DatabaseHelper.instance.updatePersonEvent(updatedEvent);
              }
            },
          ),
        ),
      );
      
      // Refresh after returning
      if (mounted) {
        _refresh();
      }
    }
  }

  Future<void> _addEvent() async {
    DateTime selectedDate = DateTime.now();
    
    // First select date
    final date = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    
    if (date != null) {
      selectedDate = date;
      
      // Then input content
      if (!mounted) return;
      
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => GenericInputScreen(
            title: '添加关键事件',
            label: '事件内容',
            hint: '输入事件描述...',
            onSave: (content) async {
              if (content.isNotEmpty) {
                final event = PersonEvent(
                  personId: widget.person.id!,
                  content: content,
                  eventDate: selectedDate.toIso8601String(),
                  createdAt: DateTime.now().toIso8601String(),
                );
                await DatabaseHelper.instance.createPersonEvent(event);
              }
            },
          ),
        ),
      );
      
      // Refresh after returning
      if (mounted) {
        _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _addEvent,
        child: const Icon(Icons.add),
      ),
      body: FutureBuilder<List<PersonEvent>>(
        future: _eventsFuture,
        builder: (context, snapshot) {
          final events = snapshot.data ?? [];
          if (events.isEmpty) {
            return const Center(child: Text('暂无关键事件'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: events.length,
            itemBuilder: (context, index) {
              final event = events[index];
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            color: Colors.blue,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(
                          child: Container(
                            width: 2,
                            color: Colors.blue.withOpacity(0.3),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DateFormat('yyyy-MM-dd').format(DateTime.parse(event.eventDate)),
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
                            ),
                            const SizedBox(height: 4),
                            Card(
                              margin: EdgeInsets.zero,
                              child: InkWell(
                                onTap: () => _editEvent(event),
                                child: Padding(
                                  padding: const EdgeInsets.all(12.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(event.content),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: IconButton(
                                        icon: const Icon(Icons.delete, size: 16, color: Colors.grey),
                                        onPressed: () async {
                                          final confirm = await showCupertinoDialog<bool>(
                                            context: context,
                                            builder: (context) => CupertinoAlertDialog(
                                              title: const Text('确认删除'),
                                              content: const Text('确定要删除这条记录吗？'),
                                              actions: [
                                                CupertinoDialogAction(
                                                  onPressed: () => Navigator.pop(context, false),
                                                  child: const Text('取消'),
                                                ),
                                                CupertinoDialogAction(
                                                  onPressed: () => Navigator.pop(context, true),
                                                  isDestructiveAction: true,
                                                  child: const Text('删除'),
                                                ),
                                              ],
                                            ),
                                          );

                                          if (confirm == true) {
                                            await DatabaseHelper.instance.deletePersonEvent(event.id!);
                                            _refresh();
                                          }
                                        },
                                      ),
                                    )
                                  ],
                                ),
                              ),
                            ),
                          ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({Key? key, required this.title}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _NotesTab extends StatefulWidget {
  final PersonProfile person;
  final Function(int) onJump;

  const _NotesTab({Key? key, required this.person, required this.onJump}) : super(key: key);

  @override
  State<_NotesTab> createState() => _NotesTabState();
}

class _NotesTabState extends State<_NotesTab> {
  late Future<List<Map<String, dynamic>>> _notesFuture;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _notesFuture = _fetchNotes();
    });
  }

  Future<List<Map<String, dynamic>>> _fetchNotes() async {
    final personId = widget.person.id!;
    final List<Map<String, dynamic>> notes = [];

    // 1. Fetch from PersonTraits (type == 'NOTE')
    final traits = await DatabaseHelper.instance.readPersonTraits(personId);
    for (var trait in traits) {
      if (trait.type == 'NOTE') {
        notes.add({
          'source': '性格',
          'content': trait.content,
          'timestamp': trait.createdAt,
          'originalObject': trait,
          'type': 'trait',
        });
      }
    }

    // 2. Fetch from PersonPerceptions (copingRemark is not empty)
    final perceptions = await DatabaseHelper.instance.readPersonPerceptions(personId);
    for (var p in perceptions) {
      if (p.copingRemark != null && p.copingRemark!.isNotEmpty) {
        String source = '';
        if (p.type == 'THEIR_VIEW') source = '对自己的看法';
        else if (p.type == 'MY_VIEW') source = '对TA的看法';
        else if (p.type == 'MY_EXPECTATION') source = '我对TA的期待';
        else if (p.type == 'THEIR_EXPECTATION') source = 'TA对我的期待';

        notes.add({
          'source': source,
          'content': '事项: ${p.copingRemark}\n来源: ${p.content}',
          'timestamp': p.createdAt,
          'originalObject': p,
          'type': 'perception',
        });
      }
    }

    // Sort by timestamp desc
    notes.sort((a, b) => b['timestamp'].compareTo(a['timestamp']));
    return notes;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _notesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        
        final notes = snapshot.data ?? [];
        if (notes.isEmpty) {
          return const Center(child: Text('暂无注意事项', style: TextStyle(color: Colors.grey)));
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: notes.length,
          itemBuilder: (context, index) {
            final note = notes[index];
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                title: Text(note['content']),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          note['source'],
                          style: const TextStyle(fontSize: 10, color: Colors.blue),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse(note['timestamp'])),
                        style: const TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
                onTap: () {
                  // Navigate logic
                  if (note['type'] == 'trait') {
                    widget.onJump(2); // Personality Tab (index 2)
                  } else if (note['type'] == 'perception') {
                    final p = note['originalObject'] as PersonPerception;
                    if (p.type == 'THEIR_VIEW' || p.type == 'MY_VIEW') {
                      widget.onJump(4); // Perception Tab (index 4)
                    } else {
                      widget.onJump(5); // Expectation Tab (index 5)
                    }
                  }
                },
              ),
            );
          },
        );
      },
    );
  }
}
