// The long lists (history, search) get one page after the other.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/core.dart';

void main() {
  testWidgets('one page after the other, an error, and starting over',
      (tester) async {
    final pages = LunaPagingController<String>(firstPageKey: 1);
    final scroll = ScrollController();
    addTearDown(pages.dispose);
    addTearDown(scroll.dispose);
    final asked = <int>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LunaPagedListView<String>(
          refreshKey: GlobalKey(),
          pagingController: pages,
          scrollController: scroll,
          listener: asked.add,
          noItemsFoundMessage: 'Nothing',
          itemBuilder: (_, item, __) => SizedBox(height: 50, child: Text(item)),
        ),
      ),
    ));
    await tester.pump();
    expect(asked, [1]);

    pages.appendPage([for (var i = 0; i < 40; i++) 'First $i'], 2);
    await tester.pump();
    expect(find.text('First 0'), findsOneWidget);
    expect(asked, [1], reason: 'the end is far away');

    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(asked, [1, 2]);

    pages.error = 'away';
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    expect(find.text('First 39'), findsOneWidget, reason: 'nothing is lost');

    pages.refresh();
    await tester.pump();
    await tester.pump();
    expect(asked, [1, 2, 1]);

    pages.appendLastPage(['Only one']);
    await tester.pumpAndSettle();
    expect(find.text('Only one'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(asked, [1, 2, 1]);
  });
}
