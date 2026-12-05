import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

class StudyAiSettings {
  const StudyAiSettings({
    this.contextTokens = 2048,
    this.maxOutputTokens = 192,
    this.temperature = 0.7,
    this.topP = 0.8,
    this.gpuLayers = 99,
  });

  final int contextTokens;
  final int maxOutputTokens;
  final double temperature;
  final double topP;
  final int gpuLayers;

  StudyAiSettings copyWith({
    int? contextTokens,
    int? maxOutputTokens,
    double? temperature,
    double? topP,
    int? gpuLayers,
  }) => StudyAiSettings(
    contextTokens: contextTokens ?? this.contextTokens,
    maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
    gpuLayers: gpuLayers ?? this.gpuLayers,
  );

  Map<String, Object> toJson() => {
    'contextTokens': contextTokens,
    'maxOutputTokens': maxOutputTokens,
    'temperature': temperature,
    'topP': topP,
    'gpuLayers': gpuLayers,
  };

  factory StudyAiSettings.fromJson(Map<String, dynamic> json) =>
      StudyAiSettings(
        contextTokens: json['contextTokens'] as int? ?? 2048,
        maxOutputTokens: json['maxOutputTokens'] as int? ?? 192,
        temperature: (json['temperature'] as num?)?.toDouble() ?? 0.7,
        topP: (json['topP'] as num?)?.toDouble() ?? 0.8,
        gpuLayers: json['gpuLayers'] as int? ?? 99,
      );
}

class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.isUser,
    this.imagePath,
    this.ocrText,
    this.modelName,
    this.modelQuant,
    this.contextSize,
    this.promptTokens,
    this.completionTokens,
    this.generationTimeMs,
    this.timeToFirstTokenMs,
    this.tokensPerSecond,
    this.thinkingMode = false,
    this.usedPhotoOcr = false,
  });

  final String text;
  final bool isUser;
  final String? imagePath;
  final String? ocrText;
  final String? modelName;
  final String? modelQuant;
  final int? contextSize;
  final int? promptTokens;
  final int? completionTokens;
  final int? generationTimeMs;
  final int? timeToFirstTokenMs;
  final double? tokensPerSecond;
  final bool thinkingMode;
  final bool usedPhotoOcr;

  ChatMessage copyWith({
    String? text,
    String? modelName,
    String? modelQuant,
    int? contextSize,
    int? promptTokens,
    int? completionTokens,
    int? generationTimeMs,
    int? timeToFirstTokenMs,
    double? tokensPerSecond,
    bool? thinkingMode,
    bool? usedPhotoOcr,
  }) => ChatMessage(
    text: text ?? this.text,
    isUser: isUser,
    imagePath: imagePath,
    ocrText: ocrText,
    modelName: modelName ?? this.modelName,
    modelQuant: modelQuant ?? this.modelQuant,
    contextSize: contextSize ?? this.contextSize,
    promptTokens: promptTokens ?? this.promptTokens,
    completionTokens: completionTokens ?? this.completionTokens,
    generationTimeMs: generationTimeMs ?? this.generationTimeMs,
    timeToFirstTokenMs: timeToFirstTokenMs ?? this.timeToFirstTokenMs,
    tokensPerSecond: tokensPerSecond ?? this.tokensPerSecond,
    thinkingMode: thinkingMode ?? this.thinkingMode,
    usedPhotoOcr: usedPhotoOcr ?? this.usedPhotoOcr,
  );

  Map<String, Object?> toJson() => {
    'text': text,
    'isUser': isUser,
    if (imagePath != null) 'imagePath': imagePath,
    if (ocrText != null) 'ocrText': ocrText,
    if (modelName != null) 'modelName': modelName,
    if (modelQuant != null) 'modelQuant': modelQuant,
    if (contextSize != null) 'contextSize': contextSize,
    if (promptTokens != null) 'promptTokens': promptTokens,
    if (completionTokens != null) 'completionTokens': completionTokens,
    if (generationTimeMs != null) 'generationTimeMs': generationTimeMs,
    if (timeToFirstTokenMs != null) 'timeToFirstTokenMs': timeToFirstTokenMs,
    if (tokensPerSecond != null) 'tokensPerSecond': tokensPerSecond,
    'thinkingMode': thinkingMode,
    'usedPhotoOcr': usedPhotoOcr,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    text: json['text'] as String? ?? '',
    isUser: json['isUser'] as bool? ?? false,
    imagePath: json['imagePath'] as String?,
    ocrText: json['ocrText'] as String?,
    modelName: json['modelName'] as String?,
    modelQuant: json['modelQuant'] as String?,
    contextSize: json['contextSize'] as int?,
    promptTokens: json['promptTokens'] as int?,
    completionTokens: json['completionTokens'] as int?,
    generationTimeMs: json['generationTimeMs'] as int?,
    timeToFirstTokenMs: json['timeToFirstTokenMs'] as int?,
    tokensPerSecond: (json['tokensPerSecond'] as num?)?.toDouble(),
    thinkingMode: json['thinkingMode'] as bool? ?? false,
    usedPhotoOcr: json['usedPhotoOcr'] as bool? ?? false,
  );
}

class StudyChat {
  const StudyChat({
    required this.id,
    required this.title,
    required this.updatedAt,
    required this.messages,
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final List<ChatMessage> messages;

  String get preview {
    for (final message in messages.reversed) {
      if (message.text.trim().isNotEmpty) return message.text.trim();
      if (message.imagePath != null) return 'Фото';
    }
    return 'Новый чат';
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'updatedAt': updatedAt.toIso8601String(),
    'messages': messages.map((message) => message.toJson()).toList(),
  };

  factory StudyChat.fromJson(Map<String, dynamic> json) => StudyChat(
    id: json['id'] as String,
    title: json['title'] as String? ?? 'Чат',
    updatedAt:
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    messages: (json['messages'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ChatMessage.fromJson)
        .toList(),
  );
}

class ChatStorageService {
  ChatStorageService._();
  static final instance = ChatStorageService._();
  static final Random _random = Random.secure();

  Future<Directory> get _supportDirectory => getApplicationSupportDirectory();

  Future<File> get _historyFile async {
    final support = await _supportDirectory;
    return File('${support.path}${Platform.pathSeparator}chats.json.gz');
  }

  Future<File> get _settingsFile async {
    final support = await _supportDirectory;
    return File('${support.path}${Platform.pathSeparator}ai_settings.json');
  }

  Future<StudyAiSettings> loadAiSettings() async {
    final file = await _settingsFile;
    if (!await file.exists()) return const StudyAiSettings();
    try {
      return StudyAiSettings.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return const StudyAiSettings();
    }
  }

  Future<void> saveAiSettings(StudyAiSettings settings) async {
    final file = await _settingsFile;
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(settings.toJson()), flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  Future<Directory> get _imagesDirectory async {
    final support = await _supportDirectory;
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}chat_images',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(0x7fffffff)}';

  Future<List<StudyChat>> loadChats() async {
    final file = await _historyFile;
    if (!await file.exists()) return [];
    final bytes = await file.readAsBytes();
    final decoded =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as List<dynamic>;
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(StudyChat.fromJson)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<void> saveChat(StudyChat chat) async {
    final chats = await loadChats();
    final index = chats.indexWhere((item) => item.id == chat.id);
    if (index < 0) {
      chats.add(chat);
    } else {
      chats[index] = chat;
    }
    chats.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final file = await _historyFile;
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(
      gzip.encode(
        utf8.encode(jsonEncode(chats.map((item) => item.toJson()).toList())),
      ),
      flush: true,
    );
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  Future<void> deleteChat(StudyChat chat) async {
    final chats = await loadChats();
    chats.removeWhere((item) => item.id == chat.id);
    final file = await _historyFile;
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(
      gzip.encode(
        utf8.encode(jsonEncode(chats.map((item) => item.toJson()).toList())),
      ),
      flush: true,
    );
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
    for (final message in chat.messages) {
      await deleteImage(message.imagePath);
    }
  }

  Future<String> saveImage(String sourcePath) async {
    final directory = await _imagesDirectory;
    final fileName = '${newId()}.jpg';
    final destination = File(
      '${directory.path}${Platform.pathSeparator}$fileName',
    );
    await File(sourcePath).copy(destination.path);
    return destination.path;
  }

  Future<void> deleteImage(String? path) async {
    if (path == null) return;
    final directory = await _imagesDirectory;
    final file = File(path);
    if (file.parent.path == directory.path && await file.exists()) {
      await file.delete();
    }
  }
}
