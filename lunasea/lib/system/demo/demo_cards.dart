import 'package:clock/clock.dart';

import 'package:lunasea/system/demo/demo.dart';

typedef _Json = Map<String, dynamic>;

/// What the demo's server shows on its cards: one of each kind, all of one
/// made-up house. Downloads go on each time somebody looks, and the buttons
/// change what the next card says.
class DemoCards {
  int _charge = 62;
  int _dream = 48;
  bool _stuck = true;
  bool _tells = true;
  final _waiting = ['sprite_fright', 'night_ferry'];

  /// What each open button does. ⚠️ After a change all of them are new, so none
  /// works twice.
  final _does = <String, String Function(_Json tap)>{};
  int _changes = 0;

  /// The card and the words for a question in small letters, or null.
  ({String words, _Json info})? answer(String text) {
    bool has(String words) => RegExp(words).hasMatch(text);
    ({String words, _Json info}) say(String words, String kind, [String? of]) =>
        (words: words, info: look({'tool': kind, 'args': {'of': of}}));

    if (has('tell me when|let me know|notify')) {
      return say('You’ll hear from me as soon as it’s here.', 'message');
    }
    if (has('^(how|what).*charge|download of charge')) {
      return say(
        _charge < 100
            ? 'It’s well past the middle, and should be here soon.'
            : 'It’s here now. Enjoy it!',
        'download',
      );
    }
    if (has('my request')) {
      return say('One arrived yesterday, and two are on their way.', 'requests');
    }
    if (has('waiting for me|approve|who asked')) {
      return say(
        _waiting.isEmpty ? 'No, nobody is.' : 'Yes. You decide with a tap.',
        'waiting',
      );
    }
    if (has('downloading|downloads')) {
      return say(
        _stuck ? 'Three things, and one needs you.' : 'Three things.',
        'downloads',
      );
    }
    if (has('harbor lights')) {
      return say(
        'Nearly. One episode of season 2 is missing, and season 3 is still '
        'on TV.',
        'series',
      );
    }
    if (has('bunny') && !has('big buck bunny')) {
      return say('I know two with a bunny.', 'which');
    }
    if (has('mara holt|who.*in (it|sintel)')) {
      return say('We have two of the three that I know.', 'person');
    }
    if (has('coming|this week')) {
      return say('Three things in the next seven days.', 'dates');
    }
    if (has('why.*sintel|sintel.*change')) {
      return say('A better copy came last night.', 'copy');
    }
    if (has('how full|storage|room|space')) {
      return say('There’s enough room in both places.', 'storage');
    }
    if (has('everything (okay|ok|all right|fine)|does that mean|health')) {
      return say(
        'Nearly. Bazarr looks for subtitles, and it doesn’t answer right now. '
        'Everything else works.',
        'health',
      );
    }
    if (has('sintel') && has('about|here|have')) {
      return say('It’s a short fantasy film, and it’s here.', 'title', 'sintel');
    }
    if (has('big buck bunny') && has('about|here|have')) {
      return say('It’s a short comedy, and it’s here.', 'title',
          'big_buck_bunny');
    }
    if (has('sprite fright') && has('about|here|have')) {
      return say('It isn’t here yet. I can ask for it.', 'title',
          'sprite_fright');
    }
    return null;
  }

  /// The card that [look] asks for, with what is true now.
  _Json look(Map look) {
    final kind = '${look['tool']}';
    final of = look['args'] is Map ? look['args']['of'] : null;
    return {
      'id': 'info-$kind',
      'kind': kind,
      'at': clock.now().millisecondsSinceEpoch ~/ 1000,
      'look': {
        'tool': kind,
        'args': {'of': of},
        'id': 'info-$kind',
      },
      'every': 5,
      ...switch (kind) {
        'download' => _download(),
        'requests' => _requests(),
        'downloads' => _downloads(),
        'waiting' => _requested(),
        'message' => _message(),
        // These don't change while somebody looks.
        'title' => {..._title('$of'), 'look': null},
        'series' => {..._series(), 'look': null},
        'which' => {..._which(), 'look': null},
        'person' => {..._person(), 'look': null},
        'dates' => {..._dates(), 'look': null},
        'copy' => {..._copy(), 'look': null},
        'storage' => {..._storage(), 'every': 30},
        _ => {..._health(), 'every': 30},
      },
    };
  }

  /// What came of a tap on a card, or null when it isn't from here.
  String? tap(Map tap) {
    final does = _does[tap['question']];
    if (does == null) return null;
    final done = does({...tap});
    _does.clear();
    _changes++;
    return done;
  }

  _Json _button(
    String text,
    String tone,
    String what,
    String Function(_Json tap) does, {
    bool yes = true,
    List<String>? reasons,
    List<_Json>? options,
  }) {
    final code = 'card-$what-$_changes';
    _does[code] = does;
    return {
      'text': text,
      'tone': tone,
      'tap': {'question': code, 'yes': yes},
      if (reasons != null) 'reason': reasons,
      if (options != null) 'options': options,
    };
  }

  static _Json _asks(String text, String ask) =>
      {'text': text, 'tone': 'plain', 'ask': ask};

  static _Json _wants(String text, String title) => {
        'text': text,
        'tone': 'main',
        'again': {
          'tool': 'preview_request',
          'args': {'title': title},
          'names': <String, dynamic>{},
        },
      };

  static String _poster(String name) => DemoMode.poster(name);

  static String _left(int percent) {
    final minutes = ((100 - percent) * 0.31).ceil();
    return 'about $minutes ${minutes == 1 ? 'minute' : 'minutes'} left';
  }

  static String _big(String text) => text[0].toUpperCase() + text.substring(1);

  /// Each look finds a little more.
  void _goOn() {
    _charge = (_charge + 3).clamp(0, 100);
    _dream = (_dream + 2).clamp(0, 100);
  }

  static _Json _coming(String title, String poster, int percent) => {
        'title': title,
        'poster': _poster(poster),
        'sub': percent < 100 ? _big(_left(percent)) : 'Since just now',
        'percent': percent < 100 ? percent : null,
        'tone': percent < 100 ? 'go' : 'ok',
        'value': percent < 100 ? '$percent%' : 'Here',
      };

  _Json _download() {
    final now = _charge;
    _goOn();
    return {
      'title': 'Charge',
      'sub': '2022, movie',
      'icon': 'movie',
      'poster': _poster('charge'),
      'state': now < 100
          ? {'tone': 'go', 'text': '$now percent, ${_left(now)}'}
          : {'tone': 'ok', 'text': 'It’s here. Enjoy it!'},
      'percent': now,
      'chips': ['4K', '14.2 GB'],
      if (now < 100)
        'buttons': [
          _asks('Tell me when it’s here', 'Tell me when Charge is here'),
        ]
      else
        // It has arrived, and that stays true.
        'look': null,
    };
  }

  _Json _requests() {
    final rows = [
      _coming('Charge', 'charge', _charge),
      {
        'title': 'Sprite Fright',
        'sub': 'Alex hasn’t decided yet',
        'poster': _poster('sprite_fright'),
        'tone': 'wait',
        'value': 'Waiting',
      },
      _coming('Elephants Dream', 'elephants_dream', _dream),
      {
        'title': 'Harbor Lights',
        'sub': 'Season 2, episode 6: no good copy found yet',
        'icon': 'series',
        'tone': 'warn',
        'value': 'Looking',
      },
      {
        'title': 'Cosmos Laundromat',
        'sub': 'Since yesterday evening',
        'poster': _poster('cosmos_laundromat'),
        'tone': 'ok',
        'value': 'Here',
      },
    ];
    _goOn();
    return {
      'title': 'Your requests',
      'sub': '4 open, 1 here since yesterday',
      'icon': 'list',
      'rows': rows,
    };
  }

  _Json _downloads() {
    final rows = [
      _coming('Charge', 'charge', _charge),
      _coming('Elephants Dream', 'elephants_dream', _dream),
      {
        'title': 'Harbor Lights',
        'sub': _stuck
            ? 'Sonarr can’t read the file of season 3, episode 3'
            : 'Season 3, episode 3, another copy',
        'icon': 'series',
        'tone': _stuck ? 'bad' : 'wait',
        'value': _stuck ? 'Stuck' : 'Next',
        'buttons': [
          if (_stuck) ...[
            _button('Try another copy', 'main', 'copy', (_) {
              _stuck = false;
              return 'Looking for another copy of Harbor Lights.';
            }),
            _button('Remove it', 'bad', 'remove', (_) {
              _stuck = false;
              return 'Removed that copy of Harbor Lights.';
            }),
          ],
        ],
      },
    ];
    _goOn();
    return {
      'title': '3 downloads',
      'sub': '41 MB a second',
      'icon': 'download',
      'state': _stuck
          ? {'tone': 'bad', 'text': 'One needs you'}
          : {'tone': 'go', 'text': 'All on their way'},
      'rows': rows,
    };
  }

  static const _reasons = [
    'You can already stream it',
    'Not enough room right now',
    'Not for our server',
  ];

  _Json _requested() {
    String title(String one) =>
        one == 'sprite_fright' ? 'Sprite Fright' : 'Night Ferry';
    String from(String one) => one == 'sprite_fright' ? 'Robin' : 'Kim';
    String approve(String one, _Json tap) {
      _waiting.remove(one);
      final choice = tap['choice'];
      return 'Approved “${title(one)}” for ${from(one)}'
          '${choice == null ? '' : ' in $choice'}.';
    }

    List<_Json> decide(String one, {List<_Json>? options}) => [
          _button('Approve', 'main', 'yes-$one', (tap) => approve(one, tap),
              options: options),
          _button('Not this one', 'plain', 'no-$one', (tap) {
            _waiting.remove(one);
            return 'Declined “${title(one)}”. ${from(one)} reads: '
                '“${tap['reason']}”';
          }, yes: false, reasons: _reasons),
        ];

    if (_waiting.isEmpty) {
      return {
        'title': 'Nobody waits for you',
        'sub': 'All decided',
        'icon': 'list',
        'state': {'tone': 'ok', 'text': 'Nothing to do'},
      };
    }
    if (_waiting.length == 1) {
      final one = _waiting.single;
      final movie = one == 'sprite_fright';
      return {
        'title': title(one),
        'sub': movie ? '2021, movie, 10 minutes' : '2024, series, 1 season',
        'icon': movie ? 'movie' : 'series',
        'poster': movie ? _poster(one) : null,
        'state': {'tone': 'warn', 'text': '${from(one)} asked 10 minutes ago'},
        'words': movie
            ? '“For Saturday evening with the kids”'
            : '“Everybody at work talks about it”',
        'facts': [
          {'name': 'Size', 'value': 'About 9 GB in 4K, 3 GB in 1080p'},
          {'name': 'Room left', 'value': '1.9 TB, plenty'},
          {'name': '${from(one)}’s other open requests', 'value': 'None'},
        ],
        'buttons': decide(one, options: [
          {'text': '1080p'},
          {'text': '4K', 'on': true},
        ]),
      };
    }
    return {
      'title': '2 requests wait for you',
      'sub': 'From Robin and Kim',
      'icon': 'list',
      'rows': [
        for (final one in _waiting)
          {
            'title': title(one),
            'sub': one == 'sprite_fright'
                ? 'Robin, about 9 GB in 4K'
                : 'Kim, season 1, about 9 GB in 1080p',
            'icon': 'series',
            'poster': one == 'sprite_fright' ? _poster(one) : null,
            'buttons': decide(one),
          },
      ],
      'buttons': [
        _button('Approve both', 'main', 'both', (_) {
          _waiting.clear();
          return 'Approved “Sprite Fright” for Robin and “Night Ferry” for '
              'Kim.';
        }),
      ],
    };
  }

  _Json _message() => {
        'title': _tells
            ? 'I’ll tell you when it’s here'
            : 'No message about this one',
        'sub': 'Charge, 2022',
        'icon': 'message',
        'state': _tells
            ? {'tone': 'ok', 'text': 'A message to your phone'}
            : {'tone': 'wait', 'text': 'You can still ask me'},
        'buttons': [
          _tells
              ? _button('Don’t tell me', 'plain', 'quiet', (_) {
                  _tells = false;
                  return 'You won’t get a message about “Charge”.';
                })
              : _button('Tell me', 'main', 'tell', (_) {
                  _tells = true;
                  return 'You’ll get a message when “Charge” is here.';
                }),
        ],
      };

  static _Json _title(String of) => switch (of) {
        'sprite_fright' => {
            'title': 'Sprite Fright',
            'sub': '2021, movie, 10 minutes',
            'icon': 'movie',
            'poster': _poster(of),
            'state': {'tone': 'wait', 'text': 'Not here yet'},
            'words': 'Somebody has to approve requests here. That’s Alex.',
            'buttons': [
              _wants('Ask for it', 'Sprite Fright'),
              _asks('What can we watch?', 'What can we watch tonight?'),
            ],
          },
        'big_buck_bunny' => {
            'title': 'Big Buck Bunny',
            'sub': '2008, movie, 10 minutes',
            'icon': 'movie',
            'poster': _poster(of),
            'state': {'tone': 'ok', 'text': 'Here, ready to watch'},
            'words': 'A big rabbit gets even with three bullies.',
            'chips': ['1080p', 'English', '0.9 GB'],
          },
        _ => {
            'title': 'Sintel',
            'sub': '2010, movie, 15 minutes',
            'icon': 'movie',
            'poster': _poster('sintel'),
            'state': {'tone': 'ok', 'text': 'Here, ready to watch'},
            'words': 'A young woman searches the world for the baby dragon she '
                'once saved.',
            'chips': ['4K', 'English', '6.4 GB'],
            'buttons': [
              _asks('Who’s in it?', 'Who is in Sintel?'),
              _asks('Why did it change?', 'Why did Sintel change?'),
            ],
          },
      };

  static _Json _series() => {
        'title': 'Harbor Lights',
        'sub': '2023, series, 3 seasons',
        'icon': 'series',
        'state': {'tone': 'go', 'text': 'Two episodes on their way'},
        'words': 'Next episode: Sunday',
        'parts': [
          {
            'name': 'Season 1',
            'text': 'all 8',
            'share': [
              ['ok', 8],
            ],
          },
          {
            'name': 'Season 2',
            'text': '7 of 8',
            'share': [
              ['ok', 5],
              ['warn', 1],
              ['ok', 2],
            ],
          },
          {
            'name': 'Season 3',
            'text': '2 so far',
            'share': [
              ['ok', 2],
              ['go', 2],
              ['wait', 4],
            ],
          },
        ],
        'buttons': [
          _wants('Get the missing one', 'Harbor Lights, season 2, episode 6'),
          _asks('What’s coming?', 'What’s coming this week?'),
        ],
      };

  static _Json _which() => {
        'title': 'Which one do you mean?',
        'sub': 'Two titles fit',
        'icon': 'list',
        'rows': [
          {
            'title': 'Big Buck Bunny',
            'sub': '2008, movie',
            'poster': _poster('big_buck_bunny'),
            'tone': 'ok',
            'value': 'Here',
            'ask': 'What’s Big Buck Bunny about?',
          },
          {
            'title': 'Bunny Tales',
            'sub': '2019, series',
            'icon': 'series',
            'tone': 'wait',
            'value': 'Not here',
          },
        ],
      };

  static _Json _person() => {
        'title': 'Mara Holt',
        'sub': 'Actor, 3 movies known',
        'icon': 'person',
        'state': {'tone': 'ok', 'text': '2 of 3 are here'},
        'rows': [
          {
            'title': 'Sintel',
            'sub': '2010',
            'poster': _poster('sintel'),
            'tone': 'ok',
            'value': 'Here',
            'ask': 'What’s Sintel about?',
          },
          {
            'title': 'Cosmos Laundromat',
            'sub': '2015',
            'poster': _poster('cosmos_laundromat'),
            'tone': 'ok',
            'value': 'Here',
          },
          {
            'title': 'Sprite Fright',
            'sub': '2021',
            'poster': _poster('sprite_fright'),
            'tone': 'wait',
            'value': 'Not here',
            'ask': 'Is Sprite Fright here?',
          },
        ],
        'buttons': [_wants('Ask for the missing one', 'Sprite Fright')],
      };

  static _Json _dates() => {
        'title': 'Coming up',
        'sub': 'The next seven days',
        'icon': 'dates',
        'rows': [
          {
            'title': 'Harbor Lights',
            'sub': 'Season 3, episode 5',
            'icon': 'series',
            'value': 'Sunday',
            'ask': 'Do we have all of Harbor Lights?',
          },
          {
            'title': 'Night Ferry',
            'sub': 'Season 1, episode 2',
            'icon': 'series',
            'value': 'Tuesday',
          },
          {
            'title': 'Bunny Tales',
            'sub': 'Season 2 begins',
            'icon': 'series',
            'value': 'Friday',
            'ask': 'Which one had the bunny?',
          },
        ],
      };

  static _Json _copy() => {
        'title': 'Sintel has a better copy now',
        'sub': '2010, movie',
        'icon': 'movie',
        'poster': _poster('sintel'),
        'state': {'tone': 'ok', 'text': 'Replaced last night'},
        'rows': [
          {'title': 'Before', 'sub': '1.1 GB, stereo', 'value': '1080p'},
          {
            'title': 'Now',
            'sub': '6.4 GB, surround',
            'tone': 'ok',
            'value': '4K',
          },
        ],
      };

  static _Json _storage() => {
        'title': 'Storage',
        'sub': '2 places',
        'icon': 'storage',
        'state': {'tone': 'ok', 'text': 'Enough room'},
        'words': 'Movies take the most, 5.2 TB.',
        'parts': [
          {
            'name': 'Cloud',
            'text': '3.1 of 5 TB',
            'share': [
              ['ok', 3.1],
              ['wait', 1.9],
            ],
          },
          {
            'name': 'Edge',
            'text': '6.9 of 8 TB',
            'share': [
              ['warn', 6.9],
              ['wait', 1.1],
            ],
          },
        ],
      };

  static _Json _health() => {
        'title': 'Your server',
        'sub': '26 parts, all asked just now',
        'icon': 'health',
        'state': {'tone': 'warn', 'text': 'One doesn’t answer'},
        'rows': [
          {
            'title': 'Everything else',
            'sub': '25 parts',
            'tone': 'ok',
            'value': 'Fine',
          },
          {
            'title': 'Bazarr',
            'sub': 'Quiet for 4 minutes',
            'tone': 'warn',
            'value': 'No answer',
          },
        ],
        'buttons': [
          _asks('What does that mean?', 'What does that mean for us?'),
        ],
      };
}
