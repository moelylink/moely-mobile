import 'dart:io';
import 'dart:ui';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path_provider/path_provider.dart';
import '../models/image_item.dart';
import '../models/image_details.dart';
import '../services/image_details_parser.dart';
import '../services/translation_service.dart';
import '../utils/download_helper.dart';
import '../utils/cache_helper.dart';
import '../utils/detail_requests.dart';
import '../utils/favorites_cache.dart';
import '../widgets/auto_scrolling_text.dart';
import '../services/wallpaper_service.dart';
import '../services/settings_service.dart';
import '../services/user_agent_service.dart';
import '../services/url_handler_service.dart';
import 'tag_grid_screen.dart';
import 'category_grid_screen.dart';
import 'artist_profile_screen.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_filex/open_filex.dart';
import '../utils/history_helper.dart';
import '../utils/toast_helper.dart';
import '../utils/interactive_swipe_route.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_service.dart';
import 'login_screen.dart';
import 'package:uuid/uuid.dart';
import 'storage_management_screen.dart';
import '../services/kanban_service.dart';

class ImageDetailScreen extends StatefulWidget {
  static final GlobalKey quickActionsKey = GlobalKey();
  static final GlobalKey sourceBtnKey = GlobalKey();
  static final GlobalKey shareFabKey = GlobalKey();
  static final GlobalKey scrollBodyKey = GlobalKey();
  static final GlobalKey previewImageKey = GlobalKey();

  final MoelyImage image;
  final bool isOnboardingTour;
  final String? heroPrefix;
  static List<MoelyImage>? _globalIndexList;

  /// Clear the in-memory global index list cache
  static void clearGlobalIndexList() {
    _globalIndexList = null;
  }

  const ImageDetailScreen({
    super.key,
    required this.image,
    this.isOnboardingTour = false,
    this.heroPrefix,
  });

  @override
  State<ImageDetailScreen> createState() => _ImageDetailScreenState();
}

class _ImageDetailScreenState extends State<ImageDetailScreen>
    with TickerProviderStateMixin {
  late MoelyImage _currentImage;
  final _requests = DetailRequests();
  late String _favoriteOwner;
  ImageDetails? _details;
  bool _isLoadingDetails = true;
  bool _hasDetailsError = false;
  Set<String> _favoritedImageUrls = {};
  final Set<String> _pendingFavoriteUrls = {};
  bool _isThumbnailCached = false;

  // Translation state
  bool _isTranslating = false;
  bool _isTranslated = false;
  String _translatedTags = '';
  String _translatedDescription = '';
  String _actualTranslationEngine = '';

  // Animation controller for heart scale effect
  late final AnimationController _heartController;
  late final Animation<double> _heartScaleAnimation;
  late final AnimationController _doubleTapBurstController;
  late final Animation<double> _doubleTapBurstScale;
  late final Animation<double> _doubleTapBurstOpacity;
  int? _doubleTapBurstIndex;
  Offset? _doubleTapBurstOffset;
  TapDownDetails? _imageDoubleTapDetails;

  // Overscroll & horizontal swipe gesture tracking state
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _overscrollBottomNotifier = ValueNotifier(0.0);
  final ValueNotifier<double> _overscrollTopNotifier = ValueNotifier(0.0);
  final ValueNotifier<double> _horizontalDragNotifier = ValueNotifier(0.0);
  late final AnimationController _horizontalResetController;
  late final Animation<double> _horizontalResetCurve;
  double _horizontalResetStartValue = 0.0;
  VelocityTracker? _swipeVelocityTracker;
  int? _activePointerId;
  bool _allowHorizontalTracking = false;
  bool? _horizontalLock;
  int _lockedHorizontalDirection = 0; // 1: swipe back, -1: swipe to artist
  bool _isDrivingRouteSwipeBack = false;
  Offset _dragAccumulatedDelta = Offset.zero;
  bool _horizontalThresholdReached = false;
  bool _isTransitioningImage = false;
  bool _hasPrevImage = false;

  // Preloading state and cached variables for instant transitions
  MoelyImage? _preloadedNextImage;
  ImageDetails? _preloadedNextDetails;
  bool _isPreloadingNext = false;

  // Track all randomly swiped or preloaded images and their URLs for surgical cache eviction on exit
  final Set<String> _randomImageIds = {};
  final Set<String> _randomImageUrlsToEvict = {};

  String get _displayTitle {
    final id = _currentImage.id.isNotEmpty
        ? _currentImage.id
        : (_details?.id ?? '');

    if (_details != null && _details!.title.isNotEmpty) {
      var t = _details!.title.trim();
      // Clean any trailing literal dots ('...' or '…') from scraped titles
      t = t.replaceAll(RegExp(r'[\.…]+$'), '').trim();

      // If title starts with "ID:" or "ID："
      if (t.toLowerCase().startsWith('id:') ||
          t.toLowerCase().startsWith('id：')) {
        // If full id is known and title does not contain the full id (e.g. truncated ID: 20586913998943...), replace with full ID
        if (id.isNotEmpty) {
          return 'ID: $id';
        }
        return t.isNotEmpty ? t : '作品详情';
      }

      // For normal titles (e.g. Pixiv artwork titles)
      if (id.isNotEmpty && !t.contains(id)) {
        return '$t (ID: $id)';
      }
      return t;
    }

    if (id.isNotEmpty) {
      return 'ID: $id';
    }
    return '作品详情';
  }

  @override
  void initState() {
    super.initState();
    _currentImage = widget.image;
    _favoriteOwner = AuthService.instance.userId;
    AuthService.instance.addListener(_onFavoriteAccountChanged);
    _heartController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _heartScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.4), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1.4, end: 1.0), weight: 50),
    ]).animate(_heartController);

    _doubleTapBurstController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _doubleTapBurstScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.4, end: 1.25)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.25, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 25,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.15),
        weight: 35,
      ),
    ]).animate(_doubleTapBurstController);
    _doubleTapBurstOpacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 15),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 45),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 40,
      ),
    ]).animate(_doubleTapBurstController);
    _doubleTapBurstController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _doubleTapBurstIndex = null;
          _doubleTapBurstOffset = null;
        });
      }
    });

    _horizontalResetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _horizontalResetCurve = CurvedAnimation(
      parent: _horizontalResetController,
      curve: Curves.easeOutCubic,
    );
    _horizontalResetController.addListener(() {
      _horizontalDragNotifier.value =
          _horizontalResetStartValue * (1.0 - _horizontalResetCurve.value);
    });

    _checkHistoryStatus();
    _checkThumbnailCache();
    if (!widget.isOnboardingTour || _currentImage.urls.isNotEmpty) {
      _loadDetails();
    } else {
      _isLoadingDetails = false;
    }
    _checkFavoriteStatus();
    if (!widget.isOnboardingTour) {
      HistoryHelper.addToHistory(_currentImage.id, _currentImage.urls);
      if (AppSettings.instance.enableOverscrollRandom) {
        _preloadNextImage();
      }
    }
  }

  Future<void> _checkThumbnailCache() async {
    final current = _requests.visit();
    try {
      final fileInfo = await AppImageCacheManager().getFileFromCache(
        _currentImage.urls,
      );
      if (mounted && current()) {
        setState(() {
          _isThumbnailCached = fileInfo != null;
        });
      }
    } catch (_) {
      if (mounted && current()) {
        setState(() {
          _isThumbnailCached = false;
        });
      }
    }
  }

  Widget _buildPlaceholder(
    BuildContext context,
    String url,
    int index,
    ThemeData theme,
    Color platformColor,
  ) {
    final plainPlaceholder = Container(
      height: 250,
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: platformColor),
          const SizedBox(height: 12),
          Text(
            '正在加载',
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              fontSize: 12,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );

    if (index == 0) {
      final blurredThumbnailPlaceholder = Stack(
        alignment: Alignment.center,
        children: [
          CachedNetworkImage(
            cacheManager: AppImageCacheManager(),
            imageUrl: _currentImage.urls,
            httpHeaders: {'User-Agent': UserAgentService.userAgent},
            fit: BoxFit.fitWidth,
            width: double.infinity,
          ),
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                child: Container(color: Colors.black.withValues(alpha: 0.4)),
              ),
            ),
          ),
          Positioned.fill(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 3,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      '正在加载',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );

      return Material(
        type: MaterialType.transparency,
        child: AnimatedCrossFade(
          firstChild: plainPlaceholder,
          secondChild: blurredThumbnailPlaceholder,
          crossFadeState: _isThumbnailCached
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 300),
          firstCurve: Curves.easeInOut,
          secondCurve: Curves.easeInOut,
          sizeCurve: Curves.easeInOut,
        ),
      );
    }

    return Material(type: MaterialType.transparency, child: plainPlaceholder);
  }

  Future<void> _checkHistoryStatus() async {
    final current = _requests.visit();
    final status = await _hasHistory();
    if (mounted && current()) {
      setState(() {
        _hasPrevImage = status;
      });
    }
  }

  Future<List<MoelyImage>> _getOrFetchIndexList() async {
    if (ImageDetailScreen._globalIndexList != null &&
        ImageDetailScreen._globalIndexList!.isNotEmpty) {
      return ImageDetailScreen._globalIndexList!;
    }

    final supportDir = await getApplicationSupportDirectory();
    final cacheFile = File('${supportDir.path}/global_index_cache.json');

    if (await cacheFile.exists()) {
      try {
        final content = await cacheFile.readAsString();
        final List<dynamic> listData = json.decode(content);
        final loaded = listData
            .map((e) => MoelyImage.fromJson(e))
            .where((img) => img.id.isNotEmpty)
            .toList();
        if (loaded.isNotEmpty) {
          ImageDetailScreen._globalIndexList = loaded;
          _fetchIndexAndSaveBackground(cacheFile);
          return ImageDetailScreen._globalIndexList!;
        }
      } catch (_) {}
    }

    try {
      final dio = UserAgentService.createDio();
      final response = await dio.get('https://www.moely.link/index.json');
      if (response.statusCode == 200 && response.data is List) {
        final List<dynamic> listData = response.data;
        ImageDetailScreen._globalIndexList = listData
            .map((e) => MoelyImage.fromJson(e))
            .where((img) => img.id.isNotEmpty)
            .toList();
        await cacheFile.writeAsString(json.encode(response.data));
        return ImageDetailScreen._globalIndexList!;
      }
    } catch (_) {}

    return ImageDetailScreen._globalIndexList ?? [];
  }

  void _fetchIndexAndSaveBackground(File cacheFile) {
    Future.microtask(() async {
      try {
        final dio = UserAgentService.createDio();
        final response = await dio.get('https://www.moely.link/index.json');
        if (response.statusCode == 200 && response.data is List) {
          final fetched = (response.data as List)
              .map((e) => MoelyImage.fromJson(e))
              .where((img) => img.id.isNotEmpty)
              .toList();
          ImageDetailScreen._globalIndexList = fetched;
          await cacheFile.writeAsString(json.encode(response.data));
        }
      } catch (_) {}
    });
  }

  Future<File> _getHistoryFile() async {
    final supportDir = await getApplicationSupportDirectory();
    return File('${supportDir.path}/detail_history.json');
  }

  Future<void> _pushToHistory(MoelyImage image) async {
    try {
      final file = await _getHistoryFile();
      List<dynamic> historyJson = [];
      if (await file.exists()) {
        final content = await file.readAsString();
        historyJson = json.decode(content) as List;
      }
      historyJson.add(image.toJson());
      await file.writeAsString(json.encode(historyJson));
    } catch (e) {
      debugPrint('Error pushing to history: $e');
    }
  }

  Future<MoelyImage?> _popFromHistory() async {
    try {
      final file = await _getHistoryFile();
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      final List<dynamic> historyJson = json.decode(content) as List;
      if (historyJson.isEmpty) return null;

      final poppedItemJson = historyJson.removeLast();
      if (historyJson.isEmpty) {
        await file.delete();
      } else {
        await file.writeAsString(json.encode(historyJson));
      }
      return MoelyImage.fromJson(poppedItemJson);
    } catch (e) {
      debugPrint('Error popping from history: $e');
      return null;
    }
  }

  Future<bool> _hasHistory() async {
    try {
      final file = await _getHistoryFile();
      if (!await file.exists()) return false;
      final content = await file.readAsString();
      final List<dynamic> historyJson = json.decode(content) as List;
      return historyJson.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearHistory() async {
    try {
      final file = await _getHistoryFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _preloadNextImage() async {
    if (!AppSettings.instance.enableOverscrollRandom) return;
    if (_isPreloadingNext || _preloadedNextImage != null) return;
    _isPreloadingNext = true;
    final current = _requests.visit();

    try {
      final indexList = await _getOrFetchIndexList();
      if (!mounted || !current() || indexList.isEmpty) return;

      final random = math.Random();
      MoelyImage randomImage = indexList[random.nextInt(indexList.length)];
      int retries = 5;
      while (randomImage.id == _currentImage.id && retries > 0) {
        randomImage = indexList[random.nextInt(indexList.length)];
        retries--;
      }

      final details = await ImageDetailsParser.fetchDetails(randomImage.id);

      if (!mounted || !current() || details == null ||
          details.id != randomImage.id ||
          (details.previewUrls.isEmpty && details.downloadUrls.isEmpty)) {
        return;
      }
      _preloadedNextImage = randomImage;
      _preloadedNextDetails = details;

      // Track random image ID and preview URLs for cache eviction
      _randomImageIds.add(randomImage.id);
      if (details.previewUrls.isNotEmpty) {
        _randomImageUrlsToEvict.addAll(details.previewUrls);
      } else if (randomImage.urls.isNotEmpty) {
        _randomImageUrlsToEvict.add(_getHighResUrl(randomImage.urls));
      }

      if (mounted && details.previewUrls.isNotEmpty) {
        final firstImgUrl = details.previewUrls.first;
        precacheImage(
          CachedNetworkImageProvider(
            firstImgUrl,
            headers: {'User-Agent': UserAgentService.userAgent},
            cacheManager: AppImageCacheManager(),
          ),
          context,
        );
      } else if (mounted && randomImage.urls.isNotEmpty) {
        final fallbackUrl = _getHighResUrl(randomImage.urls);
        precacheImage(
          CachedNetworkImageProvider(
            fallbackUrl,
            headers: {'User-Agent': UserAgentService.userAgent},
            cacheManager: AppImageCacheManager(),
          ),
          context,
        );
      }
    } catch (e) {
      debugPrint('Error preloading next image: $e');
    } finally {
      _isPreloadingNext = false;
      if (mounted && !current()) _preloadNextImage();
    }
  }

  void _switchImage(MoelyImage image, [ImageDetails? details]) {
    _requests.changeImage();
    _resetGestureTracking();
    setState(() {
      _currentImage = image;
      _details = details;
      _isLoadingDetails = details == null;
      _hasDetailsError = false;
      _favoritedImageUrls.clear();
      _pendingFavoriteUrls.clear();
      _isTranslating = false;
      _isTranslated = false;
      _translatedTags = '';
      _translatedDescription = '';
      _actualTranslationEngine = '';
      _isThumbnailCached = false;
      _preloadedNextImage = null;
      _preloadedNextDetails = null;
    });
    _checkThumbnailCache();
    _checkFavoriteStatus();
    HistoryHelper.addToHistory(image.id, image.urls);
    if (_scrollController.hasClients) _scrollController.jumpTo(0.0);
    _checkHistoryStatus();
    if (details == null) _loadDetails();
    _preloadNextImage();
  }

  Future<void> _loadRandomImage() async {
    if (_isTransitioningImage) return;
    _isTransitioningImage = true;
    setState(() {
      _isLoadingDetails = true;
    });

    try {
      if (_preloadedNextImage != null && _preloadedNextDetails != null) {
        final nextImage = _preloadedNextImage!;
        final nextDetails = _preloadedNextDetails!;

        await _pushToHistory(_currentImage);
        if (!mounted) return;

        _switchImage(nextImage, nextDetails);
        return;
      }

      final indexList = await _getOrFetchIndexList();
      if (!mounted) return;
      if (indexList.isEmpty) {
        throw Exception('Empty index list');
      }

      final random = math.Random();
      MoelyImage randomImage = indexList[random.nextInt(indexList.length)];
      int retries = 5;
      while (randomImage.id == _currentImage.id && retries > 0) {
        randomImage = indexList[random.nextInt(indexList.length)];
        retries--;
      }

      await _pushToHistory(_currentImage);
      if (!mounted) return;

      // Track random image ID and preview URLs for cache eviction
      _randomImageIds.add(randomImage.id);
      if (randomImage.urls.isNotEmpty) {
        _randomImageUrlsToEvict.add(_getHighResUrl(randomImage.urls));
      }

      _switchImage(randomImage);
    } catch (e) {
      if (!mounted) return;
      debugPrint('Error loading random image: $e');
      setState(() {
        _isLoadingDetails = false;
      });
    } finally {
      _isTransitioningImage = false;
    }
  }

  Future<void> _loadPreviousImage() async {
    if (_isTransitioningImage) return;
    _isTransitioningImage = true;
    setState(() {
      _isLoadingDetails = true;
    });

    try {
      final prevImage = await _popFromHistory();
      if (!mounted) return;
      if (prevImage != null) {
        _switchImage(prevImage);
      } else {
        setState(() {
          _isLoadingDetails = false;
        });
      }
    } finally {
      _isTransitioningImage = false;
    }
  }

  static const double _swipeTriggerThreshold = 80.0;

  bool get _canOpenArtistProfile =>
      _details?.hasArtistPage == true &&
      (_details?.artistUid?.isNotEmpty ?? false);

  String get _artistDisplayName =>
      (_details != null &&
          _details!.user != 'Unknown' &&
          _details!.user.isNotEmpty)
      ? _details!.user
      : _currentImage.cleanUser;

  void _openArtistProfile({double? initialProgress}) {
    if (!_canOpenArtistProfile) return;
    final targetUid = _details!.artistUid!;
    final targetName = _artistDisplayName;

    Navigator.push(
      context,
      InteractiveSwipePageRoute(
        initialProgress: initialProgress,
        enableSwipeBackGesture: true,
        builder: (context) => ArtistProfileScreen(
          artistUid: targetUid,
          artistName: targetName,
        ),
      ),
    );
  }

  void _animateHorizontalDragReset() {
    _horizontalResetStartValue = _horizontalDragNotifier.value;
    if (_horizontalResetStartValue.abs() <= 0.5) {
      _horizontalDragNotifier.value = 0.0;
      return;
    }
    _horizontalResetController.forward(from: 0.0);
  }

  void _resetGestureTracking({bool resetHorizontal = true}) {
    _overscrollTopNotifier.value = 0.0;
    _overscrollBottomNotifier.value = 0.0;
    if (resetHorizontal) {
      _horizontalResetController.stop();
      _horizontalDragNotifier.value = 0.0;
    }
    _allowHorizontalTracking = false;
    _horizontalLock = null;
    _lockedHorizontalDirection = 0;
    _isDrivingRouteSwipeBack = false;
    _dragAccumulatedDelta = Offset.zero;
    _horizontalThresholdReached = false;
  }

  void _cancelNavigationGesture() {
    _activePointerId = null;
    _swipeVelocityTracker = null;
    if (_isDrivingRouteSwipeBack) {
      InteractiveSwipePageRoute.of(context)?.cancelSwipeBack();
    }
    _resetGestureTracking(resetHorizontal: false);
    _animateHorizontalDragReset();
  }

  Future<void> _handleScrollRelease({double velocityX = 0.0}) async {
    const double verticalThreshold = 100.0;
    final topOverscroll = _overscrollTopNotifier.value;
    final bottomOverscroll = _overscrollBottomNotifier.value;
    final horizontalDrag = _horizontalDragNotifier.value;
    final screenWidth = MediaQuery.sizeOf(context).width;

    if (_isDrivingRouteSwipeBack) {
      _resetGestureTracking();
      InteractiveSwipePageRoute.of(context)?.endSwipeBack(velocityX, screenWidth);
      return;
    }

    if (AppSettings.instance.enableDetailGestures &&
        horizontalDrag != 0.0) {
      if (horizontalDrag < 0) {
        if (_canOpenArtistProfile) {
          final progress = (-horizontalDrag / screenWidth).clamp(0.0, 1.0);
          final bool shouldOpen =
              progress >= 0.22 || (velocityX <= -650.0 && progress > 0.05);
          if (shouldOpen && !_isTransitioningImage) {
            _resetGestureTracking(resetHorizontal: false);
            _openArtistProfile(initialProgress: progress);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _horizontalDragNotifier.value = 0.0;
              }
            });
            return;
          }
        }
        _resetGestureTracking(resetHorizontal: false);
        _animateHorizontalDragReset();
        return;
      }

      // Fallback right-swipe handling when pushed via a non-InteractiveSwipePageRoute
      final progress = (horizontalDrag / screenWidth).clamp(0.0, 1.0);
      final bool shouldPop =
          progress >= 0.25 || (velocityX >= 650.0 && progress > 0.05);
      if (shouldPop && !_isTransitioningImage && mounted) {
        _resetGestureTracking();
        Navigator.pop(context);
        return;
      }
      _resetGestureTracking(resetHorizontal: false);
      _animateHorizontalDragReset();
      return;
    }

    _resetGestureTracking();

    if (_isTransitioningImage) return;

    if (topOverscroll >= verticalThreshold && _hasPrevImage) {
      _loadPreviousImage();
    } else if (bottomOverscroll >= verticalThreshold &&
        AppSettings.instance.enableOverscrollRandom) {
      _loadRandomImage();
    }
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onFavoriteAccountChanged);
    _requests.changeImage();
    _scrollController.dispose();
    _overscrollBottomNotifier.dispose();
    _overscrollTopNotifier.dispose();
    _horizontalDragNotifier.dispose();
    _horizontalResetController.dispose();
    _heartController.dispose();
    _doubleTapBurstController.dispose();
    _clearHistory();

    // Evict all random and preloaded image and details cache dynamically upon exit
    for (final url in _randomImageUrlsToEvict) {
      try {
        CachedNetworkImage.evictFromCache(
          url,
          cacheManager: AppImageCacheManager(),
        );
      } catch (_) {}
    }
    for (final id in _randomImageIds) {
      try {
        CacheHelper.deleteDetailsFromCache(id);
      } catch (_) {}
    }

    super.dispose();
  }

  Future<void> _loadDetails({bool forceRefresh = false}) async {
    final imageId = _currentImage.id;
    final current = _requests.loadDetails();
    setState(() {
      _isLoadingDetails = true;
      _hasDetailsError = false;
    });

    try {
      final details = await ImageDetailsParser.fetchDetails(
        imageId,
        forceRefresh: forceRefresh,
      );
      if (mounted && current() && _currentImage.id == imageId) {
        if (details != null && imageId.isNotEmpty && details.id != imageId) {
          throw StateError('Unexpected image ID');
        }
        final bool isFailed =
            (details == null ||
            (details.previewUrls.isEmpty && details.downloadUrls.isEmpty));
        setState(() {
          _details = details;
          _isTranslating = false;
          _isTranslated = false;
          _hasDetailsError = isFailed;
          if (details != null && !isFailed) {
            _currentImage = MoelyImage(
              id: _currentImage.id.isNotEmpty ? _currentImage.id : details.id,
              user: (details.user.isNotEmpty && details.user != 'Unknown')
                  ? details.user
                  : _currentImage.user,
              category:
                  (details.category.isNotEmpty && details.category != 'Other')
                  ? details.category
                  : _currentImage.category,
              urls: _currentImage.urls.isNotEmpty
                  ? _currentImage.urls
                  : (details.previewUrls.isNotEmpty
                        ? details.previewUrls.first
                        : ''),
              total: _currentImage.total,
            );
          }
          _isLoadingDetails = false;
        });
        _checkFavoriteStatus();
        if (details != null && !isFailed && widget.image.urls.isEmpty) {
          HistoryHelper.addToHistory(_currentImage.id, _currentImage.urls);
        }
      }
    } catch (_) {
      if (mounted && current() && _currentImage.id == imageId) {
        setState(() {
          _isLoadingDetails = false;
          _hasDetailsError = true;
        });
      }
    }
  }

  String _getHighResUrl(String url) {
    if (url.contains('name=small')) {
      return url.replaceAll('name=small', 'name=large');
    }
    if (url.contains('name=medium')) {
      return url.replaceAll('name=medium', 'name=large');
    }
    return url;
  }

  String _getThumbnailUrl(String rawImgUrl, int index) {
    // If the HTML successfully parsed a star URL for this specific index, use it directly!
    if (_details != null && _details!.starUrls.length > index) {
      return _details!.starUrls[index];
    }

    // Otherwise, fall back to our highly reliable string replacement logic!
    if (rawImgUrl.contains('i.moely.link/') &&
        !rawImgUrl.contains('/c/540x540_70/')) {
      return rawImgUrl.replaceFirst(
        'i.moely.link/',
        'i.moely.link/c/540x540_70/',
      );
    }
    return rawImgUrl;
  }

  void _showNotification(String message, {String type = 'info'}) {
    if (!mounted) return;
    ToastType toastType;
    switch (type) {
      case 'success':
        toastType = ToastType.success;
        break;
      case 'warning':
        toastType = ToastType.warning;
        break;
      case 'error':
        toastType = ToastType.error;
        break;
      default:
        toastType = ToastType.info;
    }
    final rootContext =
        UrlHandlerService.navigatorKey.currentContext ?? context;
    ToastHelper.show(rootContext, message, type: toastType);
  }

  void _onFavoriteAccountChanged() {
    final owner = AuthService.instance.userId;
    if (!mounted || owner == _favoriteOwner) return;
    _requests.changeAccount();
    setState(() {
      _favoriteOwner = owner;
      _favoritedImageUrls.clear();
      _pendingFavoriteUrls.clear();
    });
    _checkFavoriteStatus();
  }

  Future<void> _checkFavoriteStatus() async {
    final owner = _favoriteOwner;
    if (owner.isEmpty) return;
    final current = _requests.loadFavorites();
    final targetUrl = '/img/${_currentImage.id}/';
    try {
      final cache = await FavoritesCache.open(owner);
      final rows = await cache.fetch(preferCache: true);
      if (!mounted || !current() || owner != AuthService.instance.userId) return;
      final favorites = rows
          .where((row) => row['url'] == targetUrl)
          .map((row) => row['image'].toString())
          .toSet();
      // Keep optimistic changes while the cloud operation is pending.
      favorites.removeAll(_pendingFavoriteUrls);
      favorites.addAll(_favoritedImageUrls.intersection(_pendingFavoriteUrls));
      setState(() => _favoritedImageUrls = favorites);
    } catch (e) {
      debugPrint('Error loading favorites: $e');
    }
  }

  Future<void> _setFavorite(
    String owner,
    String thumbnailUrl, {
    required bool add,
  }) async {
    if (owner != _favoriteOwner || !_pendingFavoriteUrls.add(thumbnailUrl)) return;
    final detailUrl = '/img/${_currentImage.id}/';
    final current = _requests.favoriteEdit();
    bool active() => mounted && current() && owner == AuthService.instance.userId;

    void update(bool selected) {
      setState(() {
        if (selected) {
          _favoritedImageUrls.add(thumbnailUrl);
        } else {
          _favoritedImageUrls.remove(thumbnailUrl);
        }
      });
    }

    update(add);
    _heartController.forward(from: 0.0);
    try {
      final bookmarks = Supabase.instance.client.from('bookmarks');
      Map<String, dynamic>? inserted;
      if (add) {
        inserted = await bookmarks.insert({
          'user_id': owner,
          'url': detailUrl,
          'image': thumbnailUrl,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        }).select('id, url, image, created_at').single();
      } else {
        await bookmarks.delete()
            .eq('user_id', owner)
            .eq('url', detailUrl)
            .eq('image', thumbnailUrl);
      }

      if (active()) {
        _showNotification(
          add ? '已添加到收藏！' : '已取消收藏',
          type: add ? 'success' : 'info',
        );
      }

      // The cloud write belongs to the original owner, even after navigation.
      try {
        final cache = await FavoritesCache.open(owner);
        if (inserted != null) {
          await cache.add(inserted);
        } else {
          await cache.remove(url: detailUrl, thumbnail: thumbnailUrl);
        }
      } catch (e) {
        debugPrint('Error updating favorites cache: $e');
      }
      if (!active()) {
        if (mounted && owner == _favoriteOwner && detailUrl == '/img/${_currentImage.id}/') {
          _checkFavoriteStatus();
        }
        return;
      }
    } catch (error) {
      if (!active()) return;
      update(!add);
      _showNotification(add ? '添加收藏失败，请重试' : '取消收藏失败，请重试', type: 'error');
    } finally {
      if (active()) {
        _requests.invalidateFavorites();
        _pendingFavoriteUrls.remove(thumbnailUrl);
      }
    }
  }

  void _handleImageDoubleTap(String rawImgUrl, int index) {
    if (!AppSettings.instance.enableDetailGestures) return;
    if (AuthService.instance.userId.isNotEmpty) {
      HapticFeedback.lightImpact();
      setState(() {
        _doubleTapBurstIndex = index;
        _doubleTapBurstOffset = _imageDoubleTapDetails?.localPosition;
      });
      _doubleTapBurstController.forward(from: 0.0);
    }
    _toggleFavorite(rawImgUrl, index, allowRemove: false);
  }

  void _toggleFavorite(
    String rawImgUrl,
    int index, {
    bool allowRemove = false,
  }) async {
    final userId = AuthService.instance.userId;
    final thumbnailUrl = _getThumbnailUrl(rawImgUrl, index);

    if (userId.isEmpty) {
      showDialog(
        context: context,
        builder: (context) {
          final theme = Theme.of(context);
          return AlertDialog(
            backgroundColor: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24.0,
              vertical: 24.0,
            ),
            title: const Row(
              children: [
                Icon(Icons.login_rounded, color: Colors.amber),
                SizedBox(width: 10),
                Text('需要登录', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: MediaQuery.of(context).size.width * 0.85,
              child: const Text('请先登录以使用收藏功能！'),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _showNotification('用户未登录！', type: 'warning');
                },
                child: Text(
                  '取消',
                  style: TextStyle(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const LoginScreen(),
                    ),
                  ).then((_) {
                    if (mounted) _checkFavoriteStatus();
                  });
                },
                child: const Text('确定'),
              ),
            ],
          );
        },
      );
      return;
    }

    if (_pendingFavoriteUrls.contains(thumbnailUrl)) {
      return;
    }

    if (_favoritedImageUrls.contains(thumbnailUrl)) {
      if (allowRemove) {
        HapticFeedback.lightImpact();
        await _setFavorite(userId, thumbnailUrl, add: false);
      } else {
        _showNotification('你已经收藏过了', type: 'info');
      }
    } else {
      await _setFavorite(userId, thumbnailUrl, add: true);
    }
  }

  Future<void> _handleDownload(int index) async {
    String downloadUrl = '';
    if (_details != null && _details!.downloadUrls.length > index) {
      downloadUrl = _details!.downloadUrls[index];
    } else if (index == 0) {
      downloadUrl = _getHighResUrl(_currentImage.urls);
    } else {
      return;
    }

    final extension = downloadUrl.contains('.png') ? 'png' : 'jpg';
    final totalPages =
        int.tryParse(_currentImage.total ?? '') ??
        (_details?.downloadUrls.length ?? 1);
    final filename = totalPages > 1
        ? '${_currentImage.id}_p$index.$extension'
        : '${_currentImage.id}.$extension';

    final bool startInBackground = AppSettings.instance.backgroundDownloadImages;
    final existingTask = DownloadHelper.getTaskByFilename(filename);
    final bool alreadyRunning =
        existingTask != null && existingTask.status == 'running';

    double progress = 0.0;
    int receivedBytes = 0;
    int totalBytes = 0;
    bool dialogOpen = !startInBackground;
    bool movedToBackground = startInBackground;
    bool userCancelled = false;
    StateSetter? dialogStateSetter;

    void showBackgroundToast({required bool startedDirectly}) {
      final rootContext =
          UrlHandlerService.navigatorKey.currentContext ??
          (mounted ? context : null);
      if (rootContext == null) return;
      final message = alreadyRunning
          ? '该图片已在后台下载中，可在通知栏查看进度'
          : (startedDirectly
                ? '已开始在后台下载，可在通知栏查看进度'
                : '已在后台继续下载，可在通知栏查看进度');
      ToastHelper.show(
        rootContext,
        message,
        type: ToastType.info,
        actionLabel: '下载管理',
        onActionTap: () {
          final navState = UrlHandlerService.navigatorKey.currentState;
          navState?.push(
            MaterialPageRoute(
              settings: const RouteSettings(name: '/download_manager'),
              builder: (_) => const DownloadManagementScreen(),
            ),
          );
        },
      );
    }

    if (startInBackground) {
      showBackgroundToast(startedDirectly: true);
    } else {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              dialogStateSetter = setDialogState;
              final percentText = totalBytes > 0
                  ? '${(progress * 100).toStringAsFixed(0)}% 下载中 (${DownloadHelper.formatBytes(receivedBytes)} / ${DownloadHelper.formatBytes(totalBytes)})'
                  : (receivedBytes > 0
                        ? '已下载 ${DownloadHelper.formatBytes(receivedBytes)}...'
                        : '正在连接服务器...');

              return AlertDialog(
                backgroundColor: Theme.of(context).colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 24.0,
                ),
                title: const Text(
                  '正在下载原图',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                content: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.85,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      CircularProgressIndicator(
                        value: progress > 0.0 ? progress : null,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        percentText,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      userCancelled = true;
                      dialogOpen = false;
                      Navigator.pop(dialogContext);
                      DownloadHelper.cancelTaskByFilename(filename);
                    },
                    child: Text(
                      '取消',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () {
                      movedToBackground = true;
                      dialogOpen = false;
                      Navigator.pop(dialogContext);
                      showBackgroundToast(startedDirectly: false);
                    },
                    child: const Text('后台下载'),
                  ),
                ],
              );
            },
          );
        },
      );
    }

    try {
      final savedPath = await DownloadHelper.downloadImage(
        downloadUrl,
        filename,
        rewardOwner: AuthService.instance.userId,
        onProgress: (received, total) {
          receivedBytes = received;
          totalBytes = total;
          if (mounted && dialogOpen && dialogStateSetter != null) {
            dialogStateSetter!(() {
              if (total > 0) {
                progress = (received / total).clamp(0.0, 1.0);
              }
            });
          }
        },
      );

      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.pop(context); // Close dialog
      }

      final rootContext =
          UrlHandlerService.navigatorKey.currentContext ??
          (mounted ? context : null);
      if (rootContext != null) {
        ToastHelper.show(
          rootContext,
          movedToBackground ? '后台图片下载完成' : '图片下载成功',
          type: ToastType.success,
          actionLabel: '打开',
          onActionTap: () async {
            try {
              await OpenFilex.open(savedPath);
            } catch (e) {
              debugPrint('Failed to open file: $e');
            }
          },
        );
      }
    } catch (e) {
      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.pop(context); // Close dialog
      }
      final rootContext =
          UrlHandlerService.navigatorKey.currentContext ??
          (mounted ? context : null);
      if (rootContext == null) return;

      if (e is DownloadCancelledException || userCancelled) {
        ToastHelper.show(rootContext, '已取消下载', type: ToastType.info);
      } else if (e is DownloadPausedException) {
        if (!movedToBackground) {
          ToastHelper.show(rootContext, '下载已暂停', type: ToastType.info);
        }
      } else {
        ToastHelper.show(rootContext, '下载失败: $e', type: ToastType.error);
      }
    }
  }

  Future<String> _translateDescription(String text) async {
    if (text.isEmpty) return '';

    // We want to support both Markdown links: [text](url) and HTML <a> tags: <a href="url">text</a>
    final markdownRegex = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');
    final htmlRegex = RegExp(r'<a\b[^>]*>(.*?)<\/a>', caseSensitive: false);

    final List<String> originalLinks = [];
    final List<String> innerTexts = [];
    final List<String> linkUrls = [];
    final List<bool> isHtml = [];

    String textWithPlaceholders = text;

    // 1. Process Markdown links first
    var mdMatches = markdownRegex.allMatches(textWithPlaceholders).toList();
    int placeholderIndex = 0;
    for (final match in mdMatches) {
      final original = match.group(0)!;
      final inner = match.group(1)!;
      final url = match.group(2)!;

      originalLinks.add(original);
      innerTexts.add(inner);
      linkUrls.add(url);
      isHtml.add(false);

      // Use punctuation-free alphanumeric tokens with spaces so translation engines leave them untouched
      textWithPlaceholders = textWithPlaceholders.replaceFirst(
        original,
        ' XLINK${placeholderIndex}X ',
      );
      placeholderIndex++;
    }

    // 2. Process HTML <a> tags next (on the already replaced string)
    var htmlMatches = htmlRegex.allMatches(textWithPlaceholders).toList();
    for (final match in htmlMatches) {
      final original = match.group(0)!;
      final inner = match.group(1)!;

      // Extract href if possible
      final hrefMatch = RegExp(
        r'''href=["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(original);
      final url = hrefMatch?.group(1) ?? '';

      originalLinks.add(original);
      innerTexts.add(inner);
      linkUrls.add(url);
      isHtml.add(true);

      textWithPlaceholders = textWithPlaceholders.replaceFirst(
        original,
        ' XLINK${placeholderIndex}X ',
      );
      placeholderIndex++;
    }

    if (placeholderIndex == 0) {
      final res = await TranslationService.translate(text);
      _actualTranslationEngine = res.engine;
      return res.text;
    }

    // 3. Translate the description text with placeholders
    final descriptionResult = await TranslationService.translate(
      textWithPlaceholders,
    );
    _actualTranslationEngine = descriptionResult.engine;
    String translatedText = descriptionResult.text;

    // 4. Translate inner text of each link in parallel
    final List<String> translatedInnerTexts = await Future.wait(
      innerTexts.map((inner) async {
        if (inner.trim().isEmpty) return inner;
        try {
          final res = await TranslationService.translate(inner);
          return res.text;
        } catch (_) {
          return inner;
        }
      }).toList(),
    );

    // 5. Reconstruct and restore each link back into the translated text
    for (int i = 0; i < placeholderIndex; i++) {
      final inner = translatedInnerTexts[i];
      final url = linkUrls[i];
      final isTagHtml = isHtml[i];

      String reconstructed;
      if (isTagHtml) {
        final original = originalLinks[i];
        final openTagEndIndex = original.indexOf('>');
        final openTagPart = original.substring(0, openTagEndIndex + 1);
        reconstructed = '$openTagPart$inner</a>';
      } else {
        reconstructed = '[$inner]($url)';
      }

      // Try matching our premium alphanumeric token first
      final primaryRegex = RegExp(
        'X\\s*LINK\\s*${i}\\s*X',
        caseSensitive: false,
      );

      // Resilient fallback matching standard brackets (supports missing bracket like [[L_0], [L_0]], L_0, etc.)
      final bracketRegex = RegExp(
        '\\[*\\s*[lL]_?\\s*${i}\\s*\\]*',
        caseSensitive: false,
      );

      // Resilient fallback matching Chinese brackets (e.g. 【L_0】)
      final chineseBracketRegex = RegExp(
        '【*\\s*[lL]_?\\s*${i}\\s*】*',
        caseSensitive: false,
      );

      if (primaryRegex.hasMatch(translatedText)) {
        translatedText = translatedText.replaceFirst(
          primaryRegex,
          reconstructed,
        );
      } else if (bracketRegex.hasMatch(translatedText)) {
        translatedText = translatedText.replaceFirst(
          bracketRegex,
          reconstructed,
        );
      } else if (chineseBracketRegex.hasMatch(translatedText)) {
        translatedText = translatedText.replaceFirst(
          chineseBracketRegex,
          reconstructed,
        );
      } else {
        // Literal replacements
        translatedText = translatedText
            .replaceFirst('XLINK${i}X', reconstructed)
            .replaceFirst('[[L_$i]]', reconstructed)
            .replaceFirst('[[L_$i]', reconstructed)
            .replaceFirst('[L_$i]', reconstructed);
      }
    }

    return translatedText;
  }

  Future<void> _handleTranslation() async {
    if (_isTranslated) {
      setState(() {
        _isTranslated = false;
      });
      return;
    }

    final source = _details;
    if (source == null) return;

    setState(() {
      _isTranslating = true;
    });

    try {
      // 1. Prepare parallel translation futures for tags separately
      Future<String> tagsFuture = Future.value('');
      if (_details!.tags.isNotEmpty) {
        final cleanTags = _details!.tags.map((tag) {
          var clean = tag.replaceAll('|nolink', '');
          if (clean.contains('|slug:')) {
            clean = clean.split('|slug:').first;
          }
          clean = clean.trim();
          if (clean.startsWith('#')) {
            clean = clean.substring(1).trim();
          }
          return clean;
        }).toList();

        final translatedTagFutures = cleanTags.map((tag) {
          if (tag.trim().isEmpty) return Future.value('');
          return TranslationService.translate(
            tag,
          ).then((res) => res.text).catchError((err) {
            debugPrint('Tag "$tag" translation failed: $err');
            return tag;
          });
        }).toList();

        tagsFuture = Future.wait(translatedTagFutures).then((list) {
          return list.where((t) => t.isNotEmpty).join(', ');
        });
      }

      // 2. Prepare description translation protecting all hyperlink formats
      Future<String> descFuture = Future.value('');
      final hasDescription =
          _details!.description.isNotEmpty &&
          _details!.description != '暂无描述' &&
          _details!.description != '获取描述中...';
      if (hasDescription) {
        descFuture = _translateDescription(_details!.description).catchError((
          err,
        ) {
          debugPrint('Description translation failed: $err');
          return '';
        });
      }

      // 3. Wait for both in parallel
      final results = await Future.wait([tagsFuture, descFuture]);
      if (!mounted || !identical(source, _details)) return;
      final translatedTags = results[0];
      final translatedDesc = results[1];

      setState(() {
        _translatedTags = translatedTags;
        _translatedDescription = translatedDesc;
        _isTranslated = true;
        _isTranslating = false;
      });
    } catch (e) {
      if (!mounted || !identical(source, _details)) return;
      setState(() {
        _isTranslating = false;
      });
      if (mounted) {
        final rootContext =
            UrlHandlerService.navigatorKey.currentContext ?? context;
        ToastHelper.show(rootContext, '翻译失败，请检查网络后重试', type: ToastType.error);
      }
    }
  }

  void _showWallpaperOptions(int index) {
    if (Platform.isIOS) {
      _applyWallpaper(index, 1);
      return;
    }
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface.withValues(alpha: 0.95),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Text(
                    '设为原生壁纸 (第 ${index + 1} 张)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                _buildWallpaperOptionTile(
                  icon: Icons.wallpaper_rounded,
                  title: '设置为桌面壁纸',
                  onTap: () {
                    Navigator.pop(context);
                    _applyWallpaper(index, 1);
                  },
                  theme: theme,
                ),
                _buildWallpaperOptionTile(
                  icon: Icons.lock_rounded,
                  title: '设置为锁屏壁纸',
                  onTap: () {
                    Navigator.pop(context);
                    _applyWallpaper(index, 2);
                  },
                  theme: theme,
                ),
                _buildWallpaperOptionTile(
                  icon: Icons.phonelink_setup_rounded,
                  title: '同时设置为桌面与锁屏',
                  onTap: () {
                    Navigator.pop(context);
                    _applyWallpaper(index, 3);
                  },
                  theme: theme,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWallpaperOptionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    required ThemeData theme,
  }) {
    return ListTile(
      horizontalTitleGap: 8,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: 0.1),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: theme.colorScheme.primary),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
      ),
      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
      onTap: onTap,
    );
  }

  bool _applyingWallpaper = false;

  Future<void> _applyWallpaper(int index, int type) async {
    if (_applyingWallpaper) return;
    _applyingWallpaper = true;
    try {
      await _applyWallpaperOnce(index, type);
    } finally {
      _applyingWallpaper = false;
    }
  }

  Future<void> _applyWallpaperOnce(int index, int type) async {
    final owner = AuthService.instance.userId;
    final rewardId = const Uuid().v4();
    String downloadUrl = '';
    if (_details != null && _details!.downloadUrls.length > index) {
      downloadUrl = _details!.downloadUrls[index];
    } else if (index == 0) {
      downloadUrl = _getHighResUrl(_currentImage.urls);
    } else {
      return;
    }

    final extension = downloadUrl.contains('.png') ? 'png' : 'jpg';
    final totalPages =
        int.tryParse(_currentImage.total ?? '') ??
        (_details?.downloadUrls.length ?? 1);
    final filename = totalPages > 1
        ? '${_currentImage.id}_p$index.$extension'
        : '${_currentImage.id}.$extension';

    bool dialogOpen = true;
    bool userCancelled = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 24.0,
          vertical: 24.0,
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.85,
          child: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(
                child: Text(
                  '正在下载并应用壁纸...',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              userCancelled = true;
              dialogOpen = false;
              Navigator.pop(dialogContext);
              DownloadHelper.cancelTaskByFilename(filename);
            },
            child: Text(
              '取消',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    try {
      final savedPath = await DownloadHelper.downloadImage(
        downloadUrl,
        filename,
        onProgress: (received, total) {},
      );

      final success = await WallpaperService.setWallpaper(savedPath, type);

      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.pop(context); // Close dialog
      }
      if (success) await KanbanService.instance.wallpaperReward(owner, rewardId);
      if (mounted && success) {
        if (Platform.isIOS) {
          showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text('已保存至系统相册'),
              content: const Text(
                '由于 iOS 系统限制，第三方应用无法直接更换桌面或锁屏壁纸。\n\n请打开系统「照片」App 找到刚刚保存的图片，点击分享按钮并选择「用作墙纸」，或在锁屏界面长按自定义壁纸。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('知道了'),
                ),
              ],
            ),
          );
        } else {
          _showNotification('壁纸设置成功！', type: 'success');
        }
      }
    } catch (e) {
      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.pop(context); // Close dialog
      }
      if (mounted) {
        if (e is DownloadCancelledException || userCancelled) {
          _showNotification('已取消设置壁纸', type: 'info');
        } else if (e is DownloadPausedException) {
          _showNotification('下载已暂停', type: 'info');
        } else {
          _showNotification('设置壁纸失败: $e', type: 'error');
        }
      }
    }
  }

  void _handleShare(BuildContext context) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final String shareText =
        '分享二次元插画 (ID: ${_currentImage.id}) By ${_currentImage.category} @${_currentImage.cleanUser}\n网页链接: https://www.moely.link/img/${_currentImage.id}/';
    SharePlus.instance.share(
      ShareParams(
        text: shareText,
        sharePositionOrigin: box != null
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
  }

  void _openFullscreenViewer(List<String> urls, int initialIndex) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            FullscreenImageViewer(imageUrls: urls, initialIndex: initialIndex),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platformColor = theme.colorScheme.primary;

    // List of previews to display
    final List<String> previewsToDisplay = [];
    if (_isLoadingDetails ||
        _details == null ||
        _details!.previewUrls.isEmpty) {
      previewsToDisplay.add(_getHighResUrl(_currentImage.urls));
    } else {
      previewsToDisplay.addAll(_details!.previewUrls);
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Listener(
        onPointerDown: (event) {
          if (_activePointerId == null) {
            _activePointerId = event.pointer;
            if (_horizontalResetController.isAnimating) {
              _horizontalResetController.stop();
            }
            _swipeVelocityTracker = VelocityTracker.withKind(event.kind)
              ..addPosition(event.timeStamp, event.position);
            final screenWidth = MediaQuery.sizeOf(context).width;
            // Reserve 24dp on both edges for Android system navigation gestures
            _allowHorizontalTracking =
                AppSettings.instance.enableDetailGestures &&
                event.position.dx > 24.0 &&
                event.position.dx < screenWidth - 24.0;
            _horizontalLock = null;
            _lockedHorizontalDirection = 0;
            _isDrivingRouteSwipeBack = false;
            _dragAccumulatedDelta = Offset.zero;
            _horizontalThresholdReached = false;
          } else if (event.pointer != _activePointerId) {
            _cancelNavigationGesture();
          }
        },
        onPointerMove: (event) {
          if (event.pointer != _activePointerId ||
              !_scrollController.hasClients ||
              _isTransitioningImage) {
            return;
          }

          _swipeVelocityTracker?.addPosition(event.timeStamp, event.position);
          final screenWidth = MediaQuery.sizeOf(context).width;

          if (_allowHorizontalTracking && _horizontalLock == null) {
            _dragAccumulatedDelta += event.delta;
            final absDx = _dragAccumulatedDelta.dx.abs();
            final absDy = _dragAccumulatedDelta.dy.abs();
            if (absDx > 16.0 || absDy > 16.0) {
              _horizontalLock = absDx > absDy * 1.5;
              if (_horizontalLock == true) {
                _lockedHorizontalDirection =
                    _dragAccumulatedDelta.dx >= 0 ? 1 : -1;
                if (_lockedHorizontalDirection == 1) {
                  final swipeRoute = InteractiveSwipePageRoute.of(context);
                  if (swipeRoute != null && swipeRoute.canSwipeBack) {
                    swipeRoute.startSwipeBack();
                    _isDrivingRouteSwipeBack = true;
                  }
                }
              }
            }
          }

          if (_horizontalLock == true) {
            if (_isDrivingRouteSwipeBack) {
              final swipeRoute = InteractiveSwipePageRoute.of(context);
              swipeRoute?.updateSwipeBack(event.delta.dx, screenWidth);
              final routeProgress = swipeRoute?.swipeProgress ?? 0.0;
              if (routeProgress >= 0.28 && !_horizontalThresholdReached) {
                _horizontalThresholdReached = true;
                HapticFeedback.mediumImpact();
              } else if (routeProgress < 0.28) {
                _horizontalThresholdReached = false;
              }
              return;
            }

            double nextDrag = _horizontalDragNotifier.value;
            if (_lockedHorizontalDirection == -1) {
              if (_canOpenArtistProfile) {
                nextDrag =
                    (nextDrag + event.delta.dx).clamp(-screenWidth, 0.0);
              } else {
                // High-damping feedback clamped strictly <= 0 so it never crosses into fallback right-swipe
                nextDrag =
                    (nextDrag + event.delta.dx * 0.45).clamp(-80.0, 0.0);
              }
            } else if (_lockedHorizontalDirection == 1) {
              // Fallback right-swipe tracking when pushed via standard PageRoute
              nextDrag = (nextDrag + event.delta.dx).clamp(0.0, screenWidth);
            }
            _horizontalDragNotifier.value = nextDrag;

            final double leftProgress =
                nextDrag < 0 ? (-nextDrag / screenWidth) : 0.0;
            final double rightProgress =
                nextDrag > 0 ? (nextDrag / screenWidth) : 0.0;
            final bool reached =
                (_canOpenArtistProfile && leftProgress >= 0.22) ||
                rightProgress >= 0.25;
            if (reached && !_horizontalThresholdReached) {
              _horizontalThresholdReached = true;
              HapticFeedback.mediumImpact();
            } else if (!reached) {
              _horizontalThresholdReached = false;
            }
            return;
          }

          final pos = _scrollController.position;
          final dy = event.delta.dy;

          if (_hasPrevImage &&
              _overscrollBottomNotifier.value == 0.0 &&
              (_overscrollTopNotifier.value > 0.0 ||
                  (dy > 0 && pos.pixels <= pos.minScrollExtent + 1.0))) {
            _overscrollTopNotifier.value =
                (_overscrollTopNotifier.value + dy).clamp(0.0, 200.0);
          } else if (AppSettings.instance.enableOverscrollRandom &&
              _overscrollTopNotifier.value == 0.0 &&
              (_overscrollBottomNotifier.value > 0.0 ||
                  (dy < 0 && pos.pixels >= pos.maxScrollExtent - 1.0))) {
            _overscrollBottomNotifier.value =
                (_overscrollBottomNotifier.value - dy).clamp(0.0, 200.0);
          }
        },
        onPointerUp: (event) {
          if (event.pointer == _activePointerId) {
            _activePointerId = null;
            final vx =
                _swipeVelocityTracker?.getVelocity().pixelsPerSecond.dx ?? 0.0;
            _swipeVelocityTracker = null;
            _handleScrollRelease(velocityX: vx);
          }
        },
        onPointerCancel: (event) {
          if (event.pointer == _activePointerId) _cancelNavigationGesture();
        },
        child: ValueListenableBuilder<double>(
          valueListenable: _horizontalDragNotifier,
          builder: (context, drag, detailStack) {
            final screenWidth = MediaQuery.sizeOf(context).width;
            final bool hasLeftArtistPreview =
                drag < -0.5 && _canOpenArtistProfile;
            final double leftProgress = hasLeftArtistPreview
                ? (-drag / screenWidth).clamp(0.0, 1.0)
                : 0.0;
            final bool hasFallbackRightSwipe = drag > 0.5;

            final Offset primaryOffset;
            if (hasLeftArtistPreview) {
              primaryOffset = Offset(-0.30 * screenWidth * leftProgress, 0);
            } else if (hasFallbackRightSwipe) {
              primaryOffset = Offset(drag, 0);
            } else {
              // Keep detail page stationary when no artist profile exists to avoid edge flicker
              primaryOffset = Offset.zero;
            }

            // Fixed-slot Stack with ValueKeys so detailStack is never unmounted/rebuilt
            return Stack(
              children: [
                Positioned.fill(
                  key: const ValueKey('swipe_fallback_bg'),
                  child: hasFallbackRightSwipe
                      ? ColoredBox(
                          color: theme.colorScheme.surface.withValues(
                            alpha: 0.92,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 24),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.arrow_back_ios_new_rounded,
                                    size: 18,
                                    color: platformColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    (drag / screenWidth) >= 0.25
                                        ? '松手返回'
                                        : '右滑返回',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.75),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Positioned.fill(
                  key: const ValueKey('detail_body_layer'),
                  child: Transform.translate(
                    offset: primaryOffset,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        detailStack!,
                        if (hasLeftArtistPreview)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ColoredBox(
                                color: Colors.black.withValues(
                                  alpha: 0.22 * leftProgress,
                                ),
                              ),
                            ),
                          ),
                        if (hasFallbackRightSwipe)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: -18,
                            width: 18,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.24),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned.fill(
                  key: const ValueKey('swipe_overlay_layer'),
                  child: IgnorePointer(
                    child: hasLeftArtistPreview
                        ? Transform.translate(
                            offset: Offset(
                              screenWidth * (1.0 - leftProgress),
                              0,
                            ),
                            child: _buildArtistPreviewWindow(
                              theme,
                              platformColor,
                              leftProgress,
                            ),
                          )
                        : (drag < -0.5
                              ? _buildHorizontalSwipeIndicator(
                                  platformColor,
                                  drag,
                                )
                              : const SizedBox.shrink()),
                  ),
                ),
              ],
            );
          },
          child: Stack(
          children: [
            // Dynamic scrolling view containing all illustrations and then metadata at the end (Pixiv-Style)
            Positioned.fill(
              child: SingleChildScrollView(
                key: widget.isOnboardingTour ? ImageDetailScreen.scrollBodyKey : null,
                controller: _scrollController,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.only(
                  top: MediaQuery.of(context).padding.top + 60,
                  bottom: 100, // Room for FAB share and bottom spacing
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. List of illustrations stacked vertically (前面展示图片)
                    ...List.generate(previewsToDisplay.length, (index) {
                      final imgUrl = previewsToDisplay[index];
                      final isFavorited = _favoritedImageUrls.contains(
                        _getThumbnailUrl(imgUrl, index),
                      );

                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8.0,
                          vertical: 8.0,
                        ),
                        child: Stack(
                          children: [
                            // Tap image to trigger immersive zoom view, double tap to favorite
                            ListenableBuilder(
                              listenable: AppSettings.instance,
                              builder: (context, child) {
                                final enableDoubleTap = AppSettings
                                    .instance
                                    .enableDetailGestures;
                                return GestureDetector(
                                  onTap: () => _openFullscreenViewer(
                                    previewsToDisplay,
                                    index,
                                  ),
                                  onDoubleTapDown: enableDoubleTap
                                      ? (details) =>
                                          _imageDoubleTapDetails = details
                                      : null,
                                  onDoubleTap: enableDoubleTap
                                      ? () =>
                                          _handleImageDoubleTap(imgUrl, index)
                                      : null,
                                  child: child,
                                );
                              },
                              child: Container(
                                key: (widget.isOnboardingTour && index == 0)
                                    ? ImageDetailScreen.previewImageKey
                                    : null,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.08,
                                      ),
                                      blurRadius: 16,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: Hero(
                                    tag: index == 0
                                        ? (widget.heroPrefix != null &&
                                                  _currentImage.id ==
                                                      widget.image.id
                                              ? '${widget.heroPrefix}_${_currentImage.id}'
                                              : 'img_${_currentImage.id}')
                                        : 'img_${_currentImage.id}_p$index',
                                    child: imgUrl.isEmpty
                                        ? Container(
                                            height: 250,
                                            decoration: BoxDecoration(
                                              color: theme
                                                  .colorScheme
                                                  .surfaceContainerHighest
                                                  .withValues(alpha: 0.5),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            alignment: Alignment.center,
                                            padding: const EdgeInsets.all(16),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  Icons.wifi_off_rounded,
                                                  size: 44,
                                                  color:
                                                      theme.colorScheme.error,
                                                ),
                                                const SizedBox(height: 12),
                                                Text(
                                                  '未能获取图片信息',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w500,
                                                    color: theme
                                                        .colorScheme
                                                        .onSurface
                                                        .withValues(alpha: 0.7),
                                                  ),
                                                ),
                                                const SizedBox(height: 12),
                                                ElevatedButton.icon(
                                                  onPressed: () => _loadDetails(
                                                    forceRefresh: true,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.refresh_rounded,
                                                    size: 16,
                                                  ),
                                                  label: const Text(
                                                    '重新加载',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: theme
                                                        .colorScheme
                                                        .primaryContainer,
                                                    foregroundColor: theme
                                                        .colorScheme
                                                        .onPrimaryContainer,
                                                    elevation: 0,
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                          vertical: 8,
                                                        ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        : CachedNetworkImage(
                                            cacheManager:
                                                AppImageCacheManager(),
                                            imageUrl: imgUrl,
                                            httpHeaders: {
                                              'User-Agent':
                                                  UserAgentService.userAgent,
                                            },
                                            fit: BoxFit.fitWidth,
                                            placeholder: (context, url) =>
                                                _buildPlaceholder(
                                                  context,
                                                  url,
                                                  index,
                                                  theme,
                                                  platformColor,
                                                ),
                                            errorWidget: (context, url, error) => Container(
                                              height: 250,
                                              decoration: BoxDecoration(
                                                color: theme
                                                    .colorScheme
                                                    .surfaceContainerHighest
                                                    .withValues(alpha: 0.5),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              alignment: Alignment.center,
                                              padding: const EdgeInsets.all(16),
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.broken_image_rounded,
                                                    size: 44,
                                                    color: theme
                                                        .colorScheme
                                                        .error
                                                        .withValues(alpha: 0.8),
                                                  ),
                                                  const SizedBox(height: 12),
                                                  Text(
                                                    '图片加载失败，请检查网络',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: theme
                                                          .colorScheme
                                                          .onSurface
                                                          .withValues(
                                                            alpha: 0.7,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 12),
                                                  ElevatedButton.icon(
                                                    onPressed: () {
                                                      CachedNetworkImage.evictFromCache(
                                                        imgUrl,
                                                        cacheManager:
                                                            AppImageCacheManager(),
                                                      );
                                                      setState(() {
                                                        _loadDetails(
                                                          forceRefresh: true,
                                                        );
                                                      });
                                                    },
                                                    icon: const Icon(
                                                      Icons.refresh_rounded,
                                                      size: 16,
                                                    ),
                                                    label: const Text(
                                                      '重新加载',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: theme
                                                          .colorScheme
                                                          .primaryContainer,
                                                      foregroundColor: theme
                                                          .colorScheme
                                                          .onPrimaryContainer,
                                                      elevation: 0,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 16,
                                                            vertical: 8,
                                                          ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),

                            // Double-tap heart burst animation overlay
                            if (_doubleTapBurstIndex == index &&
                                _doubleTapBurstOffset != null)
                              Positioned(
                                left: _doubleTapBurstOffset!.dx - 44,
                                top: _doubleTapBurstOffset!.dy - 44,
                                child: IgnorePointer(
                                  child: SizedBox(
                                    width: 88,
                                    height: 88,
                                    child: Center(
                                      child: AnimatedBuilder(
                                        animation: _doubleTapBurstController,
                                        builder: (context, _) {
                                          return Opacity(
                                            opacity:
                                                _doubleTapBurstOpacity.value,
                                            child: Transform.scale(
                                              scale: _doubleTapBurstScale.value,
                                              child: Icon(
                                                Icons.favorite_rounded,
                                                color: Colors.redAccent,
                                                size: 72,
                                                shadows: [
                                                  Shadow(
                                                    color: Colors.black
                                                        .withValues(alpha: 0.35),
                                                    blurRadius: 16,
                                                    offset: const Offset(0, 4),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                            // 2. Action overlay on TOP-RIGHT of EACH image: Frosted Glass download/favorite/wallpaper capsule
                            Positioned(
                              top: 14,
                              right: 14,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: 8,
                                    sigmaY: 8,
                                  ),
                                  child: Container(
                                    key: (widget.isOnboardingTour && index == 0)
                                        ? ImageDetailScreen.quickActionsKey
                                        : null,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      color: Colors.black.withValues(
                                        alpha: 0.45,
                                      ),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.15,
                                        ),
                                        width: 0.6,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.08,
                                          ),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // Favorite Action (tap capsule icon toggles add/remove)
                                        GestureDetector(
                                          onTap: () => _toggleFavorite(
                                            imgUrl,
                                            index,
                                            allowRemove: true,
                                          ),
                                          child: ScaleTransition(
                                            scale: _heartScaleAnimation,
                                            child: Icon(
                                              isFavorited
                                                  ? Icons.favorite_rounded
                                                  : Icons
                                                        .favorite_border_rounded,
                                              color: isFavorited
                                                  ? Colors.redAccent
                                                  : Colors.white,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),

                                        // Download Action
                                        GestureDetector(
                                          onTap: () => _handleDownload(index),
                                          child: const Icon(
                                            Icons.download_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                        const SizedBox(width: 14),

                                        // Wallpaper Action
                                        GestureDetector(
                                          onTap: () =>
                                              _showWallpaperOptions(index),
                                          child: const Icon(
                                            Icons.wallpaper_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // 3. Resolution overlay on BOTTOM-RIGHT of EACH image: Frosted Glass resolution badge
                            if (!_isLoadingDetails &&
                                _details != null &&
                                _details!.resolution.isNotEmpty)
                              Positioned(
                                bottom: 14,
                                right: 14,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: BackdropFilter(
                                    filter: ImageFilter.blur(
                                      sigmaX: 8,
                                      sigmaY: 8,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      color: Colors.black.withValues(
                                        alpha: 0.45,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.aspect_ratio_rounded,
                                            color: Colors.white,
                                            size: 13,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            _details!.resolution.replaceAll(
                                              '原图尺寸：',
                                              '',
                                            ),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }),

                    // Multi-image Page indicator text helper if total > 1
                    if (previewsToDisplay.length > 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18.0,
                          vertical: 4.0,
                        ),
                        child: Text(
                          '共 ${previewsToDisplay.length} 张图片，滑动浏览，轻触图片可全屏双击缩放',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.5,
                            ),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),

                    const SizedBox(height: 16),

                    // 3. Metadata details & descriptions section at the end (最后显示描述，类似Pixiv)
                    _buildPixivDetailsCard(theme, platformColor),

                    // 4. Related Works Recommendation Section (outside main card)
                    if (!_isLoadingDetails &&
                        _details != null &&
                        _details!.relatedWorks.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8.0, 8.0, 8.0, 24.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.grid_view_rounded,
                                  size: 18,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '相关推荐',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _buildRelatedWorksSection(theme),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Status bar background shield (so content doesn't bleed into status bar)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.of(context).padding.top,
              child: Container(color: theme.colorScheme.surface),
            ),

            // 4. Custom Sleek Transparent App Bar Header
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 8,
              right: 8,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Back Button with Liquid Glass Top-Left & Bottom-Right Specular Light Arcs
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ClipOval(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                              child: Container(color: Colors.transparent),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _LiquidGlassCirclePainter(
                              isDark: theme.brightness == Brightness.dark,
                              surfaceColor: theme.colorScheme.surface,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IconButton(
                            icon: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: theme.colorScheme.onSurface,
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              Clipboard.setData(
                                ClipboardData(text: _displayTitle),
                              );
                              ToastHelper.show(
                                context,
                                '已复制标题: $_displayTitle',
                              );
                            },
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              height: 48,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: theme.brightness == Brightness.dark
                                      ? [
                                          theme.colorScheme.surface.withValues(
                                            alpha: 0.55,
                                          ),
                                          theme.colorScheme.surface.withValues(
                                            alpha: 0.40,
                                          ),
                                        ]
                                      : [
                                          theme.colorScheme.surface.withValues(
                                            alpha: 0.70,
                                          ),
                                          theme.colorScheme.surface.withValues(
                                            alpha: 0.50,
                                          ),
                                        ],
                                ),
                                border: Border.all(
                                  color: theme.brightness == Brightness.dark
                                      ? Colors.white.withValues(alpha: 0.25)
                                      : Colors.white.withValues(alpha: 0.55),
                                  width: 0.8,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.08),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: RepaintBoundary(
                                child: AutoScrollingText(
                                  text: _displayTitle,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  centerWhenNoScroll: false,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Open Original Source Button with Liquid Glass Top-Left & Bottom-Right Specular Light Arcs
                  SizedBox(
                    key: widget.isOnboardingTour ? ImageDetailScreen.sourceBtnKey : null,
                    width: 48,
                    height: 48,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ClipOval(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                              child: Container(color: Colors.transparent),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _LiquidGlassCirclePainter(
                              isDark: theme.brightness == Brightness.dark,
                              surfaceColor: theme.colorScheme.surface,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IconButton(
                            icon: Icon(
                              Icons.open_in_new_rounded,
                              color: theme.colorScheme.onSurface,
                              size: 20,
                            ),
                            tooltip: '查看原帖',
                            onPressed: () {
                              if (_details != null &&
                                  _details!.sourceUrl.isNotEmpty) {
                                UrlHandlerService.launchExternalLink(
                                  context,
                                  _details!.sourceUrl,
                                );
                              } else {
                                ToastHelper.show(context, '暂无原帖链接');
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 5. Floating Share Button (右下角显示一个悬浮的分享按钮)
            Positioned(
              right: 20,
              bottom: 24,
              child: FloatingActionButton(
                key: widget.isOnboardingTour ? ImageDetailScreen.shareFabKey : null,
                onPressed: () => _handleShare(context),
                backgroundColor: platformColor,
                foregroundColor: Colors.white,
                shape: const CircleBorder(),
                elevation: 6,
                child: const Icon(Icons.share_rounded),
              ),
            ),

            // 6. Top Overscroll Indicator (Return to previous)
            Positioned(
              top: MediaQuery.of(context).padding.top + 80,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _overscrollTopNotifier,
                builder: (context, overscrollTop, _) {
                  if (overscrollTop <= 5 || !_hasPrevImage) {
                    return const SizedBox.shrink();
                  }
                  final progress =
                      (math.min(overscrollTop, 100.0) / 100.0).clamp(0.0, 1.0);
                  return Center(
                    child: RepaintBoundary(
                      child: Opacity(
                        opacity: progress,
                        child: Transform.scale(
                          scale: 0.8 + 0.2 * progress,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: platformColor,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 12,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  overscrollTop >= 100
                                      ? '释放以返回上一张'
                                      : '继续下拉返回上一张 (${overscrollTop.toInt()}/100)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // 7. Bottom Overscroll Indicator (Random next image)
            Positioned(
              bottom: 110,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _overscrollBottomNotifier,
                builder: (context, overscrollBottom, _) {
                  if (overscrollBottom <= 5) {
                    return const SizedBox.shrink();
                  }
                  final progress =
                      (math.min(overscrollBottom, 100.0) / 100.0).clamp(0.0, 1.0);
                  return Center(
                    child: RepaintBoundary(
                      child: Opacity(
                        opacity: progress,
                        child: Transform.scale(
                          scale: 0.8 + 0.2 * progress,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: platformColor,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 12,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  overscrollBottom >= 100
                                      ? '释放以探索随机图片'
                                      : '继续上拉探索随机图片 (${overscrollBottom.toInt()}/100)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // 8. Horizontal Swipe Edge Indicators removed from inner Stack (rendered at outer Stack)
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildArtistPreviewWindow(
    ThemeData theme,
    Color platformColor,
    double progress,
  ) {
    final bool isReady = progress >= 0.22;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Scaffold(
          backgroundColor: theme.colorScheme.surface,
          appBar: AppBar(
            title: SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  _artistDisplayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
            centerTitle: true,
            elevation: 0,
            backgroundColor: Colors.transparent,
            leading: const Icon(Icons.arrow_back_ios_new_rounded),
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: 12),
                child: Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.08,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.shadow.withValues(alpha: 0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: platformColor.withValues(alpha: 0.12),
                        ),
                        child: Icon(
                          Icons.palette_outlined,
                          size: 30,
                          color: platformColor,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _artistDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isReady ? '松手进入画师主页' : '继续左滑查看画师作品',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: isReady
                                    ? platformColor
                                    : theme.colorScheme.onSurface.withValues(
                                        alpha: 0.55,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: platformColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          left: -18,
          width: 18,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.24),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalSwipeIndicator(Color platformColor, double drag) {
    if (drag.abs() <= 6.0) {
      return const SizedBox.shrink();
    }
    final progress = (drag.abs() / _swipeTriggerThreshold).clamp(0.0, 1.0);

    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: RepaintBoundary(
          child: Opacity(
            opacity: progress,
            child: Transform.translate(
              offset: Offset((1.0 - progress) * 20.0, 0),
              child: Transform.scale(
                scale: 0.88 + 0.12 * progress,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade700.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.person_off_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _isLoadingDetails ? '画师信息加载中' : '暂无画师主页',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPixivDetailsCard(ThemeData theme, Color platformColor) {
    const Map<String, String> languageNames = {
      'zh-CN': '中文(简体)',
      'zh-TW': '中文(繁体)',
      'en': '英语',
      'ja': '日语',
      'ko': '韩语',
    };

    final targetLangName =
        languageNames[AppSettings.instance.translationLanguage] ?? '中文';
    final actualEngine = _actualTranslationEngine.isNotEmpty
        ? _actualTranslationEngine
        : AppSettings.instance.translationEngine;
    final String engineName;
    if (actualEngine == 'google') {
      engineName = '谷歌翻译';
    } else if (actualEngine == 'reverso') {
      engineName = 'Reverso 翻译';
    } else if (actualEngine == 'mymemory') {
      engineName = 'MyMemory 翻译';
    } else {
      engineName = '微软翻译';
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 16.0),
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24.0),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasDetailsError)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.colorScheme.error.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    size: 20,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '网络连接受限，详情与高清图未完全加载',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _loadDetails(forceRefresh: true),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text(
                      '重试',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),

          // Creator & Platform badges row
          Row(
            children: [
              Expanded(
                child: _canOpenArtistProfile
                    ? Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _openArtistProfile,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 4,
                              horizontal: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.palette_outlined,
                                  size: 15,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _details?.user.isNotEmpty == true &&
                                            _details!.user != 'Unknown'
                                        ? _details!.user
                                        : _currentImage.cleanUser,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.primary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.palette_outlined,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _details?.user.isNotEmpty == true &&
                                      _details!.user != 'Unknown'
                                  ? _details!.user
                                  : _currentImage.cleanUser,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => CategoryGridScreen(
                        categoryCode: _currentImage.category.toLowerCase(),
                        title: _currentImage.category,
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: platformColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: platformColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _currentImage.category,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: platformColor,
                    ),
                  ),
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1),
          ),

          // Illustration Description (直接渲染文本，去掉多余卡片)
          Text(
            '作品描述',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          _isLoadingDetails
              ? Text(
                  '获取描述中...',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                  ),
                )
              : _hasDetailsError
              ? Row(
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '详情加载失败',
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.colorScheme.error,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _loadDetails(forceRefresh: true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 14,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '重新加载',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : _buildClickableDescription(
                  (_isTranslated && _translatedDescription.isNotEmpty)
                      ? _translatedDescription
                      : _details?.description ?? '暂无描述',
                  theme,
                ),

          // Twitter-Style Minimalist Translation Trigger
          if (!_isLoadingDetails &&
              _details != null &&
              AppSettings.instance.enableTranslation) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: _isTranslating
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '正在翻译...',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    )
                  : InkWell(
                      onTap: _handleTranslation,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.translate_rounded,
                              size: 13,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _isTranslated
                                  ? '显示原文'
                                  : '翻译简介和标签为$targetLangName',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            if (_isTranslated) ...[
                              const SizedBox(width: 6),
                              Text(
                                '(由$engineName提供)',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
            ),
          ],

          const SizedBox(height: 20),

          // Illustration Tags List
          Text(
            '插画标签',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          _isLoadingDetails
              ? const Center(child: CircularProgressIndicator())
              : _buildTagsChipCloud(theme),
        ],
      ),
    );
  }

  Widget _buildRelatedWorksSection(ThemeData theme) {
    final items = _details?.relatedWorks ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 600 ? 3 : 2;
        const spacing = 10.0;

        return GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childAspectRatio: 0.72,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              color: theme.colorScheme.surface,
              elevation: 2,
              shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.06),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  Navigator.push(
                    context,
                    InteractiveSwipePageRoute(
                      builder: (context) => ImageDetailScreen(
                        image: MoelyImage(
                          id: item.id,
                          title: item.title.isNotEmpty ? item.title : null,
                          user: item.artist.isNotEmpty
                              ? item.artist
                              : 'Unknown',
                          category: item.category.isNotEmpty
                              ? item.category
                              : 'Other',
                          urls: item.thumb,
                        ),
                      ),
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedNetworkImage(
                            cacheManager: AppImageCacheManager(),
                            imageUrl: item.thumb,
                            httpHeaders: {
                              'User-Agent': UserAgentService.userAgent,
                            },
                            fit: BoxFit.cover,
                            placeholder: (context, url) => Container(
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: const Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            ),
                            errorWidget: (context, url, error) => Container(
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: const Center(
                                child: Icon(
                                  Icons.broken_image_rounded,
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title.isNotEmpty
                                ? item.title
                                : 'ID: ${item.id}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              _buildRelatedPlatformIcon(item.category, theme),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  item.artist.isNotEmpty
                                      ? item.artist
                                      : 'Unknown',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRelatedPlatformIcon(String category, ThemeData theme) {
    final cat = category.toLowerCase();
    if (cat == 'pixiv') {
      return FaIcon(
        FontAwesomeIcons.pixiv,
        size: 11,
        color: theme.colorScheme.primary,
      );
    } else if (cat == 'twitter') {
      return FaIcon(
        FontAwesomeIcons.squareTwitter,
        size: 11,
        color: theme.colorScheme.primary,
      );
    } else {
      return Icon(
        Icons.alternate_email_rounded,
        size: 11,
        color: theme.colorScheme.primary,
      );
    }
  }

  Widget _buildClickableDescription(String text, ThemeData theme) {
    if (text.isEmpty) return const SizedBox.shrink();

    final List<InlineSpan> spans = [];
    final linkRegex = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

    int lastIdx = 0;
    final matches = linkRegex.allMatches(text);

    for (final match in matches) {
      // 1. Add plain text before match
      if (match.start > lastIdx) {
        spans.add(
          TextSpan(
            text: text.substring(lastIdx, match.start),
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
        );
      }

      // 2. Add clickable link
      final linkText = match.group(1) ?? '';
      final url = match.group(2) ?? '';

      spans.add(
        TextSpan(
          text: linkText,
          style: TextStyle(
            fontSize: 13,
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
            decoration: TextDecoration.underline,
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () {
              UrlHandlerService.handleUrl(context, url);
            },
        ),
      );

      lastIdx = match.end;
    }

    // 3. Add remaining text
    if (lastIdx < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(lastIdx),
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
          ),
        ),
      );
    }

    return RichText(text: TextSpan(children: spans));
  }

  Widget _buildTagsChipCloud(ThemeData theme) {
    if (_details == null || _details!.tags.isEmpty) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const TagGridScreen(tag: '暂无标签'),
              ),
            );
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
              ),
            ),
            child: Text(
              '#暂无标签',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    final List<String> translatedTagList =
        _isTranslated && _translatedTags.isNotEmpty
        ? _translatedTags.split(RegExp(r'[,，、]+')).map((s) => s.trim()).toList()
        : [];

    int index = 0;

    return Wrap(
      spacing: 8.0,
      runSpacing: 8.0,
      children: _details!.tags.map((tag) {
        final isClickable = !tag.endsWith('|nolink');
        final currentIdx = index++;

        // Determine the display tag text
        String displayTag;
        if (_isTranslated &&
            translatedTagList.length > currentIdx &&
            translatedTagList[currentIdx].isNotEmpty) {
          final translatedText = translatedTagList[currentIdx];
          displayTag = translatedText.startsWith('#')
              ? translatedText
              : '#$translatedText';
        } else {
          if (tag.contains('|slug:')) {
            displayTag = tag.split('|slug:').first;
          } else {
            displayTag = tag.replaceAll('|nolink', '');
          }
        }

        final cleanTag = displayTag.replaceAll('#', '');

        String targetSlug;
        if (tag.contains('|slug:')) {
          targetSlug = tag.split('|slug:').last;
        } else {
          targetSlug = cleanTag;
        }

        if (isClickable) {
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        TagGridScreen(tag: targetSlug, displayName: cleanTag),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  ),
                ),
                child: Text(
                  displayTag,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        } else {
          // Muted non-clickable style
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.1),
              ),
            ),
            child: Text(
              displayTag,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                fontWeight: FontWeight.w500,
              ),
            ),
          );
        }
      }).toList(),
    );
  }
}

/// Fully Immersive fullscreen swipeable & zoomable view for illustration lists
class FullscreenImageViewer extends StatefulWidget {
  final List<String> imageUrls;
  final int initialIndex;

  const FullscreenImageViewer({
    super.key,
    required this.imageUrls,
    required this.initialIndex,
  });

  @override
  State<FullscreenImageViewer> createState() => _FullscreenImageViewerState();
}

class _FullscreenImageViewerState extends State<FullscreenImageViewer> {
  late final PageController _pageController;
  late int _currentIndex;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Pager with zoomable interactive viewer for each image
          Positioned.fill(
            child: PageView.builder(
              controller: _pageController,
              physics: _isZoomed
                  ? const NeverScrollableScrollPhysics()
                  : const BouncingScrollPhysics(),
              itemCount: widget.imageUrls.length,
              onPageChanged: (idx) {
                setState(() {
                  _currentIndex = idx;
                });
              },
              itemBuilder: (context, index) {
                return FullscreenImageItem(
                  imageUrl: widget.imageUrls[index],
                  onZoomStateChanged: (zoomed) {
                    setState(() {
                      _isZoomed = zoomed;
                    });
                  },
                );
              },
            ),
          ),

          // Fullscreen Header: Back button & Page Indicator
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 8,
            right: 8,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ClipOval(
                  child: Container(
                    color: Colors.black45,
                    child: IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ),
                if (widget.imageUrls.length > 1)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / ${widget.imageUrls.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                const SizedBox(width: 48), // spacer balance
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class FullscreenImageItem extends StatefulWidget {
  final String imageUrl;
  final ValueChanged<bool> onZoomStateChanged;

  const FullscreenImageItem({
    super.key,
    required this.imageUrl,
    required this.onZoomStateChanged,
  });

  @override
  State<FullscreenImageItem> createState() => _FullscreenImageItemState();
}

class _FullscreenImageItemState extends State<FullscreenImageItem>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformationController =
      TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;

  AnimationController? _animationController;
  Animation<Matrix4>? _animation;

  @override
  void initState() {
    super.initState();
    _transformationController.addListener(_handleTransformChanged);
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
  }

  @override
  void dispose() {
    _transformationController.removeListener(_handleTransformChanged);
    _transformationController.dispose();
    _animationController?.dispose();
    super.dispose();
  }

  void _handleTransformChanged() {
    final double scale = _transformationController.value.getMaxScaleOnAxis();
    final bool isZoomed = scale > 1.001;
    if (isZoomed != _isZoomed) {
      setState(() {
        _isZoomed = isZoomed;
      });
      widget.onZoomStateChanged(isZoomed);
    }
  }

  void _runAnimation(Matrix4 targetMatrix) {
    _animation?.removeListener(_onAnimationTick);
    _animationController!.stop();

    _animation =
        Matrix4Tween(
          begin: _transformationController.value,
          end: targetMatrix,
        ).animate(
          CurvedAnimation(
            parent: _animationController!,
            curve: Curves.easeOutCubic,
          ),
        );

    _animation!.addListener(_onAnimationTick);
    _animationController!.forward(from: 0.0);
  }

  void _onAnimationTick() {
    _transformationController.value = _animation!.value;
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      // Smoothly zoom out/reset
      _runAnimation(Matrix4.identity());
    } else {
      // Smoothly zoom in at double tap position
      final position = _doubleTapDetails?.localPosition ?? Offset.zero;
      final double scale = 2.5;
      final x = -position.dx * (scale - 1.0);
      final y = -position.dy * (scale - 1.0);

      final targetMatrix = Matrix4.identity()
        ..translateByDouble(x, y, 0, 1)
        ..scaleByDouble(scale, scale, scale, 1);

      _runAnimation(targetMatrix);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapDetails = details,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.0,
        child: Center(
          child: CachedNetworkImage(
            cacheManager: AppImageCacheManager(),
            imageUrl: widget.imageUrl,
            httpHeaders: {'User-Agent': UserAgentService.userAgent},
            fit: BoxFit.contain,
            placeholder: (context, url) =>
                const CircularProgressIndicator(color: Colors.white70),
            errorWidget: (context, url, error) => const Icon(
              Icons.broken_image_rounded,
              color: Colors.white38,
              size: 48,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassCirclePainter extends CustomPainter {
  final bool isDark;
  final Color surfaceColor;

  _LiquidGlassCirclePainter({required this.isDark, required this.surfaceColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. Soft Ambient Rim Glow (柔和微量外发光)
    final outerGlowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0)
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.20),
                Colors.white.withValues(alpha: 0.05),
                Colors.white.withValues(alpha: 0.12),
              ]
            : [
                Colors.white.withValues(alpha: 0.40),
                Colors.white.withValues(alpha: 0.12),
                Colors.white.withValues(alpha: 0.25),
              ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, radius - 1.2, outerGlowPaint);

    // 2. Liquid Glass Circular Fill (通透液态背景色 - 无大斜角偏色)
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                surfaceColor.withValues(alpha: 0.55),
                surfaceColor.withValues(alpha: 0.40),
              ]
            : [
                surfaceColor.withValues(alpha: 0.70),
                surfaceColor.withValues(alpha: 0.50),
              ],
      ).createShader(rect);
    canvas.drawCircle(center, radius - 0.6, fillPaint);

    // 3. Crisp Rim Border Line (柔和水滴自然描边)
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.35),
                Colors.white.withValues(alpha: 0.12),
                Colors.white.withValues(alpha: 0.25),
              ]
            : [
                Colors.white.withValues(alpha: 0.60),
                Colors.white.withValues(alpha: 0.22),
                Colors.white.withValues(alpha: 0.45),
              ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, radius - 0.6, rimPaint);

    // 4. Top-Left Compact Specular Arc (左上角精致紧凑高亮微弧光)
    final tlArcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8)
      ..shader = SweepGradient(
        center: Alignment.center,
        startAngle: math.pi * 1.14,
        endAngle: math.pi * 1.34,
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: isDark ? 0.35 : 0.50),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 0.8),
      math.pi * 1.14,
      math.pi * 0.20,
      false,
      tlArcPaint,
    );

    // 5. Bottom-Right Subtle Specular Arc (右下角极柔和次级环境微反光)
    final brArcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2)
      ..shader = SweepGradient(
        center: Alignment.center,
        startAngle: -math.pi * 0.05,
        endAngle: math.pi * 0.55,
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: isDark ? 0.18 : 0.35),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 0.8),
      -math.pi * 0.05,
      math.pi * 0.50,
      false,
      brArcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassCirclePainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.surfaceColor != surfaceColor;
  }
}
