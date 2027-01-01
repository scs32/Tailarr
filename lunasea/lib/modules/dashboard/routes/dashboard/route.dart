import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/widgets/home.dart';
import 'package:lunasea/router/routes/dashboard.dart';

/// The Dashboard home: the conversation with Tailarr.
///
/// It is a normal, full-screen chat — there is no bottom tab bar. The old Modules launcher
/// still lives in the hamburger drawer, and the release Calendar view
/// (`pages/calendar.dart`) is retained in the codebase but no longer surfaced
/// here.
///
/// With "Simple phone app" switched on for this person, the conversation is the
/// whole app: no drawer, and a small menu instead. As long as the server has no
/// conversation for them, the drawer stays, or there would be nothing at all.
class DashboardRoute extends StatefulWidget {
  const DashboardRoute({
    super.key,
  });

  @override
  State<DashboardRoute> createState() => _State();
}

class _State extends State<DashboardRoute> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final there = context.watch<ChatState>().there;
    // The server says it together with the services, so the profile changes.
    return LunaBox.profiles.listenableBuilder(
      builder: (context, _) {
        // A profile that isn't the server's own can't be left, so without the
        // drawer there would be no way out of it.
        final profile = LunaProfile.current;
        final simple = !profile.uiShowsDrawer &&
            profile.serverOwned &&
            there == ChatThere.yes;
        return LunaScaffold(
          scaffoldKey: _scaffoldKey,
          module: LunaModule.DASHBOARD,
          appBar: _appBar(simple),
          drawer:
              simple ? null : LunaDrawer(page: LunaModule.DASHBOARD.key),
          body: ChatHome(scrollController: _scroll),
        );
      },
    );
  }

  PreferredSizeWidget _appBar(bool simple) {
    return LunaAppBar(
      title: 'Tailarr',
      useDrawer: !simple,
      hideLeading: simple,
      scrollControllers: [_scroll],
      actions: [
        Consumer<ChatState>(
          builder: (context, state, _) => Row(
            children: [
              if (state.current.turns.isNotEmpty)
                LunaIconButton.appBar(
                  icon: Icons.add_comment_rounded,
                  onPressed: state.startNew,
                ),
              if (state.hasEarlier)
                LunaIconButton.appBar(
                  icon: Icons.history_rounded,
                  onPressed: DashboardRoutes.CONVERSATIONS.go,
                ),
            ],
          ),
        ),
        if (simple)
          LunaPopupMenuButton<void Function()>(
            icon: Icons.more_vert_rounded,
            tooltip: 'More',
            onSelected: (act) => act(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => LunaDrawerHeader.leaveServer(context),
                child: const Text('Leave Server'),
              ),
            ],
          ),
      ],
    );
  }
}
