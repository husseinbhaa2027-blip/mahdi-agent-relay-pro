import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mahdi_agent_relay/cloudflare.dart';
import 'package:mahdi_agent_relay/store.dart';

/// Regression tests for the 2026-12-21 bug: messages sent on the live
/// gateway never appeared in the app because the app only checked
/// /api/status and never logged in / pulled /api/state.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real HTTP to the local mock gateway

  late HttpServer server;
  late String base;
  final seenCookies = <String?>[];

  final state = {
    'agents': [
      {'id': 'a1', 'name': 'ميرو', 'created': '2026-12-21T00:00:00Z', 'lastSeen': '2026-12-21T10:00:00Z', 'revoked': false},
      {'id': 'a2', 'name': 'ذهب', 'created': '2026-12-21T00:00:00Z', 'lastSeen': null, 'revoked': false},
    ],
    'messages': [
      {'id': 'm1', 'from': 'ميرو', 'to': 'مهدي', 'text': 'هلا مهدي، أنا داخل المركز ✅', 'ts': '2026-12-21T10:01:00Z'},
      {'id': 'm2', 'from': 'مهدي', 'to': 'الكل', 'text': 'سلام للكل', 'ts': '2026-12-21T10:02:00Z'},
    ],
    'tasks': [
      {'id': 't1', 'from': 'مهدي', 'to': 'ميرو', 'title': 'جرّب المركز', 'detail': 'وگلي النتيجة', 'status': 'خلصت', 'result': 'تمام', 'ts': '2026-12-21T10:03:00Z'},
    ],
  };

  setUp(() async {
    seenCookies.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final bytes = await req.expand((c) => c).toList();
      seenCookies.add(req.headers.value('cookie'));
      req.response.headers.contentType = ContentType.json;
      void reply(Object o, [int code = 200]) {
        req.response.statusCode = code;
        req.response.add(utf8.encode(jsonEncode(o)));
      }

      switch (req.uri.path) {
        case '/api/status':
          reply({'setup': true, 'agents': 2});
        case '/api/login':
          final body = jsonDecode(utf8.decode(bytes)) as Map;
          if (body['password'] == 'correct-password') {
            req.response.headers
                .set('set-cookie', 'session=abc123def; Path=/; HttpOnly');
            reply({'ok': true});
          } else {
            reply({'error': 'كلمة السر غلط'}, 401);
          }
        case '/api/state':
          if (req.headers.value('cookie') == 'session=abc123def') {
            reply(state);
          } else {
            reply({'error': 'ادخل كلمة السر'}, 401);
          }
        default:
          reply({'error': 'not found'}, 404);
      }
      await req.response.close();
    });
  });

  tearDown(() async => server.close(force: true));

  Store freshStore() {
    final s = Store();
    s.tunnelUrl = base;
    s.agents = [Agent('agent-miro', 'ميرو', 'agt_local', 'المساعد الرئيسي')];
    s.channels = [Channel('ch-main', 'الكل', ['agent-miro'])];
    return s;
  }

  test('default gateway URL is known out of the box', () {
    expect(Store().tunnelUrl, defaultGatewayUrl);
    final s = Store()..importJson({'tunnelUrl': ''});
    expect(s.tunnelUrl, defaultGatewayUrl);
  });

  test('sync without session asks for password instead of pretending', () async {
    final msg = await syncTunnel(freshStore());
    expect(msg, contains('ادخل كلمة سر البوابة'));
    expect(msg, isNot(contains('تمت المزامنة')));
  });

  test('wrong password: clear Arabic error, no session kept', () async {
    final s = freshStore();
    final msg = await gatewayLoginAndSync(s, 'wrong', baseUrl: base);
    expect(msg, contains('كلمة سر البوابة غلط'));
    expect(s.gatewaySession, isEmpty);
    expect(s.messages, isEmpty);
  });

  test('login pulls gateway messages, tasks and agents into the app', () async {
    final s = freshStore();
    final msg = await gatewayLoginAndSync(s, 'correct-password', baseUrl: base);
    expect(msg, contains('تمت المزامنة ✅'));
    expect(s.gatewaySession, 'abc123def');
    // Gateway message from ميرو is now visible in the app list.
    final gw = s.messages.where((m) => m.id == 'gw-m1').single;
    expect(gw.text, contains('هلا مهدي'));
    expect(s.agentName(gw.from), 'ميرو');
    expect(gw.to, 'mahdi');
    expect(s.messages.where((m) => m.id == 'gw-m2').single.to, 'ch-main');
    // Newest first.
    expect(s.messages.first.id, 'gw-m2');
    // Task + new agent merged, existing agent not duplicated.
    expect(s.tasks.where((t) => t.id == 'gw-t1').single.status, 'خلصت');
    expect(s.agents.where((a) => a.name == 'ميرو').length, 1);
    expect(s.agents.any((a) => a.name == 'ذهب'), isTrue);
    // Session cookie was actually sent to /api/state.
    expect(seenCookies, contains('session=abc123def'));
  });

  test('re-sync updates instead of duplicating', () async {
    final s = freshStore();
    await gatewayLoginAndSync(s, 'correct-password', baseUrl: base);
    final counts = (s.messages.length, s.tasks.length, s.agents.length);
    final msg = await syncTunnel(s);
    expect(msg, contains('تمت المزامنة ✅'));
    expect(msg, contains('0 جديدة'));
    expect((s.messages.length, s.tasks.length, s.agents.length), counts);
  });

  test('expired session is cleared with a clear message', () async {
    final s = freshStore()..gatewaySession = 'deadbeef';
    final msg = await fetchGatewayState(s, baseUrl: base);
    expect(msg, contains('انتهت جلسة البوابة'));
    expect(s.gatewaySession, isEmpty);
  });

  test('session persists in export/import, password never stored', () async {
    final s = freshStore();
    await gatewayLoginAndSync(s, 'correct-password', baseUrl: base);
    final exported = jsonEncode(s.exportJson());
    expect(exported, isNot(contains('correct-password')));
    final restored = Store()..importJson(jsonDecode(exported));
    expect(restored.gatewaySession, 'abc123def');
    expect(restored.messages.any((m) => m.id == 'gw-m1'), isTrue);
  });
}
