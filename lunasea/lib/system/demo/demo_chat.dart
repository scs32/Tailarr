import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/system/demo/demo.dart';

/// The conversation in the demo house: a made-up server that knows a few
/// answers by heart. It speaks line by line as the real one does, so the whole
/// way from the line to the screen is the app's own. Nothing leaves the phone.
///
/// It keeps the real one's rule, too: a yes counts once, and only for what the
/// answer before has asked.
class DemoChat implements HttpClientAdapter {
  DemoChat({this.pace = const Duration(milliseconds: 45)});

  /// The time between two words.
  final Duration pace;

  static final _shared = DemoChat();

  static ChatClient client([DemoChat? server]) => ChatClient(
        Dio(BaseOptions(baseUrl: '${DemoMode.host}/'))
          ..httpClientAdapter = server ?? _shared,
      );

  /// What the empty screen offers to ask.
  static const examples = [
    'What can we watch tonight?',
    'Can we get Sprite Fright?',
    'When will Elephants Dream be here?',
  ];

  static final _films = [
    _Film('Big Buck Bunny', 2008, 'big_buck_bunny',
        'is here. It’s 10 minutes long, and a big rabbit gets even with three '
            'bullies.'),
    _Film('Sintel', 2010, 'sintel',
        'is here. It’s 15 minutes long, and a girl looks for her dragon.'),
    _Film('Tears of Steel', 2012, 'tears_of_steel',
        'is here. It’s 12 minutes long, with robots in Amsterdam.'),
    _Film('Cosmos Laundromat', 2015, 'cosmos_laundromat',
        'is here. It’s 12 minutes long, and a sheep gets an unusual offer.'),
    _Film('Elephants Dream', 2006, 'elephants_dream',
        'is on its way. Maya asked for it yesterday, and it’s downloading now: '
            'about 20 minutes to go.'),
    _Film('Sprite Fright', 2021, 'sprite_fright', null),
    _Film('Charge', 2022, 'charge', null),
  ];

  int _count = 0;
  final _open = <String, ({String answer, _Film film})>{};
  final _asked = <_Film>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final said = options.data as Map<String, dynamic>;
    return ResponseBody(
      _say(said).map((one) => utf8.encode('${json.encode(one)}\n')),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/x-ndjson'],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  Stream<Map<String, dynamic>> _say(Map<String, dynamic> said) async* {
    final id = 'demo-${++_count}';
    final tap = said['tap'];
    final again = said['again'];
    yield* tap is Map
        ? _tapped(tap['question'], yes: tap['yes'] == true)
        : again is Map
            ? _again(id, again['args']['title'])
            : _answer(id, said['message'].toString(), said['after']);
    yield {'event': 'end', 'answer': id, 'complete': true, 'cents': 0};
  }

  Stream<Map<String, dynamic>> _tapped(String code, {required bool yes}) async* {
    final question = _open.remove(code);
    if (question == null) {
      yield {'event': 'problem', 'why': 'over', 'text': 'This card is too old.'};
    } else if (!yes) {
      yield* _words('All right, nothing was changed.');
    } else {
      yield* _looking('Doing it');
      final done = _request(question.film);
      yield {'event': 'done', 'text': done};
      yield {'event': 'text', 'text': done};
    }
  }

  Stream<Map<String, dynamic>> _again(String id, String title) async* {
    yield* _looking('Looking again');
    final film = _films.firstWhere((one) => one.title == title);
    yield* _asked.contains(film)
        ? _words('${film.named} is requested already. It waits for Alex.')
        : Stream.value(_card(id, film));
  }

  Map<String, dynamic> _card(String id, _Film film) {
    final code = 'yes-$id-${film.poster}';
    _open[code] = (answer: id, film: film);
    return {
      'event': 'question',
      'id': code,
      'text': 'Ready to request “${film.title}” (${film.year}). Alex has to '
          'approve it. Shall I do it?',
      'expires_in': 24 * 60 * 60,
      'only_button': false,
      'again': {
        'tool': 'preview_request',
        'args': {'title': film.title},
        'names': <String, dynamic>{},
      },
      'buttons': [
        {'text': 'Yes', 'yes': true},
        {'text': 'No', 'yes': false},
      ],
    };
  }

  Stream<Map<String, dynamic>> _answer(
    String id,
    String message,
    Object? after,
  ) async* {
    final text = message.toLowerCase();
    final open = [
      for (final one in _open.values)
        if (one.answer == after) one.film,
    ];
    if (open.isNotEmpty &&
        RegExp(r'^(yes|yeah|yep|sure|ok|okay|please|both|go ahead|do it)\b')
            .hasMatch(text)) {
      yield* _words('Tap Yes on the card for '
          '${open.map((film) => film.named).join(' and ')}. I only change '
          'something when you tap.');
      return;
    }

    yield* _looking('Looking in the library');
    final named = [
      for (final film in _films)
        if (text.contains(film.title.toLowerCase())) film,
    ];
    if (named.isEmpty && RegExp('watch|tonight|have|new|good').hasMatch(text)) {
      yield* _words('Three short ones for tonight: Big Buck Bunny (2008) if '
          'you want to laugh, Sintel (2010) for a dragon and a few tears, and '
          'Cosmos Laundromat (2015) if you like it strange.');
      yield _cards([_films[0], _films[1], _films[3]]);
      return;
    }
    if (named.isEmpty) {
      yield* _words('I’m only the demo, so I know a few answers by heart. Ask '
          'me what you can watch tonight, or for Sprite Fright or Charge.');
      return;
    }

    final missing = <_Film>[];
    final words = <String>[];
    for (final film in named) {
      if (film.story != null) {
        words.add('${film.named} ${film.story}');
      } else if (_asked.contains(film)) {
        words.add('${film.named} is requested already. It waits for Alex.');
      } else {
        missing.add(film);
      }
    }
    if (missing.isNotEmpty) {
      words.add('${missing.map((film) => film.named).join(' and ')} '
          '${missing.length == 1 ? 'isn’t' : 'aren’t'} here yet. I can ask for '
          '${missing.length == 1 ? 'it' : 'them'}.');
    }
    yield* _words(words.join(' '));
    yield _cards(named);
    for (final film in missing) {
      yield _card(id, film);
    }
  }

  /// Tailarr's own sentence about it.
  String _request(_Film film) {
    _asked.add(film);
    return 'Requested “${film.title}” (${film.year}).';
  }

  Stream<Map<String, dynamic>> _looking(String text) async* {
    yield {'event': 'looking', 'text': text};
    await Future.delayed(pace * 25);
  }

  Stream<Map<String, dynamic>> _words(String text) async* {
    for (final word in RegExp(r'\S+\s*').allMatches(text)) {
      yield {'event': 'text', 'text': word[0]};
      await Future.delayed(pace);
    }
  }

  static Map<String, dynamic> _cards(List<_Film> films) => {
        'event': 'cards',
        'cards': [
          for (final film in films)
            {
              'title': film.title,
              'year': film.year,
              'media_type': 'movie',
              'external_id': null,
              'poster': DemoMode.poster(film.poster),
            },
        ],
      };
}

class _Film {
  _Film(this.title, this.year, this.poster, this.story);

  final String title;
  final int year;
  final String poster;

  /// What the demo says about it. Null: it isn't in the library.
  final String? story;

  String get named => '$title ($year)';
}
