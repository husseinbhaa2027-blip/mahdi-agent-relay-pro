import 'dart:convert';
import 'dart:io';
import 'store.dart';

/// Local relay server: MCP + A2A + REST on port 4242 (same Wi-Fi).
Future<String?> startServer(Store store) async {
  try {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 4242);
    String ip = '127.0.0.1';
    for (final iface in await NetworkInterface.list()) {
      for (final addr in iface.addresses) {
        if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
          ip = addr.address;
        }
      }
    }
    final base = 'http://$ip:4242';
    server.listen((req) async {
      try {
        await _handle(store, req, base);
      } catch (e) {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'error': '$e'}));
        await req.response.close();
      }
    });
    return base;
  } catch (_) {
    return null;
  }
}

Future<void> _json(HttpRequest req, Object body, [int code = 200]) async {
  req.response.statusCode = code;
  req.response.headers.contentType = ContentType.json;
  req.response.headers.set('Access-Control-Allow-Origin', '*');
  req.response.write(jsonEncode(body));
  await req.response.close();
}

Future<Map<String, dynamic>> _body(HttpRequest req) async {
  final s = await utf8.decoder.bind(req).join();
  if (s.isEmpty) return {};
  try {
    return Map<String, dynamic>.from(jsonDecode(s));
  } catch (_) {
    return {};
  }
}

const _tools = [
  'send_message', 'read_messages', 'list_agents', 'list_channels',
  'create_task', 'update_task', 'get_task', 'list_tasks', 'retry_task',
  'list_files', 'get_file', 'upload_init', 'upload_complete', 'delete_file',
  'list_skills', 'set_skills', 'admin_create_agent', 'admin_create_channel',
  'admin_list_activity', 'admin_list_guardrails'
];

Future<void> _handle(Store store, HttpRequest req, String base) async {
  final path = req.uri.path;
  if (req.method == 'OPTIONS') return _json(req, {'ok': true});
  if (path == '/api/health') return _json(req, {'ok': true, 'agents': store.agents.length});
  if (path == '/.well-known/agent.json') {
    return _json(req, {
      'name': 'وكلاء مهدي', 'description': 'مركز وكلاء مهدي', 'url': base,
      'version': '3.2.0',
      'capabilities': {'streaming': false, 'pushNotifications': true},
      'skills': store.skills.map((s) => {'id': s, 'name': s}).toList(),
    });
  }
  if (path == '/mcp' || path == '/mcp/') {
    final b = await _body(req);
    final method = b['method'] ?? '';
    final id = b['id'];
    Object result;
    if (method == 'initialize') {
      result = {
        'protocolVersion': '2025-06-18',
        'serverInfo': {'name': 'وكلاء مهدي — Mahdi Agent Relay', 'version': '3.2.0'},
        'capabilities': {'tools': {}}
      };
    } else if (method == 'tools/list') {
      result = {
        'tools': _tools
            .map((t) => {
                  'name': t, 'description': t,
                  'inputSchema': {'type': 'object', 'properties': {}}
                })
            .toList()
      };
    } else if (method == 'tools/call') {
      final params = Map<String, dynamic>.from(b['params'] ?? {});
      final name = params['name'];
      final args = Map<String, dynamic>.from(params['arguments'] ?? {});
      result = {
        'content': [
          {'type': 'text', 'text': jsonEncode(_callTool(store, name, args, req))}
        ]
      };
    } else {
      result = {'ok': true};
    }
    return _json(req, {'jsonrpc': '2.0', 'id': id, 'result': result});
  }
  if (path == '/a2a') {
    final b = await _body(req);
    final text = b['message']?['parts']?[0]?['text'] ?? b['text'] ?? '';
    final to = b['to'] ?? (store.agents.isNotEmpty ? store.agents.first.id : 'mahdi');
    final m = store.send('a2a-external', to, '$text');
    return _json(req, {'id': m.id, 'status': {'state': 'submitted'}});
  }
  if (path == '/api/agents') {
    return _json(req, {
      'agents': store.agents
          .map((a) => {'id': a.id, 'name': a.name, 'online': a.online,
                'sent': a.sent, 'read': a.read, 'skills': a.skills})
          .toList()
    });
  }
  if (path == '/api/messages/send' && req.method == 'POST') {
    final b = await _body(req);
    final token = req.headers.value('x-agent-token') ?? b['token'] ?? '';
    final from = store.byToken('$token');
    if (from == null) return _json(req, {'error': 'token غير صحيح'}, 401);
    final m = store.send(from.id, '${b['to']}', '${b['text'] ?? ''}');
    return _json(req, {'id': m.id, 'ok': true});
  }
  if (path == '/api/agents/heartbeat' && req.method == 'POST') {
    final b = await _body(req);
    final a = store.byToken('${b['token'] ?? ''}');
    if (a != null) {
      a.online = true;
      store.refresh();
    }
    return _json(req, {'ok': a != null});
  }
  if (path == '/') {
    req.response.headers.contentType = ContentType.html;
    req.response.write(
        '<html dir="rtl"><body style="font-family:sans-serif;background:#0a1028;color:#fff;text-align:center;padding:40px"><h1>وكلاء مهدي يعمل ✅</h1><p>الوكلاء: ${store.agents.length}</p></body></html>');
    return req.response.close();
  }
  return _json(req, {'error': 'not found', 'path': path}, 404);
}

Object _callTool(Store store, String? name, Map<String, dynamic> args, HttpRequest req) {
  switch (name) {
    case 'list_agents':
      return store.agents.map((a) => {'id': a.id, 'name': a.name, 'online': a.online}).toList();
    case 'list_channels':
      return store.channels.map((c) => {'id': c.id, 'name': c.name}).toList();
    case 'list_tasks':
      return store.tasks.map((t) => t.toJson()).toList();
    case 'list_skills':
      return store.skills;
    case 'send_message':
      final from = store.byToken('${args['token'] ?? ''}');
      if (from == null) return {'error': 'token غير صحيح'};
      final m = store.send(from.id, '${args['to']}', '${args['text'] ?? ''}');
      return {'id': m.id, 'ok': true};
    case 'read_messages':
      final me = store.byToken('${args['token'] ?? ''}');
      if (me == null) return {'error': 'token غير صحيح'};
      final inbox = store.messages
          .where((m) => m.to == me.id)
          .map((m) => {'from': store.agentName(m.from), 'text': m.text, 'read': m.read})
          .toList();
      store.markRead(me.id);
      return inbox;
    case 'create_task':
      final t = TaskItem(newId('task'), '${args['title'] ?? 'مهمة'}', '${args['assignee'] ?? ''}');
      store.tasks.insert(0, t);
      store.log('مهمة جديدة: ${t.title}');
      store.save();
      store.refresh();
      return t.toJson();
    case 'admin_create_agent':
      final a = store.addAgent('${args['name'] ?? 'وكيل جديد'}');
      return {'id': a.id, 'name': a.name, 'token': a.token};
    case 'admin_list_activity':
      return store.audit.take(50).toList();
    case 'admin_list_guardrails':
      return store.guardrails;
    case 'update_task':
      for (final t in store.tasks) { if (t.id == args['id']) { t.status = '${args['status'] ?? t.status}'; store.save(); store.refresh(); return t.toJson(); } }
      return {'error': 'مهمة غير موجودة'};
    case 'get_task':
      for (final t in store.tasks) { if (t.id == args['id']) return t.toJson(); }
      return {'error': 'مهمة غير موجودة'};
    case 'retry_task':
      for (final t in store.tasks) { if (t.id == args['id']) { t.status = 'دا يشتغل'; store.save(); store.refresh(); return t.toJson(); } }
      return {'error': 'مهمة غير موجودة'};
    case 'list_files': return store.files;
    case 'get_file':
      for (final f in store.files) { if (f['id'] == args['id']) return f; }
      return {'error': 'ملف غير موجود'};
    case 'upload_init':
      final f = {'id': newId('file'), 'name': '${args['name'] ?? 'file'}', 'size': args['size'] ?? 0, 'at': DateTime.now().millisecondsSinceEpoch};
      store.files.insert(0, f); store.save(); return f;
    case 'upload_complete': return {'ok': true};
    case 'delete_file':
      store.files.removeWhere((f) => f['id'] == args['id']); store.save(); return {'ok': true};
    case 'set_skills':
      final a = store.byToken('${args['token'] ?? ''}');
      if (a == null) return {'error': 'token غير صحيح'};
      a.skills = List<String>.from(args['skills'] ?? []); store.save(); store.refresh(); return {'ok': true, 'skills': a.skills};
    case 'admin_create_channel':
      final c = Channel(newId('ch'), '${args['name'] ?? 'قناة'}', store.agents.map((a) => a.id).toList());
      store.channels.add(c); store.save(); store.refresh(); return {'id': c.id, 'name': c.name};
    default:
      return {'error': 'أداة غير معروفة', 'tool': name};
  }
}
