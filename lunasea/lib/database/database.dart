import 'package:lunasea/database/box.dart';
import 'package:lunasea/database/encryption.dart';
import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/database/table.dart';
import 'package:lunasea/database/tables/lunasea.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/system/filesystem/filesystem.dart';
import 'package:lunasea/system/platform.dart';
import 'package:lunasea/utils/profile_tools.dart';
import 'package:lunasea/vendor.dart';

class LunaDatabase {
  static const String _DATABASE_LEGACY_PATH = 'database';
  static const String _DATABASE_PATH = 'LunaSea/database';

  String get path {
    if (LunaPlatform.isWindows || LunaPlatform.isLinux) return _DATABASE_PATH;
    return _DATABASE_LEGACY_PATH;
  }

  Future<void> initialize() async {
    await Hive.initFlutter(path);
    LunaTable.register();

    // At-rest encryption (security audit M2). On the FIRST launch after this
    // shipped, no key exists yet — if the install already has PLAINTEXT boxes
    // on disk, re-encrypt them before opening with the cipher. A fresh install
    // has no box files, so the migration is a no-op and the boxes are simply
    // created encrypted. The key lives in the platform secure enclave.
    final firstRun = !await LunaEncryption.hasKey();
    final key = await LunaEncryption.getOrCreateKey();
    final cipher = LunaEncryption.cipher(key);
    if (firstRun) {
      await LunaHiveMigration.encryptExistingBoxes(
        boxNames: LunaBox.values.map((box) => box.key).toList(),
        cipher: cipher,
      );
    }
    LunaBox.cipher = cipher;

    await open();
  }

  Future<void> open() async {
    await LunaBox.open();
    // ⚠️ Nobody asked for this, so the conversations stay. They count as those
    // of a profile that is gone, and can be deleted on their page.
    if (LunaBox.profiles.isEmpty) await bootstrap(keep: {LunaBox.chats});
    await migrateGlobalTailscaleToProfile();
    await migrateLegacyServerProfiles();
  }

  /// Invites accepted before the server-owned-profile feature wrote their
  /// server-driven config onto whatever profile was active (usually
  /// 'default') without marking it owned or renaming it. Detect those —
  /// a profile with a Tailarr Server host whose `tailarr` module is
  /// gateway-managed — and convert them in place: mark serverOwned and
  /// rename to the server-derived name. Runs once (already-owned profiles
  /// are skipped) and preserves the stored Tailscale identity, so the node
  /// enrollment is untouched.
  Future<void> migrateLegacyServerProfiles() async {
    for (final name in LunaProfile.list) {
      final profile = LunaBox.profiles.read(name);
      if (profile == null) continue;
      if (profile.serverOwned) continue;
      // A profile is server-attached if it points at a Tailarr Server over
      // Tailscale — regardless of whether its modules were gateway-managed
      // yet (older invites predate that marker). The services sync adopts
      // its modules on the next launch; here we only need to mark ownership.
      final isServerAttached = profile.tailarrServerEnabled &&
          profile.tailarrServerHost.isNotEmpty &&
          profile.tailscaleEnabled;
      if (!isServerAttached) continue;

      // Respect an existing custom name (e.g. "Apple Container", "Mini VM")
      // — only the generic 'default' is worth renaming to the server name.
      // Renaming touches the box key + active pointer, so it's done only in
      // that one safe case.
      if (name != LunaProfile.DEFAULT_PROFILE) {
        profile.serverOwned = true;
        await profile.save();
        continue;
      }

      final desired =
          LunaProfileTools.serverProfileName(profile.tailarrServerHost);
      if (desired == name || LunaBox.profiles.contains(desired)) {
        profile.serverOwned = true;
        await profile.save();
        continue;
      }

      // Rename at the box level (no LunaState/router — the UI isn't up yet):
      // clone under the new key, repoint the active pointer, drop the old.
      final renamed = LunaProfile.clone(profile)..serverOwned = true;
      final chats = ChatStore.ownerOf(name);
      await LunaBox.profiles.update(desired, renamed);
      // While both names are there, so that they always belong to one of them.
      await ChatStore.move(chats, ChatStore.ownerOf(desired));
      if (LunaSeaDatabase.ENABLED_PROFILE.read() == name) {
        await LunaSeaDatabase.ENABLED_PROFILE.update(desired);
      }
      await profile.delete();
    }
  }

  /// Pre-per-profile installs kept the Tailscale settings in the global
  /// table. Move them onto the enabled profile with identity 'default' —
  /// the name tailscale_embed migrates the legacy node state to — so the
  /// existing enrollment survives the upgrade untouched.
  Future<void> migrateGlobalTailscaleToProfile() async {
    final enabled = LunaSeaDatabase.TAILSCALE_ENABLED.read();
    final authKey = LunaSeaDatabase.TAILSCALE_AUTH_KEY.read();
    if (!enabled && authKey.isEmpty) return;

    final name = LunaSeaDatabase.ENABLED_PROFILE.read();
    final profile = LunaBox.profiles.read(name);
    if (profile != null) {
      final chats = ChatStore.ownerOf(name);
      profile.tailscaleEnabled = enabled;
      profile.tailscaleAuthKey = authKey;
      profile.tailscaleIdentity = 'default';
      final moved = ChatStore.move(chats, ChatStore.ownerOf(name));
      await profile.save();
      await moved;
    }

    LunaSeaDatabase.TAILSCALE_ENABLED.update(false);
    LunaSeaDatabase.TAILSCALE_AUTH_KEY.update('');
  }

  Future<void> nuke() async {
    await Hive.close();

    for (final box in LunaBox.values) {
      await Hive.deleteBoxFromDisk(box.key, path: path);
    }

    if (LunaFileSystem.isSupported) {
      await LunaFileSystem().nuke();
    }
  }

  Future<void> bootstrap({Set<LunaBox> keep = const {}}) async {
    const defaultProfile = LunaProfile.DEFAULT_PROFILE;
    await clear(keep: keep);

    LunaBox.profiles.update(defaultProfile, LunaProfile());
    LunaSeaDatabase.ENABLED_PROFILE.update(defaultProfile);
  }

  Future<void> clear({Set<LunaBox> keep = const {}}) async {
    for (final box in LunaBox.values) {
      if (!keep.contains(box)) await box.clear();
    }
  }

  /// The boxes a config backup/restore actually repopulates. The inbox
  /// (notifications), logs, and alerts are deliberately NOT here — they aren't
  /// in a backup, so clearing them on restore would lose live state (e.g. the
  /// notification inbox). See the security review of July 28, 2026 (H1).
  static const List<LunaBox> configBoxes = [
    LunaBox.profiles,
    LunaBox.indexers,
    LunaBox.externalModules,
    LunaBox.lunasea,
  ];

  Future<void> clearConfig() async {
    for (final box in configBoxes) await box.clear();
  }

  Future<void> flushConfig() async {
    for (final box in configBoxes) await box.flush();
  }

  Future<void> deinitialize() async {
    await Hive.close();
  }
}
