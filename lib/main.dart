import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Image Watcher Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      darkTheme: ThemeData.dark().copyWith(
        useMaterial3: true,
      ),
      home: const ImageWatcherPage(),
    );
  }
}

class ImageWatcherPage extends StatefulWidget {
  const ImageWatcherPage({Key? key}) : super(key: key);

  @override
  State<ImageWatcherPage> createState() => _ImageWatcherPageState();
}

class _ImageWatcherPageState extends State<ImageWatcherPage> with WidgetsBindingObserver {
  static const platform = MethodChannel('image_watcher_service');

  bool _isWatching = false;
  bool _isLoading = false;
  List<String> _processedImages = [];
  final TextEditingController _pathController = TextEditingController();
  Timer? _autoRefreshTimer;
  int _imageCount = 0;

  // Predefined camera paths
  final List<Map<String, String>> _cameraFolders = [
    {'name': 'Camera', 'path': '/storage/emulated/0/DCIM/Camera'},
    {'name': 'Screenshots', 'path': '/storage/emulated/0/Pictures/Screenshots'},
    {'name': 'WhatsApp Images', 'path': '/storage/emulated/0/WhatsApp/Media/WhatsApp Images'},
    {'name': 'Instagram', 'path': '/storage/emulated/0/DCIM/Instagram'},
    {'name': 'Downloads', 'path': '/storage/emulated/0/Download'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pathController.text = _cameraFolders[0]['path']!;
    _initialize();
  }

  Future<void> _initialize() async {
    await _checkWatchingStatus();
    await _loadProcessedImages();

    // Start auto-refresh timer if watching
    if (_isWatching) {
      _startAutoRefresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Refresh images when app comes to foreground
      _loadProcessedImages();
    }
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_isWatching && mounted) {
        _loadProcessedImages(silent: true);
      }
    });
  }

  void _stopAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
  }

  Future<void> _checkWatchingStatus() async {
    try {
      final isWatching = await platform.invokeMethod('isWatching');
      if (mounted) {
        setState(() {
          _isWatching = isWatching ?? false;
        });
      }
    } catch (e) {
      debugPrint('Error checking watching status: $e');
    }
  }

  Future<void> _loadProcessedImages({bool silent = false}) async {
    try {
      final List<dynamic> images = await platform.invokeMethod('getProcessedImages');
      if (mounted) {
        setState(() {
          final newCount = images.length;
          if (!silent && newCount > _imageCount && _imageCount > 0) {
            _showMessage('${newCount - _imageCount} new image(s) processed!');
          }
          _processedImages = images.cast<String>();
          _imageCount = newCount;
        });
      }
    } catch (e) {
      if (!silent) {
        debugPrint('Error loading processed images: $e');
      }
    }
  }

  Future<bool> _requestPermissions() async {
    // Request basic permissions
    Map<Permission, PermissionStatus> statuses = await [
      Permission.storage,
      Permission.notification,
    ].request();

    // Request manage external storage separately for Android 11+
    if (Platform.isAndroid) {
      final manageStorageStatus = await Permission.manageExternalStorage.request();
      if (!manageStorageStatus.isGranted) {
        _showPermissionDialog();
        return false;
      }
    }

    bool allGranted = statuses.values.every((status) => status.isGranted);

    if (!allGranted) {
      _showPermissionDialog();
    }

    return allGranted;
  }

  void _showPermissionDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permissions Required'),
        content: const Text(
          'This app needs storage permissions to watch for new images. '
              'Please grant all permissions in Settings.\n\n'
              'For Android 11+, enable "All files access" permission.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  Future<void> _startWatching() async {
    setState(() => _isLoading = true);

    try {
      // final hasPermissions = await _requestPermissions();
      // if (!hasPermissions) {
      //   setState(() => _isLoading = false);
      //   return;
      // }

      final folderPath = _pathController.text.trim();
      if (folderPath.isEmpty) {
        _showMessage('Please enter a folder path', isError: true);
        setState(() => _isLoading = false);
        return;
      }

      final folder = Directory(folderPath);
      if (!await folder.exists()) {
        _showMessage('Folder does not exist: $folderPath', isError: true);
        setState(() => _isLoading = false);
        return;
      }

      await platform.invokeMethod('startWatching', {'folderPath': folderPath});

      setState(() {
        _isWatching = true;
        _isLoading = false;
      });

      _startAutoRefresh();
      _showMessage('Started watching: ${folderPath.split('/').last}');
    } catch (e) {
      debugPrint('Error starting watch: $e');
      _showMessage('Error: $e', isError: true);
      setState(() => _isLoading = false);
    }
  }

  Future<void> _stopWatching() async {
    setState(() => _isLoading = true);

    try {
      await platform.invokeMethod('stopWatching');

      setState(() {
        _isWatching = false;
        _isLoading = false;
      });

      _stopAutoRefresh();
      _showMessage('Stopped watching folder');
    } catch (e) {
      debugPrint('Error stopping watch: $e');
      _showMessage('Error: $e', isError: true);
      setState(() => _isLoading = false);
    }
  }

  Future<void> _clearImages() async {
    try {
      final deleted = await platform.invokeMethod('clearProcessedImages');
      setState(() {
        _processedImages.clear();
        _imageCount = 0;
      });
      _showMessage('Cleared $deleted images');
    } catch (e) {
      debugPrint('Error clearing images: $e');
      _showMessage('Error: $e', isError: true);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: Colors.white,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  void _selectFolder(String path) {
    setState(() {
      _pathController.text = path;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Image Watche'),
        elevation: 0,
        actions: [
          if (_processedImages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'Clear all images',
              onPressed: () => _showClearDialog(),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh images',
            onPressed: () => _loadProcessedImages(),
          ),
        ],
      ),
      body: Column(
        children: [

          // Control Panel
          _buildControlPanel(),

          // Images Grid
          Expanded(
            child: _buildImageGrid(),
          ),
        ],
      ),
    );
  }


  Widget _buildControlPanel() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Select Camera Folder',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),


          const SizedBox(height: 16),

          // Custom path input
          TextField(
            controller: _pathController,
            decoration: InputDecoration(
              labelText: 'Custom Path',
              hintText: '/storage/emulated/0/DCIM/Camera',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.folder),
              suffixIcon: IconButton(
                icon: const Icon(Icons.help_outline),
                onPressed: () => _showPathHelp(),
              ),
            ),
            enabled: !_isWatching,
            maxLines: 2,
            minLines: 1,
          ),

          const SizedBox(height: 16),

          // Start/Stop button
          ElevatedButton.icon(
            onPressed: _isLoading
                ? null
                : (_isWatching ? _stopWatching : _startWatching),
            icon: _isLoading
                ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : Icon(_isWatching ? Icons.stop : Icons.play_arrow),
            label: Text(
              _isLoading
                  ? 'Processing...'
                  : (_isWatching ? 'Stop Watching' : 'Start Watching'),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _isWatching ? Colors.red : Colors.green,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageGrid() {
    if (_processedImages.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.photo_library_outlined,
              size: 80,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 16),
            Text(
              'No processed images yet',
              style: TextStyle(
                fontSize: 18,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (_isWatching) ...[
              const SizedBox(height: 8),
              Text(
                'Waiting for new images...',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade500,
                ),
              ),
              const SizedBox(height: 24),
              const CircularProgressIndicator(),
            ] else ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: _startWatching,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start Watching'),
              ),
            ],
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _processedImages.length,
      itemBuilder: (context, index) {
        final imagePath = _processedImages[index];
        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => FullImageView(
                  imagePath: imagePath,
                  allImages: _processedImages,
                  initialIndex: index,
                ),
              ),
            );
          },
          child: Hero(
            tag: imagePath,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      File(imagePath),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          color: Colors.grey.shade300,
                          child: const Icon(
                            Icons.broken_image,
                            size: 40,
                          ),
                        );
                      },
                    ),
                    // Gradient overlay
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Colors.black.withOpacity(0.6),
                              Colors.transparent,
                            ],
                          ),
                        ),
                        child: Text(
                          imagePath.split('/').last,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showClearDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear All Images?'),
        content: Text(
          'This will delete all ${_processedImages.length} processed images. '
              'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _clearImages();
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }

  void _showPathHelp() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Common Folder Paths'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Use these common paths or enter your own:',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              ..._cameraFolders.map((folder) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folder['name']!,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      folder['path']!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              )),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pathController.dispose();
    _stopAutoRefresh();
    super.dispose();
  }
}

class FullImageView extends StatefulWidget {
  final String imagePath;
  final List<String> allImages;
  final int initialIndex;

  const FullImageView({
    Key? key,
    required this.imagePath,
    required this.allImages,
    required this.initialIndex,
  }) : super(key: key);

  @override
  State<FullImageView> createState() => _FullImageViewState();
}

class _FullImageViewState extends State<FullImageView> {
  late PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  void _shareImage() {
    // Implement share functionality if needed
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Share functionality not implemented')),
    );
  }

  void _deleteImage() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Image?'),
        content: const Text('Are you sure you want to delete this image?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        final file = File(widget.allImages[_currentIndex]);
        await file.delete();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Image deleted')),
          );
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error deleting image: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${_currentIndex + 1} of ${widget.allImages.length}',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: _shareImage,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: _deleteImage,
          ),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            onPageChanged: (index) {
              setState(() {
                _currentIndex = index;
              });
            },
            itemCount: widget.allImages.length,
            itemBuilder: (context, index) {
              return Center(
                child: Hero(
                  tag: widget.allImages[index],
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 4.0,
                    child: Image.file(
                      File(widget.allImages[index]),
                      errorBuilder: (context, error, stackTrace) {
                        return const Center(
                          child: Icon(
                            Icons.broken_image,
                            color: Colors.white,
                            size: 64,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),

          // Image info overlay
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withOpacity(0.8),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.allImages[_currentIndex].split('/').last,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FutureBuilder<FileStat>(
                    future: File(widget.allImages[_currentIndex]).stat(),
                    builder: (context, snapshot) {
                      if (snapshot.hasData) {
                        final size = (snapshot.data!.size / 1024).toStringAsFixed(1);
                        return Text(
                          'Size: $size KB',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                            fontSize: 12,
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }
}