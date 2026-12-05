import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:llamadart/llamadart.dart';
import 'package:markdown_latex/markdown_latex.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_storage.dart';
import 'photo_text_recognition.dart';

void main() {
  runApp(const StudyFlowApp());
}

/// StudyFlow prototype with an optional first-run download of a local GGUF model.
class StudyFlowApp extends StatelessWidget {
  const StudyFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StudyFlow',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.action,
          secondary: AppColors.action,
          surface: AppColors.panel,
        ),
        splashColor: Colors.white10,
        highlightColor: Colors.white10,
      ),
      home: const HomeScreen(),
    );
  }
}

class AppColors {
  // The visual direction is graphite/monochrome, matching the reference.
  static const background = Color(0xFF202020);
  static const panel = Color(0xFF2B2B2B);
  static const panelDark = Color(0xFF171717);
  static const panelLight = Color(0xFF353535);
  static const border = Color(0xFF494949);
  static const text = Color(0xFFF2F2F2);
  static const muted = Color(0xFF9A9A9A);
  static const action = Color(0xFF3157B7);
  static const thinking = Color(0xFF25256F);
}

final _studyMarkdownTheme = MarkdownLatexTheme(
  brightness: Brightness.dark,
  background: Colors.transparent,
  surface: AppColors.panel,
  onSurface: AppColors.text,
  primary: AppColors.action,
  codeBackground: AppColors.panelDark,
  codeForeground: AppColors.text,
  inlineCodeColor: AppColors.panelLight,
  blockquoteBorder: AppColors.action,
  blockquoteBackground: AppColors.panelDark,
  tableBorder: AppColors.border,
  tableHeaderBackground: AppColors.panelLight,
  tableAltRowBackground: AppColors.panelDark,
  divider: AppColors.border,
  mathBackground: AppColors.panelDark,
  mathBorder: AppColors.border,
  highlightTheme: MarkdownLatexTheme.dark().highlightTheme,
);

/// The model catalogue is deliberately small for the first iPhone SE 3 test.
/// Files are downloaded into the app's private Application Support directory.
class StudyModel {
  const StudyModel({
    required this.id,
    required this.name,
    required this.parameters,
    required this.quant,
    required this.sizeLabel,
    required this.expectedBytes,
    required this.fileName,
    required this.downloadUrl,
    this.contextSize = 2048,
  });

  final String id;
  final String name;
  final String parameters;
  final String quant;
  final String sizeLabel;
  final int expectedBytes;
  final String fileName;
  final String downloadUrl;
  final int contextSize;

  static StudyModel? byId(String? id) {
    if (id == null) return null;
    for (final model in all) {
      if (model.id == id) return model;
    }
    return null;
  }

  static const all = <StudyModel>[
    StudyModel(
      id: 'qwen3-0.6b-q4km',
      name: 'Qwen3 0.6B',
      parameters: '600 млн параметров',
      quant: 'Q4_K_M',
      sizeLabel: '484 МБ',
      expectedBytes: 484000000,
      fileName: 'Qwen_Qwen3-0.6B-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/Qwen_Qwen3-0.6B-GGUF/resolve/main/Qwen_Qwen3-0.6B-Q4_K_M.gguf',
    ),
    StudyModel(
      id: 'qwen25-1.5b-q4km',
      name: 'Qwen2.5 1.5B Instruct',
      parameters: '1,5 млрд параметров',
      quant: 'Q4_K_M',
      sizeLabel: '986 МБ',
      expectedBytes: 986000000,
      fileName: 'Qwen2.5-1.5B-Instruct-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/Qwen2.5-1.5B-Instruct-Q4_K_M.gguf',
    ),
    StudyModel(
      id: 'qwen3-1.7b-q4km',
      name: 'Qwen3 1.7B',
      parameters: '1,7 млрд параметров',
      quant: 'Q4_K_M',
      sizeLabel: '1,28 ГБ',
      expectedBytes: 1280000000,
      fileName: 'Qwen_Qwen3-1.7B-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/Qwen_Qwen3-1.7B-GGUF/resolve/main/Qwen_Qwen3-1.7B-Q4_K_M.gguf',
    ),
  ];
}

class ModelLibraryService {
  ModelLibraryService._();
  static final instance = ModelLibraryService._();

  HttpClient? _activeClient;
  bool _cancelRequested = false;

  Future<Directory> get _modelsDirectory async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}models',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> fileFor(StudyModel model) async {
    final directory = await _modelsDirectory;
    return File('${directory.path}${Platform.pathSeparator}${model.fileName}');
  }

  Future<bool> isDownloaded(StudyModel model) async =>
      (await fileFor(model)).exists();

  Future<List<StudyModel>> downloadedModels() async {
    final result = <StudyModel>[];
    for (final model in StudyModel.all) {
      if (await isDownloaded(model)) result.add(model);
    }
    return result;
  }

  Future<String?> selectedModelId() async {
    final support = await getApplicationSupportDirectory();
    final file = File(
      '${support.path}${Platform.pathSeparator}active_model.txt',
    );
    if (!await file.exists()) return null;
    final value = (await file.readAsString()).trim();
    return value.isEmpty ? null : value;
  }

  Future<void> selectModel(String modelId) async {
    final model = StudyModel.byId(modelId);
    if (model == null || !await isDownloaded(model)) {
      throw StateError('Сначала скачай эту модель.');
    }
    final support = await getApplicationSupportDirectory();
    final file = File(
      '${support.path}${Platform.pathSeparator}active_model.txt',
    );
    await file.writeAsString(modelId, flush: true);
  }

  Future<void> download(
    StudyModel model, {
    required ValueChanged<double> onProgress,
  }) async {
    if (_activeClient != null)
      throw StateError('Другая загрузка уже выполняется.');

    final target = await fileFor(model);
    if (await target.exists()) return;
    final partial = File('${target.path}.part');
    if (await partial.exists()) await partial.delete();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    _activeClient = client;
    _cancelRequested = false;

    try {
      final request = await client.getUrl(Uri.parse(model.downloadUrl));
      request.followRedirects = true;
      request.headers.set(HttpHeaders.userAgentHeader, 'StudyFlow/0.1');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Сервер вернул HTTP ${response.statusCode}.',
          uri: Uri.parse(model.downloadUrl),
        );
      }

      final knownContentLength = response.contentLength;
      final total = knownContentLength > 0
          ? knownContentLength
          : model.expectedBytes;
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final chunk in response) {
          if (_cancelRequested) throw const _DownloadCancelled();
          sink.add(chunk);
          received += chunk.length;
          onProgress((received / total).clamp(0.0, 1.0));
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (_cancelRequested) throw const _DownloadCancelled();
      // Validate only against the server's actual Content-Length. Catalogue sizes
      // are rounded and must never reject a valid completed download.
      if (knownContentLength > 0 && received < knownContentLength * 0.98) {
        throw HttpException(
          'Загрузка завершилась раньше времени: ${(received / (1024 * 1024)).toStringAsFixed(1)} МБ из ${(knownContentLength / (1024 * 1024)).toStringAsFixed(1)} МБ.',
        );
      }
      if (await target.exists()) await target.delete();
      await partial.rename(target.path);
      onProgress(1);
    } catch (error) {
      if (await partial.exists()) await partial.delete();
      if (_cancelRequested) throw const _DownloadCancelled();
      rethrow;
    } finally {
      client.close(force: true);
      _activeClient = null;
      _cancelRequested = false;
    }
  }

  Future<void> cancelDownload() async {
    _cancelRequested = true;
    _activeClient?.close(force: true);
  }

  Future<void> deleteModel(StudyModel model) async {
    final file = await fileFor(model);
    if (await file.exists()) await file.delete();
    final selected = await selectedModelId();
    if (selected == model.id) {
      final support = await getApplicationSupportDirectory();
      final activeFile = File(
        '${support.path}${Platform.pathSeparator}active_model.txt',
      );
      if (await activeFile.exists()) await activeFile.delete();
    }
  }
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
  @override
  String toString() => 'Загрузка отменена.';
}

/// Loads exactly one GGUF model into memory at a time.
/// The engine is released when the user leaves a chat to keep RAM available.
class LocalAiService {
  LocalAiService._();
  static final instance = LocalAiService._();

  LlamaEngine? _engine;
  String? _loadedModelId;
  int? _loadedContextSize;
  int? _loadedGpuLayers;
  Future<void>? _loadInProgress;

  bool get isLoaded => _engine?.isReady ?? false;

  Future<void> loadModel(StudyModel model, StudyAiSettings settings) async {
    final pending = _loadInProgress;
    if (pending != null) await pending;
    if (_engine != null &&
        _loadedModelId == model.id &&
        _loadedContextSize == settings.contextTokens &&
        _loadedGpuLayers == settings.gpuLayers &&
        _engine!.isReady)
      return;
    if (_engine != null) await unload();

    final operation = _load(model, settings);
    _loadInProgress = operation;
    try {
      await operation;
    } finally {
      if (identical(_loadInProgress, operation)) _loadInProgress = null;
    }
  }

  Future<void> _load(StudyModel model, StudyAiSettings settings) async {
    final file = await ModelLibraryService.instance.fileFor(model);
    if (!await file.exists())
      throw StateError(
        'Файл модели не найден. Открой настройки и скачай модель.',
      );

    final engine = await LlamaEngine.load(
      LlamaModel(ModelSource.path(file.path)),
      params: ModelParams(
        contextSize: settings.contextTokens,
        gpuLayers: settings.gpuLayers,
      ),
    );
    _engine = engine;
    _loadedModelId = model.id;
    _loadedContextSize = settings.contextTokens;
    _loadedGpuLayers = settings.gpuLayers;
  }

  Stream<String> generate({
    required List<ChatMessage> history,
    required StudyModel model,
    required StudyAiSettings settings,
    required bool thinking,
    required ValueChanged<LlamaGenerationUsage> onUsage,
  }) async* {
    await loadModel(model, settings);
    final engine = _engine;
    if (engine == null) throw StateError('Модель не загружена.');

    final messages = <LlamaChatMessage>[
      const LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text:
            'Ты — StudyFlow, лаконичный учебный помощник. Отвечай по-русски. '
            'Не начинай с приветствий и вводных фраз. Сразу переходи к решению. '
            'Показывай только необходимые шаги и чёткий итог. Не выдумывай данные; '
            'если условие неполное или непонятное, коротко уточни это. '
            r'Формулы записывай в LaTeX: inline оборачивай в $...$, '
            r'отдельные формулы — в $$...$$. Не оставляй команды LaTeX голыми.',
      ),
      ...history.map((message) {
        final promptText = message.ocrText == null
            ? message.text
            : '${message.text.isEmpty ? 'Прочитай и помоги разобраться с текстом на фото.' : message.text}\n\n'
                  'Распознанный текст на фото:\n${message.ocrText}';
        return LlamaChatMessage.fromText(
          role: message.isUser ? LlamaChatRole.user : LlamaChatRole.assistant,
          text: promptText,
        );
      }),
    ];

    await for (final chunk in engine.create(
      messages,
      params: GenerationParams(
        maxTokens: settings.maxOutputTokens,
        temp: settings.temperature,
        topP: settings.topP,
      ),
      enableThinking: thinking,
    )) {
      final usage = chunk.usage;
      if (usage != null) onUsage(usage);
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

  Future<void> unload() async {
    final pending = _loadInProgress;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // A failed load leaves no usable engine to dispose.
      }
    }
    final engine = _engine;
    _engine = null;
    _loadedModelId = null;
    _loadedContextSize = null;
    _loadedGpuLayers = null;
    if (engine != null && !engine.isDisposed) await engine.dispose();
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<StudyChat> _chats = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshChats();
  }

  Future<void> _refreshChats() async {
    try {
      final chats = await ChatStorageService.instance.loadChats();
      if (!mounted) return;
      setState(() {
        _chats = chats;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось загрузить историю: $error')),
      );
    }
  }

  Future<void> _openNewChat() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const ChatScreen()));
    await _refreshChats();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  Future<void> _openExistingChat(StudyChat chat) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: chat.id)),
    );
    await _refreshChats();
  }

  Future<void> _deleteChat(StudyChat chat) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.panel,
        title: const Text(
          'Удалить чат?',
          style: TextStyle(color: AppColors.text),
        ),
        content: Text(
          '«${chat.title}» и прикреплённые фото будут удалены с устройства.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ChatStorageService.instance.deleteChat(chat);
    await _refreshChats();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(17, 18, 17, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(child: _AnimatedBrand()),
                      _SquareIconButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Новый чат',
                        onTap: _openNewChat,
                        size: 44,
                      ),
                    ],
                  ),
                  const SizedBox(height: 27),
                  const Text(
                    'Чаты:',
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 25,
                      height: 1.1,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _loading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.muted,
                            ),
                          )
                        : _chats.isEmpty
                        ? const Center(
                            child: Text(
                              'Здесь появятся твои чаты',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 14,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: _chats.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 9),
                            itemBuilder: (context, index) {
                              final chat = _chats[index];
                              return _ChatTile(
                                chat: chat,
                                onTap: () => _openExistingChat(chat),
                                onDelete: () => _deleteChat(chat),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 12),
                  _FlatButton(
                    onTap: _openSettings,
                    height: 58,
                    child: const Row(
                      children: [
                        Icon(
                          Icons.settings_outlined,
                          color: AppColors.muted,
                          size: 21,
                        ),
                        SizedBox(width: 11),
                        Text(
                          'Настроить StudyFlow',
                          style: TextStyle(color: AppColors.text, fontSize: 17),
                        ),
                        Spacer(),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedBrand extends StatefulWidget {
  const _AnimatedBrand();

  @override
  State<_AnimatedBrand> createState() => _AnimatedBrandState();
}

class _AnimatedBrandState extends State<_AnimatedBrand>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..forward();
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(-0.035, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text(
              'StudyFlow',
              style: TextStyle(
                color: AppColors.text,
                fontSize: 34,
                height: 1,
                fontWeight: FontWeight.w400,
                letterSpacing: -1.5,
              ),
            ),
            const SizedBox(width: 5),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                'BETA',
                style: TextStyle(
                  color: AppColors.text.withValues(alpha: 0.78),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.chat,
    required this.onTap,
    required this.onDelete,
  });

  final StudyChat chat;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _FlatButton(
      onTap: onTap,
      height: 67,
      color: AppColors.panel,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  chat.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  chat.preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Удалить чат',
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: AppColors.muted,
              size: 19,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlatButton extends StatelessWidget {
  const _FlatButton({
    required this.onTap,
    required this.child,
    this.height,
    this.color = AppColors.panel,
    this.radius = 5,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    this.borderColor,
  });

  final VoidCallback onTap;
  final Widget child;
  final double? height;
  final Color color;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: borderColor == null
                ? null
                : Border.all(color: borderColor!),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.size = 44,
    this.color = AppColors.panelDark,
    this.iconColor = AppColors.text,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final double size;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: 23, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.chatId});

  final String? chatId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  static const _followUpHints = [
    'Уточнить идею…',
    'Дополнить контекст…',
    'Запланировать это…',
    'Попросить пример…',
    'Разобрать по шагам…',
    'Спросить иначе…',
  ];

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  final ImagePicker _imagePicker = ImagePicker();
  late final AnimationController _introController;
  late final String _chatId;
  bool _thinkingMode = false;
  bool _isGenerating = false;
  bool _loadingChat = false;
  String _generationStatus = 'Подготовка…';
  String _title = 'Новый чат';
  String _composerHint = 'Начать исследование…';
  String? _pendingImagePath;
  Timer? _hintTimer;
  int _hintIndex = 0;
  Offset? _pointerDownPosition;

  @override
  void initState() {
    super.initState();
    _chatId = widget.chatId ?? ChatStorageService.instance.newId();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    if (widget.chatId != null) _loadChat();
  }

  Future<void> _loadChat() async {
    setState(() => _loadingChat = true);
    try {
      final chats = await ChatStorageService.instance.loadChats();
      final matches = chats.where((item) => item.id == widget.chatId);
      final chat = matches.isEmpty ? null : matches.first;
      if (!mounted) return;
      if (chat != null) {
        setState(() {
          _messages
            ..clear()
            ..addAll(chat.messages);
          _title = chat.title;
          _composerHint = _messages.isEmpty
              ? 'Начать исследование…'
              : _followUpHints.first;
        });
        if (_messages.isNotEmpty) _introController.value = 1;
        _scrollToBottom();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось открыть чат: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingChat = false);
    }
  }

  void _startHintCycle() {
    if (_hintTimer != null) return;
    setState(() {
      _composerHint = _followUpHints[_hintIndex];
      _hintIndex = (_hintIndex + 1) % _followUpHints.length;
    });
    _hintTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() {
        _composerHint = _followUpHints[_hintIndex];
        _hintIndex = (_hintIndex + 1) % _followUpHints.length;
      });
    });
  }

  String _titleForMessages() {
    final userMessages = _messages.where((message) => message.isUser);
    final firstUserMessage = userMessages.isEmpty ? null : userMessages.first;
    if (firstUserMessage == null) return 'Новый чат';
    final source = firstUserMessage.text.trim().isNotEmpty
        ? firstUserMessage.text.trim()
        : (firstUserMessage.ocrText?.trim().isNotEmpty ?? false)
        ? firstUserMessage.ocrText!.trim()
        : 'Фото';
    final title = source.replaceAll(RegExp(r'\s+'), ' ');
    return title.length <= 38 ? title : '${title.substring(0, 37)}…';
  }

  Future<void> _persistChat() async {
    if (_messages.isEmpty) return;
    _title = _titleForMessages();
    try {
      await ChatStorageService.instance.saveChat(
        StudyChat(
          id: _chatId,
          title: _title,
          updatedAt: DateTime.now(),
          messages: List<ChatMessage>.unmodifiable(_messages),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить чат: $error')),
        );
      }
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    if (_pendingImagePath != null) {
      unawaited(ChatStorageService.instance.deleteImage(_pendingImagePath));
    }
    _inputController.dispose();
    _scrollController.dispose();
    _introController.dispose();
    unawaited(LocalAiService.instance.unload());
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _inputController.text.trim();
    final imagePath = _pendingImagePath;
    if ((text.isEmpty && imagePath == null) || _isGenerating || _loadingChat)
      return;

    final library = ModelLibraryService.instance;
    final selectedId = await library.selectedModelId();
    final model = StudyModel.byId(selectedId);
    if (!mounted) return;

    if (model == null || !await library.isDownloaded(model)) {
      if (!mounted) return;
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.panel,
          title: const Text(
            'Модель не выбрана',
            style: TextStyle(color: AppColors.text),
          ),
          content: const Text(
            'Открой менеджер моделей в настройках, скачай GGUF и выбери её для запросов. После этого модель будет работать офлайн.',
            style: TextStyle(color: AppColors.text, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Позже'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Открыть модели'),
            ),
          ],
        ),
      );
      if (openSettings == true && mounted) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
      }
      return;
    }

    String? ocrText;
    if (imagePath != null) {
      setState(() {
        _isGenerating = true;
        _generationStatus = 'Распознаю текст на фото…';
      });
      try {
        ocrText = await PhotoTextRecognition.recognize(imagePath);
      } catch (error) {
        if (!mounted) return;
        setState(() => _isGenerating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось прочитать фото: $error')),
        );
        return;
      }
      if (!mounted) return;
    }

    final userMessage = ChatMessage(
      text: text,
      isUser: true,
      imagePath: imagePath,
      ocrText: ocrText,
      usedPhotoOcr: imagePath != null,
    );
    final aiSettings = await ChatStorageService.instance.loadAiSettings();
    if (!mounted) return;
    setState(() {
      _messages.add(userMessage);
      _pendingImagePath = null;
      _isGenerating = true;
      _generationStatus = 'Загрузка модели в память…';
      _title = _titleForMessages();
    });
    _inputController.clear();
    _startHintCycle();
    _scrollToBottom();
    await _persistChat();

    if (imagePath != null && (ocrText == null || ocrText.trim().isEmpty)) {
      setState(() {
        _messages.add(
          const ChatMessage(
            text: 'Не удалось распознать текст на фото. Попробуй загрузить снимок чётче и без бликов.',
            isUser: false,
            usedPhotoOcr: true,
          ),
        );
        _isGenerating = false;
      });
      await _persistChat();
      _scrollToBottom();
      return;
    }

    final requestHistory = List<ChatMessage>.from(_messages);
    final keepFrom = requestHistory.length > 10
        ? requestHistory.length - 10
        : 0;
    final trimmedHistory = requestHistory.skip(keepFrom).toList();
    setState(() {
      _messages.add(
        ChatMessage(
          text: '',
          isUser: false,
          modelName: model.name,
          modelQuant: model.quant,
          contextSize: aiSettings.contextTokens,
          thinkingMode: _thinkingMode,
          usedPhotoOcr: userMessage.usedPhotoOcr,
        ),
      );
      _generationStatus = _thinkingMode ? 'Размышляю…' : 'Генерирую…';
    });

    final answer = StringBuffer();
    final stopwatch = Stopwatch()..start();
    LlamaGenerationUsage? usage;
    try {
      await for (final delta in LocalAiService.instance.generate(
        history: trimmedHistory,
        model: model,
        settings: aiSettings,
        thinking: _thinkingMode,
        onUsage: (value) => usage = value,
      )) {
        answer.write(delta);
        if (!mounted) return;
        setState(() {
          _generationStatus = _thinkingMode ? 'Размышляю…' : 'Генерирую…';
        });
        _scrollToBottom();
      }

      if (!mounted) return;
      final finalText = answer.toString().trim();
      stopwatch.stop();
      final duration = usage?.duration ?? stopwatch.elapsed;
      final outputTokens = usage?.completionTokens;
      setState(() {
        _messages[_messages.length - 1] = _messages.last.copyWith(
          text: finalText.isEmpty
              ? 'Модель не выдала текст. Попробуй ещё раз.'
              : finalText,
          promptTokens: usage?.promptTokens,
          completionTokens: outputTokens,
          generationTimeMs: duration.inMilliseconds,
          timeToFirstTokenMs: usage?.timeToFirstToken?.inMilliseconds,
          tokensPerSecond: outputTokens != null && duration > Duration.zero
              ? outputTokens *
                    Duration.millisecondsPerSecond /
                    duration.inMilliseconds
              : null,
        );
        _isGenerating = false;
      });
      await _persistChat();
      _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      stopwatch.stop();
      setState(() {
        _messages[_messages.length - 1] = _messages.last.copyWith(
          text: 'Не удалось выполнить запрос.\n$error',
          generationTimeMs: stopwatch.elapsedMilliseconds,
        );
        _isGenerating = false;
      });
      await _persistChat();
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  void _showAttachments() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: BackdropFilter(
            // Deliberately subtle, neutral blur: only behind the attachment sheet.
            filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              decoration: BoxDecoration(
                color: const Color(0xF02A2A2A),
                border: Border.all(color: Colors.white12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Добавить вложение',
                    style: TextStyle(fontSize: 18, color: AppColors.text),
                  ),
                  const SizedBox(height: 8),
                  _AttachmentOption(
                    icon: Icons.photo_camera_outlined,
                    title: 'Камера',
                    onTap: () => _pickImage(ImageSource.camera, sheetContext),
                  ),
                  _AttachmentOption(
                    icon: Icons.photo_library_outlined,
                    title: 'Галерея',
                    onTap: () => _pickImage(ImageSource.gallery, sheetContext),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source, BuildContext sheetContext) async {
    Navigator.of(sheetContext).pop();
    try {
      final image = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 78,
      );
      if (image == null) return;
      final storedPath = await ChatStorageService.instance.saveImage(
        image.path,
      );
      if (!mounted) {
        await ChatStorageService.instance.deleteImage(storedPath);
        return;
      }
      final previous = _pendingImagePath;
      setState(() => _pendingImagePath = storedPath);
      if (previous != null) {
        await ChatStorageService.instance.deleteImage(previous);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось добавить фото: $error')),
      );
    }
  }

  void _toggleThinking() => setState(() => _thinkingMode = !_thinkingMode);

  Future<void> _showAnswerActions(ChatMessage message) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.panel,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: AppColors.text),
                title: const Text(
                  'Скопировать',
                  style: TextStyle(color: AppColors.text),
                ),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: message.text));
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Ответ скопирован')),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.text,
                ),
                title: const Text(
                  'Информация',
                  style: TextStyle(color: AppColors.text),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showAnswerInfo(message);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAnswerInfo(ChatMessage message) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.panel,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 35,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const Text(
                'Информация об ответе',
                style: TextStyle(color: AppColors.text, fontSize: 20),
              ),
              const SizedBox(height: 14),
              _StatRow(
                label: 'Модель',
                value: message.modelName ?? 'StudyFlow',
              ),
              if (message.modelQuant != null)
                _StatRow(label: 'Квантизация', value: message.modelQuant!),
              if (message.contextSize != null)
                _StatRow(
                  label: 'Контекст',
                  value: '${message.contextSize} токенов',
                ),
              _StatRow(label: 'Вычисления', value: 'На устройстве'),
              _StatRow(
                label: 'Токены запроса',
                value: _formatCount(message.promptTokens),
              ),
              _StatRow(
                label: 'Токены ответа',
                value: _formatCount(message.completionTokens),
              ),
              _StatRow(
                label: 'Всего токенов',
                value:
                    message.promptTokens == null ||
                        message.completionTokens == null
                    ? '—'
                    : '${message.promptTokens! + message.completionTokens!}',
              ),
              _StatRow(
                label: 'Время генерации',
                value: _formatDuration(message.generationTimeMs),
              ),
              _StatRow(
                label: 'До первого токена',
                value: _formatDuration(message.timeToFirstTokenMs),
              ),
              _StatRow(
                label: 'Скорость',
                value: message.tokensPerSecond == null
                    ? '—'
                    : '${message.tokensPerSecond!.toStringAsFixed(1)} ток./с',
              ),
              _StatRow(
                label: 'Режим',
                value: message.thinkingMode ? 'Размышление' : 'Быстрый',
              ),
              if (message.usedPhotoOcr)
                const _StatRow(
                  label: 'Распознавание фото',
                  value: 'Apple Vision · офлайн',
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatCount(int? count) => count == null ? '—' : '$count';

  String _formatDuration(int? milliseconds) {
    if (milliseconds == null) return '—';
    if (milliseconds < 1000) return '$milliseconds мс';
    return '${(milliseconds / 1000).toStringAsFixed(1)} с';
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final start = _pointerDownPosition;
    if (start == null || MediaQuery.viewInsetsOf(context).bottom == 0) return;
    if (event.position.dy - start.dy > 36) {
      FocusManager.instance.primaryFocus?.unfocus();
      _pointerDownPosition = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEmpty = _messages.isEmpty;
    return Listener(
      onPointerDown: (event) => _pointerDownPosition = event.position,
      onPointerMove: _handlePointerMove,
      onPointerUp: (_) => _pointerDownPosition = null,
      onPointerCancel: (_) => _pointerDownPosition = null,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 15, 11),
                    child: Row(
                      children: [
                        _SquareIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Назад',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            child: Text(
                              _title,
                              key: ValueKey(_title),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 23,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                        _SquareIconButton(
                          icon: Icons.more_horiz_rounded,
                          tooltip: 'Действия',
                          color: AppColors.panel,
                          onTap: () => ScaffoldMessenger.of(context)
                              .showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Дополнительные действия появятся позже',
                                  ),
                                ),
                              ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _loadingChat
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.muted,
                            ),
                          )
                        : isEmpty
                        ? _NewChatIntro(controller: _introController)
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                            itemCount:
                                _messages.length +
                                (_isGenerating &&
                                        (_messages.isEmpty ||
                                            _messages.last.isUser)
                                    ? 1
                                    : 0),
                            itemBuilder: (context, index) {
                              if (index == _messages.length) {
                                return _TypingIndicator(
                                  label: _generationStatus,
                                );
                              }
                              final message = _messages[index];
                              if (_isGenerating &&
                                  index == _messages.length - 1 &&
                                  !message.isUser &&
                                  message.text.isEmpty) {
                                return _TypingIndicator(
                                  label: _generationStatus,
                                );
                              }
                              return _MessageBubble(
                                message: message,
                                onLongPress:
                                    message.isUser || message.text.isEmpty
                                    ? null
                                    : () => _showAnswerActions(message),
                              );
                            },
                          ),
                  ),
                  _Composer(
                    controller: _inputController,
                    thinkingMode: _thinkingMode,
                    isGenerating: _isGenerating,
                    hintText: _composerHint,
                    pendingImagePath: _pendingImagePath,
                    onToggleThinking: _toggleThinking,
                    onAttach: _showAttachments,
                    onRemoveImage: () async {
                      final path = _pendingImagePath;
                      setState(() => _pendingImagePath = null);
                      await ChatStorageService.instance.deleteImage(path);
                    },
                    onSend: _sendMessage,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewChatIntro extends StatelessWidget {
  const _NewChatIntro({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );
    final slide = Tween<Offset>(
      begin: const Offset(0, 0.045),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeOutCubic));

    return Center(
      child: FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: slide,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AnimatedChevronMark(size: 112),
                const SizedBox(height: 14),
                const Text(
                  'Что\nразберём?',
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 37,
                    height: 1.12,
                    fontWeight: FontWeight.w400,
                    letterSpacing: -1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AnimatedChevronMark extends StatefulWidget {
  const AnimatedChevronMark({super.key, this.size = 82});

  final double size;

  @override
  State<AnimatedChevronMark> createState() => _AnimatedChevronMarkState();
}

class _AnimatedChevronMarkState extends State<AnimatedChevronMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return Transform.translate(
          offset: Offset(3.5 * t, 0),
          child: Opacity(
            opacity: 0.82 + (0.18 * t),
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFE0E0E0),
                  Color(0xFF777777),
                  Color(0xFFBDBDBD),
                ],
              ).createShader(bounds),
              child: Text(
                '››',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: widget.size,
                  height: 0.88,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -widget.size * 0.17,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.thinkingMode,
    required this.isGenerating,
    required this.hintText,
    required this.pendingImagePath,
    required this.onToggleThinking,
    required this.onAttach,
    required this.onRemoveImage,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool thinkingMode;
  final bool isGenerating;
  final String hintText;
  final String? pendingImagePath;
  final VoidCallback onToggleThinking;
  final VoidCallback onAttach;
  final VoidCallback onRemoveImage;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.zero,
      child: BackdropFilter(
        // A little neutral blur behind the bottom controls, not a full-screen glass effect.
        filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xD91F1F1F),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pendingImagePath != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: Image.file(
                          File(pendingImagePath!),
                          width: 58,
                          height: 58,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox(
                            width: 58,
                            height: 58,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Фото будет прочитано на устройстве',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Убрать фото',
                        onPressed: onRemoveImage,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  _SquareIconButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Вложения',
                    onTap: onAttach,
                    size: 43,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _ThinkingButton(
                        selected: thinkingMode,
                        onTap: onToggleThinking,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  _SquareIconButton(
                    icon: isGenerating
                        ? Icons.hourglass_top_rounded
                        : Icons.arrow_forward_rounded,
                    tooltip: 'Отправить',
                    onTap: isGenerating ? () {} : onSend,
                    size: 43,
                    color: AppColors.action,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.panelDark,
                    border: Border.all(color: AppColors.border, width: 1),
                  ),
                  child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 16,
                      height: 1.35,
                    ),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(
                        color: Color(0xFFA0A0A0),
                        fontSize: 16,
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 15,
                      ),
                      border: InputBorder.none,
                    ),
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    onSubmitted: (_) => onSend(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThinkingButton extends StatelessWidget {
  const _ThinkingButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.thinking : AppColors.panel,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: selected ? const Color(0xFF6868BD) : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.psychology_alt_rounded : Icons.bolt_rounded,
                size: 17,
                color: AppColors.text,
              ),
              const SizedBox(width: 6),
              Text(
                selected ? 'Размышление' : 'Быстрый режим',
                style: const TextStyle(color: AppColors.text, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, this.onLongPress});

  final ChatMessage message;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final color = message.isUser ? const Color(0xFF343E5B) : AppColors.panel;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: child,
        ),
      ),
      child: Align(
        alignment: message.isUser
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: onLongPress,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.88,
            ),
            margin: const EdgeInsets.only(bottom: 11),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.imagePath != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.file(
                      File(message.imagePath!),
                      width: 250,
                      height: 220,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(
                        width: 250,
                        height: 100,
                        child: Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (message.text.isNotEmpty) const SizedBox(height: 8),
                ],
                if (message.text.isNotEmpty)
                  MarkdownLatex(
                    data: _renderableMath(message.text),
                    theme: _studyMarkdownTheme,
                    selectable: true,
                    padding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _renderableMath(String source) {
  final parts = source.split('```');
  final bareFormula = RegExp(
    r'(?<![$\\])\(\s*([^()\n]*\\(?:frac|sqrt|sum|int|lim|pi|alpha|beta|theta|cdot|times|pm|leq|geq)[^()\n]*)\s*\)',
  );
  for (var index = 0; index < parts.length; index += 2) {
    parts[index] = parts[index]
        .replaceAllMapped(bareFormula, (match) => '\$${match[0]}\$')
        .replaceAllMapped(RegExp(r'==([^=\n]+)=='), (match) => '**${match[1]}**');
  }
  return parts.join('```');
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(color: AppColors.text, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator({this.label = 'Генерирую…'});

  final String label;

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.panel,
          borderRadius: BorderRadius.circular(5),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...List<Widget>.generate(3, (index) {
                  final phase = (_controller.value - index * 0.2) % 1.0;
                  final opacity =
                      (0.28 +
                              0.72 *
                                  (1 - (phase - 0.5).abs() * 2).clamp(0.0, 1.0))
                          .toDouble();
                  return Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: AppColors.text.withValues(alpha: opacity),
                      shape: BoxShape.circle,
                    ),
                  );
                }),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    widget.label,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AttachmentOption extends StatelessWidget {
  const _AttachmentOption({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: AppColors.muted),
        title: Text(
          title,
          style: const TextStyle(color: AppColors.text, fontSize: 15),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: AppColors.muted,
        ),
        onTap: onTap,
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _selectedId;
  final Set<String> _downloadedIds = <String>{};
  String? _downloadingId;
  double _progress = 0;
  String? _error;
  bool _loading = true;
  StudyAiSettings? _aiSettings;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final selected = await ModelLibraryService.instance.selectedModelId();
    final downloaded = await ModelLibraryService.instance.downloadedModels();
    final aiSettings = await ChatStorageService.instance.loadAiSettings();
    if (!mounted) return;
    setState(() {
      _selectedId = selected;
      _aiSettings = aiSettings;
      _downloadedIds
        ..clear()
        ..addAll(downloaded.map((model) => model.id));
      _loading = false;
    });
  }

  Future<void> _saveAiSettings(StudyAiSettings updated) async {
    final storage = ChatStorageService.instance;
    final previous = await storage.loadAiSettings();
    await storage.saveAiSettings(updated);
    if (previous.contextTokens != updated.contextTokens ||
        previous.gpuLayers != updated.gpuLayers) {
      await LocalAiService.instance.unload();
    }
  }

  Widget _aiSettingsPanel() {
    final settings = _aiSettings ?? const StudyAiSettings();
    Widget choice<T>({
      required String label,
      required T value,
      required List<T> values,
      required ValueChanged<T> onChanged,
    }) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: AppColors.text, fontSize: 13),
                ),
              ),
              DropdownButtonHideUnderline(
                child: DropdownButton<T>(
                  value: value,
                  dropdownColor: AppColors.panelLight,
                  style: const TextStyle(color: AppColors.text, fontSize: 13),
                  items: values
                      .map(
                        (item) => DropdownMenuItem<T>(
                          value: item,
                          child: Text('$item'),
                        ),
                      )
                      .toList(),
                  onChanged: (item) {
                    if (item != null) onChanged(item);
                  },
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Параметры модели',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Настройки хранятся на устройстве. Новый контекст и число GPU-слоёв применятся при следующей загрузке модели.',
            style: TextStyle(color: AppColors.muted, fontSize: 11, height: 1.4),
          ),
          const SizedBox(height: 9),
          choice<int>(
            label: 'Контекст, токенов',
            value: settings.contextTokens,
            values: const [512, 1024, 2048, 4096, 8192],
            onChanged: (value) {
              final updated = settings.copyWith(contextTokens: value);
              setState(() => _aiSettings = updated);
              unawaited(_saveAiSettings(updated));
            },
          ),
          choice<int>(
            label: 'Длина ответа, токенов',
            value: settings.maxOutputTokens,
            values: const [64, 128, 192, 256, 384, 512, 768],
            onChanged: (value) {
              final updated = settings.copyWith(maxOutputTokens: value);
              setState(() => _aiSettings = updated);
              unawaited(_saveAiSettings(updated));
            },
          ),
          choice<int>(
            label: 'Слои на GPU',
            value: settings.gpuLayers,
            values: const [0, 10, 20, 40, 99],
            onChanged: (value) {
              final updated = settings.copyWith(gpuLayers: value);
              setState(() => _aiSettings = updated);
              unawaited(_saveAiSettings(updated));
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Температура  ·  ${settings.temperature.toStringAsFixed(2)}',
                  style: const TextStyle(color: AppColors.text, fontSize: 13),
                ),
              ),
            ],
          ),
          Slider(
            value: settings.temperature,
            min: 0.1,
            max: 1.2,
            divisions: 11,
            activeColor: AppColors.action,
            onChanged: (value) => setState(
              () => _aiSettings = settings.copyWith(temperature: value),
            ),
            onChangeEnd: (value) => unawaited(
              _saveAiSettings(settings.copyWith(temperature: value)),
            ),
          ),
          Text(
            'Top-p  ·  ${settings.topP.toStringAsFixed(2)}',
            style: const TextStyle(color: AppColors.text, fontSize: 13),
          ),
          Slider(
            value: settings.topP,
            min: 0.1,
            max: 1,
            divisions: 9,
            activeColor: AppColors.action,
            onChanged: (value) => setState(
              () => _aiSettings = settings.copyWith(topP: value),
            ),
            onChangeEnd: (value) =>
                unawaited(_saveAiSettings(settings.copyWith(topP: value))),
          ),
        ],
      ),
    );
  }

  Future<void> _download(StudyModel model) async {
    setState(() {
      _downloadingId = model.id;
      _progress = 0;
      _error = null;
    });
    try {
      await ModelLibraryService.instance.download(
        model,
        onProgress: (value) {
          if (!mounted) return;
          if ((value * 100).floor() != (_progress * 100).floor() ||
              value >= 1) {
            setState(() => _progress = value);
          }
        },
      );
      final selected = await ModelLibraryService.instance.selectedModelId();
      if (selected == null)
        await ModelLibraryService.instance.selectModel(model.id);
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${model.name} скачана.')));
    } on _DownloadCancelled {
      if (mounted) {
        await _refresh();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Загрузка отменена.')));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось скачать модель: $error')),
      );
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _cancelDownload() async {
    await ModelLibraryService.instance.cancelDownload();
  }

  Future<void> _select(StudyModel model) async {
    try {
      await LocalAiService.instance.unload();
      await ModelLibraryService.instance.selectModel(model.id);
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _delete(StudyModel model) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.panel,
        title: const Text(
          'Удалить модель?',
          style: TextStyle(color: AppColors.text),
        ),
        content: Text(
          'Файл ${model.name} будет удалён из памяти приложения.',
          style: const TextStyle(color: AppColors.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (_selectedId == model.id) await LocalAiService.instance.unload();
    await ModelLibraryService.instance.deleteModel(model);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: Row(
                    children: [
                      _SquareIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Назад',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Настройки',
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 23,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 5, 16, 10),
                  child: Text(
                    'Модели',
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 27,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Text(
                    'Скачай модель один раз и выбери, какую использовать для запросов. Все вычисления выполняются на устройстве.',
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
                if (_loading)
                  const Expanded(
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.text),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      itemCount: StudyModel.all.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 9),
                      itemBuilder: (context, index) {
                        if (index == StudyModel.all.length) {
                          return _aiSettingsPanel();
                        }
                        final model = StudyModel.all[index];
                        final downloaded = _downloadedIds.contains(model.id);
                        final active = _selectedId == model.id && downloaded;
                        final downloading = _downloadingId == model.id;
                        return Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: AppColors.panel,
                            border: Border.all(
                              color: active
                                  ? AppColors.muted
                                  : AppColors.border,
                            ),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      model.name,
                                      style: const TextStyle(
                                        color: AppColors.text,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    const _ModelStatus(label: 'Используется')
                                  else if (downloaded)
                                    const _ModelStatus(label: 'Скачана')
                                  else
                                    const _ModelStatus(label: 'Не скачана'),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '${model.parameters}  ·  ${model.quant}  ·  ${model.sizeLabel}',
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                              if (downloading) ...[
                                const SizedBox(height: 13),
                                LinearProgressIndicator(
                                  value: _progress,
                                  minHeight: 4,
                                  backgroundColor: AppColors.panelDark,
                                  color: AppColors.text,
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Загрузка · ${(_progress * 100).round()}%',
                                        style: const TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _cancelDownload,
                                      child: const Text('Отмена'),
                                    ),
                                  ],
                                ),
                              ] else ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    if (!downloaded)
                                      _SmallActionButton(
                                        label: 'Скачать',
                                        icon: Icons.download_rounded,
                                        onTap: _downloadingId == null
                                            ? () => _download(model)
                                            : null,
                                      )
                                    else if (!active)
                                      _SmallActionButton(
                                        label: 'Использовать',
                                        icon: Icons.check_rounded,
                                        onTap: () => _select(model),
                                      )
                                    else
                                      const Text(
                                        'Активная модель для запросов',
                                        style: TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 11,
                                        ),
                                      ),
                                    const Spacer(),
                                    if (downloaded)
                                      IconButton(
                                        tooltip: 'Удалить модель',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _delete(model),
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          color: AppColors.muted,
                                          size: 20,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFFF9A9A),
                        fontSize: 11,
                      ),
                    ),
                  ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Text(
                    'Загруженные модели остаются на устройстве. После скачивания интернет для работы не нужен.',
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelStatus extends StatelessWidget {
  const _ModelStatus({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) =>
      Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 10));
}

class _SmallActionButton extends StatelessWidget {
  const _SmallActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.panelLight,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: AppColors.text, size: 15),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(color: AppColors.text, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
