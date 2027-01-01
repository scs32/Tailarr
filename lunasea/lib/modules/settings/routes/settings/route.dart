import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/router/router.dart';
import 'package:lunasea/router/routes.dart';
import 'package:lunasea/router/routes/settings.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/utils/profile_tools.dart';

class SettingsRoute extends StatefulWidget {
  const SettingsRoute({
    super.key,
  });

  @override
  State<SettingsRoute> createState() => _State();
}

class _State extends State<SettingsRoute> with LunaScrollControllerMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      appBar: _appBar(),
      drawer: _drawer(),
      body: _body(),
    );
  }

  Widget _drawer() => LunaDrawer(page: LunaModule.SETTINGS.key);

  PreferredSizeWidget _appBar() {
    return LunaAppBar(
      useDrawer: true,
      scrollControllers: [scrollController],
      title: LunaModule.SETTINGS.title,
    );
  }

  Future<void> _startDemo() async {
    await LunaProfileTools().enterDemo();
    LunaRouter.router.go(LunaRoutes.initialLocation);
  }

  Widget _body() {
    return LunaListView(
      controller: scrollController,
      children: [
        LunaBlock(
          title: 'settings.Configuration'.tr(),
          body: [TextSpan(text: 'settings.ConfigurationDescription'.tr())],
          trailing: const LunaIconButton(icon: Icons.device_hub_rounded),
          onTap: SettingsRoutes.CONFIGURATION.go,
        ),
        LunaBlock(
          title: 'settings.Profiles'.tr(),
          body: [TextSpan(text: 'settings.ProfilesDescription'.tr())],
          trailing: const LunaIconButton(icon: Icons.switch_account_rounded),
          onTap: SettingsRoutes.PROFILES.go,
        ),
        LunaBlock(
          title: 'settings.System'.tr(),
          body: [TextSpan(text: 'settings.SystemDescription'.tr())],
          trailing: const LunaIconButton(icon: Icons.settings_rounded),
          onTap: SettingsRoutes.SYSTEM.go,
        ),
        LunaSeaDatabase.ENABLED_PROFILE.listenableBuilder(
          builder: (_, __) => DemoMode.active
              ? const SizedBox()
              : LunaBlock(
                  title: 'Demo Mode',
                  body: const [
                    TextSpan(text: 'See the app with made-up titles.'),
                    TextSpan(
                      text: 'Your server stays connected to this phone.',
                    ),
                  ],
                  trailing: const LunaIconButton(
                    icon: Icons.theaters_rounded,
                  ),
                  onTap: _startDemo,
                ),
        ),
      ],
    );
  }
}
