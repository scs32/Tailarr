import 'package:flutter/material.dart';
import 'package:lunasea/api/pairing/quick_connect.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/string/string.dart';
import 'package:lunasea/modules/tailarr_server.dart';
import 'package:lunasea/router/routes/tailarr_server.dart';

class TailarrServerRoute extends StatefulWidget {
  const TailarrServerRoute({
    super.key,
  });

  @override
  State<TailarrServerRoute> createState() => _State();
}

class _State extends State<TailarrServerRoute> with LunaScrollControllerMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.TAILARR_SERVER,
      appBar: _appBar() as PreferredSizeWidget?,
      drawer: LunaDrawer(page: LunaModule.TAILARR_SERVER.key),
      body: _body(),
      bottomNavigationBar: _bottomActionBar(),
    );
  }

  Widget _appBar() {
    return LunaAppBar(
      useDrawer: true,
      title: LunaModule.TAILARR_SERVER.title,
      scrollControllers: [scrollController],
      actions: [
        LunaIconButton(
          icon: Icons.verified_user_rounded,
          onPressed: TailarrServerRoutes.PAIR.go,
        ),
        LunaIconButton(
          icon: Icons.people_alt_rounded,
          onPressed: TailarrServerRoutes.USERS.go,
        ),
        // Admin-only voice-AI provider config — shown only for identities with
        // the server grant (the same gate that lets a device self-configure).
        if (QuickConnect.canApprove(LunaProfile.current))
          LunaIconButton(
            icon: Icons.auto_awesome_rounded,
            onPressed: TailarrServerRoutes.AI_CONFIG.go,
          ),
        LunaIconButton(
          icon: Icons.system_update_alt_rounded,
          onPressed: TailarrServerRoutes.UPDATES.go,
        ),
      ],
    );
  }

  Widget _bottomActionBar() {
    return LunaBottomActionBar(
      actions: [
        LunaButton.text(
          text: 'Start All',
          icon: Icons.play_arrow_rounded,
          onTap: () => _fleetAction('start'),
        ),
        LunaButton.text(
          text: 'Restart All',
          icon: Icons.restart_alt_rounded,
          onTap: () => _fleetAction('restart'),
        ),
      ],
    );
  }

  Future<void> _fleetAction(String action) async {
    final state = context.read<TailarrServerState>();
    final api = state.api;
    if (api == null) return;
    final confirmed = await TailarrServerDialogs().confirmAction(
      context,
      title: '${action.toTitleCase()} All Pods',
      message:
          'Are you sure you want to $action every pod? The controller pod is never touched.',
      buttonText: action.toTitleCase(),
      buttonColor: LunaColours.accent,
    );
    if (!confirmed || !mounted) return;
    showLunaInfoSnackBar(
      title: '${action.asProgressLabel()} Fleet',
      message: 'This can take a while…',
    );
    await api.fleetAction(action).then((result) {
      if (result.ok) {
        showLunaSuccessSnackBar(
          title: 'Fleet ${action.toTitleCase()} Complete',
          message: '${result.results.length} pods processed',
        );
      } else {
        showLunaErrorSnackBar(
          title: 'Fleet ${action.toTitleCase()} Failed',
          message: result.error ?? result.status,
        );
      }
      state.reset();
    }).catchError((error, stack) {
      LunaLogger().error('Fleet action failed', error, stack);
      showLunaErrorSnackBar(
        title: 'Fleet Action Failed',
        message: serverSentence(error),
      );
    });
  }

  Widget _body() {
    return TailarrServerView<List<TailarrServerPod>>(
      load: (api) => api.getPods(),
      builder: (context, pods, refresh) => _list(pods, refresh),
    );
  }

  Widget _list(List<TailarrServerPod> pods, void Function() refresh) {
    if (pods.isEmpty)
      return LunaMessage(
        text: 'No Pods Found',
        buttonText: 'Refresh',
        onTap: refresh,
      );
    return LunaListViewBuilder(
      controller: scrollController,
      itemCount: pods.length + 1,
      itemBuilder: (context, index) =>
          index == 0 ? _requests() : _podTile(pods[index - 1]),
    );
  }

  /// What people asked for. Nothing on a server that doesn't have it yet.
  Widget _requests() {
    return TailarrServerView<TailarrServerRequests>.part(
      load: (api) => api.getWaitingRequests(),
      waiting: _requestsTile('…'),
      builder: (context, requests, _) {
        final count = requests.rows.where((row) => row.needsAnswer).length;
        return _requestsTile(
          count == 0
              ? 'Nothing waits for your answer'
              : count == 1
                  ? '1 waits for your answer'
                  : '$count wait for your answer',
          waiting: count > 0,
        );
      },
    );
  }

  Widget _requestsTile(String text, {bool waiting = false}) {
    return LunaBlock(
      title: 'Requests',
      body: [
        TextSpan(
          text: text,
          style: waiting
              ? const TextStyle(
                  color: LunaColours.orange,
                  fontWeight: LunaUI.FONT_WEIGHT_BOLD,
                )
              : null,
        ),
      ],
      trailing: const LunaIconButton(icon: Icons.movie_filter_rounded),
      onTap: TailarrServerRoutes.REQUESTS.go,
    );
  }

  Widget _podTile(TailarrServerPod pod) {
    return LunaBlock(
      title: pod.name,
      body: [
        TextSpan(
          text: pod.state.isEmpty ? 'stopped' : pod.state,
          style: TextStyle(
            color: pod.isRunning ? LunaColours.accent : LunaColours.red,
            fontWeight: LunaUI.FONT_WEIGHT_BOLD,
          ),
        ),
        if (pod.isBusy)
          TextSpan(
            text: '${pod.busy} in progress…',
            style: const TextStyle(
              color: LunaColours.orange,
              fontWeight: LunaUI.FONT_WEIGHT_BOLD,
            ),
          ),
        if (pod.identityMissing)
          const TextSpan(
            text: 'Identity tag missing — user access is blocked',
            style: TextStyle(
              color: LunaColours.red,
              fontWeight: LunaUI.FONT_WEIGHT_BOLD,
            ),
          ),
        TextSpan(text: pod.image),
      ],
      trailing: LunaIconButton(
        icon: pod.controller ? Icons.shield_rounded : Icons.dns_rounded,
        color: pod.updateAvailable
            ? LunaColours.orange
            : pod.isRunning
                ? LunaColours.accent
                : LunaColours.red,
      ),
      onTap: () => TailarrServerRoutes.POD_DETAILS.go(
        params: {'pod': pod.name},
      ),
    );
  }
}
