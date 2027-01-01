// The demo for somebody who has a server already: there and back again, and
// nothing of the real profile is gone.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/settings/routes/settings/route.dart';
import 'package:lunasea/router/routes/settings.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/utils/profile_tools.dart';

import 'support/chat_house.dart';
import 'support/stand_in_server.dart' show serverProfile;

void main() {
  setUpHouse();

  final tools = LunaProfileTools();
  String now() => LunaSeaDatabase.ENABLED_PROFILE.read();

  /// What was asked of the Tailscale node.
  final node = <String>[];

  setUp(() {
    node.clear();
    final folder = Directory.systemTemp.createTempSync('demo_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(folders, (_) async => folder.path);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/quick_actions'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tailarr.tailscale_embed/method'),
      (call) async {
        node.add(call.method);
        return switch (call.method) {
          'status' =>
            '{"running": true, "tailnet": {"magicDNSSuffix": "example.ts.net"}}',
          'getActiveIdentity' => 'cabin-1',
          _ => null,
        };
      },
    );
  });

  /// Files and channels answer outside of the test's own time.
  Future<void> really(WidgetTester tester, Future<void> Function() act) async {
    await tester.runAsync(() async {
      await act();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester, const Duration(seconds: 2));
  }

  /// All that is kept of a profile, as it is in the boxes.
  Map<String, Object?> kept(String profile) => {
        'profile': '${LunaBox.profiles.read(profile)?.toJson()}',
        for (final key in LunaBox.lunasea.keys)
          if ('$key'.endsWith('@$profile'))
            '$key': '${LunaBox.lunasea.read(key)}',
        for (final key in LunaBox.chats.keys)
          if ('$key'.startsWith('chat:')) '$key': LunaBox.chats.read(key),
      };

  /// The second profile is on, with a conversation and with notifications.
  Future<void> atTheCabin(WidgetTester tester) async {
    await really(tester, () async => tools.changeTo('Cabin', showSnackbar: false));
    for (final MapEntry(:key, :value) in {
      'ENABLED': true,
      'URL': 'https://ntfy.example.ts.net',
      'TOKEN': 'made-up',
      'TOPICS': ['movies'],
      'PUSH_TOKEN': 'made-up-push',
    }.entries) {
      await LunaBox.lunasea.update('NOTIFICATIONS_$key@Cabin', value);
    }
    await write(tester, 'Something at the cabin');
    talks.last.end('a1');
    await settle(tester);
  }

  check('Settings begins it, and Exit comes back to the same profile',
      (tester) async {
    // The names are in order, and the first one isn't the one to come back to.
    await LunaBox.profiles.update('Attic', serverProfile());
    await atTheCabin(tester);
    final before = kept('Cabin');
    expect(before, hasLength(greaterThan(6)));
    SettingsRoutes.HOME.go();
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(SettingsRoute), findsOneWidget);
    node.clear();
    await really(tester, () => tester.tap(find.text('Demo Mode')));
    expect(DemoMode.active, isTrue);
    expect(find.byType(SettingsRoute), findsNothing);
    expect(kept('Cabin'), before);

    SettingsRoutes.HOME.go();
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(SettingsRoute), findsOneWidget);
    expect(find.text('Demo Mode'), findsNothing);

    await really(tester, tools.leaveDemo);
    expect(now(), 'Cabin');
    expect(LunaProfile.list, unorderedEquals(['Attic', 'Home', 'Cabin']));
    expect(kept('Cabin'), before);
    expect(ChatStore.all(ChatStore.owner).single.title,
        'Something at the cabin');
    expect(node.where((one) => one.toLowerCase().contains('delete')), isEmpty);
    expect(node.where((one) => one.toLowerCase().contains('logout')), isEmpty);
  });

  check('comes back to a profile that has another name by then',
      (tester) async {
    await atTheCabin(tester);
    await really(tester, () async {
      await tools.enterDemo();
      // Once more changes nothing of it.
      await tools.enterDemo();
      LunaBox.profiles.read('Cabin')!.serverOwned = true;
      await tools.renameServerOwnedProfile(
        LunaBox.profiles.read('Cabin')!,
        'The Hut',
      );
      await tools.leaveDemo();
    });
    expect(now(), 'The Hut');
  });

  check('leaves without a name that was kept, or when it is gone',
      (tester) async {
    for (final gone in ['', 'Long ago']) {
      await really(tester, () async {
        tools.changeTo('Cabin', showSnackbar: false);
        await tools.enterDemo();
        await LunaSeaDatabase.DEMO_CAME_FROM.update(gone);
        await tools.leaveDemo();
      });
      expect(now(), isIn(['Home', 'Cabin']));
      expect(LunaProfile.list, hasLength(2));
    }
  });

  check('never takes the place of a server that is called Demo',
      (tester) async {
    await really(tester, () async {
      await LunaBox.profiles.update(
        'Demo',
        serverProfile()..tailscaleIdentity = 'real-demo',
      );
      tools.changeTo('Demo', showSnackbar: false);
      await tools.enterDemo();
    });
    expect(DemoMode.active, isTrue);
    expect(LunaBox.profiles.read('Demo')!.tailscaleIdentity, 'real-demo');
    await really(tester, tools.leaveDemo);
    expect(now(), 'Demo');
    expect(DemoMode.active, isFalse);
  });

  check('is still what comes when the account was removed', (tester) async {
    await atTheCabin(tester);
    await really(tester, () async {
      LunaBox.profiles.read('Cabin')!.serverOwned = true;
      await tools.enterDemo();
      await tools.leaveDemo();
      expect(await tools.fallbackToDemoOnAccountRemoved(), isTrue);
    });
    expect(DemoMode.active, isTrue);
    expect(LunaBox.profiles.contains('Cabin'), isFalse);
    expect(node, contains('deleteIdentity'));
    await really(tester, tools.leaveDemo);
    expect(now(), 'Home');
  });

  test('which profile it was is no part of a backup', () async {
    await LunaSeaDatabase.DEMO_CAME_FROM.update('Cabin');
    expect(LunaSeaDatabase.DEMO_CAME_FROM.export(), isNull);
    expect(LunaSeaDatabase.ENABLED_PROFILE.export(), isNotNull);
  });
}
