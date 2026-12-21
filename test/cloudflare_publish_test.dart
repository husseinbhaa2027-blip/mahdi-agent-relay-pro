import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mahdi_agent_relay/cloudflare.dart';
import 'package:mahdi_agent_relay/store.dart';

/// Regression tests for the 2026-12-21 publish failure:
/// `Invalid argument (string): Contains invalid characters` — the Arabic
/// worker script was written with latin1 encoding and threw before sending.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real HTTP to the local mock server

  late HttpServer server;
  late String apiBase;
  final captured = <Map<String, dynamic>>[];
  var putCount = 0;
  var failFirstPut = false;
  var verifyOk = true;
  var accountsOk = true;

  setUp(() async {
    captured.clear();
    putCount = 0;
    failFirstPut = false;
    verifyOk = true;
    accountsOk = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    apiBase = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final bytes = await req.expand((c) => c).toList();
      captured.add({
        'method': req.method,
        'path': req.uri.path,
        'auth': req.headers.value('authorization'),
        'contentType': req.headers.contentType?.toString(),
        'contentLength': req.contentLength,
        'bytes': bytes,
      });
      Map<String, dynamic> reply;
      final path = req.uri.path;
      if (path == '/user/tokens/verify') {
        reply = verifyOk
            ? {'success': true, 'result': {'status': 'active'}}
            : {
                'success': false,
                'errors': [
                  {'message': 'Invalid API Token'}
                ]
              };
      } else if (path == '/accounts') {
        reply = accountsOk
            ? {
                'success': true,
                'result': [
                  {'id': 'acct123'}
                ]
              }
            : {'success': true, 'result': []};
      } else if (req.method == 'PUT' &&
          path == '/accounts/acct123/workers/scripts/mahdi-agent-relay') {
        putCount++;
        reply = (failFirstPut && putCount == 1)
            ? {
                'success': false,
                'errors': [
                  {'message': 'migration already applied'}
                ]
              }
            : {'success': true, 'result': {'id': 'mahdi-agent-relay'}};
      } else if (path.endsWith('/subdomain') && req.method == 'POST') {
        reply = {'success': true, 'result': {'enabled': true}};
      } else if (path == '/accounts/acct123/workers/subdomain') {
        reply = {
          'success': true,
          'result': {'subdomain': 'nonexistent-test-xyz'}
        };
      } else {
        reply = {'success': false, 'errors': [{'message': 'not found $path'}]};
      }
      req.response.headers.contentType = ContentType.json;
      req.response.add(utf8.encode(jsonEncode(reply)));
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Store storeWithToken() {
    final s = Store();
    s.connectors['Cloudflare'] = 'test-token';
    return s;
  }

  test('upload body carries the Arabic worker script verbatim', () {
    final body = buildWorkerUploadBody(boundary: '----mahdi1', migration: true);
    expect(body, contains(gatewayWorkerScript));
    expect(body, contains('وكلاء مهدي 🌐'));
    expect(body, contains('"new_sqlite_classes":["RelayDO"]'));
    expect(body, startsWith('------mahdi1\r\n'));
    expect(body, endsWith('------mahdi1--\r\n'));
    // UTF-8 round-trip must be lossless (the old latin1 path threw here).
    expect(utf8.decode(utf8.encode(body)), body);

    final noMigration =
        buildWorkerUploadBody(boundary: '----mahdi1', migration: false);
    expect(noMigration, isNot(contains('migrations')));
    expect(noMigration, contains(gatewayWorkerScript));
  });

  test('cloudflareRequest sends Arabic JSON as UTF-8 bytes', () async {
    final r = await cloudflareRequest(
        'POST', '$apiBase/accounts', 'test-token', {'name': 'وكلاء مهدي 🌐'});
    expect(r['success'], isTrue);
    final sent = captured.last;
    expect(utf8.decode(sent['bytes'] as List<int>),
        jsonEncode({'name': 'وكلاء مهدي 🌐'}));
    expect(sent['contentLength'], (sent['bytes'] as List<int>).length);
    expect(sent['auth'], 'Bearer test-token');
  });

  test('publish flow: verify, account, upload, subdomain, link', () async {
    final store = storeWithToken();
    final progress = <String>[];
    final msg = await publishCloudflare(store,
        apiBase: apiBase, onProgress: progress.add);

    expect(msg, contains('اننشرت البوابة ✅'));
    expect(msg,
        contains('https://mahdi-agent-relay.nonexistent-test-xyz.workers.dev/mcp'));
    // No giant error dump ever again.
    expect(msg, isNot(contains('Content-Disposition')));
    expect(msg.length, lessThan(600));
    expect(store.tunnelUrl,
        'https://mahdi-agent-relay.nonexistent-test-xyz.workers.dev');
    expect(progress, isNotEmpty);

    final put = captured.firstWhere((c) => c['method'] == 'PUT');
    expect(put['auth'], 'Bearer test-token');
    expect(put['contentType'], contains('multipart/form-data; boundary=----mahdi'));
    final sentBody = utf8.decode(put['bytes'] as List<int>);
    expect(sentBody, contains(gatewayWorkerScript));
    expect(sentBody, contains('وكلاء مهدي 🌐'));
    expect(sentBody, contains('name="metadata"'));
    expect(sentBody, contains('name="worker.js"'));
    expect(put['contentLength'], (put['bytes'] as List<int>).length);
    expect(putCount, 1);
  });

  test('publish retries without migration when gateway already exists',
      () async {
    failFirstPut = true;
    final store = storeWithToken();
    final msg = await publishCloudflare(store, apiBase: apiBase);
    expect(msg, contains('اننشرت البوابة ✅'));
    expect(putCount, 2);
    final puts = captured.where((c) => c['method'] == 'PUT').toList();
    expect(utf8.decode(puts[0]['bytes'] as List<int>), contains('migrations'));
    expect(utf8.decode(puts[1]['bytes'] as List<int>),
        isNot(contains('migrations')));
    expect(utf8.decode(puts[1]['bytes'] as List<int>),
        contains(gatewayWorkerScript));
  });

  test('publish with empty / bad token / no account: clear Arabic errors',
      () async {
    final empty = Store();
    expect(await publishCloudflare(empty, apiBase: apiBase),
        contains('حط توكن Cloudflare أولاً'));

    verifyOk = false;
    expect(await publishCloudflare(storeWithToken(), apiBase: apiBase),
        contains('التوكن غير صحيح'));

    verifyOk = true;
    accountsOk = false;
    expect(await publishCloudflare(storeWithToken(), apiBase: apiBase),
        contains('Account policy'));
  });

  test('shortErrorText caps and flattens huge dumps', () {
    final huge = 'Invalid argument (string): Contains invalid characters.: '
        '"------mahdi123\r\n${'x' * 5000}"';
    final out = shortErrorText(huge);
    expect(out.length, lessThanOrEqualTo(221));
    expect(out, isNot(contains('\n')));
  });
}
