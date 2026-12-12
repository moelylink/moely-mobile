import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'local_store.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'cache_helper.dart';
import '../services/user_agent_service.dart';

class HistoryItem {
  final String id;
  final String thumbnailUrl;
  final DateTime timestamp;

  HistoryItem({
    required this.id,
    required this.thumbnailUrl,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'thumbnailUrl': thumbnailUrl,
    'timestamp': timestamp.toIso8601String(),
  };

  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
    id: json['id'] as String,
    thumbnailUrl: json['thumbnailUrl'] as String,
    timestamp: DateTime.parse(json['timestamp'] as String),
  );
}

class HistoryHelper {
  static Future<File> _getHistoryFile() async {
    final supportDir = await getApplicationSupportDirectory();
    final settingsDir = Directory('${supportDir.path}/settings');
    if (!settingsDir.existsSync()) {
      settingsDir.createSync(recursive: true);
    }
    return File('${settingsDir.path}/browsing_history.json');
  }

  static Future<Directory> getHistoryImagesDir() async {
    final favDir = await CacheHelper.getFavoritesCacheDir();
    final imgDir = Directory('${favDir.path}/history_images');
    if (!imgDir.existsSync()) {
      imgDir.createSync(recursive: true);
    }
    return imgDir;
  }

  static final _queue = SerialQueue();
  static final _downloads = <String, CancelToken>{};
  static final _undo = <String, Timer>{};
  static const _undoTime = Duration(seconds: 5);

  static Future<List<HistoryItem>> _read() async {
    final file = await _getHistoryFile();
    if (!await file.exists()) return [];
    return (jsonDecode(await file.readAsString()) as List)
        .map((e) => HistoryItem.fromJson(e))
        .toList();
  }

  static Future<List<HistoryItem>> getHistory() => _queue.run(_read);

  static Future<void> _write(List<HistoryItem> items) async {
    final removed = items.skip(100).toList();
    await replaceJson(await _getHistoryFile(), items.take(100).toList());
    for (final item in removed) {
      await _discard(item.id);
    }
  }

  static Future<void> addToHistory(String id, String thumbnailUrl) => _queue
      .run(() async {
        final items = await _read();
        _undo.remove(id)?.cancel();
        items.removeWhere((item) => item.id == id);
        items.insert(
          0,
          HistoryItem(
            id: id,
            thumbnailUrl: thumbnailUrl,
            timestamp: DateTime.now(),
          ),
        );
        await _write(items);
        _preview(items.first);
      })
      .catchError((Object e) {
        stderr.writeln('History write failed: $e');
      });

  // The stable file name is only used for a single path component.
  static bool _safe(String id) => RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id);

  static void _preview(HistoryItem item) {
    final id = item.id;
    if (!_safe(id) || item.thumbnailUrl.isEmpty || _downloads.containsKey(id))
      return;
    final token = CancelToken();
    _downloads[id] = token;
    unawaited(_download(item, token));
  }

  static Future<void> _download(HistoryItem item, CancelToken token) async {
    final id = item.id;
    try {
      final dir = await getHistoryImagesDir();
      final file = File('${dir.path}/$id.jpg');
      if (token.isCancelled || await file.exists()) return;
      final response = await UserAgentService.createDio().get<List<int>>(
        item.thumbnailUrl,
        cancelToken: token,
        options: Options(responseType: ResponseType.bytes),
      );
      await _queue.run(() async {
        if (token.isCancelled ||
            _downloads[id] != token ||
            response.data == null)
          return;
        await dir.create(recursive: true);
        await file.writeAsBytes(response.data!, flush: true);
      });
    } catch (_) {
      // Thumbnails are optional. A missing preview falls back to the original URL.
    } finally {
      if (_downloads[id] == token) _downloads.remove(id);
    }
  }

  static Future<void> _discard(String id) async {
    _undo.remove(id)?.cancel();
    _downloads.remove(id)?.cancel();
    if (!_safe(id)) return;
    final dir = await getHistoryImagesDir();
    final file = File('${dir.path}/$id.jpg');
    if (await file.exists()) await file.delete();
  }

  static Future<void> deleteHistoryItem(String id) => _queue.run(() async {
    final items = await _read();
    items.removeWhere((item) => item.id == id);
    await _write(items);
    _undo.remove(id)?.cancel();
    late Timer timer;
    timer = Timer(_undoTime, () {
      unawaited(
        _queue.run(() async {
          if (_undo[id] == timer) await _discard(id);
        }),
      );
    });
    _undo[id] = timer;
  });

  static Future<void> restore(HistoryItem item) => _queue.run(() async {
    final timer = _undo.remove(item.id);
    if (timer == null) return;
    timer.cancel();
    final items = await _read();
    if (items.any((e) => e.id == item.id)) return;
    items.add(item);
    items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    await _write(items);
    if (items.indexOf(item) < 100) _preview(item);
  });

  static Future<void> deleteItems(Set<String> ids) => _queue.run(() async {
    final items = await _read();
    items.removeWhere((item) => ids.contains(item.id));
    await _write(items);
    for (final id in ids) {
      await _discard(id);
    }
  });

  static Future<void> clearHistory() => _queue.run(() async {
    for (final timer in _undo.values) {
      timer.cancel();
    }
    _undo.clear();
    for (final token in _downloads.values) {
      token.cancel();
    }
    _downloads.clear();
    final file = await _getHistoryFile();
    if (await file.exists()) await file.delete();
    final dir = await getHistoryImagesDir();
    if (await FileSystemEntity.type(dir.path, followLinks: false) ==
        FileSystemEntityType.directory) {
      await dir.delete(recursive: true);
    }
  });
}
