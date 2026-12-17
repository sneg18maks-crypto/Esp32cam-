import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

void main() => runApp(const SchoolAiApp());

class SchoolAiApp extends StatelessWidget {
  const SchoolAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Школьный помощник',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3157D5)),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _storage = FlutterSecureStorage();
  static const _apiUrl = 'https://api.openai.com/v1/responses';
  final _picker = ImagePicker();
  final _keyController = TextEditingController();
  final _modelController = TextEditingController(text: 'gpt-6.3-astra');

  File? _image;
  String _answer = 'Сфотографируй задание или выбери готовое изображение.';
  bool _busy = false;
  bool _showSettings = false;

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  Future<void> _loadKey() async {
    final key = await _storage.read(key: 'openai_api_key');
    if (key != null && mounted) {
      _keyController.text = key;
    }
  }

  Future<void> _saveKey() async {
    await _storage.write(key: 'openai_api_key', value: _keyController.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('API-ключ сохранён на устройстве')),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 1800,
      );
      if (picked == null) return;
      setState(() {
        _image = File(picked.path);
        _answer = 'Фото готово. Нажми «Решить задание».';
      });
    } catch (e) {
      _showError('Не удалось получить изображение: $e');
    }
  }

  Future<void> _solve() async {
    final key = _keyController.text.trim();
    final image = _image;
    if (key.isEmpty) {
      _showError('Сначала введи API-ключ в настройках.');
      setState(() => _showSettings = true);
      return;
    }
    if (image == null) {
      _showError('Сначала сфотографируй или выбери задание.');
      return;
    }

    setState(() {
      _busy = true;
      _answer = 'Отправляю изображение и жду решение…';
    });

    try {
      final bytes = await image.readAsBytes();
      final mime = image.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';

      final response = await http
          .post(
            Uri.parse(_apiUrl),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': _modelController.text.trim().isEmpty
                  ? 'gpt-6.3-astra'
                  : _modelController.text.trim(),
              'instructions':
                  'Ты учебный помощник для ученика 8 класса. Внимательно прочитай задание на изображении. '
                  'Дай правильное решение по шагам, объясняй понятным языком. '
                  'Если условие или часть изображения неразборчивы, прямо укажи это и попроси более чёткое фото. '
                  'Не выдумывай данные. В конце выдели краткий ответ.',
              'input': [
                {
                  'role': 'user',
                  'content': [
                    {'type': 'input_text', 'text': 'Реши задание с фотографии и объясни ход решения.'},
                    {'type': 'input_image', 'image_url': dataUrl, 'detail': 'high'}
                  ]
                }
              ],
              'max_output_tokens': 1800
            }),
          )
          .timeout(const Duration(seconds: 100));

      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = body is Map && body['error'] is Map
            ? (body['error']['message'] ?? 'Неизвестная ошибка API').toString()
            : 'HTTP ${response.statusCode}';
        throw Exception(message);
      }

      final text = _extractOutputText(body);
      if (text.isEmpty) throw Exception('API вернул пустой ответ.');
      if (!mounted) return;
      setState(() => _answer = text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _answer = 'Не удалось получить ответ.\n\n$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _extractOutputText(dynamic body) {
    if (body is! Map) return '';
    final outputText = body['output_text'];
    if (outputText is String && outputText.isNotEmpty) return outputText;
    final result = <String>[];
    final output = body['output'];
    if (output is List) {
      for (final item in output) {
        if (item is Map && item['content'] is List) {
          for (final part in item['content']) {
            if (part is Map && part['type'] == 'output_text' && part['text'] is String) {
              result.add(part['text'] as String);
            }
          }
        }
      }
    }
    return result.join('\n');
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _keyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Школьный помощник'),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            onPressed: () => setState(() => _showSettings = !_showSettings),
            icon: const Icon(Icons.settings),
          )
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_showSettings) ...[
              Text('Настройки API', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              TextField(
                controller: _keyController,
                obscureText: true,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'OpenAI API key',
                  hintText: 'sk-…',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _modelController,
                decoration: const InputDecoration(
                  labelText: 'Модель API',
                  helperText: 'Укажи точное имя модели, доступное твоему API-проекту.',
                  border: OutlineInputBorder(),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: _saveKey,
                  child: const Text('Сохранить ключ'),
                ),
              ),
              const Divider(height: 28),
            ],
            if (_image != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.file(_image!, height: 220, fit: BoxFit.contain),
              )
            else
              Container(
                height: 150,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Center(child: Icon(Icons.document_scanner_outlined, size: 56)),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Сфотографировать'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Из галереи'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: _busy ? null : _solve,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome),
                label: Text(_busy ? 'Решаю…' : 'Решить задание'),
              ),
            ),
            const SizedBox(height: 20),
            Text('Ответ', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(_answer, style: const TextStyle(fontSize: 16, height: 1.45)),
            ),
            const SizedBox(height: 12),
            const Text(
              'Для отправки фото в API требуется интернет. API-запросы оплачиваются отдельно от подписки ChatGPT.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
