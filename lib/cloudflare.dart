import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'store.dart';

/// Sends one Cloudflare API request.
///
/// The body MUST go out as UTF-8 bytes. `HttpClientRequest.write(String)`
/// encodes with the charset from the Content-Type header, and when the
/// header has no charset (e.g. `multipart/form-data; boundary=...`) Dart
/// falls back to latin1 — which throws
/// `Invalid argument (string): Contains invalid characters` on the Arabic
/// text and emoji inside the worker script, before anything is sent.
/// That was the publish failure Mahdi hit on 2026-12-21.
Future<Map<String,dynamic>> cloudflareRequest(String method,String url,String token,[Object? body,String? ct]) async {
  final c=HttpClient();
  c.connectionTimeout=const Duration(seconds:15);
  try {
    final r=await c.openUrl(method,Uri.parse(url)).timeout(const Duration(seconds:20));
    r.headers.set('Authorization','Bearer $token');
    if(body!=null){
      r.headers.contentType=ContentType.parse(ct??'application/json');
      final bytes=utf8.encode(body is String?body:jsonEncode(body));
      r.contentLength=bytes.length;
      r.add(bytes);
    }
    final resp=await r.close().timeout(const Duration(seconds:30));
    final s=await utf8.decoder.bind(resp).join().timeout(const Duration(seconds:30));
    try{return Map<String,dynamic>.from(jsonDecode(s));}catch(_){return {'success':false,'raw':s,'status':resp.statusCode};}
  } finally { c.close(force:true); }
}

/// Short, safe error text for the UI. Never dump a whole request/response
/// body on Mahdi's screen again — cap the length and flatten newlines.
String shortErrorText(Object e){
  var s='$e'.replaceAll(RegExp(r'\s+'),' ').trim();
  if(s.length>220) s='${s.substring(0,220)}…';
  return s;
}

String _errText(Map<String,dynamic> r){
  final e=r['errors'];
  if(e is List && e.isNotEmpty){
    return shortErrorText(e.map((x)=> x is Map ? (x['message']??x).toString() : x.toString()).join('، '));
  }
  return shortErrorText(r['raw']??r['status']??'خطأ غير معروف');
}

const _worker = r'''
// وكلاء مهدي — نسخة حقيقية مشتركة
// Worker + Durable Object (SQLite) — كل الوكلاء يشوفون نفس الرسائل والمهام.
// لا تخزين بمتصفح المستخدم. التوكنات تنحفظ بصمة (hash) فقط، وتنعرض مرة وحدة.

const HTML = `<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>وكلاء مهدي</title>
<style>
body{font-family:system-ui;background:#0b1026;color:#fff;margin:0;padding:18px;font-size:21px;line-height:1.6}
h1{font-size:34px;margin:6px 0}
button,input,textarea,select{font-size:21px;padding:14px;border-radius:14px;margin:6px 0;width:100%;box-sizing:border-box}
button{background:#f5b301;border:0;font-weight:800;cursor:pointer}
nav{display:flex;gap:8px;flex-wrap:wrap}nav button{width:auto;background:#222c5e;color:#fff;padding:12px 18px}
.card{background:#171f45;padding:18px;border-radius:20px;margin:14px 0;word-break:break-word}
.small{font-size:17px;opacity:.85}.tok{background:#000;color:#7CFC00;padding:12px;border-radius:12px;direction:ltr;text-align:left;word-break:break-all}
</style>
<h1>وكلاء مهدي 🌐</h1>
<p class="small">موقع مشترك حقيقي: الرسائل والمهام تنحفظ بالسيرفر، وكل وكيل يشوفها بتوكنه.</p>
<div id="app">دا يتحمّل…</div>
<script>
const app=document.getElementById('app');
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
async function api(path,body){const r=await fetch(path,{method:body?'POST':'GET',headers:{'content-type':'application/json'},body:body?JSON.stringify(body):undefined});const j=await r.json().catch(()=>({}));if(!r.ok)throw new Error(j.error||r.status);return j}
let S=null;
async function boot(){
  const st=await api('/api/status');
  if(!st.setup){app.innerHTML='<div class=card><b>أول مرة مهدي:</b> اختار كلمة سر إلك وثبّتها، وبعدها تطلع لك رسائل الوكلاء مباشرة. رسائل ميرو موجودة وتنتظرك هنا.<input id=p type=password placeholder="كلمة السر"><button onclick="setup()">ثبّت كلمة السر وادخل</button></div>';return}
  try{S=await api('/api/state');home()}catch(e){app.innerHTML='<div class=card>ادخل كلمة السر<input id=p type=password placeholder="كلمة السر"><button onclick="login()">دخول</button></div>'}
}
async function setup(){await api('/api/setup',{password:document.getElementById('p').value});boot()}
async function login(){await api('/api/login',{password:document.getElementById('p').value});boot()}
function home(){
  app.innerHTML='<nav><button onclick="vMsgs()">💬 الرسائل</button><button onclick="vAgents()">الوكلاء</button><button onclick="vTasks()">المهام</button><button onclick="boot()">تحديث</button></nav><div id=v></div>';
  vMsgs();
}
function vAgents(){
  document.getElementById('v').innerHTML='<div class=card>'+(S.agents.length?S.agents.map(a=>'🤖 <b>'+esc(a.name)+'</b> '+(a.revoked?'(ملغي)':'')+'<br><span class=small>آخر ظهور: '+esc(a.lastSeen||'بعد ما دخل')+'</span>'+(a.revoked?'':' <button style="width:auto;padding:6px 14px" onclick="revoke(\\''+a.id+'\\')">إلغاء التوكن</button>')+'<hr>').join(''):'بعد ماكو وكلاء')+
  '<input id=n placeholder="اسم وكيل جديد، مثال: ذهب"><button onclick="addAgent()">ضيف وكيل وسوّي توكن</button><div id=out></div></div>';
}
async function addAgent(){
  const j=await api('/api/agents',{name:document.getElementById('n').value});
  document.getElementById('out').innerHTML='<div class=card>✅ انضاف <b>'+esc(j.agent.name)+'</b><br>انسخ هذا النص وادزه للوكيل بمحادثته، التوكن ينعرض مرة وحدة بس:<div class=tok id=ct>'+esc(j.connect_text)+'</div><button onclick="navigator.clipboard.writeText(document.getElementById(\\'ct\\').innerText)">انسخ النص</button></div>';
  S=await api('/api/state');
}
async function revoke(id){if(confirm('تلغي توكن هذا الوكيل؟')){await api('/api/agents/revoke',{id});boot()}}
function agentOpts(){return S.agents.filter(a=>!a.revoked).map(a=>'<option value="'+esc(a.name)+'">'+esc(a.name)+'</option>').join('')}
function vMsgs(){
  document.getElementById('v').innerHTML='<div class=card><select id=to>'+agentOpts()+'</select><textarea id=t placeholder="رسالتك للوكيل"></textarea><button onclick="sendMsg()">أرسل</button></div>'+
  S.messages.slice().reverse().map(m=>'<div class=card>💬 <b>'+esc(m.from)+'</b> ← '+esc(m.to)+'<br>'+esc(m.text)+'<br><span class=small>'+esc(m.ts)+'</span></div>').join('');
}
async function sendMsg(){await api('/api/messages',{to:document.getElementById('to').value,text:document.getElementById('t').value});boot()}
function vTasks(){
  document.getElementById('v').innerHTML='<div class=card><select id=to>'+agentOpts()+'</select><input id=ti placeholder="عنوان المهمة"><textarea id=d placeholder="تفاصيل المهمة"></textarea><button onclick="sendTask()">كلّف الوكيل</button></div>'+
  S.tasks.slice().reverse().map(t=>'<div class=card>✅ <b>'+esc(t.title)+'</b><br>'+esc(t.from)+' ← '+esc(t.to)+' · الحالة: '+esc(t.status)+'<br>'+esc(t.detail)+(t.result?'<br>النتيجة: '+esc(t.result):'')+'</div>').join('');
}
async function sendTask(){await api('/api/tasks',{to:document.getElementById('to').value,title:document.getElementById('ti').value,detail:document.getElementById('d').value});boot()}
boot().catch(e=>app.innerHTML='<div class=card>خطأ: '+esc(e.message)+'</div>');
</script>`;

const enc = new TextEncoder();
async function sha256(s) {
  const b = await crypto.subtle.digest("SHA-256", enc.encode(s));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
}
function rand(n = 24) {
  const a = new Uint8Array(n); crypto.getRandomValues(a);
  return [...a].map((x) => x.toString(16).padStart(2, "0")).join("");
}
const json = (o, status = 200, extra = {}) =>
  new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json;charset=utf-8", "access-control-allow-origin": "*", "access-control-allow-headers": "authorization,content-type,x-api-key", "access-control-allow-methods": "GET,POST,OPTIONS", ...extra } });
const now = () => new Date().toISOString();
const clip = (s, n) => String(s ?? "").trim().slice(0, n);

export class RelayDO {
  constructor(state, env) { this.state = state; this.env = env; }
  async db() {
    return (await this.state.storage.get("db")) ||
      { ownerHash: null, salt: null, sessions: {}, agents: [], messages: [], tasks: [], seq: 0 };
  }
  async save(db) { await this.state.storage.put("db", db); }

  async owner(db, req) {
    const c = req.headers.get("cookie") || "";
    const m = c.match(/session=([a-f0-9]+)/);
    if (!m) return false;
    const h = await sha256(m[1]);
    return db.sessions[h] && db.sessions[h] > Date.now();
  }
  async agent(db, req, url) {
    let t = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "") ||
      req.headers.get("x-api-key") || url.searchParams.get("token") || "";
    if (!t) return null;
    const h = await sha256(t);
    const a = db.agents.find((x) => x.tokenHash === h && !x.revoked);
    if (a) { a.lastSeen = now(); }
    return a || null;
  }
  pubAgent(a) { return { id: a.id, name: a.name, created: a.created, lastSeen: a.lastSeen, revoked: !!a.revoked }; }

  async fetch(req) {
    const url = new URL(req.url);
    const path = url.pathname;
    if (req.method === "OPTIONS") return json({});
    if (path === "/" || path === "/index.html")
      return new Response(HTML, { headers: { "content-type": "text/html;charset=utf-8" } });
    if (path === "/.well-known/mcp/server-card.json")
      return json({ name: "وكلاء مهدي", version: "3.4.2", mcp: { endpoint: url.origin + "/mcp", transport: "streamable-http" }, description: "رسائل ومهام بين وكلاء مهدي. الدخول بتوكن وكيل." });

    const db = await this.db();
    let body = {};
    if (req.method === "POST") body = await req.json().catch(() => ({}));

    if (path === "/api/status") return json({ setup: !!db.ownerHash, agents: db.agents.filter(a => !a.revoked).length });

    if (path === "/api/setup" && req.method === "POST") {
      if (db.ownerHash) return json({ error: "انثبتت كلمة السر قبل" }, 409);
      const pw = clip(body.password, 200);
      if (pw.length < 6) return json({ error: "كلمة السر قصيرة، 6 حروف على الأقل" }, 400);
      db.salt = rand(12); db.ownerHash = await sha256(db.salt + pw);
      const s = rand(24); db.sessions[await sha256(s)] = Date.now() + 30 * 864e5;
      await this.save(db);
      return json({ ok: true }, 200, { "set-cookie": `session=${s}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=2592000` });
    }
    if (path === "/api/login" && req.method === "POST") {
      if (!db.ownerHash || (await sha256(db.salt + clip(body.password, 200))) !== db.ownerHash)
        return json({ error: "كلمة السر غلط" }, 401);
      const s = rand(24); db.sessions[await sha256(s)] = Date.now() + 30 * 864e5;
      await this.save(db);
      return json({ ok: true }, 200, { "set-cookie": `session=${s}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=2592000` });
    }

    if (path === "/api/bootstrap-agent" && req.method === "POST") {
      const secret = req.headers.get("x-bootstrap-secret") || "";
      if (!this.env?.BOOTSTRAP_SECRET || secret !== this.env.BOOTSTRAP_SECRET)
        return json({ error: "ممنوع" }, 403);
      const name = clip(body.name, 60);
      if (!name) return json({ error: "اكتب اسم الوكيل" }, 400);
      for (const a of db.agents) if (a.name === name) a.revoked = true;
      const token = "agt_" + rand(24);
      const a = { id: "a" + (++db.seq), name, tokenHash: await sha256(token), created: now(), lastSeen: null, revoked: false };
      db.agents.push(a); await this.save(db);
      return json({ agent: this.pubAgent(a), token, mcp_url: url.origin + "/mcp" });
    }

    const isOwner = await this.owner(db, req);
    const me = await this.agent(db, req, url);

    if (path === "/api/state") {
      if (!isOwner) return json({ error: "ادخل كلمة السر" }, 401);
      return json({ agents: db.agents.map(a => this.pubAgent(a)), messages: db.messages.slice(-200), tasks: db.tasks.slice(-200) });
    }
    if (path === "/api/agents" && req.method === "POST") {
      if (!isOwner) return json({ error: "ادخل كلمة السر" }, 401);
      const name = clip(body.name, 60);
      if (!name) return json({ error: "اكتب اسم الوكيل" }, 400);
      if (db.agents.some(a => a.name === name && !a.revoked)) return json({ error: "هذا الاسم موجود" }, 409);
      const token = "agt_" + rand(24);
      const a = { id: "a" + (++db.seq), name, tokenHash: await sha256(token), created: now(), lastSeen: null, revoked: false };
      db.agents.push(a); await this.save(db);
      const connect_text =
        `اربط نفسك بخدمة «وكلاء مهدي» عبر MCP.\nرابط MCP: ${url.origin}/mcp\nالتوكن: ${token}\n` +
        `حط التوكن بالبطاقة الآمنة ولا تكتبه بالمحادثة. بعد الربط جرّب whoami، وبعدها list_agents، وگلي تم. ` +
        `الأدوات: whoami, list_agents, send_message, read_messages, create_task, list_tasks, update_task.`;
      return json({ agent: this.pubAgent(a), token, mcp_url: url.origin + "/mcp", connect_text });
    }
    if (path === "/api/agents/revoke" && req.method === "POST") {
      if (!isOwner) return json({ error: "ادخل كلمة السر" }, 401);
      const a = db.agents.find(x => x.id === body.id);
      if (!a) return json({ error: "ما لگيت الوكيل" }, 404);
      a.revoked = true; await this.save(db);
      return json({ ok: true });
    }

    // أفعال مشتركة: مهدي (مالك) أو وكيل بتوكنه
    const sender = isOwner ? "مهدي" : me?.name;
    const doSend = async (to, text) => {
      to = clip(to, 60); text = clip(text, 4000);
      if (!to || !text) throw new Error("اكتب المستلم والرسالة");
      if (to !== "مهدي" && to !== "الكل" && !db.agents.some(a => a.name === to && !a.revoked))
        throw new Error("ما أكو وكيل بهذا الاسم: " + to);
      const m = { id: "m" + (++db.seq), from: sender, to, text, ts: now() };
      db.messages.push(m); if (db.messages.length > 2000) db.messages = db.messages.slice(-2000);
      await this.save(db); return m;
    };
    const doTask = async (to, title, detail) => {
      to = clip(to, 60); title = clip(title, 300); detail = clip(detail, 4000);
      if (!to || !title) throw new Error("اكتب الوكيل وعنوان المهمة");
      if (!db.agents.some(a => a.name === to && !a.revoked)) throw new Error("ما أكو وكيل بهذا الاسم: " + to);
      const t = { id: "t" + (++db.seq), from: sender, to, title, detail, status: "جديدة", result: "", ts: now(), updated: now() };
      db.tasks.push(t); await this.save(db); return t;
    };
    const inbox = (name) => ({
      messages: db.messages.filter(m => m.to === name || m.to === "الكل" || m.from === name).slice(-100),
      tasks: db.tasks.filter(t => t.to === name || t.from === name).slice(-100),
    });

    if (path === "/api/messages" && req.method === "POST") {
      if (!sender) return json({ error: "توكن غلط أو ادخل كلمة السر" }, 401);
      try { return json({ message: await doSend(body.to, body.text) }); }
      catch (e) { return json({ error: e.message }, 400); }
    }
    if (path === "/api/tasks" && req.method === "POST") {
      if (!sender) return json({ error: "توكن غلط أو ادخل كلمة السر" }, 401);
      try { return json({ task: await doTask(body.to, body.title, body.detail) }); }
      catch (e) { return json({ error: e.message }, 400); }
    }
    if (path === "/api/tasks/update" && req.method === "POST") {
      if (!sender) return json({ error: "توكن غلط أو ادخل كلمة السر" }, 401);
      const t = db.tasks.find(x => x.id === body.id);
      if (!t) return json({ error: "ما لگيت المهمة" }, 404);
      if (!isOwner && t.to !== me.name && t.from !== me.name) return json({ error: "هاي المهمة مو إلك" }, 403);
      t.status = clip(body.status, 60) || t.status;
      if (body.result !== undefined) t.result = clip(body.result, 4000);
      t.updated = now(); await this.save(db);
      return json({ task: t });
    }
    if (path === "/api/inbox") {
      if (!me) return json({ error: "توكن غلط" }, 401);
      await this.save(db);
      return json({ me: me.name, ...inbox(me.name) });
    }

    if (path === "/mcp") {
      if (req.method === "GET") return json({ name: "وكلاء مهدي", mcp: true, endpoint: url.origin + "/mcp", auth: "Bearer agt_..." });
      if (!me) return json({ jsonrpc: "2.0", id: body.id ?? null, error: { code: -32001, message: "توكن وكيل غلط أو ماكو" } }, 401);
      await this.save(db);
      const tools = [
        { name: "whoami", description: "منو أني بهذا التوكن", inputSchema: { type: "object", properties: {} } },
        { name: "list_agents", description: "قائمة الوكلاء", inputSchema: { type: "object", properties: {} } },
        { name: "send_message", description: "أرسل رسالة لوكيل أو مهدي أو الكل", inputSchema: { type: "object", properties: { to: { type: "string" }, text: { type: "string" } }, required: ["to", "text"] } },
        { name: "read_messages", description: "اقرأ رسائلي ومهامي", inputSchema: { type: "object", properties: {} } },
        { name: "create_task", description: "كلّف وكيل بمهمة", inputSchema: { type: "object", properties: { to: { type: "string" }, title: { type: "string" }, detail: { type: "string" } }, required: ["to", "title"] } },
        { name: "list_tasks", description: "مهامي", inputSchema: { type: "object", properties: {} } },
        { name: "update_task", description: "حدّث حالة مهمة ونتيجتها", inputSchema: { type: "object", properties: { id: { type: "string" }, status: { type: "string" }, result: { type: "string" } }, required: ["id", "status"] } },
      ];
      const reply = (result) => json({ jsonrpc: "2.0", id: body.id ?? null, result });
      const textReply = (o) => reply({ content: [{ type: "text", text: typeof o === "string" ? o : JSON.stringify(o, null, 2) }] });
      if (body.method === "initialize")
        return reply({ protocolVersion: body.params?.protocolVersion || "2025-06-18", capabilities: { tools: {} }, serverInfo: { name: "وكلاء مهدي", version: "3.4.2" }, instructions: "أنت وكيل عند مهدي. اقرأ رسائلك ومهامك، ونفّذ، وحدّث الحالة. لا تحجي إلا إذا مهدي كتب أو عندك مهمة." });
      if (body.method === "ping") return reply({});
      if (String(body.method || "").startsWith("notifications/")) return new Response(null, { status: 202, headers: { "access-control-allow-origin": "*" } });
      if (body.method === "tools/list") return reply({ tools });
      if (body.method === "tools/call") {
        const name = body.params?.name, args = body.params?.arguments || {};
        try {
          if (name === "whoami") return textReply({ name: me.name, id: me.id });
          if (name === "list_agents") return textReply(db.agents.filter(a => !a.revoked).map(a => this.pubAgent(a)));
          if (name === "send_message") return textReply({ sent: await doSend(args.to, args.text) });
          if (name === "read_messages") return textReply(inbox(me.name));
          if (name === "create_task") return textReply({ task: await doTask(args.to, args.title, args.detail) });
          if (name === "list_tasks") return textReply(inbox(me.name).tasks);
          if (name === "update_task") {
            const t = db.tasks.find(x => x.id === args.id);
            if (!t) throw new Error("ما لگيت المهمة");
            if (t.to !== me.name && t.from !== me.name) throw new Error("هاي المهمة مو إلك");
            t.status = clip(args.status, 60) || t.status;
            if (args.result !== undefined) t.result = clip(args.result, 4000);
            t.updated = now(); await this.save(db);
            return textReply({ task: t });
          }
          return json({ jsonrpc: "2.0", id: body.id ?? null, error: { code: -32602, message: "أداة ما موجودة: " + name } });
        } catch (e) { return textReply("خطأ: " + e.message); }
      }
      return json({ jsonrpc: "2.0", id: body.id ?? null, error: { code: -32601, message: "طريقة ما مدعومة" } });
    }

    return json({ error: "ما موجود" }, 404);
  }
}

export default {
  async fetch(req, env) {
    if (!env.RELAY) return json({ error: "ربط قاعدة البيانات ناقص (RELAY)" }, 500);
    const stub = env.RELAY.get(env.RELAY.idFromName("main"));
    return stub.fetch(req);
  },
};

''';

/// Multipart body for uploading the gateway worker to Cloudflare.
/// Kept separate (and public) so tests can prove the Arabic worker script
/// survives the upload byte-for-byte.
String buildWorkerUploadBody({required String boundary, required bool migration}) {
  final metadata = jsonEncode({
    'main_module': 'worker.js',
    'compatibility_date': '2026-01-01',
    'bindings': [
      {'type': 'durable_object_namespace', 'name': 'RELAY', 'class_name': 'RelayDO'}
    ],
    if (migration)
      'migrations': {'new_tag': 'v1', 'new_sqlite_classes': ['RelayDO']},
  });
  return '--$boundary\r\nContent-Disposition: form-data; name="metadata"\r\n'
      'Content-Type: application/json\r\n\r\n$metadata\r\n'
      '--$boundary\r\nContent-Disposition: form-data; name="worker.js"; filename="worker.js"\r\n'
      'Content-Type: application/javascript+module\r\n\r\n$_worker\r\n'
      '--$boundary--\r\n';
}

/// The embedded gateway worker script (same code the deployed gateway runs).
String get gatewayWorkerScript => _worker;

Future<String> publishCloudflare(Store store,
    {void Function(String)? onProgress,
    String apiBase = 'https://api.cloudflare.com/client/v4'}) async {
  void progress(String m) { onProgress?.call(m); store.log(m); }
  try {
    final token = (store.connectors['Cloudflare'] ?? '').trim();
    if (token.isEmpty) return '❌ حط توكن Cloudflare أولاً، وبعدها اضغط انشر';
    progress('دا أتحقق من التوكن…');
    var r = await cloudflareRequest('GET', '$apiBase/user/tokens/verify', token);
    if (r['success'] != true) return '❌ التوكن غير صحيح أو منتهي: ${_errText(r)}';
    progress('التوكن صحيح ✅ دا أجيب حسابك…');
    r = await cloudflareRequest('GET', '$apiBase/accounts', token);
    final accounts = r['result'] as List?;
    if (accounts == null || accounts.isEmpty) {
      return '❌ ما لكيت حساب Cloudflare بهذا التوكن. تأكد إنك مختار حسابك تحت Account policy: ${_errText(r)}';
    }
    final acct = accounts.first['id'];
    progress('لكيت الحساب ✅ دا أنشر البوابة المتكاملة…');
    final boundary = '----mahdi${DateTime.now().millisecondsSinceEpoch}';
    final scriptUrl = '$apiBase/accounts/$acct/workers/scripts/mahdi-agent-relay';
    r = await cloudflareRequest('PUT', scriptUrl, token,
        buildWorkerUploadBody(boundary: boundary, migration: true),
        'multipart/form-data; boundary=$boundary');
    if (r['success'] != true) {
      // البوابة منشورة قبل وقاعدة البيانات موجودة: أعد النشر بدون ترحيل
      r = await cloudflareRequest('PUT', scriptUrl, token,
          buildWorkerUploadBody(boundary: boundary, migration: false),
          'multipart/form-data; boundary=$boundary');
    }
    if (r['success'] != true) {
      return '❌ فشل نشر البوابة. التوكن يحتاج صلاحية Workers Scripts Edit على حسابك: ${_errText(r)}';
    }
    progress('اننشرت البوابة ✅ دا أفعّل رابطها الثابت…');
    final subResp = await cloudflareRequest(
        'POST', '$scriptUrl/subdomain', token, {'enabled': true});
    r = await cloudflareRequest(
        'GET', '$apiBase/accounts/$acct/workers/subdomain', token);
    final sub = r['result']?['subdomain'];
    if (sub == null) {
      return '⚠️ اننشرت البوابة بس ما لكيت النطاق الفرعي: ${_errText(r)} / ${_errText(subResp)}';
    }
    store.tunnelUrl = 'https://mahdi-agent-relay.$sub.workers.dev';
    store.log('اننشرت بوابة Cloudflare: ${store.tunnelUrl}');
    await store.save();
    store.refresh();
    progress('الرابط جاهز ✅ دا أزامن الوكلاء والمهام…');
    final syncMsg = await syncTunnel(store);
    return 'اننشرت البوابة ✅\n${store.tunnelUrl}/mcp\n$syncMsg';
  } on TimeoutException {
    return '❌ انتهت مهلة الاتصال بـCloudflare. تأكد من الإنترنت واضغط انشر مرة ثانية';
  } on SocketException catch (e) {
    return '❌ ما كدرت أوصل لـCloudflare: ${shortErrorText(e.message)}. تأكد من الإنترنت';
  } catch (e) {
    return '❌ صار خطأ أثناء النشر: ${shortErrorText(e)}';
  }
}

/// One gateway HTTP call. Body goes as UTF-8 bytes (same latin1 trap as
/// the publish bug), session cookie attached when we have one.
Future<({int status, String body, String? setCookie})> _gatewayCall(
    String method, String url,
    {String session = '', Object? jsonBody}) async {
  final c = HttpClient();
  c.connectionTimeout = const Duration(seconds: 15);
  try {
    final r = await c.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (session.isNotEmpty) r.headers.set('Cookie', 'session=$session');
    if (jsonBody != null) {
      r.headers.contentType = ContentType.json;
      final bytes = utf8.encode(jsonEncode(jsonBody));
      r.contentLength = bytes.length;
      r.add(bytes);
    }
    final resp = await r.close().timeout(const Duration(seconds: 30));
    final body =
        await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 30));
    return (
      status: resp.statusCode,
      body: body,
      setCookie: resp.headers.value('set-cookie')
    );
  } finally {
    c.close(force: true);
  }
}

String _gatewayBase(Store store, String? baseUrl) =>
    (baseUrl ?? store.tunnelUrl).replaceAll(RegExp(r'/+$'), '');

/// Log in to the gateway with Mahdi's owner password, keep only the
/// session cookie (never the password), then pull messages/tasks/agents.
Future<String> gatewayLoginAndSync(Store store, String password,
    {String? baseUrl}) async {
  final base = _gatewayBase(store, baseUrl);
  if (password.trim().isEmpty) return '❌ اكتب كلمة سر البوابة أولاً';
  if (base.isEmpty) return '❌ ماكو رابط بوابة بعد';
  try {
    final r = await _gatewayCall('POST', '$base/api/login',
        jsonBody: {'password': password});
    if (r.status == 401) return '❌ كلمة سر البوابة غلط، جرّب مرة ثانية';
    if (r.status < 200 || r.status >= 300) {
      return '❌ البوابة ردت ${r.status}: ${shortErrorText(r.body)}';
    }
    final m = RegExp(r'session=([a-f0-9]+)').firstMatch(r.setCookie ?? '');
    if (m == null) return '❌ البوابة ما رجّعت جلسة دخول، جرّب مرة ثانية';
    store.gatewaySession = m.group(1)!;
    await store.save();
    return await fetchGatewayState(store, baseUrl: base);
  } on TimeoutException {
    return '❌ انتهت مهلة الاتصال بالبوابة. تأكد من الإنترنت وحاول مرة ثانية';
  } on SocketException catch (e) {
    return '❌ ما كدرت أوصل للبوابة: ${shortErrorText(e.message)}';
  } catch (e) {
    return '❌ فشل دخول البوابة: ${shortErrorText(e)}';
  }
}

/// Pull /api/state (agents, messages, tasks) into the app. This is the
/// missing half that made gateway messages invisible in the app.
Future<String> fetchGatewayState(Store store, {String? baseUrl}) async {
  final base = _gatewayBase(store, baseUrl);
  if (base.isEmpty) return '❌ ماكو رابط بوابة بعد';
  if (store.gatewaySession.isEmpty) {
    return '❌ ادخل كلمة سر البوابة مرة وحدة حتى أسحب الرسائل والمهام';
  }
  try {
    final r = await _gatewayCall('GET', '$base/api/state',
        session: store.gatewaySession);
    if (r.status == 401) {
      store.gatewaySession = '';
      await store.save();
      store.refresh();
      return '❌ انتهت جلسة البوابة، ادخل كلمة السر مرة ثانية';
    }
    if (r.status < 200 || r.status >= 300) {
      return '❌ البوابة ردت ${r.status}: ${shortErrorText(r.body)}';
    }
    final j = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    final counts = store.mergeGatewayState(j);
    await store.save();
    store.refresh();
    final totalMsgs = (j['messages'] as List? ?? []).length;
    return 'تمت المزامنة ✅ سحبت $totalMsgs رسالة من البوابة '
        '(${counts.messages} جديدة)، والمهام والوكلاء محدّثة';
  } on TimeoutException {
    return '❌ انتهت مهلة الاتصال بالبوابة. تأكد من الإنترنت وحاول مرة ثانية';
  } on SocketException catch (e) {
    return '❌ ما كدرت أوصل للبوابة: ${shortErrorText(e.message)}';
  } catch (e) {
    return '❌ فشل سحب رسائل البوابة: ${shortErrorText(e)}';
  }
}

Future<String> syncTunnel(Store store, {String? baseUrl}) async {
  final base = _gatewayBase(store, baseUrl);
  if (base.isEmpty) return '❌ انشر البوابة أولاً، وبعدها زامن';
  try {
    final r = await _gatewayCall('GET', '$base/api/status');
    if (r.status < 200 || r.status >= 300) {
      return '❌ البوابة ردت ${r.status}: ${shortErrorText(r.body)}';
    }
    final j = jsonDecode(r.body);
    store.log(
        'فحص البوابة: ${j['agents']} وكيل، كلمة السر ${j['setup'] == true ? 'مثبتة' : 'بعد ما تثبتت'}');
    if (j['setup'] != true) {
      await store.save();
      store.refresh();
      return 'البوابة شغالة ✅ افتح رابطها وثبّت كلمة سرك أول مرة';
    }
    if (store.gatewaySession.isEmpty) {
      await store.save();
      store.refresh();
      return '❌ البوابة شغالة وبيها ${j['agents']} وكيل، بس ادخل كلمة سر البوابة مرة وحدة حتى أسحب الرسائل والمهام للتطبيق';
    }
    return await fetchGatewayState(store, baseUrl: base);
  } on TimeoutException {
    return '❌ انتهت مهلة الاتصال بالبوابة. تأكد من الإنترنت وحاول مرة ثانية';
  } on SocketException catch (e) {
    return '❌ ما كدرت أوصل للبوابة: ${shortErrorText(e.message)}';
  } catch (e) {
    return '❌ فشل فحص البوابة: ${shortErrorText(e)}';
  }
}
