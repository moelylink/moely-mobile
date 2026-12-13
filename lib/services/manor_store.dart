import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../utils/local_store.dart';

typedef ManorData = Map<String, dynamic>;

enum ManorStatus { loading, loaded, notFound, offline, unauthorized }

class ManorAction {
  final String id;
  final String type;
  final ManorData payload;
  final bool onlineOnly;
  ManorAction(
    this.type, {
    String? id,
    this.payload = const {},
    this.onlineOnly = false,
  }) : id = id ?? const Uuid().v4();

  ManorData toJson() => {
    'id': id,
    'type': type,
    'payload': payload,
    'onlineOnly': onlineOnly,
  };
  factory ManorAction.fromJson(ManorData data) => ManorAction(
    data['type'],
    id: data['id'],
    payload: data['payload'],
    onlineOnly: data['onlineOnly'],
  );
}

class ManorCloud {
  SupabaseClient get _client => Supabase.instance.client;
  Future<ManorData?> read(String owner) async => await _client
      .from('user_manor')
      .select()
      .eq('user_id', owner)
      .maybeSingle();

  Future<ManorData> claim(String owner) async =>
      await _client.rpc('claim_starter_skin', params: {'expected_user': owner});

  Future<ManorData> submit(
    String owner,
    ManorAction action,
    String? stamp, {
    required bool resolve,
  }) async => await _client.rpc(
    'apply_manor_action',
    params: {
      'action_id': action.id,
      'action_type': resolve ? 'resolve' : action.type,
      'payload': {...action.payload, 'owner': owner},
      'expected_updated_at': stamp,
    },
  );
}

/// All access is serialized by KanbanService. The journal keeps a timer advance
/// and its associated reward in the same recoverable local commit.
class ManorStore {
  final Directory _dir;
  ManorStore._(this._dir);
  static Future<ManorStore> open(String owner) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(owner))
      throw ArgumentError('Invalid owner');
    final root = await getApplicationSupportDirectory();
    final store = ManorStore._(Directory('${root.path}/settings/manor/$owner'));
    final journal = store._file('commit');
    if (await journal.exists())
      await store._apply(jsonDecode(await journal.readAsString()));
    return store;
  }

  File _file(String name) => File('${_dir.path}/$name.json');
  Future<dynamic> read(String name) async {
    final file = _file(name);
    return await file.exists() ? jsonDecode(await file.readAsString()) : null;
  }

  Future<List<ManorAction>> pending() async => [
    for (final op in (await read('pending_actions') as List? ?? []))
      ManorAction.fromJson(op),
  ];

  Future<void> save(
    ManorData activity,
    List<ManorAction> pending,
    ManorData? cache,
  ) async {
    final data = {
      'activity': activity,
      'pending_actions': pending.map((a) => a.toJson()).toList(),
      'cache': cache,
    };
    await replaceJson(_file('commit'), data);
    await _apply(data);
  }

  Future<void> _apply(ManorData data) async {
    for (final entry in data.entries) {
      final file = _file(entry.key);
      if (entry.value != null) {
        await replaceJson(file, entry.value);
      } else if (await file.exists()) {
        await file.delete();
      }
    }
    await _file('commit').delete();
  }

  // A background download can finish after its owner has signed out.
  Future<void> addReward(
    ManorAction reward, {
    required String day,
    required int limit,
  }) async {
    final actions = await pending();
    if (actions.any((a) => a.id == reward.id)) return;
    final activity = await read('activity') as ManorData? ?? {};
    if (activity['day'] != day) {
      activity.addAll({
        'day': day,
        'touches': 0,
        'touchExp': 0,
        'wallpaperRewards': 0,
      });
    }
    final count = activity['wallpaperRewards'] as int? ?? 0;
    if (count >= limit) return;
    activity['wallpaperRewards'] = count + 1;
    await save(activity, [
      ...actions,
      reward,
    ], await read('cache') as ManorData?);
  }
}
