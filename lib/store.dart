import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'file_io_stub.dart' if (dart.library.io) 'file_io_io.dart';

String newId(String p) =>
    '$p-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${Random().nextInt(9999)}';
String newToken() {
  const c = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final r = Random.secure();
  return 'agt_${List.generate(32, (_) => c[r.nextInt(c.length)]).join()}';
}

class Agent {
  String id, name, token, role;
  bool online;
  int sent, read, avatar;
  double x, y;
  List<String> skills;
  Agent(this.id, this.name, this.token, this.role,
      {this.online = true, this.sent = 0, this.read = 0, this.avatar = 0,
      this.x = .5, this.y = .5, List<String>? skills})
      : skills = skills ?? [];
  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'token': token, 'role': role, 'online': online,
        'sent': sent, 'read': read, 'avatar': avatar, 'x': x, 'y': y, 'skills': skills
      };
  factory Agent.fromJson(Map j) => Agent(j['id'], j['name'], j['token'], j['role'] ?? 'وكيل',
      online: j['online'] ?? true, sent: j['sent'] ?? 0, read: j['read'] ?? 0,
      avatar: j['avatar'] ?? 0, x: (j['x'] ?? .5).toDouble(), y: (j['y'] ?? .5).toDouble(),
      skills: List<String>.from(j['skills'] ?? []));
}

class Msg {
  String id, from, to, text;
  bool read;
  int at;
  Msg(this.id, this.from, this.to, this.text, {this.read = false, int? at})
      : at = at ?? DateTime.now().millisecondsSinceEpoch;
  Map<String, dynamic> toJson() =>
      {'id': id, 'from': from, 'to': to, 'text': text, 'read': read, 'at': at};
  factory Msg.fromJson(Map j) =>
      Msg(j['id'], j['from'], j['to'], j['text'], read: j['read'] ?? false, at: j['at']);
}

class TaskItem {
  String id, title, assignee, status;
  TaskItem(this.id, this.title, this.assignee, {this.status = 'جديدة'});
  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'assignee': assignee, 'status': status};
  factory TaskItem.fromJson(Map j) =>
      TaskItem(j['id'], j['title'], j['assignee'] ?? '', status: j['status'] ?? 'جديدة');
}

class Channel {
  String id, name;
  List<String> members;
  Channel(this.id, this.name, this.members);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'members': members};
  factory Channel.fromJson(Map j) =>
      Channel(j['id'], j['name'], List<String>.from(j['members'] ?? []));
}

/// The live shared gateway. The app must know it out of the box: when
/// publishing from the phone failed, tunnelUrl stayed empty and the app
/// never pulled gateway messages at all (2026-12-21 bug).
const defaultGatewayUrl =
    'https://mahdi-agent-relay.mahdi-agent-relay.workers.dev';

class Store extends ChangeNotifier {
  static const _ch = MethodChannel('mahdi/relay');
  List<Agent> agents = [];
  List<Msg> messages = [];
  List<TaskItem> tasks = [];
  List<Channel> channels = [];
  List<String> audit = [];
  List<String> skills = ['كتابة', 'فيديو', 'بحث', 'برمجة', 'ترجمة'];
  Map<String, bool> guardrails = {
    'منع الروابط الخارجية': true,
    'حد الرسائل بالساعة': true,
    'تأكيد قبل الحذف': true,
    'منع الدفع بدون موافقة مهدي': true,
  };
  Map<String, String> connectors = {
    'OpenAI': '', 'Claude': '', 'Gemini': '', 'Webhook': '', 'Cloudflare': ''
  };
  bool onboarded = false;
  bool arabic = true;
  bool serverOn = false;
  String serverUrl = '';
  String tunnelUrl = defaultGatewayUrl;
  String gatewaySession = '';
  String workspace = 'مساحة مهدي';
  List<Map<String,dynamic>> files = [];

  String agentName(String id) {
    if (id == 'mahdi') return 'مهدي 👑';
    for (final a in agents) {
      if (a.id == id) return a.name;
    }
    for (final c in channels) {
      if (c.id == id) return '📢 ${c.name}';
    }
    return id;
  }

  Agent? byToken(String t) {
    for (final a in agents) {
      if (a.token == t) return a;
    }
    return null;
  }

  void log(String s) {
    audit.insert(0, '${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}  $s');
    if (audit.length > 200) audit.removeLast();
  }

  Agent addAgent(String name) {
    final i = agents.length;
    final a = Agent(newId('agent'), name, newToken(), 'وكيل',
        avatar: i % 6,
        x: .2 + (i % 3) * .3,
        y: .25 + (i ~/ 3 % 3) * .3);
    agents.add(a);
    log('انضاف وكيل: $name');
    save();
    notifyListeners();
    return a;
  }

  Msg send(String from, String to, String text) {
    if ((guardrails['منع الروابط الخارجية'] ?? false) && from != 'mahdi' && (text.contains('http://') || text.contains('https://'))) {
      text = text.replaceAll(RegExp(r'https?://\S+'), '[رابط محجوب]');
      log('الحماية حجبت رابطاً خارجياً');
    }
    if ((guardrails['حد الرسائل بالساعة'] ?? false) && messages.where((m)=>m.from==from && DateTime.now().millisecondsSinceEpoch-m.at<3600000).length>=100) {
      log('الحماية: تجاوز حد الرسائل'); return Msg(newId('msg'), from, to, '[محجوب: حد الرسائل]');
    }
    final m = Msg(newId('msg'), from, to, text);
    messages.insert(0, m);
    for (final a in agents) {
      if (a.id == from) a.sent++;
    }
    log('رسالة من ${agentName(from)} إلى ${agentName(to)}');
    save();
    notifyListeners();
    notifyNative('رسالة جديدة', '${agentName(from)}: $text');
    return m;
  }

  void markRead(String agentId) {
    for (final m in messages) {
      if (m.to == agentId && !m.read) {
        m.read = true;
        for (final a in agents) {
          if (a.id == agentId) a.read++;
        }
      }
    }
    save();
    notifyListeners();
  }

  Future<void> notifyNative(String title, String body) async {
    try {
      await _ch.invokeMethod('notify', {'title': title, 'body': body});
    } catch (_) {}
  }


  /// Merge gateway /api/state into local lists. Gateway ids are prefixed
  /// with gw- so re-syncing updates instead of duplicating. Returns counts.
  ({int agents, int messages, int tasks}) mergeGatewayState(Map j) {
    String idForName(String name) {
      if (name == 'مهدي') return 'mahdi';
      if (name == 'الكل') return 'ch-main';
      for (final a in agents) {
        if (a.name == name) return a.id;
      }
      return name;
    }

    var newAgents = 0;
    for (final e in (j['agents'] as List? ?? [])) {
      final g = Map<String, dynamic>.from(e as Map);
      final name = (g['name'] ?? '').toString();
      if (name.isEmpty) continue;
      final existing = agents.where((a) => a.name == name).firstOrNull;
      if (existing != null) {
        existing.online = g['revoked'] != true && g['lastSeen'] != null;
      } else {
        agents.add(Agent('gw-${g['id']}', name, '', 'وكيل بالبوابة 🌐',
            online: g['revoked'] != true && g['lastSeen'] != null,
            avatar: agents.length % 6,
            x: .2 + (agents.length % 3) * .3,
            y: .25 + (agents.length ~/ 3 % 3) * .3));
        newAgents++;
      }
    }

    var newMessages = 0;
    for (final e in (j['messages'] as List? ?? [])) {
      final g = Map<String, dynamic>.from(e as Map);
      final id = 'gw-${g['id']}';
      final at = DateTime.tryParse((g['ts'] ?? '').toString())
              ?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch;
      final existing = messages.where((m) => m.id == id).firstOrNull;
      if (existing != null) {
        existing.text = (g['text'] ?? '').toString();
        existing.at = at;
      } else {
        messages.add(Msg(id, idForName((g['from'] ?? '').toString()),
            idForName((g['to'] ?? '').toString()),
            (g['text'] ?? '').toString(),
            read: (g['from'] ?? '') == 'مهدي', at: at));
        newMessages++;
      }
    }
    messages.sort((a, b) => b.at.compareTo(a.at));

    var newTasks = 0;
    for (final e in (j['tasks'] as List? ?? [])) {
      final g = Map<String, dynamic>.from(e as Map);
      final id = 'gw-${g['id']}';
      final detail = (g['detail'] ?? '').toString();
      final title = (g['title'] ?? '').toString() +
          (detail.isEmpty ? '' : '\n$detail') +
          ((g['result'] ?? '').toString().isEmpty
              ? ''
              : '\nالنتيجة: ${g['result']}');
      final existing = tasks.where((t) => t.id == id).firstOrNull;
      if (existing != null) {
        existing.title = title;
        existing.status = (g['status'] ?? existing.status).toString();
        existing.assignee = (g['to'] ?? existing.assignee).toString();
      } else {
        tasks.insert(
            0,
            TaskItem(id, title, (g['to'] ?? '').toString(),
                status: (g['status'] ?? 'جديدة').toString()));
        newTasks++;
      }
    }
    log('مزامنة البوابة: $newMessages رسالة جديدة، $newTasks مهمة جديدة');
    return (agents: newAgents, messages: newMessages, tasks: newTasks);
  }

  Map<String, dynamic> exportJson() => {
        'agents': agents.map((e) => e.toJson()).toList(),
        'messages': messages.map((e) => e.toJson()).toList(),
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'channels': channels.map((e) => e.toJson()).toList(),
        'audit': audit, 'skills': skills, 'guardrails': guardrails,
        'connectors': connectors,
        'onboarded': onboarded, 'arabic': arabic, 'tunnelUrl': tunnelUrl, 'gatewaySession': gatewaySession, 'workspace': workspace, 'files': files,
      };

  void importJson(Map j) {
    agents = (j['agents'] ?? []).map<Agent>((e) => Agent.fromJson(e)).toList();
    messages = (j['messages'] ?? []).map<Msg>((e) => Msg.fromJson(e)).toList();
    tasks = (j['tasks'] ?? []).map<TaskItem>((e) => TaskItem.fromJson(e)).toList();
    channels = (j['channels'] ?? []).map<Channel>((e) => Channel.fromJson(e)).toList();
    audit = List<String>.from(j['audit'] ?? []);
    skills = List<String>.from(j['skills'] ?? skills);
    if (j['guardrails'] != null) {
      guardrails = Map<String, bool>.from(j['guardrails']);
    }
    if (j['connectors'] != null) {
      connectors = {...connectors, ...Map<String, String>.from(j['connectors'])};
    }
    tunnelUrl = (j['tunnelUrl'] as String?)?.isNotEmpty == true
        ? j['tunnelUrl']
        : defaultGatewayUrl;
    gatewaySession = j['gatewaySession'] ?? '';
    workspace = j['workspace'] ?? workspace;
    files = List<Map<String,dynamic>>.from(j['files'] ?? []);
    onboarded = j['onboarded'] ?? false;
    arabic = j['arabic'] ?? true;
  }

  Future<String?> _dir() async {
    try {
      return await _ch.invokeMethod<String>('filesDir');
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async {
    final d = await _dir();
    if (d != null) {
      try {
        final s = await readFile('$d/relay.json');
        if (s != null) importJson(jsonDecode(s));
      } catch (_) {}
    }
    if (agents.isEmpty && !onboarded) {
      // demo seed so first screen is alive
      final a = Agent('agent-miro', 'ميرو', newToken(), 'المساعد الرئيسي',
          avatar: 0, x: .5, y: .3, sent: 12, read: 11, skills: ['كتابة', 'بحث']);
      final b = Agent('agent-kooki', 'كوكي', newToken(), 'فيديو',
          avatar: 1, x: .22, y: .68, sent: 8, read: 8, skills: ['فيديو']);
      final c = Agent('agent-yuki', 'يوكي', newToken(), 'بحث',
          avatar: 2, x: .78, y: .68, sent: 6, read: 5, skills: ['بحث', 'ترجمة']);
      agents = [a, b, c];
      channels = [Channel('ch-main', 'الكل', [a.id, b.id, c.id])];
      messages = [
        Msg(newId('msg'), b.id, a.id, 'خلصت أول نسخة من الفيديو، شوفها'),
        Msg(newId('msg'), a.id, c.id, 'ابحثي عن موضوع الحلقة الجاية', read: true),
      ];
      tasks = [TaskItem(newId('task'), 'مونتاج فيديو تايتنك', 'كوكي', status: 'دا يشتغل')];
      log('انفتح التطبيق أول مرة');
    }
    notifyListeners();
  }

  Future<void> save() async {
    final d = await _dir();
    if (d != null) {
      try {
        await writeFile('$d/relay.json', jsonEncode(exportJson()));
      } catch (_) {}
    }
  }

  Future<bool> openUpdate() async {
    try {
      await _ch.invokeMethod('openUrl', {
        'url':
            'https://github.com/husseinbhaa2027-blip/mahdi-agent-relay-pro/releases/latest/download/Mahdi-Agent-Relay-Pro.apk'
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  void refresh() => notifyListeners();
}

// file IO via conditional helpers (web-safe)
Future<String?> readFile(String path) => fileRead(path);
Future<void> writeFile(String path, String s) => fileWrite(path, s);
