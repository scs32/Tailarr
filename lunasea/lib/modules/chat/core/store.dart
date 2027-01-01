import 'dart:convert';

import 'package:lunasea/database/box.dart';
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
    for (final key in LunaBox.chats.keys.toList()) {
      if (key is! String || !key.startsWith(_conversation)) continue;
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
      LunaBox.chats.update('$_conversation${one.id}', json.encode(one.toJson()));

  static Future<void> delete(Conversation one) async {
    await LunaBox.chats.delete('$_conversation${one.id}');
    await LunaBox.chats.compact();
  }

  static Future<void> deleteAll(String owner) async {
    for (final key in LunaBox.chats.keys.toList()) {
      if (key is! String || !key.startsWith(_conversation)) continue;
      // One that can't be read goes, too. Nobody could ever delete it alone.
      if (_ownerIn(key) case final one? when one != owner) continue;
      await LunaBox.chats.delete(key);
    }
    await LunaBox.chats.compact();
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
  static Future<void> move(String from, String to) async {
    if (from == to) return;
    for (final one in all(from)) {
      await save(
        Conversation.fromJson({...one.toJson(), 'owner': to}),
      );
    }
  }

  /// Did the person see that an AI outside of the server reads along?
  static bool get told => LunaBox.chats.read(_told) == true;
  static Future<void> setTold() => LunaBox.chats.update(_told, true);

  /// What the server of this profile said last: null is that nobody knows yet.
  static String? known(String owner) => LunaBox.chats.read('known:$owner');
  static Future<void> setKnown(String owner, String what) =>
      LunaBox.chats.update('known:$owner', what);
}
