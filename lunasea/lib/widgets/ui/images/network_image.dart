import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/system/demo/demo.dart';

class LunaNetworkImage extends ClipRRect {
  LunaNetworkImage({
    super.key,
    required BuildContext context,
    required double height,
    required double width,
    String? url,
    IconData? placeholderIcon,
    Map? headers,
  }) : super(
          child: SizedBox(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: height,
                  width: width,
                  child: Center(
                    child: placeholderIcon != null
                        ? Icon(
                            placeholderIcon,
                            color: LunaColours.accent,
                            size: width * 0.40,
                          )
                        : null,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).canvasColor,
                    borderRadius: BorderRadius.circular(LunaUI.BORDER_RADIUS),
                    border: LunaUI.shouldUseBorder
                        ? Border.all(color: LunaColours.white10)
                        : null,
                  ),
                ),
                if (url?.isNotEmpty ?? false)
                  LunaPicture(
                    key: ValueKey(url),
                    height: height,
                    width: width,
                    image: _picture(url!, headers),
                  ),
              ],
            ),
            height: height,
            width: width,
          ),
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(LunaUI.BORDER_RADIUS),
        );

  static ImageProvider _picture(String url, Map? headers) {
    final asset = DemoMode.posterAsset(url);
    if (asset != null) return AssetImage(asset);
    return LunaNetworkImageProvider(
      url: url,
      headers: headers?.cast<String, String>(),
    ).imageProvider;
  }
}

/// A picture that is fetched again when it didn't arrive.
///
/// A phone loses its connection for a moment all the time. Without this, one
/// picture that failed stayed away for as long as its list was open.
class LunaPicture extends StatefulWidget {
  const LunaPicture({
    super.key,
    required this.image,
    required this.width,
    required this.height,
  });

  final ImageProvider image;
  final double width;
  final double height;

  /// How long it waits before each new try. After the last one it waits until
  /// the app is opened again.
  static const waits = [
    Duration(seconds: 2),
    Duration(seconds: 6),
    Duration(seconds: 20),
  ];

  @override
  State<LunaPicture> createState() => _LunaPictureState();
}

class _LunaPictureState extends State<LunaPicture> {
  late final AppLifecycleListener _opened;
  Timer? _again;
  int _failed = 0; // how often, since the app was opened
  int _try = 0;
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _opened = AppLifecycleListener(onResume: () {
      if (!_away) return;
      _failed = 0;
      _retry();
    });
  }

  @override
  void dispose() {
    _again?.cancel();
    _opened.dispose();
    super.dispose();
  }

  void _retry() {
    _again?.cancel();
    _again = null;
    if (!mounted) return;
    // What failed can still be in memory, and would fail at once.
    widget.image.evict();
    setState(() {
      _away = false;
      _try++;
    });
  }

  /// It is called with each build of a picture that failed, so it counts once.
  void _didNotArrive() {
    if (_away) return;
    _away = true;
    if (_failed < LunaPicture.waits.length) {
      _again = Timer(LunaPicture.waits[_failed], _retry);
    }
    _failed++;
  }

  @override
  Widget build(BuildContext context) => FadeInImage(
        key: ValueKey(_try),
        height: widget.height,
        width: widget.width,
        fadeInDuration: const Duration(
          milliseconds: LunaUI.ANIMATION_SPEED_IMAGES,
        ),
        fadeOutDuration: const Duration(milliseconds: 1),
        placeholder: MemoryImage(kTransparentImage),
        fit: BoxFit.cover,
        image: widget.image,
        imageErrorBuilder: (context, error, stack) {
          _didNotArrive();
          return SizedBox(height: widget.height, width: widget.width);
        },
      );
}
