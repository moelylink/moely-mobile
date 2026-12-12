import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:mobile/services/settings_service.dart';
import 'package:mobile/utils/download_helper.dart';

class FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory supportDir;
  final Directory docsDir;

  FakePathProviderPlatform(this.supportDir, this.docsDir);

  @override
  Future<String?> getApplicationSupportPath() async => supportDir.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => docsDir.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory tempRoot;
  late Directory supportDir;
  late Directory downloadDir;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('download_helper_test_');
    supportDir = Directory('${tempRoot.path}/support')..createSync();
    downloadDir = Directory('${tempRoot.path}/downloads')..createSync();
    PathProviderPlatform.instance = FakePathProviderPlatform(
      supportDir,
      downloadDir,
    );
    await AppSettings.instance.init();
    AppSettings.instance.setDownloadPath(downloadDir.path);
    DownloadHelper.activeTasks.clear();
  });

  tearDown(() async {
    for (final task in List<DownloadTask>.from(DownloadHelper.activeTasks)) {
      await DownloadHelper.cancelTask(task);
    }
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  test('Pause and resume sends HTTP Range and completes intact file', () async {
    final payload = List<int>.generate(64 * 1024, (i) => i % 251);
    final receivedRanges = <String?>[];
    final firstChunkSent = Completer<void>();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      receivedRanges.add(rangeHeader);

      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final start = int.parse(
          rangeHeader.substring('bytes='.length).split('-').first,
        );
        final slice = payload.sublist(start);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${payload.length - 1}/${payload.length}',
        );
        req.response.headers.set(HttpHeaders.contentLengthHeader, slice.length);
        req.response.headers.set(HttpHeaders.etagHeader, '"test-etag-1"');
        req.response.add(slice);
        await req.response.close();
      } else {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set(
          HttpHeaders.contentLengthHeader,
          payload.length,
        );
        req.response.headers.set(HttpHeaders.etagHeader, '"test-etag-1"');
        // Send first 16 KB, then hold stream open until paused.
        req.response.add(payload.sublist(0, 16 * 1024));
        await req.response.flush();
        if (!firstChunkSent.isCompleted) {
          firstChunkSent.complete();
        }
        await Future<void>.delayed(const Duration(seconds: 5));
        try {
          req.response.add(payload.sublist(16 * 1024));
          await req.response.close();
        } catch (_) {}
      }
    });

    try {
      final url = 'http://127.0.0.1:${server.port}/test_image.png';
      const filename = 'range_resume.png';
      DownloadTask? createdTask;

      final downloadFuture = DownloadHelper.downloadImage(
        url,
        filename,
        onTaskCreated: (task) => createdTask = task,
        onProgress: (_, _) {},
      );

      await firstChunkSent.future;
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(createdTask, isNotNull);
      DownloadHelper.pauseTask(createdTask!);

      await expectLater(
        downloadFuture,
        throwsA(isA<DownloadPausedException>()),
      );

      expect(createdTask!.status, 'paused');
      final partFile = File('${downloadDir.path}/$filename.part');
      expect(partFile.existsSync(), isTrue);
      expect(partFile.lengthSync(), 16 * 1024);

      final doneCompleter = Completer<void>();
      DownloadHelper.resumeTask(createdTask!, onDone: doneCompleter.complete);
      await doneCompleter.future;

      final finalFile = File('${downloadDir.path}/$filename');
      expect(finalFile.existsSync(), isTrue);
      expect(partFile.existsSync(), isFalse);
      expect(finalFile.readAsBytesSync(), payload);
      expect(receivedRanges.length, 2);
      expect(receivedRanges.last, 'bytes=16384-');
      expect(DownloadHelper.activeTasks, isEmpty);
    } finally {
      await server.close(force: true);
    }
  });

  test('Cancel deletes partial file and removes active task', () async {
    final payload = List<int>.generate(32 * 1024, (i) => i % 200);
    final firstChunkSent = Completer<void>();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(HttpHeaders.contentLengthHeader, payload.length);
      req.response.add(payload.sublist(0, 8 * 1024));
      await req.response.flush();
      if (!firstChunkSent.isCompleted) {
        firstChunkSent.complete();
      }
      await Future<void>.delayed(const Duration(seconds: 5));
      try {
        await req.response.close();
      } catch (_) {}
    });

    try {
      final url = 'http://127.0.0.1:${server.port}/cancel_image.png';
      const filename = 'cancel_test.png';
      DownloadTask? createdTask;

      final downloadFuture = DownloadHelper.downloadImage(
        url,
        filename,
        onTaskCreated: (task) => createdTask = task,
        onProgress: (_, _) {},
      );

      await firstChunkSent.future;
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await DownloadHelper.cancelTask(createdTask!);
      await expectLater(
        downloadFuture,
        throwsA(isA<DownloadCancelledException>()),
      );

      final partFile = File('${downloadDir.path}/$filename.part');
      final finalFile = File('${downloadDir.path}/$filename');
      expect(partFile.existsSync(), isFalse);
      expect(finalFile.existsSync(), isFalse);
      expect(DownloadHelper.activeTasks, isEmpty);
    } finally {
      await server.close(force: true);
    }
  });

  test(
    'Server returning 200 on resume resets partial file cleanly without corruption',
    () async {
      final payload = List<int>.generate(24 * 1024, (i) => (i * 7) % 256);
      int requestCount = 0;
      final firstChunkSent = Completer<void>();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest req) async {
        requestCount++;
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set(
          HttpHeaders.contentLengthHeader,
          payload.length,
        );
        if (requestCount == 1) {
          req.response.add(payload.sublist(0, 4 * 1024));
          await req.response.flush();
          if (!firstChunkSent.isCompleted) {
            firstChunkSent.complete();
          }
          await Future<void>.delayed(const Duration(seconds: 5));
          try {
            await req.response.close();
          } catch (_) {}
        } else {
          req.response.add(payload);
          await req.response.close();
        }
      });

      try {
        final url = 'http://127.0.0.1:${server.port}/no_range.jpg';
        const filename = 'no_range.jpg';
        DownloadTask? createdTask;

        final downloadFuture = DownloadHelper.downloadImage(
          url,
          filename,
          onTaskCreated: (task) => createdTask = task,
          onProgress: (_, _) {},
        );

        await firstChunkSent.future;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        DownloadHelper.pauseTask(createdTask!);
        await expectLater(
          downloadFuture,
          throwsA(isA<DownloadPausedException>()),
        );

        final doneCompleter = Completer<void>();
        DownloadHelper.resumeTask(createdTask!, onDone: doneCompleter.complete);
        await doneCompleter.future;

        final finalFile = File('${downloadDir.path}/$filename');
        expect(finalFile.existsSync(), isTrue);
        expect(finalFile.readAsBytesSync(), payload);
      } finally {
        await server.close(force: true);
      }
    },
  );

  test('five parallel registry updates keep all files', () async {
    final paths = [for (int i = 0; i < 5; i++) '${downloadDir.path}/$i.jpg'];
    await Future.wait(paths.map(DownloadHelper.registerDownload));
    final results = await DownloadHelper.getRegisteredDownloads();
    expect(results.map((r) => r['path']), unorderedEquals(paths));
    await Future.wait(paths.take(3).map(DownloadHelper.unregisterDownload));
    expect((await DownloadHelper.getRegisteredDownloads()).length, 2);
  });

  test(
    'changed URL replaces failed task and deletes its partial file',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final paths = <String>[];
      server.listen((req) async {
        paths.add(req.uri.path);
        req.response.write(req.uri.path);
        await req.response.close();
      });
      final part = File('${downloadDir.path}/change.png.part')
        ..writeAsStringSync('partial');
      DownloadHelper.activeTasks.add(
        DownloadTask(
          url: '$base/old',
          filename: 'change.png',
          status: 'failed',
          tempPath: part.path,
        ),
      );
      final file = await DownloadHelper.downloadImage(
        '$base/new',
        'change.png',
        onProgress: (_, _) {},
      );
      expect(paths, ['/new']);
      expect(File(file).readAsStringSync(), '/new');
      expect(part.existsSync(), false);
      expect(
        (await DownloadHelper.getRegisteredDownloads()).single['path'],
        file,
      );
    },
  );

  test(
    'immediate resume waits for file flush and uses the next request',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      int requests = 0;
      final first = Completer<void>();
      final done = Completer<void>();
      final data = List<int>.generate(32768, (i) => i % 253);
      server.listen((req) async {
        requests++;
        req.response.contentLength = data.length;
        if (requests == 1) {
          req.response.add(data.sublist(0, 16384));
          await req.response.flush();
          return;
        }
        req.response.add(data);
        await req.response.close();
      });
      final future = DownloadHelper.downloadImage(
        'http://127.0.0.1:${server.port}/slow',
        'fast.png',
        onProgress: (_, _) {
          if (!first.isCompleted) first.complete();
        },
      );
      await first.future;
      final task = DownloadHelper.getTaskByFilename('fast.png')!;
      DownloadHelper.pauseTask(task);
      DownloadHelper.resumeTask(task, onDone: done.complete);
      await expectLater(future, throwsA(isA<DownloadPausedException>()));
      await done.future.timeout(const Duration(seconds: 5));
      expect(task.status, 'completed');
      expect(requests, 2);
      expect(File(task.savePath).readAsBytesSync(), data);
    },
  );

  test('bad 206 offset cannot produce a completed file', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      req.response.statusCode = 206;
      req.response.headers.set('Content-Range', 'bytes 1-2/3');
      req.response.add([1, 2]);
      await req.response.close();
    });
    await expectLater(
      DownloadHelper.downloadImage(
        'http://127.0.0.1:${server.port}/invalid',
        'invalid.jpg',
        onProgress: (_, _) {},
      ),
      throwsException,
    );
    expect(File('${downloadDir.path}/invalid.jpg').existsSync(), false);
    expect(DownloadHelper.activeTasks.single.status, 'failed');
  });

  test('failed registration retries without downloading twice', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    int requests = 0;
    server.listen((req) async {
      requests++;
      req.response.write('saved');
      await req.response.close();
    });
    final registry = File(
      '${supportDir.path}/downloads_cache/downloads_registry.json',
    );
    await registry.parent.create(recursive: true);
    await registry.writeAsString('invalid JSON');
    final url = 'http://127.0.0.1:${server.port}/register';
    await expectLater(
      DownloadHelper.downloadImage(url, 'pending.jpg', onProgress: (_, _) {}),
      throwsFormatException,
    );
    final task = DownloadHelper.activeTasks.single;
    expect(task.pendingRegistration, true);
    expect(File(task.savePath).readAsStringSync(), 'saved');
    await registry.writeAsString('[]');
    await DownloadHelper.downloadImage(
      url,
      'pending.jpg',
      onProgress: (_, _) {},
    );
    expect(requests, 1);
    expect(
      (await DownloadHelper.getRegisteredDownloads()).single['path'],
      task.savePath,
    );
  });

  test('cancelling a pending resume cannot restart the transfer', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    int requests = 0;
    server.listen((req) async {
      requests++;
      req.response.contentLength = 32768;
      req.response.add(List.filled(16384, 1));
      await req.response.flush();
    });
    final progress = Completer<void>();
    final f = DownloadHelper.downloadImage(
      'http://127.0.0.1:${server.port}/cancel',
      'cancel.png',
      onProgress: (_, _) {
        if (!progress.isCompleted) progress.complete();
      },
    );
    await progress.future;
    final task = DownloadHelper.activeTasks.single;
    DownloadHelper.pauseTask(task);
    DownloadHelper.resumeTask(task, onDone: () => fail('Unexpected resume'));
    await DownloadHelper.cancelTask(task);
    await expectLater(f, throwsA(isA<DownloadCancelledException>()));
    expect(requests, 1);
    expect(File(task.tempPath).existsSync(), false);
    expect(DownloadHelper.activeTasks, isEmpty);
  });
}
