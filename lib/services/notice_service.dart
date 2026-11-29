import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/url_handler_service.dart';
import '../utils/toast_helper.dart';
import '../widgets/markdown_rich_text.dart';

class NoticeService {
  static const String noticeUrl = 'https://mobile.moely.link/notice.md';
  static bool _isChecking = false;

  /// Fetch notice.md and show a rich-text dialog if new content is available.
  static Future<void> checkNotice({bool force = false}) async {
    if (_isChecking) return;
    _isChecking = true;

    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      );
      final response = await dio.get(
        noticeUrl,
        options: Options(responseType: ResponseType.plain),
      );

      if (response.statusCode == 200) {
        final content = response.data.toString().trim();
        final lower = content.toLowerCase();
        // Ignore empty files or HTML 404 fallback pages
        if (content.isEmpty ||
            lower.startsWith('<!doctype') ||
            lower.startsWith('<html')) {
          if (force) {
            final ctx = UrlHandlerService.navigatorKey.currentContext;
            if (ctx != null && ctx.mounted) {
              ToastHelper.show(ctx, '暂无最新公告', type: ToastType.info);
            }
          }
          return;
        }

        final contentHash = _fnv1aHash(content);
        if (!force && contentHash == AppSettings.instance.lastSeenNoticeHash) {
          return;
        }

        final context = UrlHandlerService.navigatorKey.currentContext;
        if (context != null && context.mounted) {
          await _showNoticeDialog(context, content, contentHash);
        }
      } else if (force) {
        final ctx = UrlHandlerService.navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          ToastHelper.show(ctx, '暂无最新公告', type: ToastType.info);
        }
      }
    } catch (e) {
      debugPrint('Notice check failed: $e');
      if (force) {
        final ctx = UrlHandlerService.navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          ToastHelper.show(ctx, '获取公告失败，请稍后重试', type: ToastType.error);
        }
      }
    } finally {
      _isChecking = false;
    }
  }

  /// Pure-Dart 32-bit FNV-1a hash for notice deduplication.
  static String _fnv1aHash(String input) {
    int hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return '${input.length}_${hash.toRadixString(16)}';
  }

  static Future<void> _showNoticeDialog(
    BuildContext context,
    String markdownContent,
    String contentHash,
  ) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        final theme = Theme.of(dialogContext);
        final isDark = theme.brightness == Brightness.dark;
        final maxContentHeight = MediaQuery.of(dialogContext).size.height * 0.5;

        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          backgroundColor: theme.colorScheme.surface,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24.0,
            vertical: 24.0,
          ),
          child: Container(
            width: MediaQuery.of(dialogContext).size.width * 0.85,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        theme.colorScheme.surface,
                        theme.colorScheme.surface.withBlue(
                          ((theme.colorScheme.surface.b * 255).round() + 10)
                              .clamp(0, 255),
                        ),
                      ]
                    : [
                        theme.colorScheme.surface,
                        theme.colorScheme.surface.withBlue(255),
                      ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.campaign_rounded,
                      size: 36,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '系统公告',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxContentHeight),
                  child: SingleChildScrollView(
                    child: MarkdownRichText(data: markdownContent),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () {
                    AppSettings.instance.setLastSeenNoticeHash(contentHash);
                    Navigator.of(dialogContext).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '我知道了',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
