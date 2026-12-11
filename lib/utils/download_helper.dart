import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../services/settings_service.dart';
import '../services/user_agent_service.dart';
import '../services/wallpaper_service.dart';
import 'notification_helper.dart';

class DownloadPausedException implements Exception {
  final String message;
  DownloadPausedException([this.message = '下载已暂停']);

  @override
  String toString() => message;
}

class DownloadCancelledException implements Exception {
  final String message;
  DownloadCancelledException([this.message = '下载已取消']);

  @override
  String toString() => message;
}

class DownloadTask {
  final String url;
  final String filename;
  String savePath;
  String tempPath;
  int receivedBytes;
  int totalBytes;
  double progress; // 0.0 to 1.0
  String status; // 'running', 'paused', 'completed', 'failed', 'cancelled'
  String? etag;
  String? lastModified;
  String? errorMessage;
  CancelToken? cancelToken;
  String? cancelReason; // 'pause' or 'cancel'
  VoidCallback? onStateChanged;
  DateTime updatedAt;
  Future<String>? activeFuture;

  DownloadTask({
    required this.url,
    required this.filename,
    this.savePath = '',
    this.tempPath = '',
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.progress = 0.0,
    this.status = 'running',
    this.etag,
    this.lastModified,
    this.errorMessage,
    this.cancelToken,
    this.cancelReason,
    this.onStateChanged,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'url': url,
    'filename': filename,
    'savePath': savePath,
    'tempPath': tempPath,
    'receivedBytes': receivedBytes,
    'totalBytes': totalBytes,
    'progress': progress,
    'status': status,
    'etag': etag,
    'lastModified': lastModified,
    'errorMessage': errorMessage,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status']?.toString() ?? 'paused';
    // Running tasks from a previous app session are restored as paused.
    final normalizedStatus = rawStatus == 'running' ? 'paused' : rawStatus;
    return DownloadTask(
      url: json['url']?.toString() ?? '',
      filename: json['filename']?.toString() ?? '',
      savePath: json['savePath']?.toString() ?? '',
      tempPath: json['tempPath']?.toString() ?? '',
      receivedBytes: (json['receivedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      status: normalizedStatus,
      etag: json['etag']?.toString(),
      lastModified: json['lastModified']?.toString(),
      errorMessage: json['errorMessage']?.toString(),
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class DownloadHelper {
  static final Dio _dio = UserAgentService.createDio();
  static final List<DownloadTask> activeTasks = [];
  static final List<VoidCallback> _taskListeners = [];
  static Future<void>? _loadTasksFuture;
  static Future<void> _persistChain = Future.value();

  static void addTaskListener(VoidCallback listener) {
    if (!_taskListeners.contains(listener)) {
      _taskListeners.add(listener);
    }
  }

  static void removeTaskListener(VoidCallback listener) {
    _taskListeners.remove(listener);
  }

  static void _notifyTaskListeners([DownloadTask? task]) {
    task?.onStateChanged?.call();
    for (final listener in List<VoidCallback>.from(_taskListeners)) {
      try {
        listener();
      } catch (e) {
        debugPrint('DownloadHelper listener error: $e');
      }
    }
  }

  static DownloadTask? getTaskByFilename(String filename) {
    for (final task in activeTasks) {
      if (task.filename == filename) return task;
    }
    return null;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  static Future<Directory> _getCacheDir() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/downloads_cache');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static Future<File> _getRegistryFile() async {
    final dir = await _getCacheDir();
    return File('${dir.path}/downloads_registry.json');
  }

  static Future<File> _getTasksFile() async {
    final dir = await _getCacheDir();
    return File('${dir.path}/downloads_tasks.json');
  }

  /// Loads persisted incomplete download tasks once (safe to call repeatedly).
  static Future<void> loadPersistedTasks() {
    return _loadTasksFuture ??= _performLoadPersistedTasks();
  }

  static Future<void> _performLoadPersistedTasks() async {
    try {
      final file = await _getTasksFile();
      if (!file.existsSync()) return;

      final content = await file.readAsString();
      if (content.trim().isEmpty) return;

      final List<dynamic> list = json.decode(content);
      bool changed = false;

      for (final raw in list) {
        if (raw is! Map) continue;
        final task = DownloadTask.fromJson(Map<String, dynamic>.from(raw));
        if (task.url.isEmpty || task.filename.isEmpty) continue;
        if (task.status == 'completed' || task.status == 'cancelled') continue;
        if (activeTasks.any((t) => t.filename == task.filename)) continue;

        if (task.tempPath.isNotEmpty) {
          final tempFile = File(task.tempPath);
          if (tempFile.existsSync()) {
            task.receivedBytes = tempFile.lengthSync();
          } else {
            task.receivedBytes = 0;
          }
        } else {
          task.receivedBytes = 0;
        }

        if (task.totalBytes > 0) {
          task.progress = (task.receivedBytes / task.totalBytes).clamp(0.0, 1.0);
        } else {
          task.progress = 0.0;
        }

        activeTasks.add(task);
        changed = true;
      }

      if (changed) {
        _notifyTaskListeners();
      }
    } catch (e) {
      debugPrint('Failed to load persisted download tasks: $e');
    }
  }

  static Future<void> _savePersistedTasks() {
    _persistChain = _persistChain.then((_) async {
      try {
        final file = await _getTasksFile();
        final data = activeTasks
            .where((t) => t.status != 'completed' && t.status != 'cancelled')
            .map((t) => t.toJson())
            .toList();
        await file.writeAsString(json.encode(data));
      } catch (e) {
        debugPrint('Failed to persist download tasks: $e');
      }
    });
    return _persistChain;
  }

  static Future<List<Map<String, dynamic>>> getRegisteredDownloads() async {
    try {
      final file = await _getRegistryFile();
      if (file.existsSync()) {
        final content = await file.readAsString();
        final List<dynamic> list = json.decode(content);
        final List<Map<String, dynamic>> result = [];

        for (final item in list) {
          if (item is Map) {
            result.add(Map<String, dynamic>.from(item));
          } else if (item is String) {
            // Backward compatibility migration:
            // Convert legacy path string into rich metadata record.
            final path = item;
            final f = File(path);
            final exists = f.existsSync();
            result.add({
              'path': path,
              'filename': p.basename(path),
              'size': exists ? f.lengthSync() : 0,
              'downloadTime': exists
                  ? f.lastModifiedSync().toIso8601String()
                  : DateTime.now().toIso8601String(),
            });
          }
        }
        return result;
      }
    } catch (e) {
      debugPrint('Failed to read downloads registry: $e');
    }
    return [];
  }

  static Future<void> registerDownload(String path) async {
    try {
      final list = await getRegisteredDownloads();
      final f = File(path);
      final fExists = f.existsSync();
      final size = fExists ? f.lengthSync() : 0;

      final existingIdx = list.indexWhere((item) => item['path'] == path);
      final record = {
        'path': path,
        'filename': p.basename(path),
        'size': size,
        'downloadTime': DateTime.now().toIso8601String(),
      };
      if (existingIdx >= 0) {
        list[existingIdx] = record;
      } else {
        list.add(record);
      }

      final file = await _getRegistryFile();
      await file.writeAsString(json.encode(list));
    } catch (e) {
      debugPrint('Failed to register download: $e');
    }
  }

  static Future<void> unregisterDownload(String path) async {
    try {
      final list = await getRegisteredDownloads();
      final lengthBefore = list.length;
      list.removeWhere((item) => item['path'] == path);
      if (list.length != lengthBefore) {
        final file = await _getRegistryFile();
        await file.writeAsString(json.encode(list));
      }
    } catch (e) {
      debugPrint('Failed to unregister download: $e');
    }
  }

  /// Returns the current active download directory.
  static Future<Directory> getDownloadDirectory() async {
    final customPath = AppSettings.instance.downloadPath;
    if (customPath.isNotEmpty) {
      final dir = Directory(customPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    if (Platform.isAndroid) {
      final publicDownloadDir = Directory('/storage/emulated/0/Download/Moely');
      if (!await publicDownloadDir.exists()) {
        await publicDownloadDir.create(recursive: true);
      }
      return publicDownloadDir;
    } else {
      final docDir = await getApplicationDocumentsDirectory();
      final moelyDir = Directory('${docDir.path}/MoelyDownloads');
      if (!await moelyDir.exists()) {
        await moelyDir.create(recursive: true);
      }
      return moelyDir;
    }
  }

  static Future<Directory> _getFallbackDirectory() async {
    final safeDir = await getApplicationSupportDirectory();
    final moelyFallbackDir = Directory('${safeDir.path}/MoelyDownloads');
    if (!await moelyFallbackDir.exists()) {
      await moelyFallbackDir.create(recursive: true);
    }
    return moelyFallbackDir;
  }

  /// Resolves writable save/temp paths, falling back to app support dir if needed.
  static Future<({String savePath, String tempPath})> _resolveWritablePaths(
    DownloadTask task,
  ) async {
    if (task.savePath.isNotEmpty && task.tempPath.isNotEmpty) {
      try {
        final parent = Directory(p.dirname(task.savePath));
        if (!await parent.exists()) {
          await parent.create(recursive: true);
        }
        return (savePath: task.savePath, tempPath: task.tempPath);
      } catch (_) {}
    }

    try {
      final targetDir = await getDownloadDirectory();
      final savePath = p.join(targetDir.path, task.filename);
      final tempPath = '$savePath.part';
      // Verify write access by touching/opening temp file briefly if not yet created.
      final tempFile = File(tempPath);
      if (!tempFile.existsSync()) {
        final raf = await tempFile.open(mode: FileMode.append);
        await raf.close();
      }
      return (savePath: savePath, tempPath: tempPath);
    } catch (e) {
      debugPrint('Primary download path unavailable, using fallback: $e');
      final fallbackDir = await _getFallbackDirectory();
      final savePath = p.join(fallbackDir.path, task.filename);
      return (savePath: savePath, tempPath: '$savePath.part');
    }
  }

  /// Pause an active download task (preserves .part file for Range resume).
  static void pauseTask(DownloadTask task) {
    if (task.status != 'running') return;
    task.cancelReason = 'pause';
    task.status = 'paused';
    task.updatedAt = DateTime.now();
    task.cancelToken?.cancel('User paused download');
    _notifyTaskListeners(task);
    _savePersistedTasks();
    NotificationHelper.showDownloadNotification(
      filename: task.filename,
      progress: task.progress,
      isPaused: true,
    );
  }

  /// Cancel and remove a download task, deleting any partial .part file.
  static Future<void> cancelTask(DownloadTask task) async {
    task.cancelReason = 'cancel';
    task.status = 'cancelled';
    task.updatedAt = DateTime.now();
    if (task.cancelToken != null && !task.cancelToken!.isCancelled) {
      task.cancelToken!.cancel('User cancelled download');
    }

    activeTasks.remove(task);
    _notifyTaskListeners(task);
    await _savePersistedTasks();
    await NotificationHelper.cancelNotification(task.filename);

    if (task.tempPath.isNotEmpty) {
      try {
        final tempFile = File(task.tempPath);
        if (tempFile.existsSync()) {
          await tempFile.delete();
        }
      } catch (e) {
        debugPrint('Failed to delete partial file on cancel: $e');
      }
    }
  }

  static Future<void> cancelTaskByFilename(String filename) async {
    final task = getTaskByFilename(filename);
    if (task != null) {
      await cancelTask(task);
    }
  }

  /// Resume a paused or failed download task from where it left off.
  static void resumeTask(DownloadTask task, {required VoidCallback onDone}) {
    if (task.status == 'running') return;
    task.status = 'running';
    task.errorMessage = null;
    task.cancelReason = null;
    task.cancelToken = CancelToken();
    task.updatedAt = DateTime.now();
    _notifyTaskListeners(task);
    _savePersistedTasks();

    downloadImage(
          task.url,
          task.filename,
          cancelToken: task.cancelToken,
          onProgress: (_, _) {},
        )
        .then((_) {
          onDone();
        })
        .catchError((err) {
          if (err is DownloadPausedException) {
            return;
          }
          if (err is! DownloadCancelledException) {
            debugPrint('Resume task failed: $err');
          }
          onDone();
        });
  }

  /// Downloads an image with HTTP Range resumable support.
  static Future<String> downloadImage(
    String url,
    String filename, {
    required void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
    void Function(DownloadTask task)? onTaskCreated,
  }) async {
    await loadPersistedTasks();

    DownloadTask? existing = getTaskByFilename(filename);
    if (existing != null &&
        existing.status == 'running' &&
        existing.activeFuture != null) {
      onTaskCreated?.call(existing);
      return existing.activeFuture!;
    }

    final DownloadTask task;
    if (existing != null) {
      task = existing;
      if (task.url != url) {
        // Different source URL for the same filename: reset partial state.
        if (task.tempPath.isNotEmpty) {
          final oldPart = File(task.tempPath);
          if (oldPart.existsSync()) {
            try {
              oldPart.deleteSync();
            } catch (_) {}
          }
        }
        task.receivedBytes = 0;
        task.totalBytes = 0;
        task.progress = 0.0;
        task.etag = null;
        task.lastModified = null;
      }
    } else {
      task = DownloadTask(url: url, filename: filename, status: 'running');
      activeTasks.add(task);
    }

    task.status = 'running';
    task.errorMessage = null;
    task.cancelReason = null;
    task.updatedAt = DateTime.now();
    task.cancelToken = cancelToken ?? CancelToken();
    onTaskCreated?.call(task);

    final future = _runTaskDownload(task, onProgress: onProgress);
    task.activeFuture = future;
    try {
      return await future;
    } finally {
      if (identical(task.activeFuture, future)) {
        task.activeFuture = null;
      }
    }
  }

  static Future<String> _runTaskDownload(
    DownloadTask task, {
    required void Function(int received, int total) onProgress,
  }) async {
    final paths = await _resolveWritablePaths(task);
    task.savePath = paths.savePath;
    task.tempPath = paths.tempPath;
    await _savePersistedTasks();
    _notifyTaskListeners(task);

    NotificationHelper.showDownloadNotification(
      filename: task.filename,
      progress: task.progress,
    );

    try {
      return await _executeResumableStream(task, onProgress: onProgress);
    } catch (e) {
      if (e is DownloadPausedException || e is DownloadCancelledException) {
        rethrow;
      }

      if (e is DioException && CancelToken.isCancel(e)) {
        if (task.cancelReason == 'cancel' || task.status == 'cancelled') {
          await cancelTask(task);
          throw DownloadCancelledException();
        }
        if (task.status != 'paused') {
          task.status = 'paused';
          task.updatedAt = DateTime.now();
          _notifyTaskListeners(task);
          await _savePersistedTasks();
          NotificationHelper.showDownloadNotification(
            filename: task.filename,
            progress: task.progress,
            isPaused: true,
          );
        }
        throw DownloadPausedException();
      }

      task.status = 'failed';
      task.errorMessage = _formatErrorMessage(e);
      task.updatedAt = DateTime.now();
      _notifyTaskListeners(task);
      await _savePersistedTasks();
      NotificationHelper.showDownloadNotification(
        filename: task.filename,
        progress: task.progress,
        isFailed: true,
      );
      rethrow;
    }
  }

  static Future<String> _executeResumableStream(
    DownloadTask task, {
    required void Function(int received, int total) onProgress,
    bool allowResetRetry = true,
  }) async {
    final tempFile = File(task.tempPath);
    int existingBytes = tempFile.existsSync() ? tempFile.lengthSync() : 0;

    if (task.totalBytes > 0 && existingBytes > task.totalBytes) {
      await tempFile.delete();
      existingBytes = 0;
    } else if (task.totalBytes > 0 &&
        existingBytes == task.totalBytes &&
        existingBytes > 0) {
      return await _finalizeDownload(task, tempFile);
    }

    task.receivedBytes = existingBytes;
    if (task.totalBytes > 0) {
      task.progress = (existingBytes / task.totalBytes).clamp(0.0, 1.0);
    }

    final Map<String, dynamic> headers = {};
    if (existingBytes > 0) {
      headers['Range'] = 'bytes=$existingBytes-';
    }

    final response = await _dio.get<ResponseBody>(
      task.url,
      cancelToken: task.cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        followRedirects: true,
        validateStatus: (status) =>
            status != null && (status == 200 || status == 206 || status == 416),
      ),
    );

    final statusCode = response.statusCode ?? 0;
    final respHeaders = response.headers;
    final respEtag = respHeaders.value('etag');
    final respLastModified = respHeaders.value('last-modified');
    final contentRange = respHeaders.value('content-range');
    final contentLength =
        int.tryParse(respHeaders.value('content-length') ?? '') ?? 0;

    if (statusCode == 416) {
      await _drainAndIgnoreStream(response.data?.stream);
      final rangeTotal = _parseTotalFromContentRange(contentRange);
      if (rangeTotal > 0 && existingBytes == rangeTotal) {
        return await _finalizeDownload(task, tempFile);
      }
      if (allowResetRetry) {
        if (tempFile.existsSync()) await tempFile.delete();
        task.receivedBytes = 0;
        task.totalBytes = 0;
        task.progress = 0.0;
        task.etag = null;
        task.lastModified = null;
        return await _executeResumableStream(
          task,
          onProgress: onProgress,
          allowResetRetry: false,
        );
      }
      throw Exception('下载分片校验失败 (HTTP 416)');
    }

    bool appendMode = false;
    if (statusCode == 206) {
      final etagMismatch =
          task.etag != null &&
          respEtag != null &&
          task.etag!.isNotEmpty &&
          respEtag.isNotEmpty &&
          task.etag != respEtag;
      final modifiedMismatch =
          task.lastModified != null &&
          respLastModified != null &&
          task.lastModified!.isNotEmpty &&
          respLastModified.isNotEmpty &&
          task.lastModified != respLastModified;

      if ((etagMismatch || modifiedMismatch) && allowResetRetry) {
        await _drainAndIgnoreStream(response.data?.stream);
        if (tempFile.existsSync()) await tempFile.delete();
        task.receivedBytes = 0;
        task.totalBytes = 0;
        task.progress = 0.0;
        task.etag = null;
        task.lastModified = null;
        return await _executeResumableStream(
          task,
          onProgress: onProgress,
          allowResetRetry: false,
        );
      }

      appendMode = true;
      final parsedTotal = _parseTotalFromContentRange(contentRange);
      if (parsedTotal > 0) {
        task.totalBytes = parsedTotal;
      } else if (contentLength > 0) {
        task.totalBytes = existingBytes + contentLength;
      }
    } else if (statusCode == 200) {
      // Server ignored Range or starting fresh from 0.
      appendMode = false;
      existingBytes = 0;
      task.receivedBytes = 0;
      task.totalBytes = contentLength > 0 ? contentLength : 0;
      task.progress = 0.0;
    } else {
      await _drainAndIgnoreStream(response.data?.stream);
      throw Exception('Download failed with status: $statusCode');
    }

    if (respEtag != null && respEtag.isNotEmpty) {
      task.etag = respEtag;
    }
    if (respLastModified != null && respLastModified.isNotEmpty) {
      task.lastModified = respLastModified;
    }

    final stream = response.data?.stream;
    if (stream == null) {
      throw Exception('响应数据流为空');
    }

    IOSink? sink;
    try {
      sink = tempFile.openWrite(
        mode: appendMode ? FileMode.append : FileMode.write,
      );
    } on FileSystemException {
      // Fall back to app support directory if target directory rejects writes.
      final fallbackDir = await _getFallbackDirectory();
      task.savePath = p.join(fallbackDir.path, task.filename);
      task.tempPath = '${task.savePath}.part';
      final fallbackTemp = File(task.tempPath);
      if (appendMode && tempFile.existsSync() && !fallbackTemp.existsSync()) {
        await tempFile.copy(task.tempPath);
      }
      sink = fallbackTemp.openWrite(
        mode: appendMode ? FileMode.append : FileMode.write,
      );
    }

    final completer = Completer<void>();
    late StreamSubscription<List<int>> subscription;
    DateTime lastUiNotify = DateTime.fromMillisecondsSinceEpoch(0);
    DateTime lastPersist = DateTime.now();

    void handleCancel() {
      if (!completer.isCompleted) {
        completer.completeError(
          DioException.requestCancelled(
            requestOptions: response.requestOptions,
            reason: task.cancelToken?.cancelError?.error ?? 'Cancelled',
          ),
        );
      }
    }

    task.cancelToken?.whenCancel.then((_) => handleCancel());

    subscription = stream.listen(
      (chunk) {
        if (task.cancelToken?.isCancelled ?? false) return;
        sink!.add(chunk);
        existingBytes += chunk.length;
        task.receivedBytes = existingBytes;
        if (task.totalBytes > 0) {
          task.progress = (existingBytes / task.totalBytes).clamp(0.0, 1.0);
        }

        onProgress(existingBytes, task.totalBytes);

        final now = DateTime.now();
        if (now.difference(lastUiNotify).inMilliseconds >= 100) {
          lastUiNotify = now;
          task.updatedAt = now;
          _notifyTaskListeners(task);
          if (task.totalBytes > 0) {
            NotificationHelper.showDownloadNotification(
              filename: task.filename,
              progress: task.progress,
            );
          }
        }
        if (now.difference(lastPersist).inSeconds >= 2) {
          lastPersist = now;
          _savePersistedTasks();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      cancelOnError: true,
    );

    try {
      await completer.future;
    } finally {
      try {
        await subscription.cancel();
      } catch (_) {}
      try {
        await sink.flush();
      } catch (_) {}
      try {
        await sink.close();
      } catch (_) {}
    }

    if (task.cancelToken?.isCancelled ?? false) {
      if (task.cancelReason == 'cancel' || task.status == 'cancelled') {
        await cancelTask(task);
        throw DownloadCancelledException();
      }
      task.status = 'paused';
      final activeTemp = File(task.tempPath);
      if (activeTemp.existsSync()) {
        task.receivedBytes = activeTemp.lengthSync();
        if (task.totalBytes > 0) {
          task.progress = (task.receivedBytes / task.totalBytes).clamp(0.0, 1.0);
        }
      }
      task.updatedAt = DateTime.now();
      _notifyTaskListeners(task);
      await _savePersistedTasks();
      NotificationHelper.showDownloadNotification(
        filename: task.filename,
        progress: task.progress,
        isPaused: true,
      );
      throw DownloadPausedException();
    }

    final activeTemp = File(task.tempPath);
    final finalBytes = activeTemp.existsSync()
        ? activeTemp.lengthSync()
        : existingBytes;
    if (task.totalBytes > 0 && finalBytes < task.totalBytes) {
      task.receivedBytes = finalBytes;
      task.progress = (finalBytes / task.totalBytes).clamp(0.0, 1.0);
      throw Exception('下载中断，已接收 $finalBytes / ${task.totalBytes} 字节');
    }

    return await _finalizeDownload(task, activeTemp);
  }

  static Future<String> _finalizeDownload(
    DownloadTask task,
    File tempFile,
  ) async {
    final saveFile = File(task.savePath);
    if (saveFile.existsSync()) {
      await saveFile.delete();
    }
    try {
      await tempFile.rename(task.savePath);
    } catch (_) {
      await tempFile.copy(task.savePath);
      if (tempFile.existsSync()) {
        await tempFile.delete();
      }
    }

    task.status = 'completed';
    task.progress = 1.0;
    task.errorMessage = null;
    task.updatedAt = DateTime.now();
    activeTasks.remove(task);
    _notifyTaskListeners(task);
    await _savePersistedTasks();

    NotificationHelper.showDownloadNotification(
      filename: task.filename,
      progress: 1.0,
      filePath: task.savePath,
      isCompleted: true,
    );

    if (Platform.isAndroid) {
      try {
        WallpaperService.scanFile(task.savePath);
      } catch (_) {}
    }

    await registerDownload(task.savePath);
    return task.savePath;
  }

  static int _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null || contentRange.isEmpty) return 0;
    final slashIndex = contentRange.lastIndexOf('/');
    if (slashIndex < 0 || slashIndex + 1 >= contentRange.length) return 0;
    final totalStr = contentRange.substring(slashIndex + 1).trim();
    if (totalStr == '*') return 0;
    return int.tryParse(totalStr) ?? 0;
  }

  static Future<void> _drainAndIgnoreStream(Stream<List<int>>? stream) async {
    if (stream == null) return;
    try {
      await stream.drain<void>();
    } catch (_) {}
  }

  static String _formatErrorMessage(Object error) {
    final raw = error.toString();
    if (raw.startsWith('Exception: ')) {
      return raw.substring('Exception: '.length);
    }
    return raw;
  }
}
