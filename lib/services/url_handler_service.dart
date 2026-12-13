import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/image_item.dart';
import '../views/image_detail_screen.dart';
import '../views/category_grid_screen.dart';
import '../views/tag_grid_screen.dart';
import '../views/search_grid_screen.dart';
import '../views/denoised_web_screen.dart';
import '../views/home_screen.dart';
import '../views/latest_tab.dart';
import '../views/my_widgets_screen.dart';
import '../views/widget_image_viewer_screen.dart';
import '../views/kanban_screen.dart';
import '../views/artists_list_screen.dart';
import '../views/artist_profile_screen.dart';
import 'settings_service.dart';
import 'auth_service.dart';
import '../utils/toast_helper.dart';
import '../utils/favorites_cache.dart';
import '../utils/interactive_swipe_route.dart';

class UrlHandlerService {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final AppLinks _appLinks = AppLinks();
  static String? pendingUrl;
  static BuildContext? _pendingUiContext;
  static bool _isHandlingAuthCallback = false;
  static String? _lastHandledAuthCallbackUrl;

  /// Initialize system-wide AppLinks listeners for deep linking.
  static void initialize() {
    // 1. Handle cold start deep links (launching app via a link)
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) {
        debugPrint('Cold start AppLink received: $uri');
        final urlStr = uri.toString();
        if (_pendingUiContext != null && _pendingUiContext!.mounted) {
          final ctx = _pendingUiContext!;
          _pendingUiContext = null;
          Future.delayed(const Duration(milliseconds: 100), () {
            if (ctx.mounted) {
              handleUrl(ctx, urlStr);
            }
          });
        } else {
          pendingUrl = urlStr;
        }
      }
    });

    // 2. Handle warm start deep links (app already running/in background)
    _appLinks.uriLinkStream.listen((uri) {
      debugPrint('Warm start AppLink received: $uri');
      // Give a small delay to ensure rendering context is stable
      Future.delayed(const Duration(milliseconds: 100), () {
        handleUrl(null, uri.toString());
      });
    }, onError: (err) {
      debugPrint('AppLink stream error: $err');
    });
  }

  /// Check and route any pending cold-start URL
  static void handlePendingUrl(BuildContext context) {
    if (pendingUrl != null) {
      final url = pendingUrl!;
      pendingUrl = null;
      _pendingUiContext = null;
      Future.delayed(const Duration(milliseconds: 500), () {
        handleUrl(context, url);
      });
    } else {
      _pendingUiContext = context;
    }
  }

  static void launchExternalLink(BuildContext context, String url) {
    if (AppSettings.instance.browseInApp) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DenoisedWebScreen(
            url: url,
          ),
        ),
      );
    } else {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        launchUrl(uri, mode: LaunchMode.externalApplication).catchError((err) {
          debugPrint('Failed to launch external URL: $err');
          ToastHelper.show(context, '打开外部链接失败: $err', type: ToastType.error);
          return false;
        });
      }
    }
  }

  static bool _isAuthCallbackUri(String url) {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null) return false;
    return parsed.scheme.toLowerCase() == 'moely' &&
        parsed.host.toLowerCase() == 'auth-callback';
  }

  static Future<void> _handleAuthCallback(BuildContext? context, String url) async {
    if (_isHandlingAuthCallback || _lastHandledAuthCallbackUrl == url) {
      debugPrint("Ignored duplicate/concurrent auth callback");
      return;
    }
    _isHandlingAuthCallback = true;
    _lastHandledAuthCallbackUrl = url;
    debugPrint("Intercepted Authentication Callback Deep Link: $url");

    try {
      // Small pause to allow OS radio/network stack to stabilize after returning from background browser
      await Future.delayed(const Duration(milliseconds: 150));

      final trimmedUrl = url.trim();
      final uri = Uri.parse(trimmedUrl);
      final params = <String, String>{};
      params.addAll(uri.queryParameters);

      if (uri.fragment.isNotEmpty) {
        var fragmentStr = uri.fragment;
        if (fragmentStr.startsWith('/')) {
          fragmentStr = fragmentStr.substring(1);
        }
        params.addAll(Uri.splitQueryString(fragmentStr));
      }

      final errorDesc = params['error_description'] ?? params['error'];
      if (errorDesc != null && errorDesc.isNotEmpty) {
        _lastHandledAuthCallbackUrl = null;
        AuthService.instance.decryptAuthPayload(null); // 清理本地 pendingAuthState
        debugPrint("Auth Callback error: $errorDesc");
        final toastCtx = navigatorKey.currentContext;
        if (toastCtx != null && toastCtx.mounted) {
          ToastHelper.show(toastCtx, '登录授权失败: $errorDesc', type: ToastType.error);
        }
        return;
      }

      // 防伪造加密校验：必须携带由本地 state 加密的 payload，回调 URL 不含明文 token 与 state
      final decrypted = AuthService.instance.decryptAuthPayload(params['payload']);
      if (decrypted == null) {
        debugPrint("Auth callback rejected: missing or invalid encrypted payload");
        final toastCtx = navigatorKey.currentContext;
        if (toastCtx != null && toastCtx.mounted) {
          ToastHelper.show(
            toastCtx,
            '登录凭证校验失败或已过期，请从官方客户端重新发起登录',
            type: ToastType.error,
          );
        }
        return;
      }

      final accessToken = decrypted.accessToken;
      final refreshToken = decrypted.refreshToken;

      Session? session;
      int retryCount = 0;
      const int maxRetries = 3;

      while (retryCount < maxRetries) {
        try {
          debugPrint("Recovering encrypted session (attempt ${retryCount + 1}/$maxRetries)...");
          final response = await Supabase.instance.client.auth
              .setSession(refreshToken, accessToken: accessToken)
              .timeout(const Duration(seconds: 12));
          session = response.session;
          break;
        } catch (e) {
          retryCount++;
          debugPrint("Attempt $retryCount failed with error: $e");
          // If it is an explicit AuthException (e.g. invalid grant), rethrow without futile retry
          if (e is AuthException) {
            rethrow;
          }
          if (retryCount >= maxRetries) {
            rethrow;
          }
          // Backoff delay before reconnecting
          await Future.delayed(Duration(milliseconds: 500 * retryCount));
        }
      }

      if (session != null) {
        debugPrint("Session successfully recovered: ${session.user.email}");
        // AuthService handles smooth transition to HomeScreen internally
        AuthService.instance.updateSession(session);

        final targetCtx = navigatorKey.currentContext;
        if (targetCtx != null && targetCtx.mounted) {
          ToastHelper.show(targetCtx, '🎉 登录成功，欢迎来到萌哩！', type: ToastType.success);
        }
      } else {
        final targetCtx = navigatorKey.currentContext;
        debugPrint("Session recovery returned null or failed");
        if (targetCtx != null && targetCtx.mounted) {
          ToastHelper.show(targetCtx, '登录状态同步失败，请重试', type: ToastType.error);
        }
      }
    } catch (e) {
      debugPrint("Error recovering session from deep link: $e");
      final errCtx = navigatorKey.currentContext;
      if (errCtx != null && errCtx.mounted) {
        ToastHelper.show(errCtx, '登录会话同步异常: $e', type: ToastType.error);
      }
    } finally {
      _isHandlingAuthCallback = false;
    }
  }

  /// Handle and route Moely URLs inside the app.
  /// Returns `true` if the URL was handled inside the app, `false` otherwise.
  static bool handleUrl(BuildContext? context, String url) {
    if (url.isEmpty) return false;

    // 1. Intercept Deep Link Auth Callbacks before any normalization
    if (_isAuthCallbackUri(url)) {
      _handleAuthCallback(context, url);
      return true;
    }

    // Normalize moely:// or relative urls
    String normalizedUrl = url.trim();
    if (normalizedUrl.startsWith('moely://')) {
      normalizedUrl = normalizedUrl.replaceFirst('moely://', 'https://www.moely.link/');
    } else if (normalizedUrl.startsWith('/')) {
      normalizedUrl = 'https://www.moely.link$normalizedUrl';
    }

    // Parse Uri safely
    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null) return false;

    final host = uri.host.toLowerCase();

    // If it's a website jump redirect, decode the target URL first!
    if (host == 'www.moely.link' || host == 'moely.link') {
      final path = uri.path;
      if (path.contains('/go/') || path.contains('/jump/')) {
        var target = uri.queryParameters['target'];
        if (target != null && target.isNotEmpty) {
          try {
            var base64Str = Uri.decodeComponent(target);
            while (base64Str.length % 4 != 0) {
              base64Str += '=';
            }
            final decodedBytes = base64.decode(base64Str);
            final decodedUrl = utf8.decode(decodedBytes);
            if (decodedUrl.isNotEmpty) {
              return handleUrl(context, decodedUrl);
            }
          } catch (_) {
            return handleUrl(context, target);
          }
        }
      }
    }

    // If it is NOT a moely link, treat as an external URL.
    final isMoelyHost = host == 'www.moely.link' || host == 'moely.link' || host.isEmpty;
    if (!isMoelyHost) {
      final navContext = context ?? navigatorKey.currentContext;
      if (navContext != null) {
        if (AppSettings.instance.showJumpConfirmation) {
          showDialog(
            context: navContext,
            builder: (dialogContext) {
              final theme = Theme.of(dialogContext);
              return AlertDialog(
                backgroundColor: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                insetPadding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
                title: Row(
                  children: [
                    Icon(Icons.open_in_new_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 12),
                    const Text('提示', style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                content: SizedBox(
                  width: MediaQuery.of(dialogContext).size.width * 0.85,
                  child: Text(
                    '您即将离开目前页面，前往外部网址：\n\n$normalizedUrl',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text('取消', style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6))),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      launchExternalLink(navContext, normalizedUrl);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: const Text('确认前往', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              );
            },
          );
        } else {
          launchExternalLink(navContext, normalizedUrl);
        }
        return true;
      }
      return false;
    }

    // Process moely.link URLs
    final path = uri.path;
    final queryParams = uri.queryParameters;

    final navContext = context ?? navigatorKey.currentContext;
    if (navContext == null) return false;

    // 0. Kanban routing: /kanban
    if (path.startsWith('/kanban')) {
      if (!AuthService.instance.isLoggedIn || AuthService.instance.userId.isEmpty) {
        ToastHelper.show(
          navContext,
          '需要登录才能游玩萌哩小屋',
          type: ToastType.warning,
        );
        return true;
      }
      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => const KanbanScreen(),
        ),
      );
      return true;
    }

    // 0. Widget premium routing: /premium
    if (path.startsWith('/premium')) {
      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => const MyWidgetsScreen(),
        ),
      );
      return true;
    }

    // 0. Widget configuration deep link: /widget/gallery/config
    if (path.startsWith('/widget/gallery/config')) {
      final widgetIdStr = queryParams['widgetId'];
      final widgetId = int.tryParse(widgetIdStr ?? '');
      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => MyWidgetsScreen(initialConfigureWidgetId: widgetId),
        ),
      );
      return true;
    }

    // 0. Widget click deep link: /widget/gallery/click
    if (path.startsWith('/widget/gallery/click')) {
      final widgetIdStr = queryParams['widgetId'];
      final widgetId = int.tryParse(widgetIdStr ?? '');
      final owner = queryParams['owner'];
      if (owner != null && owner != AuthService.instance.userId) return true;
      final imageUrl = queryParams['image'];
      if (imageUrl != null && imageUrl.isNotEmpty) {
        _handleGalleryWidgetClick(navContext, widgetId, imageUrl);
      }
      return true;
    }

    // 1. Search Query: ?s=query
    if (queryParams.containsKey('s')) {
      final query = queryParams['s'];
      if (query != null && query.isNotEmpty) {
        Navigator.push(
          navContext,
          MaterialPageRoute(
            builder: (context) => SearchGridScreen(query: query),
          ),
        );
        return true;
      }
    }

    // 2. Image Detail: /img/<id>/ or /img/<id>
    final imgMatch = RegExp(r'^/img/(\d+)').firstMatch(path);
    if (imgMatch != null) {
      final id = imgMatch.group(1)!;
      Navigator.push(
        navContext,
        InteractiveSwipePageRoute(
          builder: (context) => ImageDetailScreen(
            image: MoelyImage(
              id: id,
              user: 'Loading...',
              category: 'Other',
              urls: '',
            ),
          ),
        ),
      );
      return true;
    }

    // 3. Random page: /random/ or /random
    if (path == '/random/' || path == '/random') {
      Navigator.popUntil(navContext, (route) => route.isFirst);
      HomeScreen.homeKey.currentState?.switchTab(2); // Switch to Random Tab
      return true;
    }

    // 4. Tag page: /tags/<tag_name>/(page/<num>/)?
    final tagMatch = RegExp(r'^/tags/([^/]+)').firstMatch(path);
    if (tagMatch != null) {
      final tagName = Uri.decodeComponent(tagMatch.group(1)!);
      
      // Parse optional page number
      int pageNum = 1;
      final pageInPathMatch = RegExp(r'/page/(\d+)').firstMatch(path);
      if (pageInPathMatch != null) {
        pageNum = int.tryParse(pageInPathMatch.group(1) ?? '1') ?? 1;
      }

      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => TagGridScreen(
            tag: tagName,
            initialPage: pageNum,
          ),
        ),
      );
      return true;
    }

    // 5. Category page: /category/<category_code>/(page/<num>/)?
    final categoryMatch = RegExp(r'^/category/([^/]+)').firstMatch(path);
    if (categoryMatch != null) {
      final categoryCode = categoryMatch.group(1)!.toLowerCase();
      
      // Parse optional page number
      int pageNum = 1;
      final pageInPathMatch = RegExp(r'/page/(\d+)').firstMatch(path);
      if (pageInPathMatch != null) {
        pageNum = int.tryParse(pageInPathMatch.group(1) ?? '1') ?? 1;
      }

      String title = categoryCode;
      if (categoryCode == 'pixiv') {
        title = 'Pixiv 插画';
      } else if (categoryCode == 'twitter') {
        title = 'Twitter 插画';
      } else {
        title = '${categoryCode[0].toUpperCase()}${categoryCode.substring(1)}';
      }
      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => CategoryGridScreen(
            categoryCode: categoryCode,
            title: title,
            initialPage: pageNum,
          ),
        ),
      );
      return true;
    }

    // 6. Artists library page: /artists or /artists/
    if (path == '/artists' || path == '/artists/') {
      Navigator.push(
        navContext,
        MaterialPageRoute(
          builder: (context) => const ArtistsListScreen(),
        ),
      );
      return true;
    }

    // 7. Artist profile page: /artist/<artist_uid>/(page/<num>/)?
    final artistMatch = RegExp(r'^/artist/([^/]+)').firstMatch(path);
    if (artistMatch != null) {
      final artistUid = Uri.decodeComponent(artistMatch.group(1)!);
      Navigator.push(
        navContext,
        InteractiveSwipePageRoute(
          enableSwipeBackGesture: true,
          builder: (context) => ArtistProfileScreen(
            artistUid: artistUid,
            artistName: artistUid,
          ),
        ),
      );
      return true;
    }

    // 8. Latest / Homepage: / or /page/<num>/
    if (path == '/' || path == '') {
      Navigator.popUntil(navContext, (route) => route.isFirst);
      HomeScreen.homeKey.currentState?.switchTab(0); // Switch to Latest Tab
      LatestTab.initialPage = 1;
      LatestTab.latestTabKey.currentState?.jumpToPage(1);
      return true;
    }

    final pageMatch = RegExp(r'^/page/(\d+)').firstMatch(path);
    if (pageMatch != null) {
      final pageNum = int.tryParse(pageMatch.group(1) ?? '1') ?? 1;
      Navigator.popUntil(navContext, (route) => route.isFirst);
      HomeScreen.homeKey.currentState?.switchTab(0); // Switch to Latest Tab
      LatestTab.initialPage = pageNum;
      LatestTab.latestTabKey.currentState?.jumpToPage(pageNum);
      return true;
    }

    return false;
  }

  static Future<void> _handleGalleryWidgetClick(BuildContext context, int? widgetId, String imageUrl) async {
    final owner = AuthService.instance.userId;
    try {
      if (owner.isNotEmpty) {
        final cache = await FavoritesCache.open(owner);
        final bookmarks = await cache.read() ?? [];
        if (!context.mounted || owner != AuthService.instance.userId) return;
        dynamic matchedItem;
        for (final item in bookmarks) {
          final id = item['id'].toString();
          final itemImage = item['image'].toString();
          if (itemImage == imageUrl || cache.image(id).path == imageUrl) {
            matchedItem = item;
            break;
          }
        }
        
        if (matchedItem != null) {
          final urlStr = matchedItem['url']?.toString() ?? '';
          final regExp = RegExp(r'/img/(\d+)');
          final match = regExp.firstMatch(urlStr);
          String workId = matchedItem['id'].toString();
          if (match != null) {
            workId = match.group(1)!;
          } else {
            final digitsMatch = RegExp(r'(\d+)').firstMatch(urlStr);
            if (digitsMatch != null) {
              workId = digitsMatch.group(1)!;
            }
          }
          
          final imageItem = MoelyImage(
            id: workId,
            user: 'Collection',
            category: 'Star',
            urls: matchedItem['image'].toString(),
          );
          
          if (context.mounted) {
            Navigator.push(
              context,
              InteractiveSwipePageRoute(
                builder: (context) => ImageDetailScreen(image: imageItem),
              ),
            );
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('Error looking up bookmark for widget click: $e');
    }

    if (owner != AuthService.instance.userId ||
        imageUrl.contains('/favorites_cache/') ||
        imageUrl.contains('/favorites/images/')) return;
    // 2. Fallback: If not in favorites (e.g. a local image), show a simple full-screen image viewer
    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => WidgetImageViewerScreen(
            imageUrl: imageUrl,
            widgetId: widgetId,
          ),
        ),
      );
    }
  }
}
