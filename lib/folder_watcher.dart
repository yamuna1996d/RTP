// import 'dart:io';
//
// import 'package:flutter/services.dart';
// import 'package:flutter/material.dart';
//
// class DSLRImageWatcher {
//   static const platform = MethodChannel('com.example.rpt/image_service');
//   static const EventChannel _eventChannel = EventChannel(
//     'com.example.rpt/image_events',
//   );
//
//   // Callback for new images
//   final Function(DSLRImage) onNewImage;
//
//   DSLRImageWatcher({required this.onNewImage});
//
//
//   Future<void> startWatching() async {
//     try {
//       await platform.invokeMethod('startService');
//
//       // Explicitly fetch pending images
//       final pending = await platform.invokeMethod<List>('getPendingImages');
//       if (pending != null) {
//         for (var map in pending) {
//           final image = DSLRImage.fromMap(Map<String, dynamic>.from(map));
//           onNewImage(image);
//         }
//       }
//
//       // Listen for new images
//       _eventChannel.receiveBroadcastStream().listen((dynamic event) {
//         if (event is Map) {
//           final image = DSLRImage.fromMap(Map<String, dynamic>.from(event));
//           onNewImage(image);
//         }
//       });
//
//     } catch (e) {
//       print('Error starting DSLR Image Watcher: $e');
//     }
//   }
//
//
//
//   Future<void> _requestPendingImages() async {
//     try {
//       await platform.invokeMethod('getPendingImages');
//     } catch (e) {
//       print('Error requesting pending images: $e');
//     }
//   }
//
//   Future<void> stopWatching() async {
//     try {
//       await platform.invokeMethod('stopService');
//     } catch (e) {
//       print('Error stopping service: $e');
//     }
//   }
// }
//
// class DSLRImage {
//   final String originalPath;
//   final String processedPath;
//   final String fileName;
//   final DateTime timestamp;
//   final String sourceApp;
//
//   DSLRImage({
//     required this.originalPath,
//     required this.processedPath,
//     required this.fileName,
//     required this.timestamp,
//     required this.sourceApp,
//   });
//
//   factory DSLRImage.fromMap(Map<String, dynamic> map) {
//     return DSLRImage(
//       originalPath: map['originalPath'] ?? '',
//       processedPath: map['processedPath'] ?? '',
//       fileName: map['fileName'] ?? '',
//       timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] ?? 0),
//       sourceApp: map['sourceApp'] ?? 'Unknown',
//     );
//   }
// }
//
// // Example Usage Widget
// class DSLRImageGallery extends StatefulWidget {
//   @override
//   _DSLRImageGalleryState createState() => _DSLRImageGalleryState();
// }
//
// class _DSLRImageGalleryState extends State<DSLRImageGallery> {
//   final List<DSLRImage> _images = [];
//   late DSLRImageWatcher _watcher;
//
//   @override
//   void initState() {
//     super.initState();
//     _watcher = DSLRImageWatcher(
//       onNewImage: (image) {
//         setState(() {
//           _images.insert(0, image);
//         });
//         _showNewImageSnackbar(image);
//       },
//     );
//     _watcher.startWatching();
//   }
//
//   void _showNewImageSnackbar(DSLRImage image) {
//     ScaffoldMessenger.of(context).showSnackBar(
//       SnackBar(
//         content: Text('New image from ${image.sourceApp}: ${image.fileName}'),
//         duration: Duration(seconds: 3),
//         action: SnackBarAction(
//           label: 'View',
//           onPressed: () {
//             // Navigate to image detail
//           },
//         ),
//       ),
//     );
//   }
//
//   @override
//   void dispose() {
//     _watcher.stopWatching();
//     super.dispose();
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       appBar: AppBar(title: Text('DSLR Images (${_images.length})')),
//       body: _images.isEmpty
//           ? Center(
//               child: Column(
//                 mainAxisAlignment: MainAxisAlignment.center,
//                 children: [
//                   Icon(Icons.camera_alt, size: 64, color: Colors.grey),
//                   SizedBox(height: 16),
//                   Text(
//                     'No DSLR images yet',
//                     style: TextStyle(fontSize: 18, color: Colors.grey),
//                   ),
//                   SizedBox(height: 8),
//                   Text(
//                     'Import photos from your camera app',
//                     style: TextStyle(fontSize: 14, color: Colors.grey),
//                   ),
//                 ],
//               ),
//             )
//           : GridView.builder(
//               padding: EdgeInsets.all(8),
//               gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
//                 crossAxisCount: 3,
//                 crossAxisSpacing: 8,
//                 mainAxisSpacing: 8,
//               ),
//               itemCount: _images.length,
//               itemBuilder: (context, index) {
//                 final image = _images[index];
//                 return _buildImageCard(image);
//               },
//             ),
//     );
//   }
//
//   Widget _buildImageCard(DSLRImage image) {
//     return Card(
//       clipBehavior: Clip.antiAlias,
//       child: InkWell(
//         onTap: () {
//           // Open full image
//           _showImageDetail(image);
//         },
//         child: Stack(
//           fit: StackFit.expand,
//           children: [
//             Image.file(
//               File(image.processedPath),
//               fit: BoxFit.cover,
//               errorBuilder: (context, error, stackTrace) {
//                 return Container(
//                   color: Colors.grey[300],
//                   child: Icon(Icons.broken_image, color: Colors.grey),
//                 );
//               },
//             ),
//             Positioned(
//               bottom: 0,
//               left: 0,
//               right: 0,
//               child: Container(
//                 padding: EdgeInsets.all(4),
//                 decoration: BoxDecoration(
//                   gradient: LinearGradient(
//                     begin: Alignment.bottomCenter,
//                     end: Alignment.topCenter,
//                     colors: [Colors.black87, Colors.transparent],
//                   ),
//                 ),
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   mainAxisSize: MainAxisSize.min,
//                   children: [
//                     Text(
//                       image.sourceApp,
//                       style: TextStyle(
//                         color: Colors.white,
//                         fontSize: 10,
//                         fontWeight: FontWeight.bold,
//                       ),
//                       maxLines: 1,
//                       overflow: TextOverflow.ellipsis,
//                     ),
//                     Text(
//                       _formatTime(image.timestamp),
//                       style: TextStyle(color: Colors.white70, fontSize: 9),
//                     ),
//                   ],
//                 ),
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
//
//   void _showImageDetail(DSLRImage image) {
//     Navigator.push(
//       context,
//       MaterialPageRoute(
//         builder: (context) => Scaffold(
//           appBar: AppBar(title: Text(image.fileName)),
//           body: Column(
//             children: [
//               Expanded(
//                 child: InteractiveViewer(
//                   child: Image.file(
//                     File(image.originalPath),
//                     fit: BoxFit.contain,
//                   ),
//                 ),
//               ),
//               Container(
//                 padding: EdgeInsets.all(16),
//                 color: Colors.grey[200],
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   children: [
//                     Text('Source: ${image.sourceApp}'),
//                     Text('Imported: ${_formatDateTime(image.timestamp)}'),
//                     Text('File: ${image.fileName}'),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//         ),
//       ),
//     );
//   }
//
//   String _formatTime(DateTime time) {
//     final now = DateTime.now();
//     final diff = now.difference(time);
//
//     if (diff.inMinutes < 1) return 'Just now';
//     if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
//     if (diff.inHours < 24) return '${diff.inHours}h ago';
//     return '${diff.inDays}d ago';
//   }
//
//   String _formatDateTime(DateTime time) {
//     return '${time.day}/${time.month}/${time.year} ${time.hour}:${time.minute.toString().padLeft(2, '0')}';
//   }
// }
