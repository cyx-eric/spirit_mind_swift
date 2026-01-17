import 'package:flutter/material.dart';
import '../widgets/auto_resizing_text_field.dart';

class GenericInputScreen extends StatefulWidget {
  final String title;
  final String label;
  final String hint;
  final String? initialValue;
  final Function(String) onSave;

  const GenericInputScreen({
    Key? key,
    required this.title,
    required this.label,
    required this.hint,
    this.initialValue,
    required this.onSave,
  }) : super(key: key);

  @override
  State<GenericInputScreen> createState() => _GenericInputScreenState();
}

class _GenericInputScreenState extends State<GenericInputScreen> {
  late TextEditingController _controller;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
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
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                widget.onSave(_controller.text);
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              AutoResizingTextField(
                controller: _controller,
                labelText: widget.label,
                hintText: widget.hint,
                minLines: 3,
                maxLines: 10,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入内容';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    if (_formKey.currentState!.validate()) {
                      widget.onSave(_controller.text);
                      Navigator.pop(context);
                    }
                  },
                  child: const Text('保存'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
