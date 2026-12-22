import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The alarm and notification implementation lives in Android. Other targets
/// deliberately become a no-op instead of pretending that an alarm was armed.
class CourseReminderBridge {
  const CourseReminderBridge._();

  static const _channel = MethodChannel('newclass/reminders');
  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<bool> requestPermission() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on Object {
      return false;
    }
  }

  static Future<bool> sync(Map<String, Object?> payload) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('sync', {
            'payload': jsonEncode(payload),
          }) ??
          false;
    } on Object {
      return false;
    }
  }
}
