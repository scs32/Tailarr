import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/int/bytes.dart';
import 'package:lunasea/modules/tailarr_server.dart';

class PodBackupsRoute extends StatefulWidget {
  final String pod;

  const PodBackupsRoute({
    super.key,
    required this.pod,
  });

  @override
  State<PodBackupsRoute> createState() => _State();
}

class _State extends State<PodBackupsRoute> with LunaScrollControllerMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.TAILARR_SERVER,
      appBar: _appBar() as PreferredSizeWidget?,
      body: _body(),
      bottomNavigationBar: _bottomActionBar(),
    );
  }

  Widget _appBar() {
    return LunaAppBar(
      title: '${widget.pod}: Backups',
      scrollControllers: [scrollController],
    );
  }

  Widget _bottomActionBar() {
    return LunaBottomActionBar(
      actions: [
        LunaButton.text(
          text: 'Back Up Now',
          icon: Icons.save_rounded,
          onTap: _createBackup,
        ),
      ],
    );
  }

  Widget _body() {
    return TailarrServerView<List<TailarrServerBackup>>(
      load: (api) => api.getBackups(widget.pod),
      builder: (context, backups, refresh) => _list(backups, refresh),
    );
  }

  Widget _list(List<TailarrServerBackup> backups, void Function() refresh) {
    if (backups.isEmpty) {
      return LunaMessage(
        text: 'No Backups Found',
        buttonText: 'Refresh',
        onTap: refresh,
      );
    }
    return LunaListViewBuilder(
      controller: scrollController,
      itemCount: backups.length,
      itemBuilder: (context, index) => _backupTile(backups[index]),
    );
  }

  Widget _backupTile(TailarrServerBackup backup) {
    final timestamp = backup.timestamp;
    return LunaBlock(
      title: timestamp == null
          ? backup.ts
          : DateFormat('MMMM dd, y — HH:mm').format(timestamp),
      body: [
        TextSpan(text: backup.size.asBytes()),
        if (backup.reason.isNotEmpty) TextSpan(text: backup.reason),
        TextSpan(text: backup.image),
      ],
      trailing: LunaIconButton(
        icon: LunaIcons.DELETE,
        color: LunaColours.red,
        onPressed: () => _deleteBackup(backup),
      ),
      onTap: () => _restoreBackup(backup),
    );
  }

  Future<void> _createBackup() async {
    final state = context.read<TailarrServerState>();
    final api = state.api;
    if (api == null) return;
    final confirmed = await TailarrServerDialogs().confirmAction(
      context,
      title: 'Back Up ${widget.pod}',
      message:
          'The pod is stopped, snapshotted, and restarted — expect a brief outage. Continue?',
      buttonText: 'Back Up',
      buttonColor: LunaColours.accent,
    );
    if (!confirmed || !mounted) return;
    showLunaInfoSnackBar(
      title: 'Backing Up ${widget.pod}',
      message: 'This can take a while…',
    );
    await api.createBackup(widget.pod).then((result) {
      if (result.ok) {
        showLunaSuccessSnackBar(title: 'Backup Created', message: widget.pod);
      } else {
        showLunaErrorSnackBar(
          title: 'Backup Failed',
          message: result.error ?? result.status,
        );
      }
      state.reset();
    }).catchError((error, stack) {
      LunaLogger().error('Backup failed', error, stack);
      showLunaErrorSnackBar(
        title: 'Backup Failed',
        message: serverSentence(error),
      );
    });
  }

  Future<void> _restoreBackup(TailarrServerBackup backup) async {
    final state = context.read<TailarrServerState>();
    final api = state.api;
    if (api == null) return;
    final confirmed = await TailarrServerDialogs().confirmAction(
      context,
      title: 'Restore Backup',
      message:
          'Restore ${widget.pod} from ${backup.ts}? The pod\'s current data is REPLACED with this snapshot.',
      buttonText: 'Restore',
    );
    if (!confirmed || !mounted) return;
    showLunaInfoSnackBar(
      title: 'Restoring ${widget.pod}',
      message: 'This can take a while…',
    );
    await api.restoreBackup(widget.pod, backup.ts).then((result) {
      if (result.ok) {
        showLunaSuccessSnackBar(
          title: 'Restore Complete',
          message: widget.pod,
        );
      } else {
        showLunaErrorSnackBar(
          title: 'Restore Failed',
          message: result.error ?? result.status,
        );
      }
      state.reset();
    }).catchError((error, stack) {
      LunaLogger().error('Restore failed', error, stack);
      showLunaErrorSnackBar(
        title: 'Restore Failed',
        message: serverSentence(error),
      );
    });
  }

  Future<void> _deleteBackup(TailarrServerBackup backup) async {
    final state = context.read<TailarrServerState>();
    final api = state.api;
    if (api == null) return;
    final confirmed = await TailarrServerDialogs().confirmAction(
      context,
      title: 'Delete Backup',
      message: 'Delete the ${backup.ts} snapshot of ${widget.pod}?',
      buttonText: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await api.deleteBackup(widget.pod, backup.ts).then((result) {
      if (result.ok) {
        showLunaSuccessSnackBar(title: 'Backup Deleted', message: backup.ts);
      } else {
        showLunaErrorSnackBar(
          title: 'Delete Failed',
          message: result.error ?? result.status,
        );
      }
      state.reset();
    }).catchError((error, stack) {
      LunaLogger().error('Backup delete failed', error, stack);
      showLunaErrorSnackBar(
        title: 'Delete Failed',
        message: serverSentence(error),
      );
    });
  }
}
