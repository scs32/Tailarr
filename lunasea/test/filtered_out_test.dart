// "No Series Found" in a library with thirteen shows: the filter "Missing" was on, and
// nothing was missing. The page says which filter hides them, and one tap shows all.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/radarr.dart';
import 'package:lunasea/modules/sonarr.dart';
import 'package:lunasea/modules/sonarr/routes/catalogue/route.dart';
import 'package:lunasea/modules/radarr/routes/catalogue/route.dart';

import 'support/stand_in_server.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late StandInServer server;

  setUp(() async {
    server = StandInServer(
      (call) => switch (call.path) {
        '/api/v3/series' => Answer.json([
          for (final id in [1, 2])
            {
              'id': id,
              'title': 'Show $id',
              'monitored': true,
              'ended': id == 1,
              'qualityProfileId': 1,
              'statistics': {'episodeCount': 9, 'episodeFileCount': 9},
            },
        ]),
        '/api/v3/movie' => Answer.json([
          {
            'id': 1,
            'title': 'Film 1',
            'monitored': true,
            'hasFile': true,
            'qualityProfileId': 1,
          },
        ]),
        '/api/v3/wanted/missing' || '/api/v3/queue' => Answer.json({
          'page': 1,
          'pageSize': 10,
          'totalRecords': 0,
          'records': [],
        }),
        _ => Answer.json([]),
      },
    );
    HttpOverrides.global = server;
    await openProfiles({
      'Home': serverProfile()
        ..sonarrEnabled = true
        ..sonarrHost = 'https://sonarr.example.ts.net'
        ..sonarrKey = 'made-up'
        ..radarrEnabled = true
        ..radarrHost = 'https://radarr.example.ts.net'
        ..radarrKey = 'made-up',
    });
  });

  tearDown(() async {
    HttpOverrides.global = null;
    binding.resetInternalState();
    await Hive.close();
  });

  Future<void> open<T extends ChangeNotifier>(
    WidgetTester tester,
    T state,
    Widget page,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<T>.value(
        value: state,
        child: MaterialApp(home: page),
      ),
    );
    await settle(tester);
  }

  Color? icon(WidgetTester tester, IconData it) =>
      tester.widget<Icon>(find.byIcon(it)).color;

  testWidgets('shows: the filter is named, and one tap shows all', (tester) async {
    final state = SonarrState();
    await open(tester, state, const SonarrCatalogueRoute());
    expect(find.textContaining('Show 1', findRichText: true), findsOneWidget);
    expect(icon(tester, Icons.filter_list_rounded), isNull);

    state.seriesFilterType = SonarrSeriesFilter.MISSING;
    await settle(tester);
    expect(find.textContaining('Nothing matches the filter'), findsOneWidget);
    expect(find.text('sonarr.NoSeriesFound'), findsNothing);
    expect(icon(tester, Icons.filter_list_rounded), LunaColours.accent);

    await tester.tap(find.text('Show All'));
    await settle(tester);
    expect(state.seriesFilterType, SonarrSeriesFilter.ALL);
    expect(find.textContaining('Show 2', findRichText: true), findsOneWidget);

    // Words that no title has are another matter.
    state.seriesSearchQuery = 'zebra';
    await settle(tester);
    expect(find.textContaining('Nothing matches the filter'), findsNothing);
    expect(find.text('sonarr.NoSeriesFound'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('films: the same', (tester) async {
    final state = RadarrState();
    await open(tester, state, const RadarrCatalogueRoute());
    expect(find.textContaining('Film 1', findRichText: true), findsOneWidget);
    state.moviesFilterType = RadarrMoviesFilter.MISSING;
    await settle(tester);
    expect(find.textContaining('Nothing matches the filter'), findsOneWidget);
    expect(icon(tester, LunaIcons.FILTER), LunaColours.accent);
    await tester.tap(find.text('Show All'));
    await settle(tester);
    expect(find.textContaining('Film 1', findRichText: true), findsOneWidget);
    state.dispose(); // or it asks for the queue again and again
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
