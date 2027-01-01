import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/talk.dart';
import 'package:lunasea/modules/dashboard/core/state.dart';
import 'package:lunasea/modules/lidarr/core/state.dart';
import 'package:lunasea/modules/radarr/core/state.dart';
import 'package:lunasea/modules/search/core/state.dart';
import 'package:lunasea/modules/settings/core/state.dart';
import 'package:lunasea/modules/sonarr/core/state.dart';
import 'package:lunasea/modules/sabnzbd/core/state.dart';
import 'package:lunasea/modules/nzbget/core/state.dart';
import 'package:lunasea/modules/tailarr_server/core/state.dart';
import 'package:lunasea/modules/tautulli/core/state.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules.dart';
import 'package:lunasea/router/router.dart';

class LunaState {
  LunaState._();

  static BuildContext get context => LunaRouter.navigator.currentContext!;

  /// Calls `.reset()` on all states which extend [LunaModuleState].
  static void reset([BuildContext? context]) {
    final ctx = context ?? LunaState.context;
    LunaModule.values.forEach((module) => module.state(ctx)?.reset());
    // No modules, but each profile has its own conversations and its own server
    // to talk to.
    // ⚠️ The conversation first: a line that closes keeps what was said, and it
    // may have been deleted just before.
    ctx.read<ChatState>().reset();
    ctx.read<TalkState>().reset();
    ctx.read<VoiceAssistantState>().reset();
  }

  static MultiProvider providers({required Widget child}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DashboardState()),
        ChangeNotifierProvider(create: (_) => SettingsState()),
        ChangeNotifierProvider(create: (_) => SearchState()),
        ChangeNotifierProvider(create: (_) => LidarrState()),
        ChangeNotifierProvider(create: (_) => RadarrState()),
        ChangeNotifierProvider(create: (_) => SonarrState()),
        ChangeNotifierProvider(create: (_) => NZBGetState()),
        ChangeNotifierProvider(create: (_) => SABnzbdState()),
        ChangeNotifierProvider(create: (_) => TailarrServerState()),
        ChangeNotifierProvider(create: (_) => TautulliState()),
        ChangeNotifierProvider(create: (_) => VoiceAssistantState()),
        ChangeNotifierProvider(create: (_) => ChatState()),
        ChangeNotifierProvider(
          create: (context) => TalkState(context.read<ChatState>()),
        ),
      ],
      child: child,
    );
  }
}

abstract class LunaModuleState extends ChangeNotifier {
  /// Reset the state back to the default
  void reset();
}
