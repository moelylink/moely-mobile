import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/history_helper.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'download_helper_test.dart' show FakePathProviderPlatform;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory images;
  Future<File> preview(String id) =>
      File('${images.path}/$id.jpg').writeAsBytes([42]);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('history_');
    PathProviderPlatform.instance = FakePathProviderPlatform(root, root);
    images = await HistoryHelper.getHistoryImagesDir();
  });
  tearDown(() async {
    await HistoryHelper.clearHistory();
    root.deleteSync(recursive: true);
  });
  test(
    'parallel visits remain ordered, eviction removes only history files',
    () async {
      final old = await preview('0');
      await Future.wait([
        for (int i = 0; i <= 100; i++) HistoryHelper.addToHistory('$i', ''),
      ]);
      final list = await HistoryHelper.getHistory();
      expect(list.length, 100);
      expect(list.first.id, '100');
      expect(list.last.id, '1');
      expect(old.existsSync(), false);
      final file = await preview('1');
      await HistoryHelper.deleteItems({'1', '2'});
      expect(file.existsSync(), false);
      expect((await HistoryHelper.getHistory()).length, 98);
    },
  );
  test(
    'undo merges recent visits and cannot resurrect cleared history',
    () async {
      await HistoryHelper.addToHistory('a', '');
      final item = (await HistoryHelper.getHistory()).single;
      final image = await preview('a');
      await HistoryHelper.deleteHistoryItem('a');
      await HistoryHelper.addToHistory('b', '');
      await HistoryHelper.restore(item);
      expect((await HistoryHelper.getHistory()).map((e) => e.id), ['b', 'a']);
      expect(image.existsSync(), true);
      final favorite = File('${images.parent.path}/a.jpg')
        ..writeAsStringSync('favorite');
      await HistoryHelper.deleteHistoryItem('a');
      await HistoryHelper.clearHistory();
      await HistoryHelper.restore(item);
      expect(await HistoryHelper.getHistory(), isEmpty);
      expect(image.existsSync(), false);
      expect(favorite.existsSync(), true);
    },
  );
}
