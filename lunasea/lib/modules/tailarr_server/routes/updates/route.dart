import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

class UpdatesRoute extends StatefulWidget {
  const UpdatesRoute({
    super.key,
  });

  @override
  State<UpdatesRoute> createState() => _State();
}

class _State extends State<UpdatesRoute> with LunaScrollControllerMixin {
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
      title: 'Image Updates',
      scrollControllers: [scrollController],
    );
  }

  Widget _bottomActionBar() {
    return LunaBottomActionBar(
      actions: [
        LunaButton.text(
          text: 'Check Now',
          icon: LunaIcons.REFRESH,
          onTap: () async {
            final api = context.read<TailarrServerState>().api;
            try {
              await api?.refreshUpdates();
            } catch (error) {
              showLunaErrorSnackBar(
                title: 'Update Check Failed',
                message: serverSentence(error),
              );
              return;
            }
            showLunaInfoSnackBar(
              title: 'Checking for Updates',
              message: 'Refresh in a moment to see results',
            );
          },
        ),
      ],
    );
  }

  Widget _body() {
    return TailarrServerView<TailarrServerUpdates>(
      load: (api) => api.getUpdates(),
      builder: (context, updates, refresh) => _list(updates, refresh),
    );
  }

  Widget _list(TailarrServerUpdates updates, void Function() refresh) {
    if (updates.images.isEmpty) {
      return LunaMessage(
        text:
            updates.checking ? 'Checking for Updates…' : 'No Image Data Found',
        buttonText: 'Refresh',
        onTap: refresh,
      );
    }
    final images = [...updates.images]..sort((a, b) {
        if (a.updateAvailable != b.updateAvailable) {
          return a.updateAvailable ? -1 : 1;
        }
        return a.image.compareTo(b.image);
      });
    return LunaListViewBuilder(
      controller: scrollController,
      itemCount: images.length,
      itemBuilder: (context, index) => _imageTile(images[index]),
    );
  }

  Widget _imageTile(TailarrServerImageUpdate image) {
    return LunaBlock(
      title: image.image,
      body: [
        TextSpan(
          text: image.updateAvailable ? 'Update available' : 'Up to date',
          style: TextStyle(
            color:
                image.updateAvailable ? LunaColours.orange : LunaColours.accent,
            fontWeight: LunaUI.FONT_WEIGHT_BOLD,
          ),
        ),
      ],
      trailing: LunaIconButton(
        icon: image.updateAvailable
            ? Icons.download_rounded
            : Icons.check_circle_rounded,
        color: image.updateAvailable ? LunaColours.orange : LunaColours.accent,
      ),
    );
  }
}
