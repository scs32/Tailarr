import 'package:flutter/material.dart';
import 'package:lunasea/api/pairing/quick_connect.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

/// What the server knows, on a page that stays useful when it doesn't answer.
///
/// This server restarts itself in an update, so "no answer" is ordinary here:
/// what was there stays, with a note above it, and the page asks again by
/// itself. It also offers to connect this device when the server wants that.
class TailarrServerView<T> extends StatefulWidget {
  const TailarrServerView({
    super.key,
    required this.load,
    required this.builder,
    this.every,
  }) : waiting = null;

  /// A part of a page that can be missing: [waiting] until it is there, and
  /// nothing if it doesn't come.
  const TailarrServerView.part({
    super.key,
    required this.load,
    required this.builder,
    required Widget this.waiting,
  }) : every = null;

  final Future<T> Function(TailarrServerAPI api) load;

  /// `refresh` is for a button: it asks again and shows that it does.
  final Widget Function(BuildContext context, T data, void Function() refresh)
      builder;

  /// Ask again this often while the page is open.
  final Duration? every;

  final Widget? waiting;

  /// Is [context] on a page that couldn't be read again? What stands there was
  /// true some time ago.
  static bool isStale(BuildContext context) =>
      context.findAncestorWidgetOfExactType<_Stale>() != null;

  @override
  State<TailarrServerView<T>> createState() => _State<T>();
}

class _State<T> extends State<TailarrServerView<T>> {
  static const _again = [5, 10, 20, 30];

  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  late final TailarrServerState _state = context.read<TailarrServerState>();

  Future<void>? _loading;
  Timer? _timer;
  String _server = '';
  T? _data;
  Object? _error;
  int _failures = 0;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    _state.addListener(_ask);
    _ask();
  }

  @override
  void dispose() {
    _state.removeListener(_ask);
    _timer?.cancel();
    super.dispose();
  }

  void _ask() {
    final server = _state.server;
    setState(() {
      if (server != _server) {
        _server = server;
        _data = null;
        _error = null;
        _failures = 0;
      }
      if (isServerAuthRequired(_error)) _error = null;
      _loading = _load();
    });
  }

  /// Never fails: a fault is something to show. Only the newest question
  /// counts.
  Future<void> _load() async {
    _timer?.cancel();
    final api = _state.api;
    if (api == null) return;
    final asked = Object();
    _asked = asked;
    T? data;
    Object? error;
    try {
      data = await widget.load(api);
    } catch (e, stack) {
      error = e;
      if (_failures == 0 && !isServerAuthRequired(e) && _asked == asked) {
        LunaLogger().warning('The server did not answer a page: $e');
        LunaLogger().debug(stack.toString());
      }
    }
    if (!mounted || _asked != asked) return;
    setState(() {
      _error = error;
      if (error == null) {
        _data = data;
        _failures = 0;
      }
    });
    if (error == null) {
      if (widget.every != null) _askIn(widget.every!);
    } else if (isServerAuthRequired(error)) {
      _state.dropRefusedToken(error);
    } else {
      final wait = _again[_failures.clamp(0, _again.length - 1)];
      _failures++;
      _askIn(Duration(seconds: wait));
    }
  }

  Object? _asked;

  void _askIn(Duration time) => _timer = Timer(time, () {
        // Coming back asks anyway.
        if (!_state.away) _ask();
      });

  /// Somebody asks: everything on the page is asked again.
  Future<void> _refresh() async {
    _state.reset();
    await _loading;
  }

  void _show() => _refreshKey.currentState?.show();

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (widget.waiting != null) {
      if (data != null) return widget.builder(context, data, _show);
      if (_error != null || _state.api == null) return const SizedBox.shrink();
      return widget.waiting!;
    }
    return LunaRefreshIndicator(
      context: context,
      key: _refreshKey,
      onRefresh: _refresh,
      child: _body(context, data),
    );
  }

  Widget _body(BuildContext context, T? data) {
    if (_state.api == null) {
      return const LunaMessage(
        text: "This profile doesn't have a server address yet.",
      );
    }
    if (isServerAuthRequired(_error)) return _connectGate();
    if (data == null) {
      if (_error == null) return const LunaLoader();
      return LunaMessage(
        text: serverSentence(_error),
        buttonText: 'lunasea.TryAgain'.tr(),
        onTap: _show,
      );
    }
    final page = widget.builder(context, data, _show);
    if (_error == null) return page;
    return Column(
      children: [
        LunaBanner(
          headerText: 'Not up to date',
          bodyText: serverSentence(_error),
          icon: Icons.cloud_off_rounded,
          iconColor: LunaColours.orange,
        ),
        Expanded(child: _Stale(child: page)),
      ],
    );
  }

  Widget _connectGate() {
    return LunaMessage(
      text: 'Connect this device to manage your server.',
      buttonText: _connecting ? 'Connecting…' : 'Connect This Device',
      onTap: _connecting ? null : _connect,
    );
  }

  Future<void> _connect() async {
    setState(() => _connecting = true);
    final result = await connectThisDevice(_state);
    if (!mounted) return;
    setState(() => _connecting = false);
    if (!result.ok) {
      showLunaErrorSnackBar(
        title: 'Could Not Connect',
        message: result.error ?? 'The device could not authorize itself.',
      );
    }
  }
}

class _Stale extends StatelessWidget {
  const _Stale({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Sign this device in to the server of the profile.
Future<QuickConnectResult> connectThisDevice(TailarrServerState state) async {
  final result = await QuickConnect.selfConfigure(
    LunaProfile.current,
    deviceLabel: 'Tailarr app',
    // Don't mint a second admin token if the stored one still works (B26).
    verifyExistingToken: () async {
      try {
        await state.api!.getPods();
        return true;
      } catch (_) {
        return false;
      }
    },
  );
  if (result.ok) state.reset();
  return result;
}
