import 'dart:convert';

import 'package:appdrop/home.dart';
import 'package:appdrop/main.dart';
import 'package:appdrop/phone.dart';
import 'package:appdrop/review.dart';
import 'package:appdrop/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> release({
  String status = 'pending',
  bool installed = false,
  bool auto = false,
  List<String> newPermissions = const [],
  String? errorCode,
  int id = 7,
  String version = '1.2',
  bool canShare = false,
  DateTime? at,
}) => {
  'id': id,
  'agent': {'id': 3, 'name': 'VPS'},
  'package_name': 'com.example.demo',
  'label': 'Demo',
  'version_name': version,
  'version_code': 2,
  'permissions': newPermissions,
  'new_permissions': newPermissions,
  'cert_sha256': 'ab' * 32,
  'size': 1048576,
  'note': 'Fix login',
  'status': status,
  'error_code': errorCode,
  'error': null,
  'installed_version': installed ? '1.1' : null,
  'is_installed': installed,
  'can_open': installed,
  'auto': auto,
  'progress': null,
  'can_share': canShare,
  'created_at': (at ?? DateTime.now()).toUtc().toIso8601String(),
  'updated_at': (at ?? DateTime.now()).toUtc().toIso8601String(),
};

void main() {
  final calls = <MethodCall>[];
  var releases = <Map<String, dynamic>>[];
  var history = <Map<String, dynamic>>[];
  var paired = true;
  String? offer;
  String? nativeLink;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    calls.clear();
    paired = true;
    offer = nativeLink = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('appdrop'),
      (call) async {
        calls.add(call);
        return switch (call.method) {
          'state' => {
            'paired': paired,
            'server': 'https://d.test',
            'push': true,
            'canInstall': true,
            'canNotify': paired,
          },
          'sync' => jsonEncode({
            'releases': releases,
            'agents': [
              {'id': 3, 'name': 'VPS'},
            ],
          }),
          'history' => jsonEncode({'releases': history}),
          'connectCode' => 'K7PM-42MX',
          'checkOffer' => (nativeLink = offer) != null,
          'takePairLink' => () {
            final link = nativeLink;
            nativeLink = null;
            return link;
          }(),
          'declineOffer' => offer = null,
          'pair' => () {
            paired = true;
            offer = null;
          }(),
          _ => null,
        };
      },
    );
  });

  Future<void> show(WidgetTester tester, Map<String, dynamic> r) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    releases = [r];
    final phone = Phone();
    await tester.runAsync(phone.refresh);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: phone,
          builder: (_, _) => HomePage(phone: phone),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('pairing links', () {
    expect(parsePairLink(Uri.parse('appdrop://pair?server=https%3A%2F%2Fd.test&code=abc')), (
      server: 'https://d.test',
      code: 'abc',
    ));
    expect(parsePairLink(Uri.parse('https://d.test/pair#abc')), (server: 'https://d.test', code: 'abc'));
    expect(parsePairLink(Uri.parse('https://d.test/other#abc')), null);
    expect(parsePairLink(Uri.parse('https://d.test/pair')), null);
    expect(parsePairLink(Uri.parse('appdrop://pair?server=https%3A%2F%2Fgood.test%40evil.test&code=a')), null);
  });

  testWidgets('first setup shows a code, then asks before connecting', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    paired = false;
    releases = [];
    final phone = Phone();
    await tester.runAsync(phone.refresh);
    await tester.pumpWidget(AppDrop(phone: phone));
    await tester.pump();
    await tester.pump();
    expect(find.text('K7PM-42MX'), findsOneWidget);
    expect(find.text('Turn on notifications'), findsOneWidget);

    await tester.tap(find.text('Open in Claude'));
    await tester.pump();
    final link = Uri.parse(calls.firstWhere((c) => c.method == 'browse').arguments['url'] as String);
    expect('${link.origin}${link.path}', 'https://claude.ai/code/new');
    expect(link.query, isNot(contains('+')));
    expect(link.queryParameters['q'], contains('My phone code is K7PM-42MX.'));

    offer = 'appdrop://pair?server=https%3A%2F%2Fd.test&code=abc';
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Connect to this server?'), findsOneWidget);
    expect(find.text('d.test'), findsOneWidget);
    expect(calls.map((c) => c.method), isNot(contains('pair')));

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(calls.firstWhere((c) => c.method == 'pair').arguments, {'server': 'https://d.test', 'code': 'abc'});
    expect(find.text('No builds yet'), findsOneWidget);

    // The test app shows up even when no push arrives.
    releases = [release()];
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for you'), findsOneWidget);
  });

  test('permission names', () {
    expect(permissionName('android.permission.READ_CONTACTS'), 'Read contacts');
    expect(permissionName('com.example.CUSTOM'), 'com.example.CUSTOM');
  });

  testWidgets('approving sends the exact release and the auto choice', (tester) async {
    await show(tester, release(newPermissions: ['android.permission.CAMERA']));
    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();
    expect(find.text('Install Demo?'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    final args = calls.firstWhere((c) => c.method == 'install').arguments as Map;
    expect(args['auto'], false);
    expect((jsonDecode(args['release'] as String) as Map)['id'], 7);
  });

  testWidgets('declining installs nothing', (tester) async {
    await show(tester, release(installed: true));
    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();
    expect(find.text('Update Demo?'), findsOneWidget);
    expect(find.text('No new permissions'), findsOneWidget);
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), contains('reject'));
    expect(calls.map((c) => c.method), isNot(contains('install')));
  });

  testWidgets('a signature mismatch offers to uninstall', (tester) async {
    await show(tester, release(status: 'failed', installed: true, errorCode: 'signature_mismatch'));
    expect(find.text('Uninstall old version'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('history shows what happened to each build', (tester) async {
    final old = DateTime(2024, 3, 5, 14, 2);
    history = [
      release(id: 5, version: '1.4'),
      release(id: 4, version: '1.3', status: 'rejected'),
      release(id: 3, status: 'installed', installed: true),
      release(id: 2, version: '1.1', status: 'superseded', at: old),
      release(id: 1, version: '1.0', status: 'installed', at: old),
    ];
    await show(tester, release(status: 'installed', installed: true));
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Waiting for you'), findsOneWidget);
    expect(find.textContaining('Declined, '), findsOneWidget);
    expect(find.textContaining('Updated from 1.0, '), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Demo 1.0'), 200);
    expect(find.text('Replaced by a newer build, 2:02 PM'), findsOneWidget);
    expect(find.text('Installed, 2:02 PM'), findsOneWidget);
  });

  testWidgets('share sends the release, and is hidden without a file', (tester) async {
    await show(tester, release(status: 'installed', installed: true));
    expect(find.byTooltip('Share APK'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await show(tester, release(status: 'installed', installed: true, canShare: true));
    await tester.tap(find.byTooltip('Share APK'));
    await tester.pumpAndSettle();
    final args = calls.firstWhere((c) => c.method == 'share').arguments as Map;
    expect((jsonDecode(args['release'] as String) as Map)['id'], 7);
  });
}
