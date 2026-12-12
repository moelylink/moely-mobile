import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/local_store.dart';
import 'auth_service.dart';
import 'manor_store.dart';
import 'widget_service.dart';

enum KanbanState { idle, studying, sleeping, eating }

class GourmetItem {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  final String imagePath;
  final Color color;
  final double starReward;

  const GourmetItem({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.imagePath,
    required this.color,
    this.starReward = 0.1,
  });
}

class KanbanService extends ChangeNotifier with WidgetsBindingObserver {
  static final KanbanService instance = KanbanService._();
  static const MethodChannel _widgetChannel = MethodChannel(
    'link.moely.mobile/widget',
  );
  KanbanState _currentState = KanbanState.idle;
  static const int dailyWallpaperRewardLimit = 3;
  int _dailyTouches = 0;
  int _dailyTouchExp = 0;
  int _dailyWallpaperRewards = 0;
  String _lastTouchDate = '';
  String _currentBubbleText = '你好呀，今天又是美好的一天！';

  // Moe Manor properties
  int _feedStock = 0;
  int _currentBowlFeed = 0; // Current feed in bowl (0, 100, or 200)
  int _speedCardCount = 0; // Speed-up cards in bag
  int _doubleFeedCardCount = 0; // Double-feed cards in bag
  double _collectedStars = 0.0;
  int _level = 1;
  int _exp = 0;

  // Gourmet inventory: map of gourmet ID to count
  static const List<GourmetItem> allGourmets = [
    GourmetItem(
      id: 'fish',
      name: '香酥小鱼干',
      description: '萌哩最爱的小鱼干，香脆爽口',
      icon: Icons.set_meal_rounded,
      imagePath: 'assets/gourmet/fish.png',
      color: Color(0xFF38BDF8),
    ),
    GourmetItem(
      id: 'pudding',
      name: '焦糖布丁',
      description: 'Q弹嫩滑，奶香浓郁的小甜点',
      icon: Icons.bakery_dining_rounded,
      imagePath: 'assets/gourmet/pudding.png',
      color: Color(0xFFFBBF24),
    ),
    GourmetItem(
      id: 'cake',
      name: '草莓小蛋糕',
      description: '松软香甜的草莓夹心蛋糕',
      icon: Icons.cake_rounded,
      imagePath: 'assets/gourmet/cake.png',
      color: Color(0xFFF43F5E),
    ),
    GourmetItem(
      id: 'burger',
      name: '萌哩小汉堡',
      description: '肉饼厚实多汁的美味汉堡',
      icon: Icons.lunch_dining_rounded,
      imagePath: 'assets/gourmet/burger.png',
      color: Color(0xFFF97316),
      starReward: 0.2,
    ),
    GourmetItem(
      id: 'sushi',
      name: '三文鱼手握',
      description: '鲜美肥嫩的日料手握寿司',
      icon: Icons.dinner_dining_rounded,
      imagePath: 'assets/gourmet/sushi.png',
      color: Color(0xFFFB7185),
    ),
    GourmetItem(
      id: 'cookie',
      name: '奶油曲奇饼',
      description: '酥香可口的手工黄油曲奇',
      icon: Icons.cookie_rounded,
      imagePath: 'assets/gourmet/cookie.png',
      color: Color(0xFFA16207),
      starReward: 0.2,
    ),
  ];

  Map<String, int> _gourmetInventory = {'fish': 2, 'pudding': 1, 'cake': 1};
  String _lastClaimDate = '';
  DateTime? _eatingEndTime;
  DateTime? _stateStartTime;
  static const List<String> allSkins = [
    'capoo',
    'siamese',
    'salary',
    'shuitun',
    'shengnv',
  ];
  static const double skinUnlockCost = 20.0;
  static const double customGalleryUnlockCost = 20.0;

  String _currentSkin = 'capoo';
  List<String> _unlockedSkins = ['capoo'];
  bool _isCustomGalleryUnlocked = false;

  String get currentSkin => _currentSkin;
  List<String> get unlockedSkins => _unlockedSkins;
  bool get isCustomGalleryUnlocked => _isCustomGalleryUnlocked;

  KanbanState get currentState => _currentState;
  int get dailyTouches => _lastTouchDate == _day ? _dailyTouches : 0;
  int get dailyTouchExp => _lastTouchDate == _day ? _dailyTouchExp : 0;
  int get dailyWallpaperRewards =>
      _lastTouchDate == _day ? _dailyWallpaperRewards : 0;
  String get currentBubbleText => _currentBubbleText;

  int get feedStock => _feedStock;
  int get currentBowlFeed => _currentBowlFeed;
  int get speedCardCount => _speedCardCount;
  int get doubleFeedCardCount => _doubleFeedCardCount;
  double get collectedStars => double.parse(_collectedStars.toStringAsFixed(1));
  Map<String, int> get gourmetInventory => Map.unmodifiable(_gourmetInventory);
  int get totalGourmetCount =>
      _gourmetInventory.values.fold(0, (sum, count) => sum + count);
  List<GourmetItem> get ownedGourmets =>
      allGourmets.where((g) => (_gourmetInventory[g.id] ?? 0) > 0).toList();
  int get level => _level;
  int get exp => _exp;
  int get expToNextLevel => 100; // Fixed 100 EXP needed per level
  double get speedMultiplier =>
      1.0 + (_level - 1) * 0.05; // +5% speed boost per level
  DateTime? get eatingEndTime => _eatingEndTime;

  /// Check if pet is hungry (been in idle state for >= 4 hours)
  bool get isHungry =>
      _currentState == KanbanState.idle &&
      _stateStartTime != null &&
      nowTime.difference(_stateStartTime!).inSeconds >= 14400;

  static const int sleepStartHour = 20; // 晚上 20:00 (8:00 PM) 开放入睡
  static const int sleepEndHour = 6; // 早上 06:00 (6:00 AM) 自动醒来

  /// 检查当前是否在允许睡觉的时间段（晚上 20:00 ~ 早上 06:00）
  bool get isSleepTime => isHourInSleepWindow(nowTime.hour);

  static bool isHourInSleepWindow(int hour) {
    return hour >= sleepStartHour || hour < sleepEndHour;
  }

  /// Get the emoji associated with the current state
  String get stateEmoji {
    if (isHungry) return '🥺';
    switch (_currentState) {
      case KanbanState.idle:
        return '😸';
      case KanbanState.studying:
        return '📝';
      case KanbanState.sleeping:
        return '💤';
      case KanbanState.eating:
        return '😋';
    }
  }

  /// 获取当前看板娘状态与皮肤所对应的资源图片路径（供桌面小部件加载使用）
  String get currentPetAssetPath {
    final skin = _currentSkin;
    if (isHungry && _currentState == KanbanState.idle) {
      return 'assets/pet/$skin/hungry.webp';
    }
    switch (_currentState) {
      case KanbanState.idle:
        return 'assets/pet/$skin/play.webp';
      case KanbanState.studying:
        return 'assets/pet/$skin/work.webp';
      case KanbanState.sleeping:
        return 'assets/pet/$skin/sleep.webp';
      case KanbanState.eating:
        return 'assets/pet/$skin/eating.webp';
    }
  }

  /// 趣味大转盘 8 种奖品定义
  static const List<Map<String, dynamic>> wheelPrizes = [
    {'id': 'thanks', 'name': '谢谢惠顾', 'weight': 10},
    {'id': 'feed_50', 'name': '50g饲料', 'weight': 20, 'feed': 50},
    {'id': 'feed_100', 'name': '100g饲料', 'weight': 15, 'feed': 100},
    {'id': 'feed_150', 'name': '150g饲料', 'weight': 15, 'feed': 150},
    {'id': 'feed_200', 'name': '200g饲料', 'weight': 10, 'feed': 200},
    {'id': 'star_1', 'name': '星星*1', 'weight': 10, 'star': 1.0},
    {'id': 'card_speed', 'name': '加速卡', 'weight': 10, 'speedCard': 1},
    {'id': 'card_double', 'name': '加饭卡', 'weight': 10, 'doubleCard': 1},
  ];

  void _touchMessage() {
    // Touch feedback based on state
    List<String> touchQuotes;

    switch (_currentState) {
      case KanbanState.idle:
        touchQuotes = ['唔嗯……摸摸头会变聪明吗？', '好舒服呀，谢谢主人~', '嘿嘿，最喜欢主人了！', '喵呜~ 贴贴！'];
        break;
      case KanbanState.studying:
        touchQuotes = ['呜……正在努力看书呢，别挠我痒痒呀~', '嘘，等我把这页看完再陪你玩哦！', '呀，头发都被揉乱啦~'];
        break;
      case KanbanState.sleeping:
        touchQuotes = ['唔……呼……主人，别捏我脸蛋呀……', 'zZZ……萌哩要抱抱……', '哼咪……梦到吃大餐了嘛……'];
        break;
      case KanbanState.eating:
        touchQuotes = [
          '呜头头……主人揉揉我，吃得更香了！',
          '别挠我呀，萌哩正在认真干饭呢！',
          '唔！嘴里塞满啦，没法说话啦……',
        ];
        break;
    }

    _currentBubbleText = (touchQuotes..shuffle()).first;
  }

  /// Sync the current state text and character image to native Android widget
  Future<void> _syncToNativeWidget() async {
    if (!WidgetService.isPlatformAndroid) return;
    try {
      await _widgetChannel.invokeMethod('updatePetStatus', {
        'owner': _owner,
        'assetPath': currentPetAssetPath,
        'emoji': stateEmoji,
        'bubbleText': _currentBubbleText,
        'skin': _currentSkin,
        'stateIndex': _currentState.index,
        'isHungry': isHungry,
        'level': _level,
        'exp': _exp,
        'feedStock': _feedStock,
        'collectedStars': collectedStars.toStringAsFixed(1),
      });
    } on PlatformException catch (e) {
      debugPrint('Failed to sync pet status to native widget: ${e.message}');
    }
  }

  final ManorCloud _cloud;
  final DateTime Function() _clock;
  KanbanService._() : _cloud = ManorCloud(), _clock = DateTime.now;
  @visibleForTesting
  KanbanService.testing(this._cloud, this._clock);

  final _queue = SerialQueue();
  int _epoch = 0;
  String _owner = '';
  ManorStore? _store;
  ManorData? _cache;
  List<ManorAction> _pending = [];
  Timer? _retry;
  Timer? _activityTimer;
  DateTime? _lastRead;
  Future<void>? _read;
  String? _meal;
  bool _busy = false;
  bool _checking = false;
  bool _registered = false;
  ManorStatus _status = ManorStatus.unauthorized;
  ManorStatus get status => _status;
  bool get busy => _busy;
  String get owner => _owner;
  int get pendingFeed =>
      50 * _pending.where((a) => a.type == 'wallpaper').length;
  bool get hasClaimedStarterSkin => _cache != null;
  // UTC+8 wall clock, independent of the device time zone.
  DateTime get nowTime => _clock().toUtc().add(const Duration(hours: 8));
  String get _day => nowTime.toIso8601String().substring(0, 10);
  bool get canClaimDailyFeed => _lastClaimDate != _day;
  String? _warning;
  String? get warning => _warning;
  static const _offline = '当前处于离线状态，请联网后操作';
  static const _timeout = Duration(seconds: 12);

  Future<void> init() async {
    if (_registered) return;
    _registered = true;
    AuthService.instance.addListener(_onAuthStatusChanged);
    WidgetsBinding.instance.addObserver(this);
    final root = await getApplicationSupportDirectory();
    final legacy = File('${root.path}/settings/kanban_settings.json');
    try {
      if (await legacy.exists()) await legacy.delete();
    } on FileSystemException {
      debugPrint('Legacy manor cache was ignored');
    }
    await switchAccount(AuthService.instance.userId, initial: true);
  }

  void _onAuthStatusChanged() {
    final id = AuthService.instance.userId;
    if (id != _owner) {
      unawaited(switchAccount(id));
    } else if (id.isNotEmpty) {
      unawaited(pullFromCloud(force: true));
    }
  }

  Future<void> switchAccount(String user, {bool initial = false}) async {
    if (user == _owner && !initial && _store != null) return;
    final epoch = ++_epoch;
    _retry?.cancel();
    _activityTimer?.cancel();
    _owner = user;
    _read = null;
    _lastRead = null;
    _store = null;
    _pending = [];
    _warning = null;
    _busy = false;
    _checking = false;
    _restoreActivity({});
    _assets(null);
    _status = user.isEmpty ? ManorStatus.unauthorized : ManorStatus.loading;
    _publish();
    if (user.isEmpty) return;
    await _guard(epoch, () async {
      final store = await ManorStore.open(user);
      final cache = await store.read('cache') as ManorData?;
      final activity = await store.read('activity') as ManorData?;
      final pending = await store.pending();
      if (epoch != _epoch) return;
      _store = store;
      _pending = pending;
      _restoreActivity(activity ?? {});
      if (cache?['user_id'] == user) _assets(cache);
      _publish();
    });
    if (epoch != _epoch || _store == null) return;
    unawaited(
      pullFromCloud().then((_) {
        if (epoch == _epoch) return syncPendingWidgetActions();
      }),
    );
  }

  void _assets(ManorData? data) {
    _cache = data;
    _feedStock = data?['feed_stock'] ?? 0;
    _speedCardCount = data?['speed_card_count'] ?? 0;
    _doubleFeedCardCount = data?['double_feed_card_count'] ?? 0;
    _collectedStars = (data?['collected_stars'] as num?)?.toDouble() ?? 0;
    _level = data?['level'] ?? 1;
    _exp = data?['exp'] ?? 0;
    _currentSkin = data?['current_skin'] ?? 'capoo';
    _unlockedSkins = List<String>.from(data?['unlocked_skins'] ?? []);
    if (data != null && !_unlockedSkins.contains(_currentSkin))
      _unlockedSkins.add(_currentSkin);
    _isCustomGalleryUnlocked = data?['is_custom_gallery_unlocked'] ?? false;
    _lastClaimDate = data?['last_claim_date'] ?? '';
    _gourmetInventory = Map<String, int>.from(data?['gourmet_inventory'] ?? {});
  }

  void _restoreActivity(ManorData data) {
    _currentState = KanbanState.values[data['state'] ?? 0];
    _stateStartTime = DateTime.tryParse(data['start'] ?? '') ?? nowTime;
    _eatingEndTime = DateTime.tryParse(data['end'] ?? '');
    _currentBowlFeed = data['bowl'] ?? 0;
    _meal = data['meal'];
    _lastTouchDate = data['day'] ?? '';
    _dailyTouches = data['touches'] ?? 0;
    _dailyTouchExp = data['touchExp'] ?? 0;
    _dailyWallpaperRewards = data['wallpaperRewards'] ?? 0;
    _currentBubbleText = data['bubble'] ?? '你好呀，今天又是美好的一天！';
    _resetDay();
  }

  void _resetDay() {
    if (_day != _lastTouchDate) {
      _lastTouchDate = _day;
      _dailyTouchExp = _dailyTouches = _dailyWallpaperRewards = 0;
    }
  }

  Future<void> _save() => _store!.save(
    {
      'state': _currentState.index,
      'start': _stateStartTime?.toIso8601String(),
      'end': _eatingEndTime?.toIso8601String(),
      'bowl': _currentBowlFeed,
      'meal': _meal,
      'day': _lastTouchDate,
      'touches': _dailyTouches,
      'touchExp': _dailyTouchExp,
      'wallpaperRewards': _dailyWallpaperRewards,
      'bubble': _currentBubbleText,
    },
    _pending,
    _cache,
  );

  bool? _publishedGallery;
  void _publish() {
    notifyListeners();
    if (WidgetService.isPlatformAndroid) {
      if (_publishedGallery != _isCustomGalleryUnlocked) {
        _publishedGallery = _isCustomGalleryUnlocked;
        unawaited(WidgetService.setPremiumUnlocked(_isCustomGalleryUnlocked));
      }
      unawaited(_syncToNativeWidget());
    }
  }

  Future<void> _guard(int epoch, Future<void> Function() work) => _queue.run(
    () async {
      if (epoch != _epoch) return;
      try {
        await work();
      } catch (e) {
        if (epoch != _epoch) return;
        debugPrint('Manor operation failed: ${e.runtimeType}');
        final unauthorized =
            e is AuthException ||
            (e is PostgrestException &&
                ['42501', 'PGRST301', 'PGRST303'].contains(e.code));
        _status = unauthorized ? ManorStatus.unauthorized : ManorStatus.offline;
        _warning = unauthorized
            ? '登录状态已失效，请重新登录'
            : e is FileSystemException
            ? '本地存档保存失败'
            : _offline;
        _lastRead = null;
        _retry?.cancel();
      } finally {
        if (epoch == _epoch) {
          _schedule();
          _publish();
        }
      }
    },
  );

  void _schedule() {
    if (_owner.isEmpty || _store == null || status == ManorStatus.unauthorized)
      return;
    if (status == ManorStatus.offline ||
        (_pending.isNotEmpty && _cache != null)) {
      if (_retry?.isActive != true) {
        _retry = Timer(
          status == ManorStatus.offline
              ? const Duration(seconds: 30)
              : const Duration(minutes: 2),
          () => unawaited(pullFromCloud(force: true)),
        );
      }
    } else {
      _retry?.cancel();
    }
    _activityTimer?.cancel();
    if (_currentState != KanbanState.idle &&
        (status == ManorStatus.loaded || _currentState == KanbanState.eating)) {
      final next = _due;
      if (next != null)
        _activityTimer = Timer(next.difference(nowTime), checkProgress);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        pullFromCloud(force: true).then((_) => syncPendingWidgetActions()),
      );
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(pushToCloud());
    }
  }

  Future<void> pullFromCloud({bool force = false}) {
    if (_owner.isEmpty) return Future.value();
    if (_read != null) return _read!;
    if (_store == null && _status == ManorStatus.offline)
      return switchAccount(_owner);
    if (!force &&
        _lastRead != null &&
        nowTime.difference(_lastRead!) < const Duration(seconds: 30))
      return Future.value();
    final epoch = _epoch;
    final future = _guard(epoch, () async {
      if (_store == null) return;
      await _readCloud(epoch);
      if (epoch != _epoch) return;
      await _settle(epoch);
    });
    _read = future;
    return future.whenComplete(() {
      if (epoch == _epoch) _read = null;
    });
  }

  Future<void> _readCloud(int epoch) async {
    final data = await _cloud.read(_owner).timeout(_timeout);
    if (epoch != _epoch) return;
    if (data != null && data['user_id'] != _owner)
      throw StateError('Owner mismatch');
    _status = data == null ? ManorStatus.notFound : ManorStatus.loaded;
    _warning = null;
    _lastRead = nowTime;
    if (data == null) {
      _restoreActivity({});
      _pending.removeWhere((a) => a.type != 'wallpaper');
    }
    _assets(data);
    await _save();
  }

  Future<String?> claimStarterSkinIfNeeded() async {
    if (_busy || status != ManorStatus.notFound) return null;
    final epoch = _epoch;
    String? result;
    _busy = true;
    notifyListeners();
    await _guard(epoch, () async {
      if (status != ManorStatus.notFound) return;
      final data = await _cloud.claim(_owner).timeout(_timeout);
      if (epoch != _epoch || data['user_id'] != _owner) return;
      _assets(data);
      _status = ManorStatus.loaded;
      _lastRead = nowTime;
      _currentBubbleText = '初次见面！我是你的专属萌哩伙伴，以后请多关照呀~';
      await _save();
      if (epoch == _epoch) result = _currentSkin;
    });
    if (epoch != _epoch) return null;
    _busy = false;
    notifyListeners();
    if (result != null) unawaited(pushToCloud());
    return result;
  }

  Future<void> pushToCloud({bool force = false}) {
    if (_owner.isEmpty || _pending.isEmpty) return Future.value();
    final epoch = _epoch;
    return _guard(epoch, () async {
      if (_store != null && _status == ManorStatus.loaded) await _drain(epoch);
    });
  }

  Future<ManorData?> _send(
    int epoch,
    ManorAction op, {
    bool resolve = false,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final res = await _cloud
          .submit(_owner, op, _cache?['updated_at'], resolve: resolve)
          .timeout(_timeout);
      if (epoch != _epoch) return null;
      final data = res['state'] as ManorData?;
      if (data == null || data['user_id'] != _owner)
        throw StateError('Missing manor');
      _assets(data);
      final code = res['status'];
      if (code == 'conflict' && attempt == 0 && op.type != 'select_skin')
        continue;
      if (code == 'ok') {
        _applyLocal(op, res);
        _warning = null;
      } else {
        _warning = switch (code) {
          'already_claimed' => '今天已经签到过了',
          'daily_limit' => '今日壁纸奖励已达上限（每天最多 3 次）',
          'conflict' => '云端数据已更新，请重新操作',
          'cancelled' => '上次操作未完成，未扣费',
          _ => '资源不足或操作条件已改变，请重试',
        };
      }
      _pending.removeWhere((a) => a.id == op.id);
      await _save();
      return code == 'ok' ? res : null;
    }
    return null;
  }

  Future<void> _drain(int epoch) async {
    while (epoch == _epoch &&
        _pending.isNotEmpty &&
        status == ManorStatus.loaded) {
      final op = _pending.first;
      await _send(epoch, op, resolve: op.onlineOnly);
    }
  }

  double get _stepSeconds =>
      (_currentState == KanbanState.sleeping ? 2160 : 720) / speedMultiplier;
  DateTime get _wake {
    final start = _stateStartTime!;
    return DateTime.utc(
      start.year,
      start.month,
      start.day + (start.hour < sleepEndHour ? 0 : 1),
      sleepEndHour,
    );
  }

  DateTime? get _due {
    if (_currentState == KanbanState.eating) return _eatingEndTime;
    if (_currentState == KanbanState.idle || _stateStartTime == null)
      return null;
    final next = _stateStartTime!.add(
      Duration(microseconds: (_stepSeconds * 1e6).ceil()),
    );
    return _currentState == KanbanState.sleeping && _wake.isBefore(next)
        ? _wake
        : next;
  }

  void checkProgress() {
    if (_checking || _owner.isEmpty || _store == null) return;
    final due = _due;
    if (due == null || nowTime.isBefore(due)) {
      if (isHungry && !_currentBubbleText.contains('肚子好饿')) {
        _currentBubbleText = '咕噜噜……萌哩已经玩了 4 个小时，肚子好饿呀！';
        notifyListeners();
      }
      return;
    }
    if (status != ManorStatus.loaded && _currentState != KanbanState.eating)
      return;
    final epoch = _epoch;
    _checking = true;
    unawaited(
      _guard(epoch, () => _settle(epoch)).whenComplete(() {
        if (epoch == _epoch) _checking = false;
      }),
    );
  }

  void _idle(DateTime at) {
    _currentState = KanbanState.idle;
    _stateStartTime = at;
    _meal = null;
    _currentBowlFeed = 0;
    _eatingEndTime = null;
  }

  Future<void> _settle(int epoch) async {
    await _drain(epoch);
    if (epoch != _epoch) return;
    final now = nowTime;
    if (_currentState == KanbanState.eating &&
        _eatingEndTime != null &&
        !now.isBefore(_eatingEndTime!)) {
      if (_meal != null)
        _pending.add(ManorAction('finish_meal', payload: {'meal': _meal}));
      _idle(_eatingEndTime!);
      _currentBubbleText = '吃饱啦！成长经验等待结算~';
      await _save();
      await _drain(epoch);
      return;
    }
    if (_status != ManorStatus.loaded ||
        (_currentState != KanbanState.studying &&
            _currentState != KanbanState.sleeping))
      return;
    final sleep = _currentState == KanbanState.sleeping;
    final wake = sleep ? _wake : null;
    final done = wake != null && !now.isBefore(wake);
    final end = done ? wake : now;
    final step = (_stepSeconds * 1e6).ceil();
    final steps = math.min(
      10000,
      end.difference(_stateStartTime!).inMicroseconds ~/ step,
    );
    if (steps > 0) {
      final op = ManorAction(
        sleep ? 'sleep' : 'study',
        payload: {
          'steps': steps,
          'until': _stateStartTime!
              .add(Duration(microseconds: steps * step))
              .toIso8601String(),
          if (done && steps < 10000) 'wake': wake.toIso8601String(),
        },
      );
      _pending.add(op);
      await _save();
      await _drain(epoch);
    } else if (done) {
      _idle(wake);
      _currentBubbleText = '早上好呀，萌哩睡醒啦！';
      await _save();
    }
  }

  void _applyLocal(ManorAction op, ManorData res) {
    final at = DateTime.parse(
      res['applied_at'],
    ).toUtc().add(const Duration(hours: 8));
    switch (op.type) {
      case 'feed':
      case 'double_feed':
      case 'top_up':
        _currentState = KanbanState.eating;
        _meal = op.id;
        _currentBowlFeed = op.type == 'feed' ? 100 : 200;
        if (op.type == 'top_up' && _eatingEndTime != null) {
          _eatingEndTime = _eatingEndTime!.add(const Duration(hours: 1));
        } else {
          _stateStartTime = at;
          _eatingEndTime = at.add(Duration(hours: _currentBowlFeed ~/ 100));
        }
        _currentBubbleText = '大口大口吃饲料中……嚼嚼嚼！';
      case 'finish_meal':
        _currentBubbleText = '吃饱啦！成长经验已到账~';
      case 'study':
      case 'sleep':
        if (op.payload['switched'] != true) {
          _stateStartTime = DateTime.parse(op.payload['until']);
          final earned = res['steps'] * (op.type == 'study' ? 0.05 : 0.1);
          _currentBubbleText =
              '收获了 ${earned.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} 颗星星 ⭐！';
          if (op.type == 'study' && _feedStock < 5) {
            _idle(at);
            _currentBubbleText = '饲料不足，萌哩暂停了学习模式~';
          } else if (op.payload['wake'] != null) {
            _idle(DateTime.parse(op.payload['wake']));
          }
        } else {
          final earned = res['steps'] * (op.type == 'study' ? 0.05 : 0.1);
          _currentBubbleText =
              '收获了 ${earned.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} 颗星星 ⭐！';
        }
      case 'speed':
        if (_currentState == KanbanState.eating) {
          _eatingEndTime = _eatingEndTime!.subtract(const Duration(hours: 1));
        } else if (_currentState != KanbanState.idle) {
          _stateStartTime = _stateStartTime!.subtract(const Duration(hours: 1));
        }
        _currentBubbleText = '使用加速卡，活动推进了 1 小时！';
      case 'daily':
        _currentBubbleText = '签到成功！领取了 50g 饲料！';
      case 'gourmet':
        _currentBubbleText = '美食真好吃！星星和经验已到账~';
      case 'select_skin':
        _currentBubbleText = '换装成功！你看我好看吗？';
      case 'wheel':
        _currentBubbleText = '转盘结果：${wheelPrizes[res["index"]]["name"]}';
      case 'wallpaper':
        _currentBubbleText = '完成壁纸任务，收获了 50g 饲料！';
    }
  }

  Future<ManorData?> _act(
    String kind, {
    String? item,
    KanbanState? next,
  }) async {
    if (_busy || _owner.isEmpty) return null;
    if (_status != ManorStatus.loaded) {
      _warning = _status == ManorStatus.offline ? _offline : '请先进入小屋领取初始伙伴';
      notifyListeners();
      return null;
    }
    final epoch = _epoch;
    _warning = null;
    _busy = true;
    notifyListeners();
    ManorData? result;
    await _guard(epoch, () async {
      if (next != null) await _readCloud(epoch);
      if (epoch != _epoch || status != ManorStatus.loaded) return;
      await _settle(epoch);
      if (epoch != _epoch || status != ManorStatus.loaded) return;
      if (next != null) {
        if (_currentState == KanbanState.eating || next == KanbanState.eating)
          return;
        if (next == KanbanState.studying && _feedStock < 5) return;
        if (next == KanbanState.sleeping && !isSleepTime) return;
        if (_currentState != next) {
          _currentState = next;
          _stateStartTime = nowTime;
          _currentBubbleText = switch (next) {
            KanbanState.studying => '开始认真学习，努力赚取星星！',
            KanbanState.sleeping => '萌哩钻进被窝，晚安~',
            _ => '萌哩来到客厅休息玩耍啦！',
          };
          await _save();
        }
        result = {};
        return;
      }
      if (kind == 'feed' && _currentState == KanbanState.eating) return;
      if (kind == 'gourmet' && _currentState == KanbanState.sleeping) return;
      if (kind == 'speed' && _currentState == KanbanState.idle) {
        _warning = '当前没有进行中的活动';
        return;
      }
      if (kind == 'double_feed' && _currentState != KanbanState.idle) return;
      if (kind == 'top_up' &&
          (_currentState != KanbanState.eating || _currentBowlFeed != 100))
        return;
      final op = ManorAction(kind, onlineOnly: true, payload: {'item': ?item});
      _pending.add(op);
      await _save();
      if (epoch != _epoch) return;
      result = await _send(epoch, op);
      if (epoch == _epoch && result != null && kind == 'speed')
        await _settle(epoch);
    });
    if (epoch != _epoch) return null;
    _busy = false;
    notifyListeners();
    return result;
  }

  Future<bool> updateState(KanbanState next) async {
    if (_busy || _owner.isEmpty) return false;
    if (_status != ManorStatus.loaded) {
      _warning = _status == ManorStatus.offline ? _offline : '请先进入小屋领取初始伙伴';
      notifyListeners();
      return false;
    }
    if (_currentState == KanbanState.eating || next == KanbanState.eating) {
      return false;
    }
    if (next == KanbanState.studying && _feedStock < 5) return false;
    if (next == KanbanState.sleeping && !isSleepTime) return false;

    final epoch = _epoch;
    _warning = null;

    if (_currentState != next) {
      // Queue any elapsed steps from the previous study/sleep session before switching
      if (_currentState == KanbanState.studying ||
          _currentState == KanbanState.sleeping) {
        final now = nowTime;
        final sleep = _currentState == KanbanState.sleeping;
        final wake = sleep ? _wake : null;
        final done = wake != null && !now.isBefore(wake);
        final end = done ? wake : now;
        final step = (_stepSeconds * 1e6).ceil();
        final steps = math.min(
          10000,
          end.difference(_stateStartTime!).inMicroseconds ~/ step,
        );
        if (steps > 0) {
          _pending.add(
            ManorAction(
              sleep ? 'sleep' : 'study',
              payload: {
                'steps': steps,
                'until': _stateStartTime!
                    .add(Duration(microseconds: steps * step))
                    .toIso8601String(),
                'switched': true,
              },
            ),
          );
        }
      }

      _currentState = next;
      _stateStartTime = nowTime;
      _currentBubbleText = switch (next) {
        KanbanState.studying => '开始认真学习，努力赚取星星！',
        KanbanState.sleeping => '萌哩钻进被窝，晚安~',
        _ => '萌哩来到客厅休息玩耍啦！',
      };
      // Update UI immediately without waiting for disk/network I/O
      notifyListeners();
    }

    await _guard(epoch, () async {
      await _save();
      if (_pending.isNotEmpty && _status == ManorStatus.loaded) {
        await _drain(epoch);
      }
    });
    return epoch == _epoch;
  }
  Future<bool> claimDailyFeed() async => await _act('daily') != null;
  Future<bool> feedMascot() async => await _act('feed') != null;
  Future<bool> useSpeedCard() async => await _act('speed') != null;
  Future<bool> useDoubleFeedCard() async =>
      await _act(
        _currentState == KanbanState.eating ? 'top_up' : 'double_feed',
      ) !=
      null;
  Future<bool> feedGourmet(String id) async =>
      await _act('gourmet', item: id) != null;
  Future<bool> buy(String product) async =>
      await _act('buy', item: product) != null;
  Future<bool> unlockCustomGallery() async => await _act('gallery') != null;
  Future<bool> unlockSkin(String skin) async =>
      await _act('unlock', item: skin) != null;
  Future<bool> selectSkin(String skin) async =>
      await _act('select_skin', item: skin) != null;
  Future<List<GourmetItem>?> buyRandomGourmetWithStars() async {
    final res = await _act('buy', item: 'gourmet');
    if (res == null) return null;
    final rawItems = res['items'] as List?;
    final ids = rawItems != null
        ? rawItems.map((e) => e.toString()).toList()
        : (res['item'] != null ? [res['item'].toString()] : <String>[]);
    return ids
        .map((id) => allGourmets.firstWhere((g) => g.id == id))
        .toList();
  }

  Future<ManorData?> spinLuckyWheel() async {
    final res = await _act('wheel');
    if (res == null) return null;
    final index = res['index'] as int;
    return {'index': index, 'prize': wheelPrizes[index]};
  }

  Future<void> wallpaperReward(String owner, String id) async {
    if (owner.isEmpty) return;
    final op = ManorAction('wallpaper', id: id);
    await _queue.run(() async {
      if (owner != _owner || _store == null) {
        await (await ManorStore.open(owner)).addReward(op);
        return;
      }
      if (_pending.any((a) => a.id == id)) return;
      _resetDay();
      if (_dailyWallpaperRewards >= dailyWallpaperRewardLimit) return;
      _dailyWallpaperRewards++;
      _pending.add(op);
      await _save();
      if (owner == _owner) {
        _schedule();
        _publish();
      }
    });
    if (owner == _owner) unawaited(pushToCloud());
  }

  Future<void> touchMascot() => _guard(_epoch, () async {
    if (_cache == null || _store == null) return;
    _resetDay();
    if (isHungry) {
      _currentBubbleText = '咕噜噜……肚子好饿呀，快给我喂点饲料吧~';
      return;
    }
    _touchMessage();
    _dailyTouches++;
    if (_dailyTouchExp < 10) {
      final xp = math.min(10 - _dailyTouchExp, math.Random().nextInt(2) + 1);
      _dailyTouchExp += xp;
      _pending.add(ManorAction('touch', payload: {'xp': xp}));
      _currentBubbleText += '（成长值 +$xp，今日 $_dailyTouchExp/10）';
    } else {
      _currentBubbleText += '（今日摸头经验已达上限 10/10）';
    }
    await _save();
  });

  Future<void> syncPendingWidgetActions() async {
    if (!WidgetService.isPlatformAndroid || _owner.isEmpty || _cache == null)
      return;
    final epoch = _epoch;
    try {
      final data = await _widgetChannel.invokeMapMethod<String, dynamic>(
        'consumePendingPetWidgetActions',
        {'owner': _owner},
      );
      if (epoch != _epoch || data?['owner'] != _owner) return;
      if (data?['pendingFeed'] == true && status == ManorStatus.loaded)
        await feedMascot();
      final count = math.min(10, data?['pendingTouches'] as int? ?? 0);
      for (int i = 0; i < count && epoch == _epoch; i++) {
        await touchMascot();
      }
    } on PlatformException catch (e) {
      debugPrint('Pet widget: ${e.code}');
    }
  }

  @override
  void dispose() {
    ++_epoch;
    _retry?.cancel();
    _activityTimer?.cancel();
    if (_registered) {
      AuthService.instance.removeListener(_onAuthStatusChanged);
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
