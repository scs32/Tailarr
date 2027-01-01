import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lunasea/database/models/external_module.dart';
import 'package:lunasea/database/models/indexer.dart';
import 'package:lunasea/database/models/log.dart';
import 'package:lunasea/database/models/notification.dart';
import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/database/table.dart';
import 'package:lunasea/system/logger.dart';
import 'package:lunasea/vendor.dart';

enum LunaBox<T> {
  alerts<dynamic>('alerts'),

  /// Conversations with Tailarr. ⚠️ They stay on this phone: never in a backup
  /// of the configuration, never in the log.
  chats<dynamic>('chats'),
  externalModules<LunaExternalModule>('external_modules'),
  indexers<LunaIndexer>('indexers'),
  logs<LunaLog>('logs'),
  lunasea<dynamic>('lunasea'),
  notifications<LunaNotification>('notifications'),
  profiles<LunaProfile>('profiles');

  final String key;
  const LunaBox(this.key);

  /// At-rest encryption cipher, set by [LunaDatabase] before [open]. When set,
  /// every box is opened encrypted (security audit M2). Null on web / before
  /// initialization.
  static HiveCipher? cipher;

  Box<T> get _instance => Hive.box<T>(key);

  Iterable<dynamic> get keys => _instance.keys;
  Iterable<T> get data => _instance.values;

  int get size => _instance.length;
  bool get isEmpty => _instance.isEmpty;

  static Future<void> open() async {
    for (final box in LunaBox.values) await box._open();
  }

  T? read(dynamic key, {T? fallback}) {
    return _instance.get(key, defaultValue: fallback);
  }

  T? readAt(int index) {
    return _instance.getAt(index);
  }

  bool contains(dynamic key) {
    return _instance.containsKey(key);
  }

  Future<int> create(T value) async {
    return _instance.add(value);
  }

  Future<void> update(dynamic key, T value) {
    return _instance.put(key, value);
  }

  Future<void> delete(dynamic key) async {
    return _instance.delete(key);
  }

  /// Take what was deleted out of the file, too. Until then it is only marked.
  Future<void> compact() => _instance.compact();

  Future<void> clear() async {
    // Await the deletion: the old forEach launched async deletes and returned
    // immediately, so a caller (backup restore / rollback) could start writing
    // while clears were still in flight and deletion errors went unhandled.
    await _instance.clear();
  }

  /// Force pending writes to disk. Used as a durability barrier by the backup
  /// restore so an I/O failure surfaces synchronously instead of being lost.
  Future<void> flush() => _instance.flush();

  Future<Box<T>> _open() async {
    return Hive.openBox<T>(key, encryptionCipher: cipher);
  }

  Stream<BoxEvent> watch([dynamic key]) {
    return _instance.watch(key: key);
  }

  ValueListenable<Box<T>> listenable([List<dynamic>? keys]) {
    return _instance.listenable(keys: keys);
  }

  ValueListenableBuilder listenableBuilder({
    required Widget Function(BuildContext, Widget?) builder,
    List<dynamic>? selectKeys,
    List<LunaTableMixin>? selectItems,
    Key? key,
    Widget? child,
  }) {
    final items = selectItems?.map((item) => item.key).toList();
    final keys = [...?selectKeys, ...?items];

    return ValueListenableBuilder(
      key: key,
      valueListenable: listenable(keys.isNotEmpty ? keys : null),
      builder: (context, _, widget) => builder(context, widget),
      child: child,
    );
  }
}

extension LunaBoxExtension on LunaBox {
  /// This only works for boxes that are typed specifically for a hive object
  /// Should be improved to actually support every box.
  List<Map<String, dynamic>> export() {
    try {
      return _instance.keys
          .map<Map<String, dynamic>>((k) => _instance.get(k)!.toJson())
          .toList();
    } catch (error, stack) {
      LunaLogger().error('Failed to export LunaBox', error, stack);
      return [];
    }
  }
}
