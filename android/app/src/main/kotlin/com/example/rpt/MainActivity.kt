package com.example.rpt

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register the FolderWatcherPlugin manually
        flutterEngine.plugins.add(FolderWatcherPlugin())
    }
}