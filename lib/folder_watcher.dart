import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

class FolderWatcher {
  static const _channel = MethodChannel('folder_watcher');
  static const _eventChannel = EventChannel('folder_watcher_events');

  static Stream<CompressedImage>? _imageStream;

  static Future<bool> startWatching(String path) async {
    try {
      final res = await _channel.invokeMethod('startWatching', {'folderPath': path, 'quality': 85});
      return res == true;
    } catch (e) {
      print('Start watching error: $e');
      return false;
    }
  }

  static Future<bool> stopWatching() async {
    try {
      final res = await _channel.invokeMethod('stopWatching');
      return res == true;
    } catch (e) {
      print('Stop watching error: $e');
      return false;
    }
  }

  static Future<bool> isWatching() async {
    try {
      final res = await _channel.invokeMethod('isWatching');
      return res == true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> requestPermissions() async {
    try {
      final res = await _channel.invokeMethod('requestPermissions');
      return res == true;
    } catch (e) {
      print('Permissions error: $e');
      return false;
    }
  }


  static Future<String?> getTempDirectory() async {
    try {
      final path = await _channel.invokeMethod<String>('getTempDirectory');
      return path;
    } catch (e) {
      print('Get temp directory error: $e');
      return null;
    }
  }

  static Future<List<CompressedImage>> getCompressedImages() async {
    try {
      final res = await _channel.invokeMethod('getCompressedImages');
      if (res is List) {
        return res.map((e) => CompressedImage.fromMap(Map<String, dynamic>.from(e))).toList();
      }
    } catch (e) {
      print('Get images error: $e');
    }
    return [];
  }

  static Stream<CompressedImage> get onNewImage {
    _imageStream ??= _eventChannel.receiveBroadcastStream().map((event) {
      return CompressedImage.fromMap(Map<String, dynamic>.from(event));
    });
    return _imageStream!;
  }
}

class CompressedImage {
  final String originalPath;
  final String compressedPath;
  final int originalSize;
  final int compressedSize;
  final DateTime timestamp;

  CompressedImage({
    required this.originalPath,
    required this.compressedPath,
    required this.originalSize,
    required this.compressedSize,
    required this.timestamp,
  });

  factory CompressedImage.fromMap(Map<String, dynamic> map) {
    return CompressedImage(
      originalPath: map['originalPath'],
      compressedPath: map['compressedPath'],
      originalSize: map['originalSize'],
      compressedSize: map['compressedSize'],
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp']),
    );
  }

  int get savedBytes => originalSize - compressedSize;
  String get fileName => compressedPath.split('/').last;
  File get file => File(compressedPath);
}
