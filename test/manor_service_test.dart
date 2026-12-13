import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/kanban_service.dart';
import 'package:mobile/services/manor_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'download_helper_test.dart' show FakePathProviderPlatform;

class TestCloud extends ManorCloud {
  DateTime now = DateTime.utc(2026, 1, 1, 4);
  final rows = <String, ManorData>{};
  final calls = <String>[];
  final receipts = <String, ManorData>{};
  bool offline = false, loseReply = false;
  int claims = 0;
  Completer<void>? block;
  Completer<void>? started;

  ManorData row(String owner) => rows.putIfAbsent(
    owner,
    () => {
      'user_id': owner,
      'level': owner == 'a' ? 9 : 1,
      'feed_stock': 200,
      'exp': 0,
      'current_skin': owner == 'a' ? 'salary' : 'capoo',
      'updated_at': now.toIso8601String(),
      'unlocked_skins': [owner == 'a' ? 'salary' : 'capoo'],
    },
  );

  @override
  Future<ManorData?> read(String owner) async {
    if (offline) throw const SocketException('offline');
    final value = rows[owner];
    return value == null ? null : {...value};
  }

  @override
  Future<ManorData> claim(String owner) async {
    claims++;
    return {...row(owner)};
  }

  @override
  Future<ManorData> submit(
    String owner,
    ManorAction action,
    String? stamp, {
    required bool resolve,
  }) async {
    calls.add(action.type);
    if (started?.isCompleted == false) started!.complete();
    await block?.future;
    if (offline) throw const SocketException('offline');
    final data = row(owner);
    if (receipts.containsKey(action.id))
      return {
        ...receipts[action.id]!,
        'state': {...data},
      };
    if (resolve)
      return {
        'status': 'cancelled',
        'state': {...data},
      };
    final result = <String, dynamic>{
      'status': 'ok',
      'applied_at': now.toIso8601String(),
    };
    switch (action.type) {
      case 'wallpaper':
        data['feed_stock'] += 50;
      case 'feed':
        data['feed_stock'] -= 100;
      case 'finish_meal':
        data['exp'] += 10;
      case 'touch':
        data['exp'] += action.payload['xp'];
      case 'study':
      case 'sleep':
        result['steps'] = action.payload['steps'];
        final steps = result['steps'] as int;
        final paired = steps + (data['carry'] as int? ?? 0);
        final earned = action.type == 'study' ? paired ~/ 2 : steps;
        result['earned_tenths'] = earned;
        if (action.type == 'study') data['carry'] = paired % 2;
        data['collected_stars'] =
            (((data['collected_stars'] ?? 0) * 10).floor() + earned) / 10;
        if (action.type == 'study') data['feed_stock'] -= result['steps'] * 5;
      case 'wheel':
        data['feed_stock'] -= 50;
        result['index'] = 1;
    }
    receipts[action.id] = result;
    if (loseReply) {
      loseReply = false;
      throw const SocketException('lost');
    }
    return {
      ...result,
      'state': {...data},
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestCloud cloud;
  late KanbanService service;
  late Directory root;
  Future<void> login(String name) async {
    await service.switchAccount(name);
    await service.pullFromCloud();
  }

  Future<void> restart() async {
    await service.switchAccount('');
    service.dispose();
    service = KanbanService.testing(cloud, () => cloud.now);
    await login('a');
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('manor_');
    PathProviderPlatform.instance = FakePathProviderPlatform(root, root);
    cloud = TestCloud();
    service = KanbanService.testing(cloud, () => cloud.now);
  });
  tearDown(() async {
    await service.switchAccount('');
    service.dispose();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'read failure cannot create a new account or overwrite cloud state',
    () async {
      cloud.offline = true;
      await login('a');
      expect(service.status, ManorStatus.offline);
      expect(await service.claimStarterSkinIfNeeded(), isNull);
      expect(cloud.claims, 0);
      cloud.offline = false;
      await service.pullFromCloud(force: true);
      expect(service.status, ManorStatus.notFound);
      await service.wallpaperReward('a', 'before');
      expect(service.pendingFeed, 50);
      expect(await service.claimStarterSkinIfNeeded(), 'salary');
      await service.pushToCloud();
      expect(service.feedStock, 250);
      expect(await service.claimStarterSkinIfNeeded(), isNull);
      expect(cloud.claims, 1);
    },
  );
  test('accounts do not share assets or delayed replies', () async {
    cloud.row('a');
    cloud.row('b');
    await login('a');
    expect(service.level, 9);
    cloud.block = Completer();
    cloud.started = Completer();
    final old = service.feedMascot();
    await cloud.started!.future;
    final switching = login('b');
    expect(service.level, 1);
    cloud.block!.complete();
    await old;
    await switching;
    expect(service.unlockedSkins, ['capoo']);
    expect(service.currentState, KanbanState.idle);
    expect(service.feedStock, 200);
    expect(cloud.row('b')['level'], 1);
  });
  test('in-flight sync cannot discard the next reward', () async {
    cloud.row('a');
    await login('a');
    cloud.block = Completer();
    cloud.started = Completer();
    await service.wallpaperReward('a', 'one');
    await cloud.started!.future;
    final next = service.wallpaperReward('a', 'two');
    cloud.block!.complete();
    await next;
    await service.pushToCloud();
    expect(service.feedStock, 300);
    expect(service.pendingFeed, 0);
  });
  test(
    'online debit with a lost response restores one timer and one reward',
    () async {
      cloud.row('a');
      await login('a');
      cloud.loseReply = true;
      expect(await service.feedMascot(), false);
      await restart();
      expect(service.currentState, KanbanState.eating);
      expect(service.feedStock, 100);
      cloud.now = cloud.now.add(const Duration(hours: 1));
      await service.pullFromCloud(force: true);
      await restart();
      expect(service.exp, 10);
      expect(service.currentState, KanbanState.idle);
      expect(cloud.calls.where((a) => a == 'finish_meal').length, 1);
    },
  );
  test(
    'offline earnings persist and cannot be spent until confirmed',
    () async {
      cloud.row('a');
      await login('a');
      cloud.offline = true;
      await service.pullFromCloud(force: true);
      await service.wallpaperReward('a', 'offline');
      await restart();
      expect(service.pendingFeed, 50);
      expect(await service.feedMascot(), false);
      expect(await service.spinLuckyWheel(), isNull);
      cloud.offline = false;
      await service.pullFromCloud(force: true);
      expect(service.feedStock, 250);
      expect(service.pendingFeed, 0);
    },
  );
  test(
    'sleep stops at the first 06:00 and study keeps its remainder',
    () async {
      cloud.row('b');
      await login('b');
      await service.updateState(KanbanState.studying);
      cloud.now = cloud.now.add(const Duration(minutes: 17));
      await service.pullFromCloud(force: true);
      expect(service.feedStock, 195);
      cloud.now = cloud.now.add(const Duration(minutes: 7));
      await service.pullFromCloud(force: true);
      expect(service.feedStock, 190);
      await service.updateState(KanbanState.idle);
      cloud.now = DateTime.utc(2026, 1, 1, 16);
      await service.updateState(KanbanState.sleeping);
      cloud.now = cloud.now.add(const Duration(days: 2));
      await service.pullFromCloud(force: true);
      expect(service.currentState, KanbanState.idle);
      expect(service.collectedStars, closeTo(1.1, 1e-9));
    },
  );
  test(
    'touch cap survives restart and wheel settles without animation',
    () async {
      cloud.row('a');
      await login('a');
      for (int i = 0; i < 12; i++) {
        await service.touchMascot();
      }
      await restart();
      expect(service.dailyTouchExp, 10);
      expect(service.exp, 10);
      expect((await service.spinLuckyWheel())?['index'], 1);
      expect(service.feedStock, 150);
    },
  );

  test('offline meal completion is paid once after restart', () async {
    cloud.row('a');
    await login('a');
    await service.feedMascot();
    cloud.offline = true;
    await service.pullFromCloud(force: true);
    cloud.now = cloud.now.add(const Duration(hours: 2));
    service.checkProgress();
    await service.touchMascot();
    expect(service.currentState, KanbanState.idle);
    expect(service.exp, 0);
    cloud.offline = false;
    await restart();
    expect(cloud.calls.where((v) => v == 'finish_meal').length, 1);
    expect(service.exp, 10 + service.dailyTouchExp);
  });
  test(
    'reward completion while logged in as B is delivered only to A',
    () async {
      cloud.row('a');
      cloud.row('b');
      await login('b');
      await service.wallpaperReward('a', 'late');
      expect(service.feedStock, 200);
      await login('a');
      expect(service.feedStock, 250);
      expect(cloud.row('b')['feed_stock'], 200);
    },
  );

  test('switching during settlement charges each interval only once', () async {
    cloud.row('b');
    await login('b');
    await service.updateState(KanbanState.studying);
    cloud.now = cloud.now.add(const Duration(minutes: 12));
    cloud.block = Completer();
    cloud.started = Completer();
    service.checkProgress();
    await cloud.started!.future.timeout(const Duration(seconds: 4));
    final stop = service.updateState(KanbanState.idle);
    cloud.block!.complete();
    expect(await stop, isTrue);
    expect(cloud.calls.where((a) => a == 'study'), hasLength(1));
    expect(service.currentState, KanbanState.idle);
    expect(service.feedStock, 195);
    expect(service.collectedStars, 0);
    expect(service.starBalanceText, '0.0');
    await service.updateState(KanbanState.studying);
    cloud.now = cloud.now.add(const Duration(minutes: 12));
    await service.updateState(KanbanState.idle);
    expect(service.collectedStars, 0.1);
    expect(service.feedStock, 190);
  });

  test(
    'legacy star balances are floored before display and spending',
    () async {
      cloud.row('b')['collected_stars'] = 1.99;
      await login('b');
      expect(service.collectedStars, 1.9);
      expect(service.starBalanceText, '1.9');
    },
  );

  test(
    'late background wallpaper rewards respect the original account and day',
    () async {
      cloud.row('a');
      cloud.row('b');
      await login('b');
      for (int i = 1; i <= 3; i++) {
        await service.wallpaperReward('b', 'id$i');
        await service.pushToCloud();
      }
      await login('a');
      await service.wallpaperReward('b', 'id4');
      await login('b');
      expect(service.feedStock, 350);
      expect(service.dailyWallpaperRewards, 3);
      await login('a');
      cloud.now = cloud.now.add(const Duration(days: 1));
      await service.wallpaperReward('b', 'id5');
      await login('b');
      expect(service.feedStock, 400);
      expect(service.dailyWallpaperRewards, 1);
    },
  );
}
