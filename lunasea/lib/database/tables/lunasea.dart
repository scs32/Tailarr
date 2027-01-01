import 'package:lunasea/database/models/external_module.dart';
import 'package:lunasea/database/models/indexer.dart';
import 'package:lunasea/database/models/log.dart';
import 'package:lunasea/database/models/notification.dart';
import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/types/indexer_icon.dart';
import 'package:lunasea/types/list_view_option.dart';
import 'package:lunasea/modules.dart';
import 'package:lunasea/database/table.dart';
import 'package:lunasea/types/log_type.dart';
import 'package:lunasea/vendor.dart';
import 'package:lunasea/widgets/ui.dart';

enum LunaSeaDatabase<T> with LunaTableMixin<T> {
  ANDROID_BACK_OPENS_DRAWER<bool>(true),
  DRAWER_AUTOMATIC_MANAGE<bool>(true),
  DRAWER_MANUAL_ORDER<List>([]),
  ENABLED_PROFILE<String>(LunaProfile.DEFAULT_PROFILE),
  NETWORKING_TLS_VALIDATION<bool>(true),
  TAILSCALE_ENABLED<bool>(false),
  TAILSCALE_AUTH_KEY<String>(''),
  THEME_AMOLED<bool>(false),
  THEME_AMOLED_BORDER<bool>(false),
  THEME_IMAGE_BACKGROUND_OPACITY<int>(20),
  QUICK_ACTIONS_LIDARR<bool>(false),
  QUICK_ACTIONS_RADARR<bool>(false),
  QUICK_ACTIONS_SONARR<bool>(false),
  QUICK_ACTIONS_NZBGET<bool>(false),
  QUICK_ACTIONS_SABNZBD<bool>(false),
  QUICK_ACTIONS_OVERSEERR<bool>(false),
  QUICK_ACTIONS_TAUTULLI<bool>(false),
  QUICK_ACTIONS_SEARCH<bool>(false),
  USE_24_HOUR_TIME<bool>(false),
  ENABLE_IN_APP_NOTIFICATIONS<bool>(true),
  CHANGELOG_LAST_BUILD_VERSION<int>(0),

  /// The profile that was on before the demo, to come back to. Empty: none.
  DEMO_CAME_FROM<String>('');

  @override
  LunaTable get table => LunaTable.lunasea;

  @override
  final T fallback;

  const LunaSeaDatabase(this.fallback);

  @override
  void register() {
    Hive.registerAdapter(LunaExternalModuleAdapter());
    Hive.registerAdapter(LunaIndexerAdapter());
    Hive.registerAdapter(LunaProfileAdapter());
    Hive.registerAdapter(LunaLogAdapter());
    Hive.registerAdapter(LunaNotificationAdapter());
    Hive.registerAdapter(LunaIndexerIconAdapter());
    Hive.registerAdapter(LunaLogTypeAdapter());
    Hive.registerAdapter(LunaModuleAdapter());
    Hive.registerAdapter(LunaListViewOptionAdapter());
  }

  /// It says what this phone does right now, so it's no part of a backup.
  @override
  List get blockedFromImportExport => [DEMO_CAME_FROM];

  @override
  dynamic export() {
    LunaSeaDatabase db = this;
    switch (db) {
      case LunaSeaDatabase.DRAWER_MANUAL_ORDER:
        return LunaDrawer.moduleOrderedList()
            .map<String>((module) => module.key)
            .toList();
      default:
        return super.export();
    }
  }

  @override
  Future<void> import(dynamic value) async {
    LunaSeaDatabase db = this;
    dynamic result;

    switch (db) {
      case LunaSeaDatabase.DRAWER_MANUAL_ORDER:
        List<LunaModule> item = [];
        (value as List).cast<String>().forEach((val) {
          LunaModule? module = LunaModule.fromKey(val);
          if (module != null) item.add(module);
        });
        result = item;
        break;
      default:
        result = value;
        break;
    }

    return super.import(result);
  }
}
