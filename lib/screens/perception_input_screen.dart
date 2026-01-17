import 'package:flutter/material.dart';
import '../widgets/auto_resizing_text_field.dart';

class PerceptionInputScreen extends StatefulWidget {
  final String title;
  final String initialPolarity; // 'POSITIVE' or 'NEGATIVE'
  final String? initialContent;
  final String? initialRemark;
  final Function(String polarity, String content, String remark) onSave;

  const PerceptionInputScreen({
    Key? key,
    required this.title,
    this.initialPolarity = 'POSITIVE',
    this.initialContent,
    this.initialRemark,
    required this.onSave,
  }) : super(key: key);

  @override
  State<PerceptionInputScreen> createState() => _PerceptionInputScreenState();
}

class _PerceptionInputScreenState extends State<PerceptionInputScreen> {
  late String _polarity;
  late TextEditingController _contentController;
  late TextEditingController _remarkController;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _polarity = widget.initialPolarity;
    _contentController = TextEditingController(text: widget.initialContent ?? '');
    _remarkController = TextEditingController(text: widget.initialRemark ?? '');
  }

  @override
  void dispose() {
    _contentController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _save,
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
              const Text('类型', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('正面'),
                    selected: _polarity == 'POSITIVE',
                    onSelected: (v) => setState(() => _polarity = 'POSITIVE'),
                    selectedColor: Colors.green[100],
                    avatar: const Icon(Icons.thumb_up, size: 16, color: Colors.green),
                  ),
                  const SizedBox(width: 12),
                  ChoiceChip(
                    label: const Text('负面'),
                    selected: _polarity == 'NEGATIVE',
                    onSelected: (v) => setState(() => _polarity = 'NEGATIVE'),
                    selectedColor: Colors.red[100],
                    avatar: const Icon(Icons.thumb_down, size: 16, color: Colors.red),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              
              AutoResizingTextField(
                controller: _contentController,
                labelText: '看法内容',
                hintText: '输入具体的看法...',
                minLines: 3,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入看法内容';
                  }
                  return null;
                },
              ),
              
              const SizedBox(height: 24),
              
              AutoResizingTextField(
                controller: _remarkController,
                labelText: '注意事项',
                hintText: '输入注意事项（可选）...',
                minLines: 2,
              ),
              
              const SizedBox(height: 32),
              
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _save,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: const Text('保存', style: TextStyle(fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save() {
    if (_formKey.currentState!.validate()) {
      widget.onSave(_polarity, _contentController.text, _remarkController.text);
      Navigator.pop(context);
    }
  }
}
