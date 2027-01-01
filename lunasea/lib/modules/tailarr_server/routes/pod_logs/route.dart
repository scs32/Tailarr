import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/string/string.dart';
import 'package:lunasea/modules/tailarr_server.dart';

class PodLogsRoute extends StatefulWidget {
  final String pod;

  const PodLogsRoute({
    super.key,
    required this.pod,
  });

  @override
  State<PodLogsRoute> createState() => _State();
}

class _State extends State<PodLogsRoute> with LunaScrollControllerMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      module: LunaModule.TAILARR_SERVER,
      appBar: _appBar() as PreferredSizeWidget?,
      body: _body(),
    );
  }

  Widget _appBar() {
    return LunaAppBar(
      title: '${widget.pod}: Logs',
      scrollControllers: [scrollController],
    );
  }

  Widget _body() {
    return TailarrServerView<TailarrServerActionResult>(
      load: (api) => api.getLogs(widget.pod),
      builder: (context, logs, refresh) => _list(logs, refresh),
    );
  }

  Widget _list(TailarrServerActionResult result, void Function() refresh) {
    final lines = result.output
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return LunaMessage(
        text: 'No Logs Found',
        buttonText: 'Refresh',
        onTap: refresh,
      );
    }
    return LunaListViewBuilder(
      controller: scrollController,
      itemCount: lines.length,
      itemBuilder: (context, index) => LunaBlock(
        title: lines[index],
        onTap: () async => lines[index].copyToClipboard(),
      ),
    );
  }
}
