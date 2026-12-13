import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cache_helper.dart';
import 'local_store.dart';

/// A cache is bound to the account that started the request. Never infer the
/// owner of legacy favorites.json or images from whoever happens to log in next.
class FavoritesCache {
  FavoritesCache._(this.owner, this.directory);
  final String owner;
  final Directory directory;
  static final _queues = <String, SerialQueue>{};
  SerialQueue get _queue => _queues.putIfAbsent(owner, SerialQueue.new);
  File get _file => File('${directory.path}/favorites.json');
  Directory get images => Directory('${directory.path}/images');

  static Future<FavoritesCache> open(String owner) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(owner)) {
      throw ArgumentError('A signed-in user is required');
    }
    final root = await CacheHelper.getFavoritesCacheDir();
    final cache = FavoritesCache._(
      owner,
      Directory('${root.path}/accounts/$owner'),
    );
    await cache.images.create(recursive: true);
    return cache;
  }

  File image(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError('Invalid bookmark id');
    }
    return File('${images.path}/$id.jpg');
  }

  Future<List<dynamic>?> _read() async {
    if (!await _file.exists()) return null;
    try {
      final data = jsonDecode(await _file.readAsString());
      return data is List ? data.whereType<Map>().toList() : null;
    } on FormatException {
      return null;
    }
  }

  Future<List<dynamic>?> read() => _queue.run(_read);

  // Serialize whole refreshes with edits so a slow fetch cannot overwrite
  // an insert/delete that completed while the fetch was in flight.
  Future<List<dynamic>> fetch({bool preferCache = false}) =>
      _queue.run(() async {
        if (preferCache) {
          final rows = await _read();
          if (rows != null) return rows;
        }
        final client = Supabase.instance.client;
        if (client.auth.currentUser?.id != owner)
          throw StateError('Account changed');
        final rows = await client
            .from('bookmarks')
            .select('id, url, image, created_at')
            .eq('user_id', owner)
            .order('created_at', ascending: false);
        await _write(rows);
        return rows;
      });

  Future<void> _write(List<dynamic> rows) async {
    try {
      await replaceJson(_file, rows);
    } on FileSystemException catch (e) {
      debugPrint('Favorites cache unavailable: ${e.message}');
    }
  }

  Future<void> add(Map<String, dynamic> row) => _queue.run(() async {
    final rows = await _read();
    // An absent snapshot may mean other bookmarks have never been loaded.
    if (rows == null) return;
    await _write([row, ...rows.where((r) => r['id'] != row['id'])]);
  });

  Future<void> remove({String? id, String? url, String? thumbnail}) =>
      _queue.run(() async {
        final rows = await _read();
        final removed = <String>{if (id != null) id};
        if (rows != null) {
          rows.removeWhere((r) {
            final match = id != null
                ? r['id'].toString() == id
                : url != null &&
                      thumbnail != null &&
                      r['url'] == url &&
                      r['image'] == thumbnail;
            if (match) removed.add(r['id'].toString());
            return match;
          });
          await _write(rows);
        }
        for (final key in removed) {
          final file = image(key);
          if (await file.exists()) await file.delete();
        }
      });
}
