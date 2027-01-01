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
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.DASHBOARD,
      appBar: _appBar(),
      drawer: LunaDrawer(page: LunaModule.DASHBOARD.key),
      body: ChatHome(scrollController: _scroll),
    );
  }

  PreferredSizeWidget _appBar() {
    return LunaAppBar(
      title: 'Tailarr',
      useDrawer: true,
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
      ],
    );
  }
}
