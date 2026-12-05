import 'dart:io';

import 'package:flutter/services.dart';

class PhotoTextRecognition {
  PhotoTextRecognition._();

  static const MethodChannel _channel = MethodChannel('studyflow/vision');

  static Future<String> recognize(String imagePath) async {
    if (!Platform.isIOS) {
      throw UnsupportedError('Распознавание фото пока доступно на iPhone.');
    }
    return await _channel.invokeMethod<String>('recognizeText', {
          'path': imagePath,
        }) ??
        '';
  }
}
