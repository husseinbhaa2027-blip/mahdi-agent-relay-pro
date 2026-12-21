import 'dart:convert';
import 'dart:io';
import 'store.dart';

Future<Map<String,dynamic>> _req(String method,String url,String token,[Object? body,String? ct]) async {
  final c=HttpClient(); final r=await c.openUrl(method,Uri.parse(url));
  r.headers.set('Authorization','Bearer $token');
  if(body!=null){r.headers.contentType=ContentType.parse(ct??'application/json'); r.write(body is String?body:jsonEncode(body));}
  final resp=await r.close(); final s=await utf8.decoder.bind(resp).join(); c.close();
  try{return Map<String,dynamic>.from(jsonDecode(s));}catch(_){return {'success':false,'raw':s,'status':resp.statusCode};}
}

const _worker = r'''
export default { async fetch(req, env) {
 const url=new URL(req.url); const cors={'Access-Control-Allow-Origin':'*','Content-Type':'application/json'};
 if(req.method==='OPTIONS') return new Response('{}',{headers:cors});
 const j=o=>new Response(JSON.stringify(o),{headers:cors});
 if(url.pathname==='/.well-known/agent.json') return j({name:'وكلاء مهدي',url:url.origin,version:'3.3.1',capabilities:{streaming:false,pushNotifications:true},skills:[]});
 if(url.pathname==='/api/health') return j({ok:true,gateway:'cloudflare'});
 if(url.pathname==='/mcp'){
   const b=await req.json().catch(()=>({})); const id=b.id;
   if(b.method==='initialize') return j({jsonrpc:'2.0',id,result:{protocolVersion:'2025-06-18',serverInfo:{name:'وكلاء مهدي — Mahdi Agent Relay',version:'3.3.1'},capabilities:{tools:{}}}});
   if(b.method==='tools/list'){const t=['send_message','read_messages','list_agents','list_channels','create_task','update_task','get_task','list_tasks','retry_task','list_files','get_file','upload_init','upload_complete','delete_file','list_skills','set_skills'];return j({jsonrpc:'2.0',id,result:{tools:t.map(n=>({name:n,description:n,inputSchema:{type:'object',properties:{}}}))}});}
   if(b.method==='tools/call'){
     const name=b.params?.name, a=b.params?.arguments||{};
     const agents=JSON.parse(await env.RELAY.get('agents')||'[]');
     const me=agents.find(x=>x.token===a.token);
     let out={ok:true};
     if(name==='list_agents') out=agents.map(x=>({id:x.id,name:x.name,online:x.online}));
     else if(name==='send_message'){ if(!me) out={error:'token غير صحيح'}; else {const q=JSON.parse(await env.RELAY.get('queue')||'[]'); const m={id:'msg-'+Date.now(),from:me.id,to:a.to,text:a.text,read:false,at:Date.now()}; q.unshift(m); await env.RELAY.put('queue',JSON.stringify(q.slice(0,500))); out={id:m.id,ok:true};}}
     else if(name==='read_messages'){ if(!me) out={error:'token غير صحيح'}; else {const q=JSON.parse(await env.RELAY.get('queue')||'[]'); out=q.filter(m=>m.to===me.id);}}
     else if(name==='list_tasks') out=JSON.parse(await env.RELAY.get('tasks')||'[]');
     else if(name==='create_task'){const t=JSON.parse(await env.RELAY.get('tasks')||'[]'); const task={id:'task-'+Date.now(),title:a.title||'مهمة',assignee:a.assignee||'',status:'جديدة'}; t.unshift(task); await env.RELAY.put('tasks',JSON.stringify(t)); out=task;}
     else out={ok:true,tool:name,note:'تتم مزامنتها مع التطبيق'};
     return j({jsonrpc:'2.0',id,result:{content:[{type:'text',text:JSON.stringify(out)}]}});
   }
   return j({jsonrpc:'2.0',id,result:{ok:true}});
 }
 if(url.pathname==='/api/sync'&&req.method==='POST'){const b=await req.json(); await env.RELAY.put('agents',JSON.stringify(b.agents||[])); await env.RELAY.put('tasks',JSON.stringify(b.tasks||[])); const q=JSON.parse(await env.RELAY.get('queue')||'[]'); return j({ok:true,queue:q});}
 return j({error:'not found'});
}}
''';

Future<String> publishCloudflare(Store store) async {
  final token=(store.connectors['Cloudflare']??'').trim();
  if(token.isEmpty) return 'حط توكن Cloudflare أولاً';
  var r=await _req('GET','https://api.cloudflare.com/client/v4/user/tokens/verify',token);
  if(r['success']!=true) return 'التوكن غير صحيح أو منتهي';
  r=await _req('GET','https://api.cloudflare.com/client/v4/accounts',token);
  final accounts=r['result'] as List?; if(accounts==null||accounts.isEmpty) return 'ما لكيت حساب Cloudflare';
  final acct=accounts.first['id'];
  // KV namespace
  r=await _req('GET','https://api.cloudflare.com/client/v4/accounts/$acct/storage/kv/namespaces?per_page=100',token);
  String? kv; for(final n in (r['result'] as List? ?? [])){ if(n['title']=='mahdi-agent-relay') kv=n['id']; }
  if(kv==null){ r=await _req('POST','https://api.cloudflare.com/client/v4/accounts/$acct/storage/kv/namespaces',token,{'title':'mahdi-agent-relay'}); kv=r['result']?['id']; }
  if(kv==null) return 'فشل إنشاء مخزن KV: ${r['errors']}';
  // upload worker multipart
  final boundary='----mahdi${DateTime.now().millisecondsSinceEpoch}';
  final metadata=jsonEncode({'main_module':'worker.js','compatibility_date':'2024-11-01','bindings':[{'type':'kv_namespace','name':'RELAY','namespace_id':kv}]});
  final body='--$boundary\r\nContent-Disposition: form-data; name="metadata"\r\nContent-Type: application/json\r\n\r\n$metadata\r\n--$boundary\r\nContent-Disposition: form-data; name="worker.js"; filename="worker.js"\r\nContent-Type: application/javascript+module\r\n\r\n$_worker\r\n--$boundary--\r\n';
  r=await _req('PUT','https://api.cloudflare.com/client/v4/accounts/$acct/workers/scripts/mahdi-agent-relay',token,body,'multipart/form-data; boundary=$boundary');
  if(r['success']!=true) return 'فشل نشر البوابة: ${r['errors']}';
  await _req('POST','https://api.cloudflare.com/client/v4/accounts/$acct/workers/scripts/mahdi-agent-relay/subdomain',token,{'enabled':true});
  r=await _req('GET','https://api.cloudflare.com/client/v4/accounts/$acct/workers/subdomain',token);
  final sub=r['result']?['subdomain'];
  if(sub==null) return 'اننشرت البوابة بس ما لكيت النطاق الفرعي';
  store.tunnelUrl='https://mahdi-agent-relay.$sub.workers.dev';
  store.log('اننشرت بوابة Cloudflare: ${store.tunnelUrl}');
  await store.save(); store.refresh();
  await syncTunnel(store);
  return 'اننشرت البوابة ✅ ${store.tunnelUrl}/mcp';
}

Future<String> syncTunnel(Store store) async {
  if(store.tunnelUrl.isEmpty) return 'انشر البوابة أولاً';
  try{
    final c=HttpClient(); final r=await c.postUrl(Uri.parse('${store.tunnelUrl}/api/sync'));
    r.headers.contentType=ContentType.json;
    r.write(jsonEncode({'agents':store.agents.map((a)=>a.toJson()).toList(),'tasks':store.tasks.map((t)=>t.toJson()).toList()}));
    final resp=await r.close(); final s=await utf8.decoder.bind(resp).join(); c.close();
    final j=jsonDecode(s); int added=0;
    for(final q in (j['queue'] as List? ?? [])){
      if(!store.messages.any((m)=>m.id==q['id'])){store.messages.insert(0,Msg(q['id'],q['from'],q['to'],q['text'],read:q['read']??false,at:q['at'])); added++;}
    }
    store.log('مزامنة البوابة: $added رسالة جديدة'); await store.save(); store.refresh();
    return 'تمت المزامنة ✅ $added رسالة جديدة';
  }catch(e){ return 'فشلت المزامنة: $e'; }
}
