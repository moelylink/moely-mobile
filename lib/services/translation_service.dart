import 'dart:convert';
import 'package:dio/dio.dart';
import 'user_agent_service.dart';
import 'settings_service.dart';

class TranslationResult {
  final String text;
  final String engine; // 'google', 'microsoft', 'reverso' or 'mymemory'

  TranslationResult({required this.text, required this.engine});
}

class TranslationService {
  static final Dio _dio = UserAgentService.createDio(
    options: BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );

  /// Main translation method with engine selection & automatic fallback
  static Future<TranslationResult> translate(String text, {String? engine, String? toLanguage}) async {
    if (text.trim().isEmpty) {
      return TranslationResult(
        text: '',
        engine: engine ?? AppSettings.instance.translationEngine,
      );
    }
    
    final targetLang = toLanguage ?? AppSettings.instance.translationLanguage;
    final preferredEngine = engine ?? AppSettings.instance.translationEngine;

    final orderedEngines = <String>[];
    if (preferredEngine == 'google') {
      orderedEngines.addAll(['google', 'reverso', 'microsoft', 'mymemory']);
    } else if (preferredEngine == 'reverso') {
      orderedEngines.addAll(['reverso', 'google', 'microsoft', 'mymemory']);
    } else if (preferredEngine == 'mymemory') {
      orderedEngines.addAll(['mymemory', 'google', 'microsoft', 'reverso']);
    } else {
      orderedEngines.addAll(['microsoft', 'reverso', 'google', 'mymemory']);
    }

    final errors = <String>[];
    for (final eng in orderedEngines) {
      try {
        if (eng == 'google') {
          final res = await _translateWithGoogle(text, targetLang);
          return TranslationResult(text: res, engine: 'google');
        } else if (eng == 'reverso') {
          final res = await _translateWithReverso(text, targetLang);
          return TranslationResult(text: res, engine: 'reverso');
        } else if (eng == 'mymemory') {
          final res = await _translateWithMyMemory(text, targetLang);
          return TranslationResult(text: res, engine: 'mymemory');
        } else {
          final res = await _translateWithMicrosoft(text, targetLang);
          return TranslationResult(text: res, engine: 'microsoft');
        }
      } catch (e) {
        errors.add('$eng: $e');
      }
    }
    throw Exception('Translation failed on all engines: ${errors.join("; ")}');
  }

  /// Reverso Translation Engine
  static Future<String> _translateWithReverso(String text, String toLanguage) async {
    final fromLang = _detectSourceLanguage(text, toLanguage);
    final destinationLang = _mapLanguageToReverso(toLanguage);

    const url = 'https://api.reverso.net/translate/v1/translation';
    final response = await _dio.post(
      url,
      data: jsonEncode({
        'input': text,
        'from': fromLang,
        'to': destinationLang,
        'format': 'text',
        'options': {
          'origin': 'reversomobile',
          'sentenceSplitter': false,
          'contextResults': false,
          'languageDetection': true
        }
      }),
      options: Options(
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'Accept': 'application/json, text/plain, */*',
          'User-Agent': 'ReversoContext/4.6.0 (Android; 30)',
          'X-Reverso-Origin': 'reversomobile',
          'Origin': 'https://translation.reverso.net',
          'Referer': 'https://translation.reverso.net/',
        },
      ),
    );

    if (response.statusCode == 200 && response.data != null) {
      var data = response.data;
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is Map && data.containsKey('translation')) {
        final List<dynamic> translations = data['translation'];
        if (translations.isNotEmpty) {
          return translations[0].toString();
        }
      }
    }
    throw Exception('Invalid response from Reverso Translator');
  }

  static String _mapLanguageToReverso(String lang) {
    switch (lang.toLowerCase()) {
      case 'zh-cn':
      case 'zh-tw':
      case 'zh':
        return 'chi';
      case 'en':
        return 'eng';
      case 'ja':
        return 'jpn';
      case 'ko':
        return 'kor';
      default:
        if (lang.length == 3) return lang.toLowerCase();
        throw Exception('Language $lang is not supported by Reverso');
    }
  }

  static String _detectSourceLanguage(String text, String targetLang) {
    // If the text contains Hiragana or Katakana, it's Japanese
    final hasJapaneseKana = RegExp(r'[\u3040-\u309f\u30a0-\u30ff]').hasMatch(text);
    if (hasJapaneseKana) {
      return 'jpn';
    }
    
    // If target language is English (which means we might be translating CJK text)
    final hasCJK = RegExp(r'[\u4e00-\u9fff]').hasMatch(text);
    if (hasCJK) {
      return targetLang.toLowerCase().startsWith('en') ? 'chi' : 'jpn';
    }
    
    // Default to English
    return 'eng';
  }

  static const String _bingUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0';
  static const Duration _bingSessionTtl = Duration(minutes: 10);

  static String? _bingIg;
  static String? _bingIid;
  static String? _bingKey;
  static String? _bingToken;
  static String? _bingCookie;
  static DateTime? _bingSessionTime;
  static Future<void>? _bingInitFuture;

  static void _clearBingSession() {
    _bingIg = null;
    _bingIid = null;
    _bingKey = null;
    _bingToken = null;
    _bingCookie = null;
    _bingSessionTime = null;
  }

  static Future<void> _ensureBingSession({bool forceRefresh = false}) {
    if (!forceRefresh &&
        _bingIg != null &&
        _bingKey != null &&
        _bingToken != null &&
        _bingSessionTime != null &&
        DateTime.now().difference(_bingSessionTime!) < _bingSessionTtl) {
      return Future.value();
    }
    if (!forceRefresh && _bingInitFuture != null) {
      return _bingInitFuture!;
    }
    final future = _fetchBingSession().whenComplete(() {
      _bingInitFuture = null;
    });
    _bingInitFuture = future;
    return future;
  }

  static Future<void> _fetchBingSession() async {
    final response = await _dio.get<String>(
      'https://www.bing.com/translator',
      options: Options(
        responseType: ResponseType.plain,
        headers: const {
          'User-Agent': _bingUserAgent,
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        },
      ),
    );
    final html = response.data ?? '';
    if (response.statusCode != 200 || html.isEmpty) {
      throw Exception('Failed to load Bing Translator page (${response.statusCode})');
    }

    final igMatch = RegExp(r'IG:"([^"]+)"').firstMatch(html);
    final iidMatch = RegExp(r'data-iid="([^"]+)"').firstMatch(html);
    final abuseMatch = RegExp(
      r'params_AbusePreventionHelper\s*=\s*\[(\d+),"([^"]+)",(\d+)\]',
    ).firstMatch(html);

    if (igMatch == null || abuseMatch == null) {
      throw Exception('Failed to extract Bing Translator session parameters');
    }

    final setCookies = response.headers['set-cookie'] ?? const <String>[];
    final cookiePairs = <String>[];
    for (final raw in setCookies) {
      final pair = raw.split(';').first.trim();
      if (pair.isNotEmpty) {
        cookiePairs.add(pair);
      }
    }

    _bingIg = igMatch.group(1)!;
    _bingIid = iidMatch?.group(1) ?? 'translator.5023';
    _bingKey = abuseMatch.group(1)!;
    _bingToken = abuseMatch.group(2)!;
    _bingCookie = cookiePairs.join('; ');
    _bingSessionTime = DateTime.now();
  }

  static String _mapLanguageToMicrosoft(String lang) {
    switch (lang.toLowerCase()) {
      case 'zh-cn':
      case 'zh':
        return 'zh-Hans';
      case 'zh-tw':
      case 'zh-hk':
        return 'zh-Hant';
      default:
        return lang;
    }
  }

  /// Microsoft Bing Web Translation Engine (keyless)
  static Future<String> _translateWithMicrosoft(String text, String toLanguage) async {
    final targetLang = _mapLanguageToMicrosoft(toLanguage);

    for (var attempt = 0; attempt < 2; attempt++) {
      await _ensureBingSession(forceRefresh: attempt > 0);

      final ig = _bingIg!;
      final iid = _bingIid ?? 'translator.5023';
      final key = _bingKey!;
      final token = _bingToken!;
      final cookie = _bingCookie ?? '';

      final url = 'https://www.bing.com/ttranslatev3?isVertical=1&IG=$ig&IID=$iid.1';
      final formBody =
          'fromLang=auto-detect'
          '&text=${Uri.encodeQueryComponent(text)}'
          '&to=${Uri.encodeQueryComponent(targetLang)}'
          '&token=${Uri.encodeQueryComponent(token)}'
          '&key=${Uri.encodeQueryComponent(key)}'
          '&tryFetchingGenderDebiasedTranslations=true';

      final headers = <String, dynamic>{
        'User-Agent': _bingUserAgent,
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': '*/*',
        'Origin': 'https://www.bing.com',
        'Referer': 'https://www.bing.com/translator',
      };
      if (cookie.isNotEmpty) {
        headers['Cookie'] = cookie;
      }

      final response = await _dio.post<String>(
        url,
        data: formBody,
        options: Options(
          responseType: ResponseType.plain,
          headers: headers,
        ),
      );

      final rawBody = response.data?.trim() ?? '';
      if (response.statusCode == 200 && rawBody.isNotEmpty) {
        final decoded = jsonDecode(rawBody);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded[0];
          if (first is Map) {
            final translations = first['translations'];
            if (translations is List && translations.isNotEmpty) {
              final translatedText = translations[0]['text'];
              if (translatedText != null) {
                return translatedText.toString();
              }
            }
          }
        }
      }

      // Session may have expired or been rejected; clear and retry once.
      _clearBingSession();
    }

    throw Exception('Invalid response from Microsoft Bing Translator');
  }

  /// Google Translation Engine (GTX client fallback)
  static Future<String> _translateWithGoogle(String text, String toLanguage) async {
    final encodedText = Uri.encodeComponent(text);
    final url = 'https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$toLanguage&dt=t&q=$encodedText';
    
    final response = await _dio.get(
      url,
      options: Options(
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        },
      ),
    );

    if (response.statusCode == 200 && response.data is List) {
      final List<dynamic> data = response.data;
      if (data.isNotEmpty && data[0] is List) {
        final List<dynamic> parts = data[0];
        final StringBuffer buffer = StringBuffer();
        for (var part in parts) {
          if (part is List && part.isNotEmpty) {
            buffer.write(part[0].toString());
          }
        }
        return buffer.toString();
      }
    }
    throw Exception('Invalid response from Google GTX Translator');
  }

  static String _mapToMyMemoryLang(String lang) {
    switch (lang.toLowerCase()) {
      case 'zh-cn':
      case 'zh':
        return 'zh-CN';
      case 'zh-tw':
      case 'zh-hk':
        return 'zh-TW';
      default:
        return lang;
    }
  }

  static String _detectMyMemorySourceLang(String text, String targetLang) {
    switch (_detectSourceLanguage(text, targetLang)) {
      case 'jpn':
        return 'ja';
      case 'chi':
        return 'zh-CN';
      default:
        return 'en';
    }
  }

  /// MyMemory Public Translation Engine (4th-level fallback)
  static Future<String> _translateWithMyMemory(String text, String toLanguage) async {
    final sourceLang = _detectMyMemorySourceLang(text, toLanguage);
    final targetLang = _mapToMyMemoryLang(toLanguage);

    if (sourceLang.toLowerCase() == targetLang.toLowerCase()) {
      return text;
    }

    final url =
        'https://api.mymemory.translated.net/get'
        '?q=${Uri.encodeQueryComponent(text)}'
        '&langpair=${Uri.encodeQueryComponent('$sourceLang|$targetLang')}';

    final response = await _dio.get(
      url,
      options: Options(
        headers: const {
          'User-Agent': _bingUserAgent,
          'Accept': 'application/json',
        },
      ),
    );

    if (response.statusCode == 200 && response.data != null) {
      var data = response.data;
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is Map) {
        if (data['quotaFinished'] == true) {
          throw Exception('MyMemory daily quota exceeded');
        }
        final status = data['responseStatus'];
        final responseData = data['responseData'];
        if (status == 200 && responseData is Map) {
          final translated = responseData['translatedText']?.toString().trim() ?? '';
          if (translated.isNotEmpty) {
            return translated;
          }
        }
      }
    }
    throw Exception('Invalid response from MyMemory Translator');
  }
}
