import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

/// One request: approve it with a quality and a library, decline it, or see
/// what becomes of it.
class RequestDetailsRoute extends StatefulWidget {
  const RequestDetailsRoute({super.key, required this.id});

  final String id;

  @override
  State<RequestDetailsRoute> createState() => _State();
}

class _State extends State<RequestDetailsRoute> with LunaScrollControllerMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// What the person chose. Null: nothing yet, so the server's default stands.
  int? _quality;
  int? _library;

  /// Why the last answer didn't work.
  ({String title, String text})? _said;

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.TAILARR_SERVER,
      appBar: LunaAppBar(
        title: 'Request',
        scrollControllers: [scrollController],
      ) as PreferredSizeWidget?,
      body: TailarrServerView<({TailarrServerRequest? row})>(
        load: _load,
        every: const Duration(seconds: 10),
        builder: (context, found, refresh) {
          final row = found.row;
          if (row == null) {
            return LunaMessage(
              text: "This request isn't on your server any more.",
              buttonText: 'Refresh',
              onTap: refresh,
            );
          }
          return Builder(
            builder: (context) =>
                _page(row, TailarrServerView.isStale(context)),
          );
        },
      ),
    );
  }

  Future<({TailarrServerRequest? row})> _load(TailarrServerAPI api) async {
    TailarrServerRequest? among(TailarrServerRequests all) =>
        all.rows.where((row) => row.id == widget.id).firstOrNull;
    return (
      row: among(await api.getWaitingRequests()) ??
          among(await api.getAnsweredRequests()),
    );
  }

  Widget _page(TailarrServerRequest row, bool stale) {
    final explains = row.explains(stale: stale);
    final said = _said;
    return LunaListView(
      controller: scrollController,
      children: [
        RequestTile(request: row, stale: stale),
        if (said != null)
          LunaBanner(
            headerText: said.title,
            bodyText: said.text,
            icon: Icons.error_outline_rounded,
            iconColor: LunaColours.orange,
          ),
        if (explains.isNotEmpty)
          LunaBanner(
            headerText: row.says(stale: stale),
            bodyText: explains,
          ),
        if (row.askedAt != null)
          LunaBlock(
            title: 'Asked For',
            body: [
              TextSpan(
                text: DateFormat('MMMM d, y, h:mm a').format(row.askedAt!),
              ),
            ],
          ),
        if (row.needsAnswer)
          ..._decide(row, stale)
        else if (row.gotQuality != null)
          LunaBlock(
            title: 'Quality',
            body: [TextSpan(text: row.gotQuality)],
          ),
      ],
    );
  }

  List<Widget> _decide(TailarrServerRequest row, bool stale) {
    final state = context.read<TailarrServerState>();
    final busy = state.answering.contains(row.id);
    final quality = row.chosenQuality(_quality);
    final library = row.library?.chosen(_library);
    final whyNot = stale
        ? "We can't reach your server, so you can't answer right now."
        : library == null && _library != null && row.library != null
            ? 'The library you chose is gone. Choose a library, then you can '
                'approve it.'
            : row.whyNot(quality);
    return [
      _choice(
        title: 'Quality',
        none: 'Choose a quality',
        options: row.quality.options,
        chosen: quality,
        note: row.qualityNote(quality),
        onPicked: busy ? null : (id) => _quality = id,
      ),
      if (row.library != null)
        _choice(
          title: 'Library',
          none: 'Choose a library',
          options: row.library!.options,
          chosen: library,
          note: '',
          onPicked: busy ? null : (id) => _library = id,
        ),
      if (row.library != null && row.library!.note.isNotEmpty && library == null)
        LunaBanner(
          headerText: 'Library',
          bodyText: row.library!.note,
          iconColor: LunaColours.orange,
        ),
      if (whyNot.isNotEmpty)
        LunaBanner(
          headerText: "You Can't Approve This Yet",
          bodyText: whyNot,
          iconColor: LunaColours.orange,
        ),
      if (busy)
        const LunaBanner(
          headerText: 'Sending Your Answer',
          bodyText: 'This can take a minute or two. You can leave this page.',
        ),
      LunaButtonContainer(
        children: [
          LunaButton(
            type: LunaButtonType.TEXT,
            text: 'Decline',
            icon: Icons.close_rounded,
            color: stale ? LunaColours.grey : LunaColours.red,
            loadingState: busy ? LunaLoadingState.ACTIVE : null,
            onTap: stale ? null : () => _decline(row),
          ),
          LunaButton(
            type: LunaButtonType.TEXT,
            text: 'Approve',
            icon: Icons.check_rounded,
            color: whyNot.isEmpty ? LunaColours.accent : LunaColours.grey,
            loadingState: busy ? LunaLoadingState.ACTIVE : null,
            onTap: whyNot.isNotEmpty
                ? null
                : () => _answer(
                      row,
                      'Approved',
                      (api) => api.approveRequest(
                        row.id,
                        quality: quality!,
                        library: library,
                      ),
                    ),
          ),
        ],
      ),
    ];
  }

  Widget _choice({
    required String title,
    required String none,
    required List<RequestOption> options,
    required int? chosen,
    required String note,
    required void Function(int id)? onPicked,
  }) {
    final one = options.where((one) => one.id == chosen).firstOrNull;
    final about = note.isEmpty ? one?.note ?? '' : note;
    return LunaBlock(
      title: title,
      body: [
        TextSpan(
          text: one?.name ?? none,
          style: TextStyle(
            color: one == null ? LunaColours.orange : LunaColours.accent,
            fontWeight: LunaUI.FONT_WEIGHT_BOLD,
          ),
        ),
        if (about.isNotEmpty) TextSpan(text: about),
      ],
      trailing: const LunaIconButton.arrow(),
      onTap: onPicked == null || options.isEmpty
          ? null
          : () async {
              final id = await TailarrServerDialogs().pick(
                context,
                title: title,
                options: options,
                chosen: chosen,
              );
              if (id != null && mounted) setState(() => onPicked(id));
            },
    );
  }

  Future<void> _decline(TailarrServerRequest row) async {
    final reason = await TailarrServerDialogs().declineReason(
      context,
      message: row.hearsAnswer
          ? '${row.who} gets your reason in a message.'
          : 'Tailarr sends no message about this one. Your reason is kept '
              'with the request.',
    );
    if (reason == null || !mounted) return;
    await _answer(row, 'Declined', (api) => api.declineRequest(row.id, reason));
  }

  /// Send one answer, once. It can take longer than somebody stays on this
  /// page, so the state of the tab knows which ones are under way.
  Future<void> _answer(
    TailarrServerRequest row,
    String done,
    Future<RequestAnswer> Function(TailarrServerAPI api) send,
  ) async {
    final state = context.read<TailarrServerState>();
    final api = state.api;
    if (api == null || !state.answering.add(row.id)) return;
    setState(() => _said = null);

    ({String title, String text})? said;
    try {
      final answer = await send(api);
      if (answer.ok) {
        showLunaSuccessSnackBar(
          title: '$done: ${row.title}',
          message: answer.note,
        );
      } else if (answer.goingOn) {
        showLunaInfoSnackBar(title: 'Not Finished Yet', message: answer.error);
      } else {
        said = (title: "That Didn't Work", text: answer.error);
      }
    } catch (error, stack) {
      LunaLogger().error('Answering a request failed', error, stack);
      said = (title: 'No Answer Yet', text: serverSentence(error));
    }
    state.answering.remove(row.id);
    if (mounted) {
      setState(() => _said = said);
    } else if (said != null) {
      showLunaErrorSnackBar(title: said.title, message: said.text);
    }
    state.reset();
  }
}
