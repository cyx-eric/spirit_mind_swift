import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_quill/markdown_quill.dart';
import '../../db/database_helper.dart';
import '../../models/diary_note.dart';

class DiaryEditorScreen extends StatefulWidget {
  final int folderId;
  final DiaryNote? note;

  const DiaryEditorScreen({
    Key? key,
    required this.folderId,
    this.note,
  }) : super(key: key);

  @override
  State<DiaryEditorScreen> createState() => _DiaryEditorScreenState();
}

class _DiaryEditorScreenState extends State<DiaryEditorScreen> {
  late QuillController _controller;
  final FocusNode _focusNode = FocusNode();
  bool _isDirty = false;
  bool _isProcessingShortcut = false;
  int? _currentNoteId;

  String? _createdAt;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _currentNoteId = widget.note?.id;
    _createdAt = widget.note?.createdAt;
    
    _loadContent();
  }

  void _loadContent() {
    // Use widget.note.content as initial content, but when editing existing notes,
    // we should always have the latest content from widget.note
    final content = widget.note?.content ?? '';
    
    if (content.isEmpty) {
      _controller = QuillController.basic();
    } else {
      try {
        // Convert Markdown to Delta
        final mdDocument = md.Document(encodeHtml: false);
        final mdToDelta = MarkdownToDelta(markdownDocument: mdDocument);
        final delta = mdToDelta.convert(content);
        
        _controller = QuillController(
          document: Document.fromDelta(delta),
          selection: const TextSelection.collapsed(offset: 0),
        );
      } catch (e) {
        debugPrint('Error parsing markdown: $e');
        // Fallback to plain text if parsing fails
        _controller = QuillController(
          document: Document()..insert(0, content),
          selection: const TextSelection.collapsed(offset: 0),
        );
      }
    }

    _controller.addListener(_onContentChanged);
  }

  void _onContentChanged() {
    if (!_isDirty) {
      setState(() => _isDirty = true);
    }
    
    _checkMarkdownShortcuts();

    // Auto-save debounce
    if (_debounceTimer?.isActive ?? false) _debounceTimer!.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _saveNote();
    });
  }

  void _checkMarkdownShortcuts() {
    if (_isProcessingShortcut) return;

    final selection = _controller.selection;
    if (!selection.isCollapsed) return;

    final currentOffset = selection.baseOffset;
    if (currentOffset <= 0) return;

    // Only trigger on space
    final lastChar = _controller.document.toPlainText().substring(currentOffset - 1, currentOffset);
    if (lastChar != ' ') return;

    // Get current line
    final plainText = _controller.document.toPlainText();
    int lineStart = plainText.lastIndexOf('\n', currentOffset - 2);
    if (lineStart == -1) lineStart = 0;
    else lineStart += 1; // Skip the newline

    final lineText = plainText.substring(lineStart, currentOffset);
    final trimmedLine = lineText.trimRight(); // Remove the trailing space we just typed

    // Define shortcuts
    Attribute? attribute;
    int deleteLength = 0;

    if (trimmedLine == '#') {
      attribute = Attribute.h1;
      deleteLength = 2; // "# "
    } else if (trimmedLine == '##') {
      attribute = Attribute.h2;
      deleteLength = 3; // "## "
    } else if (trimmedLine == '###') {
      attribute = Attribute.h3;
      deleteLength = 4; // "### "
    } else if (trimmedLine == '-' || trimmedLine == '*') {
      attribute = Attribute.ul;
      deleteLength = 2; // "- " or "* "
    } else if (trimmedLine == '1.') {
      attribute = Attribute.ol;
      deleteLength = 3; // "1. "
    } else if (trimmedLine == '>') {
      attribute = Attribute.blockQuote;
      deleteLength = 2; // "> "
    } else if (trimmedLine == '[]' || trimmedLine == '-[]') { // Simple checkbox check
       attribute = Attribute.unchecked;
       deleteLength = trimmedLine.length + 1;
    }

    if (attribute != null) {
      _isProcessingShortcut = true;
      // Remove the shortcut text (e.g., "# ")
      _controller.replaceText(lineStart, deleteLength, '', null);
      
      // Apply the attribute to the line
      _controller.formatSelection(attribute);
      
      // Restore cursor position (it moves back because we deleted text)
      _controller.updateSelection(
        TextSelection.collapsed(offset: lineStart),
        ChangeSource.local,
      );
      _isProcessingShortcut = false;
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    // _saveNote is now called in PopScope
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<DiaryNote?> _saveNote() async {
    // Always save the latest content from memory, regardless of _isDirty state

    // Convert Delta to Markdown
    final delta = _controller.document.toDelta();
    final deltaToMd = DeltaToMarkdown();
    final markdownContent = deltaToMd.convert(delta);
    
    final fullText = markdownContent.trim();
    
    if (fullText.isEmpty) {
      // If empty and existing, delete it.
      if (_currentNoteId != null) {
        await DatabaseHelper.instance.deleteDiaryNote(_currentNoteId!);
      }
      if (mounted) {
        setState(() => _isDirty = false);
      }
      return null;
    }

    // Extract title (first line or first few words)
    // We get the plain text for title extraction to avoid markdown symbols
    final plainText = _controller.document.toPlainText().trim();
    final lines = plainText.split('\n');
    String title = lines.isNotEmpty ? lines.first.trim() : '无标题';
    if (title.isEmpty) title = '无标题';
    if (title.length > 50) title = title.substring(0, 50) + '...';

    final now = DateTime.now().toIso8601String();
    DiaryNote savedNote;

    if (_currentNoteId == null) {
      // Create
      final newNote = DiaryNote(
        folderId: widget.folderId,
        title: title,
        content: fullText,
        createdAt: now,
        updatedAt: now,
      );
      final newId = await DatabaseHelper.instance.createDiaryNote(newNote);
      savedNote = DiaryNote(
        id: newId,
        folderId: widget.folderId,
        title: title,
        content: fullText,
        createdAt: now,
        updatedAt: now,
      );
      if (mounted) {
        setState(() {
          _currentNoteId = newId;
          _createdAt = now;
          _isDirty = false;
        });
      }
    } else {
      // Update
      savedNote = DiaryNote(
        id: _currentNoteId,
        folderId: widget.folderId,
        title: title,
        content: fullText,
        createdAt: _createdAt ?? now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.updateDiaryNote(savedNote);
      if (mounted) {
        setState(() => _isDirty = false);
      }
    }
    
    return savedNote;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true, // Allow system to handle swipe gestures
      onPopInvokedWithResult: (bool didPop, dynamic result) async {
        // This callback is called after a pop is requested (including swipe gestures)
        if (!didPop) {
          // If pop hasn't happened yet (we're handling it), save first
          // Cancel any pending auto-save timer
          _debounceTimer?.cancel();
          
          // Always save the latest content before allowing pop
          final savedNote = await _saveNote();
          
          // Return the saved note to the previous screen for immediate UI update
          if (mounted && savedNote != null) {
            Navigator.of(context).pop(savedNote);
          }
        }
        // When canPop is true, system will automatically handle pop after this callback
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 640) {
            return _buildMobileLayout();
          } else {
            return _buildDesktopLayout();
          }
        },
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: Text(_isDirty ? '编辑中...' : '已保存'),
        centerTitle: true,
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
      ),
      body: _buildEditorBody(),
    );
  }

  Widget _buildDesktopLayout() {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: Text(_isDirty ? '编辑中...' : '已保存'),
        centerTitle: true,
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () async {
            // Cancel any pending auto-save timer
            _debounceTimer?.cancel();
            
            // Always save the latest content
            final savedNote = await _saveNote();
            
            // Manually pop after save is complete
            if (mounted) {
              Navigator.of(context).pop(savedNote);
            }
          },
        ),
      ),
      body: _buildEditorBody(),
    );
  }

  Widget _buildEditorBody() {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800), // Max width for desktop readability
        child: Container(
          width: double.infinity,
          height: double.infinity, // Fill the vertical space
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
          child: QuillEditor.basic(
              controller: _controller,
              focusNode: _focusNode,
              config: QuillEditorConfig(
                placeholder: '开始写作... (支持 Markdown 快捷键，如 # 标题)',
                padding: const EdgeInsets.all(24),
                autoFocus: true,
                customStyles: DefaultStyles(
                  h1: DefaultTextBlockStyle(
                    const TextStyle(fontSize: 32, height: 1.15, fontWeight: FontWeight.bold, color: Colors.white),
                    const HorizontalSpacing(0, 0),
                    const VerticalSpacing(16, 0),
                    const VerticalSpacing(0, 0),
                    null,
                  ),
                  h2: DefaultTextBlockStyle(
                    const TextStyle(fontSize: 24, height: 1.15, fontWeight: FontWeight.bold, color: Colors.white),
                    const HorizontalSpacing(0, 0),
                    const VerticalSpacing(16, 0),
                    const VerticalSpacing(0, 0),
                    null,
                  ),
                  h3: DefaultTextBlockStyle(
                    const TextStyle(fontSize: 20, height: 1.15, fontWeight: FontWeight.bold, color: Colors.white),
                    const HorizontalSpacing(0, 0),
                    const VerticalSpacing(16, 0),
                    const VerticalSpacing(0, 0),
                    null,
                  ),
                  paragraph: DefaultTextBlockStyle(
                    const TextStyle(fontSize: 16, height: 1.5, color: Colors.white),
                    const HorizontalSpacing(0, 0),
                    const VerticalSpacing(0, 0),
                    const VerticalSpacing(0, 0),
                    null,
                  ),
                ),
              ),
            ),
        ),
      ),
    );
  }
}
