import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/favorites_cache.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'download_helper_test.dart' show FakePathProviderPlatform;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PathProviderPlatform platform;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('favorites_test_');
    platform = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProviderPlatform(root, root);
  });

  tearDown(() async {
    PathProviderPlatform.instance = platform;
    await root.delete(recursive: true);
  });

  Future<void> seed(FavoritesCache cache) async {
    await File('${cache.directory.path}/favorites.json').writeAsString('[]');
  }

  test('unowned favorites never become the next user’s favorites', () async {
    final legacy = File('${root.path}/favorites_cache/favorites.json');
    await legacy.create(recursive: true);
    await legacy.writeAsString('[{"id":1}]');
    final cache = await FavoritesCache.open('a');
    expect(await cache.read(), isNull);
    await expectLater(FavoritesCache.open(''), throwsArgumentError);
    await expectLater(FavoritesCache.open('../b'), throwsArgumentError);
    expect(() => cache.image('../bad'), throwsArgumentError);
  });

  test(
    'late edits and preview deletion stay in the original account',
    () async {
      final a = await FavoritesCache.open('a');
      final b = await FavoritesCache.open('b');
      for (final cache in [a, b]) {
        await seed(cache);
        await cache.add({'id': 1, 'url': '/img/42/', 'image': cache.owner});
        await cache.image('1').writeAsString(cache.owner);
      }
      await a.remove(url: '/img/42/', thumbnail: 'a');
      expect(await a.read(), isEmpty);
      expect(await a.image('1').exists(), isFalse);
      expect((await b.read())!.single['image'], 'b');
      expect(await b.image('1').readAsString(), 'b');
    },
  );

  test(
    'overlapping edits across handles do not lose unrelated bookmarks',
    () async {
      final first = await FavoritesCache.open('a');
      final second = await FavoritesCache.open('a');
      await seed(first);
      await Future.wait([
        first.add({'id': 1}),
        second.add({'id': 2}),
        first.add({'id': 3}),
        second.remove(id: '2'),
      ]);
      expect((await first.read())!.map((row) => row['id']), [3, 1]);
    },
  );
}
