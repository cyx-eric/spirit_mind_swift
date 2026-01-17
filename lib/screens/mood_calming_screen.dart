import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:intl/intl.dart';
import 'package:easy_image_viewer/easy_image_viewer.dart';
import '../../db/database_helper.dart';

class MoodCalmingScreen extends StatefulWidget {
  const MoodCalmingScreen({Key? key}) : super(key: key);

  @override
  State<MoodCalmingScreen> createState() => _MoodCalmingScreenState();
}

class _MoodCalmingScreenState extends State<MoodCalmingScreen> with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _beliefs = [];
  List<Map<String, dynamic>> _behaviors = [];
  bool _isLoading = true;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final beliefs = await DatabaseHelper.instance.readSoothingItems('belief');
    final behaviors = await DatabaseHelper.instance.readSoothingItems('behavior');
    if (mounted) {
      setState(() {
        _beliefs = List.from(beliefs); // Create a modifiable copy
        _behaviors = List.from(behaviors); // Create a modifiable copy
        _isLoading = false;
      });
    }
  }

  void _onReorder(List<Map<String, dynamic>> items, int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      final item = items.removeAt(oldIndex);
      items.insert(newIndex, item);
    });
    // Update order in DB
    DatabaseHelper.instance.updateSoothingItemsOrder(items);
  }

  void _showImagePreview(BuildContext context, List<String> imagePaths, int initialIndex) {
    // Filter out non-existent images
    final validImagePaths = imagePaths.where((path) => File(path).existsSync()).toList();
    
    if (validImagePaths.isEmpty) {
      print('No valid images to show');
      return;
    }
    
    // Create image providers for each valid image path
    final imageProviders = validImagePaths.map((path) => Image.file(File(path)).image).toList();
    
    // Use MultiImageProvider to support initialIndex
    final multiImageProvider = MultiImageProvider(imageProviders, initialIndex: initialIndex);
    
    // Use easy_image_viewer with swipe down to dismiss and double tap to zoom
    showImageViewerPager(
      context,
      multiImageProvider,
      onViewerDismissed: (index) {
        print('Image viewer dismissed at index: $index');
      },
      swipeDismissible: true,
      doubleTapZoomable: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('心情平复'),
        centerTitle: true,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '信念', icon: Icon(Icons.lightbulb_outline)),
            Tab(text: '行为', icon: Icon(Icons.accessibility_new)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {
              _navigateToAddScreen(_tabController.index == 0);
            },
            icon: const Icon(Icons.add),
            tooltip: '添加',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildList(_beliefs, true),
                _buildList(_behaviors, false),
              ],
            ),
    );
  }

  Widget _buildList(List<Map<String, dynamic>> items, bool isBelief) {
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(
              '暂无内容，点击右上角添加',
              style: TextStyle(color: Colors.grey.shade500),
            ),
          ],
        ),
      );
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.all(16.0),
      itemCount: items.length,
      onReorder: (oldIndex, newIndex) => _onReorder(items, oldIndex, newIndex),
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            return child!;
          },
          child: child,
        );
      },
      itemBuilder: (context, index) {
        final item = items[index];
        final imagePathString = item['image_path'] as String?;
        final List<String> imagePaths = (imagePathString != null && imagePathString.isNotEmpty)
            ? imagePathString.split('|')
            : [];
            
        final createdAt = DateTime.parse(item['created_at']);
        
        return Card(
          key: Key(item['id'].toString()),
          margin: const EdgeInsets.only(bottom: 16),
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item['content'] != null && item['content'].toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: Text(
                      item['content'],
                      style: const TextStyle(fontSize: 16, height: 1.5),
                    ),
                  ),
                
                if (imagePaths.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: imagePaths.length == 1
                        ? GestureDetector(
                            onTap: () => _showImagePreview(context, imagePaths, 0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(imagePaths.first),
                                width: double.infinity,
                                height: 200,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) {
                                  print('Error loading single image: $error');
                                  return Container(
                                    height: 200,
                                    width: double.infinity,
                                    color: Colors.grey.shade200,
                                    child: const Center(child: Icon(Icons.broken_image, color: Colors.grey)),
                                  );
                                },
                              ),
                            ),
                          )
                        : SizedBox(
                            // Calculate grid height based on number of images
                            height: (imagePaths.length <= 3) 
                                ? 120.0 
                                : (imagePaths.length <= 6) 
                                  ? 240.0 
                                  : 360.0,
                              child: GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 4,
                                  mainAxisSpacing: 4,
                                  childAspectRatio: 1.0,
                                ),
                                itemCount: imagePaths.length,
                                itemBuilder: (context, imgIndex) {
                                  final imagePath = imagePaths[imgIndex];
                                  return GestureDetector(
                                    onTap: () => _showImagePreview(context, imagePaths, imgIndex),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: Image.file(
                                        File(imagePath),
                                        width: double.infinity,
                                        height: double.infinity,
                                        fit: BoxFit.cover,
                                        errorBuilder: (context, error, stackTrace) {
                                          print('Error loading grid image $imgIndex: $error, path: $imagePath');
                                          return Container(
                                            color: Colors.grey[200],
                                            child: const Center(
                                              child: Icon(Icons.broken_image, color: Colors.grey, size: 20),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                  ),
                
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(createdAt),
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20, color: Colors.grey),
                          onPressed: () => _navigateToEditScreen(item, isBelief),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20, color: Colors.grey),
                          onPressed: () => _deleteItem(item['id'], isBelief),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _navigateToAddScreen(bool isBelief) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MoodItemInputScreen(isBelief: isBelief),
      ),
    );

    if (result == true) {
      _loadData();
    }
  }

  Future<void> _navigateToEditScreen(Map<String, dynamic> item, bool isBelief) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MoodItemInputScreen(
          isBelief: isBelief,
          existingItem: item,
        ),
      ),
    );

    if (result == true) {
      _loadData();
    }
  }

  Future<void> _deleteItem(int id, bool isBelief) async {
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
      await DatabaseHelper.instance.deleteSoothingItem(id);
      _loadData();
    }
  }
}



class MoodItemInputScreen extends StatefulWidget {
  final bool isBelief;
  final Map<String, dynamic>? existingItem;

  const MoodItemInputScreen({Key? key, required this.isBelief, this.existingItem}) : super(key: key);

  @override
  State<MoodItemInputScreen> createState() => _MoodItemInputScreenState();
}

class _MoodItemInputScreenState extends State<MoodItemInputScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<File> _selectedImages = [];
  bool _isSaving = false;
  final ImagePicker _picker = ImagePicker();
  int? _itemId;
  String _originalImagePaths = '';

  @override
  void initState() {
    super.initState();
    if (widget.existingItem != null) {
      // Initialize for edit mode
      _itemId = widget.existingItem!['id'] as int;
      _controller.text = widget.existingItem!['content'] as String;
      _originalImagePaths = widget.existingItem!['image_path'] as String? ?? '';
      // Load existing images
      if (_originalImagePaths.isNotEmpty) {
        final paths = _originalImagePaths.split('|');
        for (var path in paths) {
          final file = File(path);
          if (file.existsSync()) {
            _selectedImages.add(file);
          }
        }
      }
    }
  }

  Future<void> _pickImage() async {
    try {
      final List<XFile>? images = await _picker.pickMultiImage();
      if (images != null && images.isNotEmpty) {
        setState(() {
          _selectedImages.addAll(images.map((img) => File(img.path)));
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('选择图片失败: $e')),
      );
    }
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty && _selectedImages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入内容或选择图片')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      // Save all images
      List<String> savedImagePaths = [];
      if (_selectedImages.isNotEmpty) {
        final appDir = await getApplicationDocumentsDirectory();
        for (var img in _selectedImages) {
          final fileName = '${DateTime.now().millisecondsSinceEpoch}_${path.basename(img.path)}';
          final savedImage = await img.copy(path.join(appDir.path, fileName));
          savedImagePaths.add(savedImage.path);
        }
      }

      // Join paths with a separator (e.g., |) or store as JSON string if preferred.
      // For simplicity and backward compatibility with single string column, we'll join them.
      // Assuming paths don't contain '|'.
      final imagePathString = savedImagePaths.join('|');

      if (_itemId != null) {
        // Edit mode: update existing item
        await DatabaseHelper.instance.updateSoothingItem({
          'id': _itemId,
          'content': text,
          'image_path': imagePathString,
        });
      } else {
        // Add mode: create new item
        final now = DateTime.now().toIso8601String();
        await DatabaseHelper.instance.createSoothingItem({
          'type': widget.isBelief ? 'belief' : 'behavior',
          'content': text,
          'image_path': imagePathString,
          'created_at': now,
        });
      }

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showImagePreview(BuildContext context, String imagePath) {
    // Check if file exists before showing preview
    final file = File(imagePath);
    if (!file.existsSync()) {
      print('Image file does not exist: $imagePath');
      return; // Don't show preview for non-existent files
    }

    // Create image provider for the image path
    final imageProvider = Image.file(file).image;
    
    // Use easy_image_viewer with swipe down to dismiss and double tap to zoom
    showImageViewer(
      context,
      imageProvider,
      onViewerDismissed: () {
        print('Image viewer dismissed');
      },
      swipeDismissible: true,
      doubleTapZoomable: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false, // Custom leading
        leading: TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消', style: TextStyle(color: Colors.black, fontSize: 16)),
        ),
        leadingWidth: 70,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: SizedBox(
              height: 32,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF07C160), // WeChat Green
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('发表', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                hintText: '这一刻的想法...',
                hintStyle: TextStyle(color: Colors.grey, fontSize: 16),
                border: InputBorder.none,
              ),
              maxLines: 5,
              autofocus: true,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 20),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: _selectedImages.length + 1,
              itemBuilder: (context, index) {
                if (index == _selectedImages.length) {
                  // Add button
                  return GestureDetector(
                    onTap: _pickImage,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F0F0F), // Very dark grey background, almost black
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.add, color: Color(0xFF666666), size: 40), // Darker grey icon
                    ),
                  );
                }
                
                final image = _selectedImages[index];
                return Stack(
                  children: [
                    GestureDetector(
                      onTap: () => _showImagePreview(context, image.path),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.file(
                          image,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedImages.removeAt(index);
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
