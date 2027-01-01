import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

/// Which server the tab talks to, and when its pages have to ask it again. What
/// a page shows is the page's own (see [TailarrServerView]).
class TailarrServerState extends LunaModuleState with WidgetsBindingObserver {
  TailarrServerState() {
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Something changed: every page that is open asks the server again.
  @override
  void reset() => notifyListeners();

  /// The requests whose answer is on its way to the server. That can take two
  /// minutes, and nobody may send a second one meanwhile.
  final Set<String> answering = {};

  bool get enabled => LunaProfile.current.tailarrServerEnabled;
  String get host => LunaProfile.current.tailarrServerHost.trim();

  /// Which server this is. What is known about one must never be shown under
  /// another.
  String get server => '${LunaSeaDatabase.ENABLED_PROFILE.read()}\n$host';

  TailarrServerAPI? _api;
  String _apiHost = '';
  Map<String, dynamic> _apiHeaders = const {};

  /// The server of the profile as it is now. The gateway writes a new address
  /// or sign-in into the profile without telling anyone, so this looks each
  /// time. Null without an address.
  TailarrServerAPI? get api {
    if (!enabled || host.isEmpty) return null;
    final profile = LunaProfile.current;
    final token = profile.serverAdminToken.trim();
    final headers = <String, dynamic>{
      ...Map<String, dynamic>.from(profile.tailarrServerHeaders),
      // The sign-in goes with every call, reads included. Without one the
      // server answers 401, and the page offers to connect.
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    if (_api == null || _apiHost != host || !mapEquals(_apiHeaders, headers)) {
      _apiHost = host;
      _apiHeaders = headers;
      _api = TailarrServerAPI(host: host, headers: headers);
    }
    return _api;
  }

  /// Forget a sign-in that the server refused, so that every page agrees that
  /// this device isn't connected. Only on 401 (403 is a right that is missing),
  /// and only the one that was refused: the answer can arrive after somebody
  /// connected again or switched to another server.
  void dropRefusedToken(Object error) {
    if (error is! DioException || error.response?.statusCode != 401) return;
    final profile = LunaProfile.current;
    final token = profile.serverAdminToken.trim();
    if (token.isEmpty ||
        error.requestOptions.headers['Authorization'] != 'Bearer $token') {
      return;
    }
    profile.serverAdminToken = '';
    if (profile.isInBox) profile.save();
  }

  /// The app is in the background.
  bool get away => _away;
  bool _away = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _away = true;
    if (state != AppLifecycleState.resumed || !_away) return;
    _away = false;
    _api?.dropReads();
    notifyListeners();
  }
}
