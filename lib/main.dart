import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DSLR Image Watcher',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: DSLRImageWatcherHome(),
    );
  }
}

class DSLRImageWatcherHome extends StatefulWidget {
  @override
  _DSLRImageWatcherHomeState createState() => _DSLRImageWatcherHomeState();
}

class _DSLRImageWatcherHomeState extends State<DSLRImageWatcherHome> with WidgetsBindingObserver {
  final List<DSLRImage> _images = [];
  late DSLRImageWatcher _watcher;
  bool _isServiceRunning = false;
  bool _hasPermissions = false;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAndRequestPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_isServiceRunning) {
      _watcher.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // if (state == AppLifecycleState.resumed && _isServiceRunning) {
    //   // App returned to foreground, check for new images
    //   _loadPendingImages();
    // }
    if (state == AppLifecycleState.resumed&& _isServiceRunning) {
      // App returned to foreground
      print('🔄 App resumed, loading pending images...');

      // Give iOS a moment to process any pending photo library changes
      Future.delayed(Duration(milliseconds: 500), () {
        _loadPendingImages();
      });
    }
  }

  Future<void> _checkAndRequestPermissions() async {
    bool granted = true;

    if (Platform.isAndroid) {
      granted = await _requestAndroidPermissions();
    }
    // else if (Platform.isIOS) {
    //   granted = await _requestIOSPermissions();
    // }

    setState(() {
      _hasPermissions = granted;
    });

    if (granted) {
      _initializeWatcher();
    }
  }

  Future<bool> _requestAndroidPermissions() async {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    if (sdkInt >= 33) {
      // Android 13+
      final status = await Permission.photos.request();
      if (status.isGranted) {
        await Permission.notification.request();
        return true;
      }
    } else if (sdkInt >= 30) {
      // Android 11-12
      var status = await Permission.manageExternalStorage.request();
      if (!status.isGranted) {
        status = await Permission.storage.request();
      }
      return status.isGranted;
    } else {
      // Android 10 and below
      final status = await Permission.storage.request();
      return status.isGranted;
    }

    return false;
  }
  Future<void> _forceRescan() async {
    print('🔄 Triggering force rescan...');
    try {
      await DSLRImageWatcher.platform.invokeMethod('forceRescan');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rescanning albums...')),
      );
      await Future.delayed(Duration(seconds: 1));
      await _loadPendingImages();
    } catch (e) {
      print('Error during force rescan: $e');
    }
  }

  Future<void> _resetAndRescan() async {
    print('🔄 Resetting last processed date and rescanning...');
    try {
      await DSLRImageWatcher.platform.invokeMethod('resetLastProcessed');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reset complete, rescanning last 30 days...')),
      );
      await Future.delayed(Duration(seconds: 2));
      await _loadPendingImages();
    } catch (e) {
      print('Error during reset: $e');
    }
  }
  // Future<bool> _requestIOSPermissions() async {
  //   // iOS: Request photo library permission
  //   var status = await Permission.photos.request();
  //
  //   if (status.isDenied || status.isPermanentlyDenied) {
  //     // Show alert to open settings
  //     setState(() {
  //       _statusMessage = 'Please enable Photo Library access in Settings';
  //     });
  //     return false;
  //   }

  //   return status.isGranted || status.isLimited;
  // }

  // Future<void> _initializeWatcher() async {
  //   bool running = false;
  //   try {
  //     running = await DSLRImageWatcher.platform.invokeMethod('checkServiceRunning') ?? false;
  //   } catch (e) {
  //     print('Error checking service running: $e');
  //   }
  //
  //   _watcher = DSLRImageWatcher(
  //     onNewImage: (image) {
  //       setState(() {
  //         if (!_images.any((img) => img.originalPath == image.originalPath)) {
  //           _images.insert(0, image);
  //         }
  //       });
  //       _showNewImageNotification(image);
  //     },
  //   );
  //
  //   setState(() {
  //     _isServiceRunning = running;
  //   });
  //
  //   if (!running) {
  //     await _startWatcher();
  //   } else {
  //     await _watcher.setupListener();
  //     await Future.delayed(Duration(milliseconds: 200));
  //     await _loadPendingImages();
  //   }
  // }
// Key fixes for the Flutter side:

  // @override
  // void didChangeAppLifecycleState(AppLifecycleState state) {
  //   print('📱 App state changed to: $state');
  //
  //
  // }

  Future<void> _loadPendingImages() async {
    try {
      print('🔍 Requesting pending images from native side...');
      final List<dynamic>? pendingList = await DSLRImageWatcher.platform
          .invokeMethod('getPendingImages');

      if (pendingList != null && pendingList.isNotEmpty) {
        print('✅ Loading ${pendingList.length} pending images');
        setState(() {
          for (var imageMap in pendingList) {
            final image = DSLRImage.fromMap(
                Map<String, dynamic>.from(imageMap));
            // Check for duplicates using both original path and timestamp
            final isDuplicate = _images.any((img) =>
            img.originalPath == image.originalPath ||
                (img.fileName == image.fileName &&
                    img.timestamp
                        .difference(image.timestamp)
                        .abs()
                        .inSeconds < 2)
            );

            if (!isDuplicate) {
              _images.insert(0, image);
            }
          }

          // Sort by timestamp descending
          _images.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        });
      } else {
        print('ℹ️ No pending images found');
      }
    } catch (e) {
      print('❌ Error loading pending images: $e');
    }
  }

  Future<void> _initializeWatcher() async {
    bool running = false;
    try {
      running = await DSLRImageWatcher.platform.invokeMethod('checkServiceRunning') ?? false;
      print('🔍 Service running status: $running');
    } catch (e) {
      print('❌ Error checking service running: $e');
    }

    _watcher = DSLRImageWatcher(
      onNewImage: (image) {
        print('🆕 New image received: ${image.fileName}');
        setState(() {
          // More robust duplicate check
          final isDuplicate = _images.any((img) =>
          img.originalPath == image.originalPath ||
              (img.fileName == image.fileName &&
                  img.timestamp.difference(image.timestamp).abs().inSeconds < 2)
          );

          if (!isDuplicate) {
            _images.insert(0, image);
            // Sort to maintain chronological order
            _images.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          }
        });
        _showNewImageNotification(image);
      },
    );

    setState(() {
      _isServiceRunning = running;
    });

    if (running) {
      print('✅ Service already running, setting up listener and loading images...');
      await _watcher.setupListener();
      // Load pending images after a short delay
      await Future.delayed(Duration(milliseconds: 500));
      await _loadPendingImages();
    } else {
      print('▶️ Starting new watcher service...');
      await _startWatcher();
    }
  }
  // Future<void> _loadPendingImages() async {
  //   try {
  //     final List<dynamic>? pendingList = await DSLRImageWatcher.platform.invokeMethod('getPendingImages');
  //
  //     if (pendingList != null && pendingList.isNotEmpty) {
  //       print('Loading ${pendingList.length} pending images');
  //       setState(() {
  //         for (var imageMap in pendingList) {
  //           final image = DSLRImage.fromMap(Map<String, dynamic>.from(imageMap));
  //           if (!_images.any((img) => img.originalPath == image.originalPath)) {
  //             _images.insert(0, image);
  //           }
  //         }
  //       });
  //     }
  //   } catch (e) {
  //     print('Error loading pending images: $e');
  //   }
  // }

  Future<void> _startWatcher() async {
    await _watcher.startWatching();
    setState(() {
      _isServiceRunning = true;
      _statusMessage = Platform.isIOS
          ? 'Monitoring photo library for DSLR imports'
          : 'Monitoring DSLR folders';
    });
  }

  Future<void> _stopWatcher() async {
    await _watcher.stopWatching();
    setState(() {
      _isServiceRunning = false;
      _statusMessage = 'Service paused';
    });
  }

  void _showNewImageNotification(DSLRImage image) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.camera_alt, color: Colors.white),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'New ${image.sourceApp} photo',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    image.fileName,
                    style: TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        backgroundColor: Colors.green[700],
        duration: Duration(seconds: 4),
        action: SnackBarAction(
          label: 'View',
          textColor: Colors.white,
          onPressed: () => _showImageDetail(image),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasPermissions) {
      return _buildPermissionScreen();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('DSLR Images (${_images.length})'),
        actions: [
          // Add these debug buttons
          IconButton(
            icon: Icon(Icons.refresh),
            tooltip: 'Force Rescan',
            onPressed: _forceRescan,
          ),
          IconButton(
            icon: Icon(Icons.restore),
            tooltip: 'Reset & Rescan (30 days)',
            onPressed: _resetAndRescan,
          ),
          IconButton(
            icon: Icon(_isServiceRunning ? Icons.stop : Icons.play_arrow),
            tooltip: _isServiceRunning ? 'Stop Watching' : 'Start Watching',
            onPressed: _isServiceRunning ? _stopWatcher : _startWatcher,
          ),
          IconButton(
            icon: Icon(Icons.info_outline),
            onPressed: _showInfoDialog,
          ),
        ],
        // ... rest of your AppBar
      ),
      body: Column(
        children: [
          _buildStatusBanner(),
          Expanded(
            child: _images.isEmpty ? _buildEmptyState() : _buildImageGrid(),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionScreen() {
    return Scaffold(
      appBar: AppBar(title: Text('DSLR Image Watcher')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.folder_off, size: 80, color: Colors.grey),
            SizedBox(height: 24),
            Text(
              Platform.isIOS ? 'Photo Library Access Required' : 'Storage Permission Required',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 12),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                Platform.isIOS
                    ? 'This app needs access to your photo library to detect images imported from DSLR camera apps'
                    : 'This app needs storage permission to monitor DSLR camera folders',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600]),
              ),
            ),
            if (_statusMessage.isNotEmpty) ...[
              SizedBox(height: 16),
              Text(
                _statusMessage,
                style: TextStyle(color: Colors.orange[700], fontWeight: FontWeight.w500),
              ),
            ],
            SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: () {
                if (Platform.isIOS && _statusMessage.isNotEmpty) {
                  openAppSettings();
                } else {
                  _checkAndRequestPermissions();
                }
              },
              icon: Icon(Icons.settings),
              label: Text(Platform.isIOS && _statusMessage.isNotEmpty ? 'Open Settings' : 'Grant Permission'),
              style: ElevatedButton.styleFrom(
                padding: EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBanner() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      color: _isServiceRunning ? Colors.green[50] : Colors.grey[200],
      child: Row(
        children: [
          Icon(
            _isServiceRunning ? Icons.check_circle : Icons.pause_circle,
            color: _isServiceRunning ? Colors.green : Colors.grey,
            size: 20,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              _statusMessage.isEmpty
                  ? (_isServiceRunning
                  ? (Platform.isIOS
                  ? 'Monitoring photo library for DSLR imports...'
                  : 'Monitoring DSLR folders for new images...')
                  : 'Service paused - tap play to resume')
                  : _statusMessage,
              style: TextStyle(
                color: _isServiceRunning ? Colors.green[900] : Colors.grey[700],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageGrid() {
    return GridView.builder(
      padding: EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.75,
      ),
      itemCount: _images.length,
      itemBuilder: (context, index) => _buildImageCard(_images[index]),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.photo_camera, size: 80, color: Colors.grey[400]),
          SizedBox(height: 24),
          Text(
            'No DSLR images yet',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.grey[700]),
          ),
          SizedBox(height: 12),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 60),
            child: Text(
              Platform.isIOS
                  ? 'Import photos from Canon, Nikon, Sony or other DSLR camera apps to your photo library'
                  : 'Import photos from Canon, Nikon, Sony or other DSLR camera apps',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey[600], height: 1.5),
            ),
          ),
          SizedBox(height: 32),
          Container(
            padding: EdgeInsets.all(16),
            margin: EdgeInsets.symmetric(horizontal: 40),
            decoration: BoxDecoration(
              color: Colors.blue[50],
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  'Supported Apps:',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue[900]),
                ),
                SizedBox(height: 8),
                Text(
                  'Canon Camera Connect\nNikon SnapBridge\nSony Imaging Edge\nFujifilm Camera Remote\nand more...',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.blue[700]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageCard(DSLRImage image) {
    return Card(
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _showImageDetail(image),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Image.file(
                File(image.processedPath),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    color: Colors.grey[300],
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.broken_image, color: Colors.grey, size: 32),
                        SizedBox(height: 4),
                        Text('Error', style: TextStyle(fontSize: 10, color: Colors.grey)),
                      ],
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: EdgeInsets.all(8),
              color: Colors.black87,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    image.sourceApp,
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatTime(image.timestamp),
                        style: TextStyle(color: Colors.white70, fontSize: 9),
                      ),
                      Text(
                        image.getFormattedFileSize(),
                        style: TextStyle(color: Colors.blue[300], fontSize: 9, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showImageDetail(DSLRImage image) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: Text(image.fileName),
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
          ),
          body: Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4.0,
                  child: Center(
                    child: Image.file(
                      File(image.originalPath),
                      errorBuilder: (context, error, stackTrace) {
                        return Image.file(File(image.processedPath));
                      },
                    ),
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(20),
                color: Colors.grey[900],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildInfoRow(Icons.camera_alt, 'Source', image.sourceApp),
                    SizedBox(height: 12),
                    _buildInfoRow(Icons.access_time, 'Imported', _formatDateTime(image.timestamp)),
                    SizedBox(height: 12),
                    _buildInfoRow(Icons.insert_drive_file, 'File', image.fileName),
                    SizedBox(height: 12),
                    _buildInfoRow(Icons.storage, 'Size', image.getFormattedFileSize()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.white70),
        SizedBox(width: 12),
        Text('$label: ', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
        Expanded(
          child: Text(value, style: TextStyle(color: Colors.white), overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  void _showInfoDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.info, color: Colors.blue),
            SizedBox(width: 12),
            Text('About'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Platform.isIOS
                  ? 'This app automatically detects DSLR photos in your photo library based on file size, resolution, and camera metadata.'
                  : 'This app automatically detects and displays photos imported from DSLR cameras.',
              style: TextStyle(height: 1.5),
            ),
            SizedBox(height: 16),
            Text('Supported cameras:', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('• Canon (Camera Connect)\n• Nikon (SnapBridge)\n• Sony (Imaging Edge)\n• Fujifilm\n• Olympus\n• Panasonic\n• And more...'),
            if (Platform.isIOS) ...[
              SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Images are detected based on high resolution (>12MP) and file size (>3MB).',
                  style: TextStyle(fontSize: 12, color: Colors.blue[900]),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inSeconds < 10) return 'Just now';
    if (diff.inMinutes < 1) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.day}/${time.month}/${time.year}';
  }

  String _formatDateTime(DateTime time) {
    return '${time.day}/${time.month}/${time.year} at ${time.hour}:${time.minute.toString().padLeft(2, '0')}';
  }
}

class DSLRImageWatcher {
  static const platform = MethodChannel('com.example.rpt/image_service');
  static const EventChannel _eventChannel = EventChannel('com.example.rpt/image_events');

  final Function(DSLRImage) onNewImage;
  StreamSubscription? _subscription;

  DSLRImageWatcher({required this.onNewImage});

  Future<void> setupListener() async {
    _subscription = _eventChannel.receiveBroadcastStream().listen((dynamic event) {
      if (event is Map) {
        final image = DSLRImage.fromMap(Map<String, dynamic>.from(event));
        onNewImage(image);
      }
    });
  }

  Future<void> startWatching() async {
    try {
      await platform.invokeMethod('startService');
      await setupListener();
      await Future.delayed(Duration(milliseconds: 200));

      final List<dynamic>? pending = await platform.invokeMethod('getPendingImages');
      if (pending != null) {
        for (var map in pending) {
          final image = DSLRImage.fromMap(Map<String, dynamic>.from(map));
          onNewImage(image);
        }
      }

      print('DSLR Image Watcher started successfully');
    } catch (e) {
      print('Error starting DSLR Image Watcher: $e');
    }
  }

  Future<void> stopWatching() async {
    try {
      await platform.invokeMethod('stopService');
      await _subscription?.cancel();
      _subscription = null;
    } catch (e) {
      print('Error stopping service: $e');
    }
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}

class DSLRImage {
  final String originalPath;
  final String processedPath;
  final String fileName;
  final DateTime timestamp;
  final String sourceApp;
  late final int fileSize;

  DSLRImage({
    required this.originalPath,
    required this.processedPath,
    required this.fileName,
    required this.timestamp,
    required this.sourceApp,
  }) {
    try {
      final file = File(originalPath);
      fileSize = file.existsSync() ? file.lengthSync() : 0;
    } catch (e) {
      fileSize = 0;
    }
  }

  factory DSLRImage.fromMap(Map<String, dynamic> map) {
    return DSLRImage(
      originalPath: map['originalPath'] ?? '',
      processedPath: map['processedPath'] ?? '',
      fileName: map['fileName'] ?? '',
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] ?? 0),
      sourceApp: map['sourceApp'] ?? 'Unknown',
    );
  }

  String getFormattedFileSize() {
    if (fileSize == 0) return 'Unknown';

    const kb = 1024;
    const mb = kb * 1024;
    const gb = mb * 1024;

    if (fileSize >= gb) {
      return '${(fileSize / gb).toStringAsFixed(2)} GB';
    } else if (fileSize >= mb) {
      return '${(fileSize / mb).toStringAsFixed(2)} MB';
    } else if (fileSize >= kb) {
      return '${(fileSize / kb).toStringAsFixed(2)} KB';
    } else {
      return '$fileSize B';
    }
  }
}