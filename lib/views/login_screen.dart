import 'package:flutter/material.dart';

import '../utils/toast_helper.dart';
import '../utils/browser_helper.dart';
import '../services/auth_service.dart';
import '../services/settings_service.dart';
import '../services/url_handler_service.dart';
import '../widgets/feature_intro_carousel.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isLoading = false;
  final ValueNotifier<double> _loginFactor = ValueNotifier<double>(0.0);
  bool _initializedPage = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        UrlHandlerService.handlePendingUrl(context);
      }
    });
  }

  bool get _shouldStartOnLogin =>
      AppSettings.instance.hasSeenFeatureIntro || Navigator.canPop(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedPage) {
      _initializedPage = true;
      _loginFactor.value = _shouldStartOnLogin ? 1.0 : 0.0;
    }
  }

  @override
  void dispose() {
    _loginFactor.dispose();
    super.dispose();
  }

  Future<void> _handleWebLogin() async {
    AppSettings.instance.setHasSeenFeatureIntro(true);
    setState(() {
      _isLoading = true;
    });

    try {
      final state = AuthService.instance.createAuthState();
      final loginUrl = Uri.https('user.moely.link', '/login/', {
        'redirect': 'moely://auth-callback',
        'state': state,
      }).toString();
      await BrowserHelper.launchWithChromePriority(loginUrl);
    } catch (e) {
      if (mounted) {
        ToastHelper.show(
          context,
          '操作失败: $e',
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseColor = isDark ? Colors.black : Colors.white;
    final introColors = [
      theme.colorScheme.primary.withValues(alpha: isDark ? 0.24 : 0.16),
      baseColor,
      baseColor,
    ];
    final loginColors = [
      Color.alphaBlend(
        theme.colorScheme.primaryContainer.withValues(alpha: isDark ? 0.55 : 0.65),
        theme.colorScheme.surface,
      ),
      Color.alphaBlend(
        theme.colorScheme.primaryContainer.withValues(alpha: isDark ? 0.35 : 0.42),
        theme.colorScheme.surface,
      ),
      Color.alphaBlend(
        theme.colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.16),
        theme.colorScheme.surface,
      ),
    ];

    return Scaffold(
      backgroundColor: baseColor,
      body: Stack(
        children: [
          // 1. Dynamic background: black/white with extended top theme gradient on intro pages,
          //    full theme-colored gradient on the login page
          ValueListenableBuilder<double>(
            valueListenable: _loginFactor,
            builder: (context, t, _) {
              return Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(introColors[0], loginColors[0], t)!,
                      Color.lerp(introColors[1], loginColors[1], t)!,
                      Color.lerp(introColors[2], loginColors[2], t)!,
                    ],
                    stops: const [0.0, 0.48, 1.0],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              );
            },
          ),
          
          // 1. Feature Intro Carousel with Login Screen on the rightmost page
          SafeArea(
            child: FeatureIntroCarousel(
              initialPage: _shouldStartOnLogin ? 7 : 0,
              loginPage: _buildLoginPage(theme),
              onPageProgress: (page) {
                if (page >= 6.95 && !AppSettings.instance.hasSeenFeatureIntro) {
                  AppSettings.instance.setHasSeenFeatureIntro(true);
                }
                final t = (page - 6.0).clamp(0.0, 1.0);
                if (_loginFactor.value != t) {
                  _loginFactor.value = t;
                }
              },
            ),
          ),

          // 2. Back button above carousel (if pushed from Mine/Settings)
          if (Navigator.canPop(context))
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(left: 8.0, top: 8.0),
                child: IconButton.filledTonal(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLoginPage(ThemeData theme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0),
        child: Card(
          elevation: 4,
          shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.08),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22.0, vertical: 32.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'logo.png',
                    width: 80,
                    height: 80,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '登录以继续',
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  '登录萌哩账号，探索次元美图',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.shield_outlined, color: theme.colorScheme.primary, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '我们将拉起您的浏览器以进行安全登录，登录后将自动返回应用。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.4,
                            fontSize: 12,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: _isLoading ? null : _handleWebLogin,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.open_in_browser_rounded),
                            SizedBox(width: 10),
                            Text(
                              '立即登录/注册',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
