import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';
import 'package:lunasea/router/routes/tailarr_server.dart';

/// What people asked for: what waits for an answer, and what became of the rest.
class RequestsRoute extends StatefulWidget {
  const RequestsRoute({super.key});

  @override
  State<RequestsRoute> createState() => _State();
}

class _State extends State<RequestsRoute> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _pages = LunaPageController();
  final _scroll = [ScrollController(), ScrollController()];

  @override
  void dispose() {
    _pages.dispose();
    for (final one in _scroll) {
      one.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.TAILARR_SERVER,
      appBar: LunaAppBar(
        title: 'Requests',
        pageController: _pages,
        scrollControllers: _scroll,
      ) as PreferredSizeWidget?,
      bottomNavigationBar: LunaBottomNavigationBar(
        pageController: _pages,
        scrollControllers: _scroll,
        icons: const [Icons.how_to_vote_rounded, Icons.downloading_rounded],
        titles: const ['Waiting', 'Answered'],
      ),
      body: LunaPageView(
        controller: _pages,
        children: [
          _Requests(
            load: (api) => api.getWaitingRequests(),
            scroll: _scroll[0],
            none: 'Nothing waits for your answer.',
          ),
          _Requests(
            load: (api) => api.getAnsweredRequests(),
            scroll: _scroll[1],
            none: 'No request has an answer yet.',
          ),
        ],
      ),
    );
  }
}

class _Requests extends StatefulWidget {
  const _Requests({
    required this.load,
    required this.scroll,
    required this.none,
  });

  final Future<TailarrServerRequests> Function(TailarrServerAPI api) load;
  final ScrollController scroll;
  final String none;

  @override
  State<_Requests> createState() => _RequestsState();
}

class _RequestsState extends State<_Requests>
    with AutomaticKeepAliveClientMixin {
  /// Of the finished ones, until somebody wants to see all.
  static const _few = 3;
  bool _all = false;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TailarrServerView<TailarrServerRequests>(
      load: widget.load,
      every: const Duration(seconds: 10),
      builder: (context, requests, refresh) {
        if (requests.rows.isEmpty) {
          return LunaMessage(
            text: widget.none,
            buttonText: 'Refresh',
            onTap: refresh,
          );
        }
        return Builder(builder: (context) => _list(context, requests));
      },
    );
  }

  Widget _list(BuildContext context, TailarrServerRequests requests) {
    final stale = TailarrServerView.isStale(context);
    return LunaListView(
      controller: widget.scroll,
      children: [
        if (!stale)
          for (final sentence in requests.unread)
            LunaBanner(
              headerText: "We Can't Tell Everything",
              bodyText: sentence,
              icon: Icons.help_outline_rounded,
              iconColor: LunaColours.orange,
            ),
        for (final place in RequestPlace.values)
          ..._group(place, [
            for (final row in requests.rows)
              if (row.place(stale: stale) == place) row,
          ], stale),
      ],
    );
  }

  List<Widget> _group(
    RequestPlace place,
    List<TailarrServerRequest> rows,
    bool stale,
  ) {
    if (rows.isEmpty) return const [];
    final few = place == RequestPlace.done && !_all && rows.length > _few;
    return [
      LunaHeader(text: place.title),
      for (final row in few ? rows.take(_few) : rows)
        RequestTile(
          key: ValueKey(row.id),
          request: row,
          stale: stale,
          onTap: () => TailarrServerRoutes.REQUEST_DETAILS.go(
            params: {'id': row.id},
          ),
        ),
      if (few)
        LunaButtonContainer(
          children: [
            LunaButton.text(
              text: 'Show All ${rows.length}',
              icon: Icons.expand_more_rounded,
              onTap: () => setState(() => _all = true),
            ),
          ],
        ),
    ];
  }
}

/// One title: what, how much of it, who, and how far it is.
class RequestTile extends StatelessWidget {
  const RequestTile({
    super.key,
    required this.request,
    required this.stale,
    this.onTap,
  });

  final TailarrServerRequest request;
  final bool stale;
  final void Function()? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = request.percent(stale: stale);
    return LunaBlock(
      title: request.year == null
          ? request.title
          : '${request.title} (${request.year})',
      posterUrl: request.poster,
      posterPlaceholderIcon: LunaIcons.VIDEO_CAM,
      body: [
        TextSpan(text: request.scope),
        TextSpan(text: request.who),
        TextSpan(
          text: request.says(stale: stale),
          style: TextStyle(
            color: _colour(request.place(stale: stale)),
            fontWeight: LunaUI.FONT_WEIGHT_BOLD,
          ),
        ),
      ],
      bottom: percent == null
          ? null
          : LunaLinearPercentIndicator(percent: percent / 100),
      bottomHeight: LunaLinearPercentIndicator.height,
      trailing: onTap == null ? null : const LunaIconButton.arrow(),
      onTap: onTap,
    );
  }

  static Color _colour(RequestPlace place) {
    switch (place) {
      case RequestPlace.you:
      case RequestPlace.unsure:
        return LunaColours.orange;
      case RequestPlace.way:
        return LunaColours.accent;
      case RequestPlace.missing:
      case RequestPlace.done:
        return LunaColours.grey;
    }
  }
}
