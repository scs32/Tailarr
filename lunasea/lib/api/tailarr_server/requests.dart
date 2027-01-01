/// What people asked for, as `GET api/requests` tells it, and the rules for
/// what may be said about it. They are the rules of the server's own web page:
/// a quality that nobody could look up is never chosen by itself, and "nobody
/// could look" never reads like "nothing is happening".
library;

import 'package:intl/intl.dart';

String _text(Object? value) => value is String ? value.trim() : '';
int? _number(Object? value) => value is num ? value.toInt() : null;
Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};
Iterable<Map<String, dynamic>> _maps(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];
DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

String _day(DateTime day) =>
    DateFormat(day.year == DateTime.now().year ? 'MMM d' : 'MMM d, y')
        .format(day);

/// Where a request stands: who has to do something about it.
enum RequestPlace {
  you('Needs You'),
  unsure("Tailarr Can't Tell"),
  way('On the Way'),
  missing('Not Found Yet'),
  done('Done');

  const RequestPlace(this.title);
  final String title;
}

class TailarrServerRequests {
  const TailarrServerRequests(this.rows, this.unread);

  final List<TailarrServerRequest> rows;

  /// For each app that couldn't be asked about its downloads: one sentence.
  final List<String> unread;

  factory TailarrServerRequests.fromJson(Map<String, dynamic> json) {
    final activity = _map(json['activity']);
    final libraries = _map(activity['libraries']);
    final arrs = _map(activity['arrs']).values.whereType<Map<String, dynamic>>();
    return TailarrServerRequests(
      [
        for (final row in _maps(json['requests']))
          TailarrServerRequest.fromJson(
            row,
            libraryAnswered: _map(libraries[row['kind']])['ok'] == true,
          ),
      ],
      [
        for (final arr in arrs)
          if (arr['ok'] != true)
            _text(arr['error']).isNotEmpty
                ? _text(arr['error'])
                : "Tailarr couldn't ask "
                    '${arr['media'] == 'movie' ? 'Radarr' : 'Sonarr'} '
                    "what it's downloading.",
      ],
    );
  }
}

class TailarrServerRequest {
  const TailarrServerRequest({
    required this.id,
    required this.status,
    required this.movie,
    required this.title,
    required this.year,
    required this.poster,
    required this.scope,
    required this.who,
    required this.known,
    required this.askedAt,
    required this.quality,
    required this.library,
    required this.goingOn,
    required this.ended,
    required this.open,
    required this.help,
    required this.hearsAnswer,
    required this.gotQuality,
    required this.download,
    required this.libraryAnswered,
  });

  final String id;
  final String status;
  final bool movie;
  final String title;
  final int? year;
  final String? poster;

  /// How much was asked for: "Season 2", "The whole series".
  final String scope;
  final String who;

  /// [who] is a name, and not a sentence about nobody.
  final bool known;
  final DateTime? askedAt;
  final RequestQuality quality;

  /// Only when there is something to choose.
  final RequestLibrary? library;

  /// Approved, but Radarr or Sonarr isn't done with adding it. Tailarr goes on
  /// by itself until it has [ended].
  final String? goingOn;
  final bool ended;

  /// The server's answer to "is somebody still working on it". Not known: yes.
  final bool open;

  /// The person asks if another quality can help.
  final bool help;
  final bool hearsAnswer;
  final String? gotQuality;
  final RequestDownload download;
  final bool libraryAnswered;

  String get app => movie ? 'Radarr' : 'Sonarr';
  bool get waiting => status == 'pending_approval';

  /// Somebody has to answer it.
  bool get needsAnswer => waiting && (goingOn == null || ended);

  factory TailarrServerRequest.fromJson(
    Map<String, dynamic> json, {
    bool libraryAnswered = false,
  }) {
    final movie = json['kind'] == 'movie';
    final requester = _map(json['requester']);
    final known = requester['resolved'] == true &&
        _text(requester['display']).isNotEmpty;
    final goingOn = _map(json['going_on']);
    final said = _text(goingOn['said']);
    final poster = _text(json['artwork_url']);
    final got = _text(json['applied_profile_name']);
    return TailarrServerRequest(
      id: _text(json['id']),
      status: _text(json['status']),
      movie: movie,
      title: _text(json['title']),
      year: _number(json['year']),
      poster: poster.isEmpty ? null : poster,
      scope: movie ? 'Movie' : _text(_map(json['scope'])['label']),
      who: known
          ? _text(requester['display'])
          : "Somebody who isn't on the People page",
      known: known,
      askedAt: _time(json['requested_at']),
      quality: RequestQuality.fromJson(_map(json['quality'])),
      library: json['library'] is Map<String, dynamic>
          ? RequestLibrary.fromJson(json['library'])
          : null,
      goingOn: said.isEmpty ? null : said,
      ended: goingOn['ended'] == true,
      open: json['open'] != false,
      help: json['help'] is Map,
      hearsAnswer: json['hears_answer'] == true,
      gotQuality: got.isEmpty ? null : shortQuality(got),
      download: json['download'] is Map<String, dynamic>
          ? RequestDownload.fromJson(json['download'])
          : RequestDownload.notSaid,
      libraryAnswered: libraryAnswered || json['copies'] is Map,
    );
  }

  /// [stale]: the last look failed, so nobody knows what the library does now.
  RequestPlace place({bool stale = false}) {
    if (waiting) return needsAnswer ? RequestPlace.you : RequestPlace.way;
    if (!open) return RequestPlace.done;
    if (help) return RequestPlace.you;
    if (stale) return RequestPlace.unsure;
    // `absent` is about the downloads alone. Whether it is there already, only
    // the library knows.
    if (download.state == 'absent' && !libraryAnswered) {
      return RequestPlace.unsure;
    }
    return _places[download.state] ?? RequestPlace.unsure;
  }

  /// A few words for the list: "Downloading, 42%".
  String says({bool stale = false}) {
    if (waiting) return needsAnswer ? 'Waits for your answer' : 'On its way';
    final at = place(stale: stale);
    if (at == RequestPlace.done) {
      switch (status) {
        case 'available':
          return download.gone ? download.label : 'It arrived';
        case 'declined':
          return 'Declined';
        case 'cancelled':
          return 'Closed';
      }
      return "We can't tell how this one ended";
    }
    if (help) return '$who asks if another quality can help';
    if (at == RequestPlace.unsure) return "We can't tell";
    final percent = this.percent(stale: stale);
    return percent == null ? download.label : '${download.label}, $percent%';
  }

  /// All that is known about it, for its own page.
  String explains({bool stale = false}) {
    if (waiting) return goingOn ?? '';
    if (stale && open) {
      return "Your server didn't answer just now, so we can't tell what "
          '$app is doing.';
    }
    if (!open && !(status == 'available' && download.gone)) return '';
    if (download.state == 'absent' && !libraryAnswered) {
      return "It isn't downloading. $app didn't say whether it's here already.";
    }
    return [download.detail, download.date]
        .where((one) => one.isNotEmpty)
        .join(' ');
  }

  /// Null is "nobody knows", and never 0.
  int? percent({bool stale = false}) =>
      waiting || !open || stale || place() == RequestPlace.unsure
          ? null
          : download.percent;

  /// The quality that stands there. Null: none, and then it can't be approved.
  /// One that was [picked] and is gone since counts as none: the default
  /// instead of it would be a quality that nobody chose.
  int? chosenQuality(int? picked) {
    final id = picked ?? (quality.canPreselect ? quality.preselected : null);
    return quality.options.any((one) => one.id == id) ? id : null;
  }

  /// Why it can't be approved as it is, or ''.
  String whyNot(int? chosen) {
    if (!quality.read) {
      return "Tailarr can't read the qualities in $app right now, so you "
          "can't approve this yet.";
    }
    if (quality.options.isEmpty) {
      return "$app has no qualities at all, so you can't approve this yet.";
    }
    return chosen == null ? 'Choose a quality, then you can approve it.' : '';
  }

  /// Where the offered quality comes from.
  String qualityNote(int? chosen) {
    if (chosen == null || chosen != quality.preselected) return '';
    if (!quality.canPreselect) return '';
    if (quality.source == 'box_default') return "The server's default";
    return known ? "From $who's settings" : 'From their settings';
  }

  static const _places = {
    'paused': RequestPlace.you,
    'client_away': RequestPlace.you,
    'stuck': RequestPlace.you,
    'no_file': RequestPlace.you,
    'removed': RequestPlace.you,
    'not_wanted': RequestPlace.you,
    'downloading': RequestPlace.way,
    'unpacking': RequestPlace.way,
    'importing': RequestPlace.way,
    'queued': RequestPlace.way,
    'in_queue': RequestPlace.way,
    'on_disk': RequestPlace.way,
    'not_out': RequestPlace.way,
    'failed': RequestPlace.missing,
    'absent': RequestPlace.missing,
    'no_copy': RequestPlace.missing,
    'resting': RequestPlace.missing,
  };
}

/// "Tailarr — HD Stream" is "HD Stream" here.
String shortQuality(String name) => name.startsWith('Tailarr — ')
    ? name.substring('Tailarr — '.length)
    : name;

class RequestOption {
  const RequestOption(this.id, this.name, {this.note = ''});

  final int id;
  final String name;

  /// What to know before choosing it.
  final String note;
}

class RequestQuality {
  const RequestQuality({
    required this.options,
    required this.read,
    required this.source,
    required this.preselected,
  });

  final List<RequestOption> options;

  /// The list could be read. An empty one is something else.
  final bool read;
  final String source;
  final int? preselected;

  /// Only these two name a quality for this person. The server says any other
  /// source to explain why there is none.
  bool get canPreselect =>
      read && (source == 'box_default' || source == 'person_policy');

  factory RequestQuality.fromJson(Map<String, dynamic> json) {
    final names = [
      for (final one in _maps(json['options']))
        if (_number(one['id']) != null)
          RequestOption(_number(one['id'])!, _text(one['name'])),
    ];
    bool twice(String name) =>
        names.where((o) => shortQuality(o.name) == shortQuality(name)).length >
        1;
    return RequestQuality(
      options: [
        for (final one in names)
          RequestOption(
            one.id,
            twice(one.name) ? one.name : shortQuality(one.name),
          ),
      ],
      read: json['options_ok'] == true,
      source: _text(json['source']),
      preselected: _number(json['preselected_id']),
    );
  }
}

class RequestLibrary {
  const RequestLibrary({
    required this.options,
    required this.preselected,
    required this.note,
  });

  final List<RequestOption> options;
  final int? preselected;
  final String note;

  /// Like [TailarrServerRequest.chosenQuality]: one that was [picked] and is
  /// gone since isn't replaced by the default.
  int? chosen(int? picked) {
    if (picked == null) return preselected;
    return options.any((one) => one.id == picked) ? picked : null;
  }

  factory RequestLibrary.fromJson(Map<String, dynamic> json) => RequestLibrary(
        options: [
          for (final one in _maps(json['options']))
            if (_number(one['id']) != null)
              RequestOption(
                _number(one['id'])!,
                _text(one['name']),
                note: one['usable'] == false
                    ? "Isn't there right now"
                    : one['hidden'] == true
                        ? "Whoever asked can't see it"
                        : '',
              ),
        ],
        preselected: _number(json['preselected_id']),
        note: _text(json['note']),
      );
}

class RequestDownload {
  const RequestDownload({
    required this.state,
    required this.label,
    required this.detail,
    this.date = '',
    this.percent,
  });

  /// The server's word for the program, [label] and [detail] for the person.
  final String state;
  final String label;
  final String detail;
  final String date;
  final int? percent;

  /// It was there, and isn't any more.
  bool get gone => state == 'no_file' || state == 'removed';

  static const notSaid = RequestDownload(
    state: 'unknown',
    label: "We can't tell",
    detail: "The server didn't say what the library is doing about this one. "
        "That doesn't mean that nothing is downloading.",
  );

  factory RequestDownload.fromJson(Map<String, dynamic> json) {
    final progress = json['progress'];
    return RequestDownload(
      state: _text(json['state']),
      label: _text(json['label']).isEmpty
          ? notSaid.label
          : _text(json['label']),
      detail: _text(json['detail']),
      date: _when(_map(json['when'])),
      percent: progress is num && progress.isFinite
          ? (progress * 100).round().clamp(0, 100)
          : null,
    );
  }

  static const _whenWords = {
    'out': 'The date in Radarr is ….',
    'looks': 'Radarr looks for it from … on.',
    'came': 'It came out on ….',
    'airs': 'It airs on ….',
    'next': 'The next one airs on ….',
    'aired': 'It aired on ….',
    'newest': 'The newest one aired on ….',
    'searched': 'Last search: ….',
    'taken': 'The last copy was taken on ….',
    'failed': 'The last download failed on ….',
  };

  static String _when(Map<String, dynamic> when) {
    final at = _number(when['at']);
    final day = DateTime.tryParse(_text(when['day'])) ??
        (at == null ? null : DateTime.fromMillisecondsSinceEpoch(at * 1000));
    final words = _whenWords[when['what']];
    return words == null || day == null ? '' : words.replaceAll('…', _day(day));
  }
}

/// What the server says to an answer.
class RequestAnswer {
  const RequestAnswer({
    required this.ok,
    required this.error,
    required this.goingOn,
    required this.note,
  });

  final bool ok;
  final String error;

  /// Not a failure: it is on its way, and nobody has to approve it again.
  final bool goingOn;

  /// It worked, and there is something to know about it.
  final String note;

  factory RequestAnswer.fromJson(Map<String, dynamic> json) => RequestAnswer(
        ok: json['ok'] == true,
        error: _text(json['error']).isEmpty
            ? "That didn't work, and the server didn't say why."
            : _text(json['error']),
        goingOn: json['going_on'] == true,
        note: _text(json['library_note']),
      );
}
