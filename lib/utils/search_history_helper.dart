import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class SearchHistoryHelper {
  static const int _maxHistoryCount = 20;

  static Future<File> _getHistoryFile() async {
    final supportDir = await getApplicationSupportDirectory();
    final settingsDir = Directory('${supportDir.path}/settings');
    if (!settingsDir.existsSync()) {
      settingsDir.createSync(recursive: true);
    }
    return File('${settingsDir.path}/search_history.json');
  }

  /// Get search history list (most recent first)
  static Future<List<String>> getHistory() async {
    try {
      final file = await _getHistoryFile();
      if (file.existsSync()) {
        final content = await file.readAsString();
        final List<dynamic> jsonList = json.decode(content);
        return jsonList.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
      }
    } catch (e) {
      debugPrint('[SearchHistoryHelper] Failed to read search history: $e');
    }
    return [];
  }

  /// Add a query to search history (max 20 items, moves duplicates to the top)
  static Future<void> addHistory(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return;

    try {
      final list = await getHistory();
      list.removeWhere((item) => item.toLowerCase() == cleanQuery.toLowerCase());
      list.insert(0, cleanQuery);

      if (list.length > _maxHistoryCount) {
        list.removeRange(_maxHistoryCount, list.length);
      }

      final file = await _getHistoryFile();
      await file.writeAsString(json.encode(list));
    } catch (e) {
      debugPrint('[SearchHistoryHelper] Failed to save search history: $e');
    }
  }

  /// Remove a specific query from search history
  static Future<void> removeHistory(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return;

    try {
      final list = await getHistory();
      final beforeLen = list.length;
      list.removeWhere((item) => item.toLowerCase() == cleanQuery.toLowerCase());
      if (list.length != beforeLen) {
        final file = await _getHistoryFile();
        await file.writeAsString(json.encode(list));
      }
    } catch (e) {
      debugPrint('[SearchHistoryHelper] Failed to remove search history item: $e');
    }
  }

  /// Clear all search history
  static Future<void> clearHistory() async {
    try {
      final file = await _getHistoryFile();
      if (file.existsSync()) {
        await file.writeAsString(json.encode([]));
      }
    } catch (e) {
      debugPrint('[SearchHistoryHelper] Failed to clear search history: $e');
    }
  }
}
