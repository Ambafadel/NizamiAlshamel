package com.ammarbafdel.nizamalshamel

import com.ammarbafdel.nizamalshamel.auth.BiometricGate
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BiometricGate.register(flutterEngine, this)
    }
}
