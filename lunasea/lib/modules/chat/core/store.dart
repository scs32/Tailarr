import 'dart:convert';

import 'package:lunasea/database/box.dart';
import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/database/tables/lunasea.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/system/logger.dart';

/// The conversations, on this phone only. The box is encrypted like all others,
/// and isn't part of a backup of the configuration.
class ChatStore {
  const ChatStore._();

  static const _conversation = 'chat:';
  static const _told = 'told';

  /// Whose conversations these are: each profile has its own, and another
  /// server never gets to read them.
  static String get owner => ownerOf(LunaSeaDatabase.ENABLED_PROFILE.read());

  /// A profile keeps its Tailscale identity when its name changes.
  static String ownerOf(String profile) {
    final identity = LunaBox.profiles.read(profile)?.tailscaleIdentity ?? '';
    return identity.isNotEmpty ? 'node:$identity' : 'name:$profile';
  }

  /// The newest first.
  static List<Conversation> all(String owner) {
    final found = <Conversation>[];
    for (final key in _keys) {
      try {
        final one =
            Conversation.fromJson(json.decode(LunaBox.chats.read(key)));
        if (one.owner == owner) found.add(one);
      } catch (error) {
        // ⚠️ Only what kind of error: the text can have somebody's words in it.
        LunaLogger().warning('A conversation can\'t be read: ${error.runtimeType}');
      }
    }
    return found..sort((a, b) => b.changed.compareTo(a.changed));
  }

  static Future<void> save(Conversation one) =>
      LunaBox.chats.update(_keyOf(one), json.encode(one.toJson()));

  /// Is it still kept, and for the same profile?
  static bool has(Conversation one) => _ownerIn(_keyOf(one)) == one.owner;

  static Future<void> delete(Conversation one) => _delete([_keyOf(one)]);

  /// Those of [owner], and no others.
  static Future<void> deleteAll(String owner) => _delete([
        for (final key in _keys)
          if (_ownerIn(key) == owner) key,
      ]);

  /// What somebody was asked about, and nothing that came in the meantime.
  /// Of [gone] only what is still [lost]: its profile may be back.
  static Future<void> deleteThese(
    List<Conversation> own,
    List<String> gone,
  ) {
    final still = lost.toSet();
    return _delete([
      for (final one in own) _keyOf(one),
      for (final key in gone)
        if (still.contains(key)) key,
    ]);
  }

  static String _keyOf(Conversation one) => '$_conversation${one.id}';

  static Future<void> _delete(List<String> keys) async {
    for (final key in keys) {
      await LunaBox.chats.delete(key);
    }
    await LunaBox.chats.compact();
  }

  static List<String> get _keys => [
        for (final key in LunaBox.chats.keys)
          if (key is String && key.startsWith(_conversation)) key,
      ];

  /// Conversations that no profile on this phone can open: their profile is gone,
  /// as after a backup of another phone, or they can't be read.
  ///
  /// ⚠️ They are only counted and deleted, and never shown: they may be somebody
  /// else's. And never deleted without a question, because a backup of the
  /// right phone brings them back.
  static List<String> get lost {
    final owners = {for (final one in LunaProfile.list) ownerOf(one)};
    return [
      for (final key in _keys)
        if (!owners.contains(_ownerIn(key))) key,
    ];
  }

  /// The profile is gone, and so is what was said there.
  static Future<void> forget(String owner) async {
    await deleteAll(owner);
    await LunaBox.chats.delete('known:$owner');
  }

  static String? _ownerIn(String key) {
    try {
      return (json.decode(LunaBox.chats.read(key)) as Map)['owner'] as String;
    } catch (_) {
      return null;
    }
  }

  /// Keep the conversations of a profile whose owner changed with its name.
  ///
  /// ⚠️ All at once, before the first wait. Otherwise some of them belong to
  /// nobody for a moment, and could be deleted as [lost].
  static Future<void> move(String from, String to) async {
    if (from == to) return;
    await Future.wait([
      for (final one in all(from))
        save(Conversation.fromJson({...one.toJson(), 'owner': to})),
    ]);
  }

  /// Did the person see that an AI outside of the server reads along?
  static bool get told => LunaBox.chats.read(_told) == true;
  static Future<void> setTold() => LunaBox.chats.update(_told, true);

  /// What the server of this profile said last: null is that nobody knows yet.
  static String? known(String owner) => LunaBox.chats.read('known:$owner');
  static Future<void> setKnown(String owner, String what) =>
      LunaBox.chats.update('known:$owner', what);
}
