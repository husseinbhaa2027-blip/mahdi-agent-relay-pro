import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'store.dart';
import 'server_stub.dart' if (dart.library.io) 'server_io.dart';
import 'cloudflare.dart';

const gold = Color(0xFFFFC233);
const bg = Color(0xFF0A1028);
const card = Color(0xFF18224A);
final store = Store();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  final url = await startServer(store);
  if (url != null) {
    store.serverOn = true;
    store.serverUrl = url;
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (_, __) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'وكلاء مهدي',
        locale: Locale(store.arabic ? 'ar' : 'en'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: bg,
          fontFamily: 'Tajawal',
          colorScheme: const ColorScheme.dark(
              primary: gold, surface: card, onPrimary: Colors.black),
          textTheme: const TextTheme(
            headlineMedium: TextStyle(
                fontSize: 34, fontWeight: FontWeight.bold, color: Colors.white),
            titleLarge: TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white),
            bodyLarge: TextStyle(fontSize: 21, color: Colors.white, height: 1.5),
            bodyMedium: TextStyle(fontSize: 19, color: Color(0xFFDDE6FF), height: 1.5),
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: gold,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(68),
              textStyle: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.bold, fontFamily: 'Tajawal'),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: card,
            hintStyle: const TextStyle(fontSize: 20, color: Colors.white54),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: gold, width: 2)),
          ),
        ),
        home: store.onboarded ? const Home() : const Onboarding(),
      ),
    );
  }
}

String connectText(Agent a) =>
    'اربط نفسك بمركز وكلاء مهدي.\nرابط الربط: ${store.tunnelUrl.isNotEmpty ? store.tunnelUrl : (store.serverUrl.isEmpty ? 'http://IP-تلفون-مهدي:4242' : store.serverUrl)}/mcp\nاسمك: ${a.name}\nرمزك السري: ${a.token}\nلا تشارك رمزك مع أحد.';

Future<void> copyText(BuildContext c, String s, String done) async {
  await Clipboard.setData(ClipboardData(text: s));
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(
        content: Text(done, style: const TextStyle(fontSize: 22)),
        backgroundColor: Colors.green.shade800,
        duration: const Duration(seconds: 3)));
  }
}

bool isMiro(Agent a) => a.id == 'agent-miro' || a.name.trim() == 'ميرو';
ImageProvider agentImage(Agent a) => isMiro(a)
    ? const AssetImage('assets/images/miro_black.webp')
    : AssetImage('assets/images/agent_${a.avatar}.png');

class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  final nameCtl = TextEditingController(text: 'ميرو');
  @override
  Widget build(BuildContext context) {
    final pages = [
      ('أهلاً مهدي 👋', 'هذا مركز وكلائك.\nكل وكلائك بمكان واحد، يراسلون بعضهم وتشوف كلشي.'),
      ('ضيف أول وكيل', 'اكتب اسمه واضغط الزر الكبير.\nراح نجهز له رابط ربط تنسخه بضغطة وحدة.'),
      ('خلصنا ✅', 'انسخ رابط الربط والصقه عند وكيلك.\nبعدها راح يظهر هنا ويكدر يراسل الباقين.'),
    ];
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(
            child: Image.asset('assets/images/hero_network.webp', fit: BoxFit.cover)),
        Container(color: bg.withValues(alpha: .72)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset('assets/images/miro_black.webp', height: 220),
                  const SizedBox(height: 12),
                  Text(pages[step].$1,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 20),
                  Text(pages[step].$2,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 36),
                  if (step == 1)
                    TextField(
                        controller: nameCtl,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 26, color: Colors.white),
                        decoration: const InputDecoration(hintText: 'اسم الوكيل')),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () async {
                      if (step == 0) {
                        setState(() => step = 1);
                      } else if (step == 1) {
                        final a = store.addAgent(
                            nameCtl.text.trim().isEmpty ? 'وكيل' : nameCtl.text.trim());
                        await copyText(context, connectText(a),
                            'اننسخ رابط الربط ✅ الصقه عند وكيلك');
                        setState(() => step = 2);
                      } else {
                        store.onboarded = true;
                        store.save();
                        store.refresh();
                      }
                    },
                    child: Text(step == 0
                        ? 'يلا نبدأ ▶'
                        : step == 1
                            ? '➕ ضيف الوكيل وانسخ الرابط'
                            : 'ادخل المركز 🏠'),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () {
                      store.onboarded = true;
                      store.save();
                      store.refresh();
                    },
                    child: const Text('تخطي، أدخل مباشرة',
                        style: TextStyle(fontSize: 22, color: gold)),
                  ),
                ]),
          ),
        ),
      ]),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBuilder(
          animation: store,
          builder: (_, __) => switch (tab) {
                0 => Dashboard(),
                1 => NetworkMap(),
                2 => MessagesScreen(),
                3 => TasksScreen(),
                _ => MoreScreen(),
              }),
      bottomNavigationBar: NavigationBar(
        height: 86,
        backgroundColor: const Color(0xFF111A3D),
        indicatorColor: gold,
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home, size: 34), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.hub, size: 34), label: 'الخريطة'),
          NavigationDestination(icon: Icon(Icons.chat, size: 34), label: 'الرسائل'),
          NavigationDestination(icon: Icon(Icons.task_alt, size: 34), label: 'المهام'),
          NavigationDestination(icon: Icon(Icons.more_horiz, size: 34), label: 'المزيد'),
        ],
      ),
    );
  }
}

Widget bigCard({required Widget child}) => Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: gold.withValues(alpha: .35), width: 1.5)),
      child: child,
    );

class Dashboard extends StatelessWidget {
  const Dashboard({super.key});
  @override
  Widget build(BuildContext context) {
    final unread = store.messages.where((m) => !m.read).length;
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(20), children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(children: [
            Image.asset('assets/images/hero_network.webp',
                height: 210, width: double.infinity, fit: BoxFit.cover),
            Container(
                height: 210,
                color: bg.withValues(alpha: .45),
                alignment: Alignment.center,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Image.asset('assets/images/miro_black.webp', height: 190),
                  const SizedBox(width: 12),
                  const Text('وكلاء مهدي',
                      style: TextStyle(
                          fontSize: 44, fontWeight: FontWeight.bold, color: Colors.white)),
                ])),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _stat('👥 وكلاء', '${store.agents.length}')),
          const SizedBox(width: 12),
          Expanded(child: _stat('✉️ غير مقروء', '$unread')),
          const SizedBox(width: 12),
          Expanded(child: _stat('✅ مهام', '${store.tasks.length}')),
        ]),
        bigCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              store.serverOn
                  ? '🟢 المركز شغال\n${store.serverUrl}'
                  : '🔴 المركز واقف (افتح التطبيق على الواي فاي)',
              style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 14),
          if (store.tunnelUrl.isNotEmpty) Text('🌐 البوابة الثابتة:\n${store.tunnelUrl}/mcp', style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.copy, size: 30),
            label: const Text('انسخ رابط المركز'),
            onPressed: () =>
                copyText(context, '${store.serverUrl}/mcp', 'اننسخ الرابط ✅'),
          ),
        ])),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          icon: const Icon(Icons.person_add, size: 32),
          label: const Text('➕ ضيف وكيل جديد'),
          onPressed: () => showAddAgent(context),
        ),
        const SizedBox(height: 20),
        Text('وكلائك', style: Theme.of(context).textTheme.titleLarge),
        ...store.agents.map((a) => bigCard(
              child: Row(children: [
                CircleAvatar(
                    radius: 36,
                    backgroundColor: Colors.white,
                    backgroundImage: agentImage(a)),
                const SizedBox(width: 16),
                Expanded(
                    child: Text(
                        '${a.name} ${a.online ? '🟢' : '⚪'}\n${a.role} • أرسل ${a.sent} • قرأ ${a.read}',
                        style: Theme.of(context).textTheme.bodyLarge)),
                IconButton(
                    iconSize: 40,
                    icon: const Icon(Icons.link, color: gold),
                    tooltip: 'انسخ رابط الربط',
                    onPressed: () => copyText(
                        context, connectText(a), 'اننسخ رابط ربط ${a.name} ✅')),
                PopupMenuButton<String>(
                  iconSize: 40,
                  onSelected: (v) {
                    if (v == 'rotate') { a.token = newToken(); store.log('تدوير توكن ${a.name}'); }
                    if (v == 'revoke') { a.token = newToken(); a.online = false; store.log('إلغاء توكن ${a.name}'); }
                    if (v == 'delete') { store.agents.remove(a); store.log('انحذف وكيل ${a.name}'); }
                    store.save(); store.refresh();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rotate', child: Text('🔄 تدوير التوكن', style: TextStyle(fontSize: 22))),
                    PopupMenuItem(value: 'revoke', child: Text('🚫 إلغاء التوكن', style: TextStyle(fontSize: 22))),
                    PopupMenuItem(value: 'delete', child: Text('🗑️ حذف الوكيل', style: TextStyle(fontSize: 22))),
                  ],
                ),
              ]),
            )),
      ]),
    );
  }

  Widget _stat(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration:
            BoxDecoration(color: card, borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 36, fontWeight: FontWeight.bold, color: gold)),
          Text(label, style: const TextStyle(fontSize: 19, color: Colors.white)),
        ]),
      );
}

void showAddAgent(BuildContext context) {
  final ctl = TextEditingController();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF111A3D),
    builder: (c) => Padding(
      padding: EdgeInsets.only(
          left: 24, right: 24, top: 28,
          bottom: MediaQuery.of(c).viewInsets.bottom + 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('اسم الوكيل الجديد',
            style: TextStyle(
                fontSize: 30, fontWeight: FontWeight.bold, color: Colors.white)),
        const SizedBox(height: 18),
        TextField(
            controller: ctl,
            autofocus: true,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, color: Colors.white),
            decoration: const InputDecoration(hintText: 'مثال: ذهب')),
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: () async {
            final a =
                store.addAgent(ctl.text.trim().isEmpty ? 'وكيل جديد' : ctl.text.trim());
            Navigator.pop(c);
            await copyText(
                context, connectText(a), 'انضاف ${a.name} واننسخ رابط ربطه ✅');
          },
          child: const Text('ضيف وانسخ رابط الربط ✅'),
        ),
      ]),
    ),
  );
}

class NetworkMap extends StatelessWidget {
  const NetworkMap({super.key});
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('خريطة الوكلاء 🗺️\nاسحب أي وكيل ورتبه بمزاجك',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white)),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            return Stack(children: [
              Positioned.fill(
                  child: CustomPaint(painter: _LinesPainter())),
              ...store.agents.map((a) {
                final left = a.x * box.maxWidth - 55;
                final top = a.y * box.maxHeight - 55;
                return Positioned(
                  left: left.clamp(0, box.maxWidth - 110),
                  top: top.clamp(0, box.maxHeight - 130),
                  child: GestureDetector(
                    onPanUpdate: (d) {
                      a.x = ((a.x * box.maxWidth + d.delta.dx) / box.maxWidth)
                          .clamp(.05, .95);
                      a.y = ((a.y * box.maxHeight + d.delta.dy) / box.maxHeight)
                          .clamp(.05, .92);
                      store.refresh();
                    },
                    onPanEnd: (_) => store.save(),
                    onTap: () => copyText(
                        context, connectText(a), 'اننسخ رابط ربط ${a.name} ✅'),
                    child: Column(children: [
                      CircleAvatar(
                          radius: 46,
                          backgroundColor: gold,
                          child: CircleAvatar(
                              radius: 42,
                              backgroundColor: Colors.white,
                              backgroundImage: agentImage(a))),
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(14)),
                        child: Text('${a.name} • ${a.sent}/${a.read}',
                            style:
                                const TextStyle(fontSize: 20, color: Colors.white)),
                      ),
                    ]),
                  ),
                );
              }),
            ]);
          }),
        ),
      ]),
    );
  }
}

class _LinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = const Color(0xFF50C8FF).withValues(alpha: .55)
      ..strokeWidth = 3;
    final pts =
        store.agents.map((a) => Offset(a.x * s.width, a.y * s.height)).toList();
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        canvas.drawLine(pts[i], pts[j], paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}


/// Gateway pull card: owner-password login (once) + refresh. Without this
/// the app only ever showed local data and gateway messages were invisible.
class GatewaySyncCard extends StatefulWidget {
  const GatewaySyncCard({super.key});
  @override
  State<GatewaySyncCard> createState() => _GatewaySyncCardState();
}

class _GatewaySyncCardState extends State<GatewaySyncCard> {
  final pwCtl = TextEditingController();
  bool busy = false;
  String status = '';

  @override
  void initState() {
    super.initState();
    if (store.gatewaySession.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _run(() => syncTunnel(store)));
    }
  }

  Future<void> _run(Future<String> Function() action) async {
    if (busy) return;
    setState(() { busy = true; status = 'دا أسحب من البوابة… انتظر مهدي'; });
    final msg = await action();
    if (!mounted) return;
    setState(() { busy = false; status = msg; });
  }

  @override
  Widget build(BuildContext context) {
    return bigCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('🌐 رسائل ومهام البوابة',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: gold)),
        const SizedBox(height: 10),
        if (store.gatewaySession.isEmpty) ...[
          const Text('ادخل كلمة سر البوابة مرة وحدة، وبعدها الرسائل تنسحب وحدها. كلمة السر ما تنحفظ، بس جلسة الدخول.',
              style: TextStyle(fontSize: 20, color: Colors.white)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('gateway-password'),
            controller: pwCtl,
            obscureText: true,
            style: const TextStyle(fontSize: 24, color: Colors.white),
            decoration: const InputDecoration(hintText: 'كلمة سر البوابة'),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('gateway-login'),
            icon: busy
                ? const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(color: Colors.black))
                : const Icon(Icons.login, size: 32),
            label: Text(busy ? 'دا يشتغل… انتظر' : 'ادخل واسحب الرسائل ✅'),
            onPressed: busy ? null : () => _run(() => gatewayLoginAndSync(store, pwCtl.text)),
          ),
        ] else
          ElevatedButton.icon(
            key: const ValueKey('gateway-refresh'),
            icon: busy
                ? const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(color: Colors.black))
                : const Icon(Icons.refresh, size: 32),
            label: Text(busy ? 'دا يشتغل… انتظر' : '🔄 حدّث من البوابة'),
            onPressed: busy ? null : () => _run(() => syncTunnel(store)),
          ),
        if (status.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(status,
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: status.startsWith('تمت') ? Colors.greenAccent : Colors.orangeAccent)),
        ],
      ]),
    );
  }
}

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final ctl = TextEditingController();
  String to = 'ch-main';
  @override
  Widget build(BuildContext context) {
    final targets = <String, String>{
      for (final c in store.channels) c.id: '📢 ${c.name} (الكل)',
      for (final a in store.agents) a.id: a.name,
    };
    if (!targets.containsKey(to) && targets.isNotEmpty) to = targets.keys.first;
    return SafeArea(
      child: Column(children: [
        const Padding(
            padding: EdgeInsets.all(20),
            child: Text('الرسائل 💬',
                style: TextStyle(
                    fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white))),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: GatewaySyncCard()),
        Expanded(
          child: store.messages.isEmpty
              ? const Center(
                  child: Text('ماكو رسائل بعد\nابعت أول رسالة بالأسفل 👇',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 24, color: Colors.white70)))
              : ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: store.messages
                      .map((m) => bigCard(
                              child: Row(children: [
                            Expanded(child: Text(
                            '${store.agentName(m.from)} ← ${store.agentName(m.to)} ${m.read ? '✓✓' : '• جديد'}\n${m.text}',
                            style: Theme.of(context).textTheme.bodyLarge,
                            )),
                            IconButton(iconSize: 36, icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () { store.messages.remove(m); store.save(); store.refresh(); }),
                          ])))
                      .toList(),
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Wrap(
              spacing: 10,
              children: targets.entries
                  .map((e) => ChoiceChip(
                        label: Text(e.value, style: const TextStyle(fontSize: 20)),
                        selected: to == e.key,
                        selectedColor: gold,
                        onSelected: (_) => setState(() => to = e.key),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: ctl,
                      style: const TextStyle(fontSize: 22, color: Colors.white),
                      decoration:
                          const InputDecoration(hintText: 'اكتب رسالتك هنا'))),
              const SizedBox(width: 12),
              SizedBox(
                width: 110,
                child: ElevatedButton(
                  onPressed: () {
                    if (ctl.text.trim().isEmpty) return;
                    store.send('mahdi', to, ctl.text.trim());
                    ctl.clear();
                  },
                  child: const Text('ابعت'),
                ),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class TasksScreen extends StatelessWidget {
  const TasksScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('المهام ✅',
            style: TextStyle(
                fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
        const SizedBox(height: 16),
        const GatewaySyncCard(),
        ElevatedButton.icon(
          icon: const Icon(Icons.add_task, size: 32),
          label: const Text('مهمة جديدة'),
          onPressed: () {
            final ctl = TextEditingController();
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: const Color(0xFF111A3D),
              builder: (c) => Padding(
                padding: EdgeInsets.only(
                    left: 24,
                    right: 24,
                    top: 28,
                    bottom: MediaQuery.of(c).viewInsets.bottom + 28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: ctl,
                      autofocus: true,
                      style: const TextStyle(fontSize: 26, color: Colors.white),
                      decoration: const InputDecoration(hintText: 'شنو المهمة؟')),
                  const SizedBox(height: 18),
                  ElevatedButton(
                      onPressed: () {
                        store.tasks.insert(
                            0,
                            TaskItem(
                                newId('task'),
                                ctl.text.trim().isEmpty ? 'مهمة' : ctl.text.trim(),
                                store.agents.isNotEmpty
                                    ? store.agents.first.name
                                    : ''));
                        store.log('مهمة جديدة: ${ctl.text}');
                        store.save();
                        store.refresh();
                        Navigator.pop(c);
                      },
                      child: const Text('ضيف المهمة ✅')),
                ]),
              ),
            );
          },
        ),
        ...store.tasks.map((t) => bigCard(
              child: Row(children: [
                Expanded(
                    child: Text('${t.title}\n👤 ${t.assignee} • ${t.status}',
                        style: Theme.of(context).textTheme.bodyLarge)),
                IconButton(
                    iconSize: 42,
                    icon: Icon(
                        t.status == 'خلصت'
                            ? Icons.check_circle
                            : Icons.play_circle,
                        color: gold),
                    onPressed: () {
                      t.status = t.status == 'خلصت' ? 'دا يشتغل' : 'خلصت';
                      store.save();
                      store.refresh();
                    }),
                PopupMenuButton<String>(
                  iconSize: 40,
                  onSelected: (v) {
                    if (v == 'retry') t.status = 'دا يشتغل';
                    if (v == 'cancel') t.status = 'ملغاة';
                    if (v == 'delete') store.tasks.remove(t);
                    store.save(); store.refresh();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'retry', child: Text('🔁 إعادة محاولة', style: TextStyle(fontSize: 22))),
                    PopupMenuItem(value: 'cancel', child: Text('⛔ إلغاء', style: TextStyle(fontSize: 22))),
                    PopupMenuItem(value: 'delete', child: Text('🗑️ حذف', style: TextStyle(fontSize: 22))),
                  ],
                ),
              ]),
            )),
      ]),
    );
  }
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget tile(String title, String sub, IconData icon, VoidCallback onTap) =>
        bigCard(
            child: Material(
                color: Colors.transparent,
                child: ListTile(
          leading: Icon(icon, size: 44, color: gold),
          title: Text(title,
              style: const TextStyle(
                  fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white)),
          subtitle:
              Text(sub, style: const TextStyle(fontSize: 19, color: Colors.white70)),
          trailing: const Icon(Icons.arrow_back_ios, color: gold, size: 30),
          onTap: onTap,
        )));
    void page(String title, Widget Function() body) => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => Scaffold(
                  appBar: AppBar(
                      title: Text(title, style: const TextStyle(fontSize: 28)),
                      backgroundColor: const Color(0xFF111A3D)),
                  body:
                      AnimatedBuilder(animation: store, builder: (_, __) => body()),
                )));
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('المزيد ⚙️',
            style: TextStyle(
                fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
        tile('القنوات 📢', 'رسالة وحدة توصل للكل', Icons.campaign, () {
          page(
              'القنوات',
              () => ListView(padding: const EdgeInsets.all(20), children: [
                ElevatedButton(
                    onPressed: () {
                      store.channels.add(Channel(
                          newId('ch'),
                          'قناة ${store.channels.length + 1}',
                          store.agents.map((a) => a.id).toList()));
                      store.save();
                      store.refresh();
                    },
                    child: const Text('➕ قناة جديدة')),
                ...store.channels.map((c) => bigCard(
                    child: Row(children: [
                      Expanded(child: Text('📢 ${c.name}\nالأعضاء: ${c.members.length}',
                        style: Theme.of(context).textTheme.bodyLarge)),
                      IconButton(iconSize: 38, icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () { store.channels.remove(c); store.save(); store.refresh(); }),
                    ]))),
              ]));
        }),
        tile('قواعد الحماية 🛡️', 'شنو مسموح وشنو ممنوع', Icons.shield, () {
          page(
              'الحماية',
              () => ListView(padding: const EdgeInsets.all(20), children: [
                ...store.guardrails.entries.map((e) => bigCard(
                        child: Material(color: Colors.transparent, child: SwitchListTile(
                      title: Text(e.key,
                          style: const TextStyle(fontSize: 24, color: Colors.white)),
                      value: e.value,
                      activeThumbColor: gold,
                      onChanged: (v) {
                        store.guardrails[e.key] = v;
                        store.log('حماية «${e.key}»: ${v ? 'مفعلة' : 'موقوفة'}');
                        store.save();
                        store.refresh();
                      },
                    )))),
              ]));
        }),
        tile('المهارات 🎯', 'كل وكيل شنو يعرف يسوي', Icons.psychology, () {
          page(
              'المهارات',
              () => ListView(padding: const EdgeInsets.all(20), children: [
                Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: store.skills
                        .map((s) => Chip(
                            label: Text(s, style: const TextStyle(fontSize: 24)),
                            backgroundColor: card))
                        .toList()),
                const SizedBox(height: 20),
                ...store.agents.map((a) => bigCard(
                    child: Text(
                        '${a.name}: ${a.skills.isEmpty ? 'بدون مهارات بعد' : a.skills.join('، ')}',
                        style: Theme.of(context).textTheme.bodyLarge))),
              ]));
        }),
        tile('سجل النشاط 📜', 'منو سوّى شنو ومتى', Icons.history, () {
          page(
              'سجل النشاط',
              () => ListView(
                  padding: const EdgeInsets.all(20),
                  children: store.audit
                      .map((s) => bigCard(
                          child:
                              Text(s, style: Theme.of(context).textTheme.bodyLarge)))
                      .toList()));
        }),
        tile('الموصلات 🔌', 'OpenAI وClaude وGemini وغيرها', Icons.cable, () {
          page('الموصلات', () => ConnectorsPage());
        }),
        tile('الملفات والروابط 🔗', 'روابط ملفات تنتهي بعد ساعة', Icons.folder,
            () {
          page(
              'الملفات',
              () => ListView(padding: const EdgeInsets.all(20), children: [
                const Text(
                    'الوكلاء يكدرون يرفعون ملفات عبر المركز، وكل ملف له رابط سري ينتهي بعد ساعة حتى ما ينتشر.',
                    style: TextStyle(fontSize: 22, color: Colors.white)),
                const SizedBox(height: 20),
                ElevatedButton(
                    onPressed: () {
                      final exp = DateTime.now()
                          .add(const Duration(hours: 1))
                          .millisecondsSinceEpoch;
                      final sig = base64Url
                          .encode(utf8.encode('$exp-${Random().nextInt(999999)}'));
                      copyText(
                          context,
                          '${store.serverUrl}/api/files/demo/download?exp=$exp&sig=$sig',
                          'اننسخ رابط ملف تجريبي ✅');
                    },
                    child: const Text('انسخ رابط ملف تجريبي')),
              ]));
        }),
        tile('مساحة العمل والدعوة 🏠', store.workspace, Icons.workspaces, () {
          copyText(context, 'انضم لمركز وكلاء مهدي: ${store.tunnelUrl.isNotEmpty ? store.tunnelUrl : store.serverUrl}/mcp', 'اننسخت الدعوة ✅');
        }),
        tile(store.arabic ? 'English 🌐' : 'العربية 🌐',
            store.arabic ? 'Switch language' : 'بدّل اللغة', Icons.language, () {
          store.arabic = !store.arabic;
          store.save();
          store.refresh();
        }),
        tile('تحديث التطبيق 🔄', 'نزّل أحدث نسخة، بياناتك تبقى', Icons.system_update,
            () async {
          final ok = await store.openUpdate();
          if (!ok && context.mounted) {
            copyText(
                context,
                'https://github.com/husseinbhaa2027-blip/mahdi-agent-relay-pro/releases/latest/download/Mahdi-Agent-Relay-Pro.apk',
                'اننسخ رابط التحديث ✅');
          }
        }),
        tile('نسخة احتياطية 💾', 'انسخ كل بياناتك', Icons.backup, () {
          copyText(context, jsonEncode(store.exportJson()),
              'اننسخت النسخة الاحتياطية ✅');
        }),
      ]),
    );
  }
}


class ConnectorsPage extends StatefulWidget {
  const ConnectorsPage({super.key});
  @override
  State<ConnectorsPage> createState() => _ConnectorsPageState();
}

class _ConnectorsPageState extends State<ConnectorsPage> {
  bool busy = false;
  String status = '';

  Future<void> _publish() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = 'دا أنشر البوابة… انتظر مهدي';
    });
    final msg = await publishCloudflare(store, onProgress: (m) {
      if (mounted) setState(() => status = m);
    });
    if (!mounted) return;
    setState(() {
      busy = false;
      status = msg;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 22)),
        backgroundColor:
            msg.startsWith('اننشرت') ? Colors.green.shade800 : Colors.red.shade800,
        duration: const Duration(seconds: 6)));
  }

  Future<void> _sync() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = 'دا أزامن ويا البوابة… انتظر مهدي';
    });
    final msg = await syncTunnel(store);
    if (!mounted) return;
    setState(() {
      busy = false;
      status = msg;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 22)),
        backgroundColor:
            msg.startsWith('تمت') ? Colors.green.shade800 : Colors.red.shade800,
        duration: const Duration(seconds: 6)));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(20), children: [
      const Text(
          'المفاتيح تنكتب هنا داخل التطبيق بس، لا تدزها لأحد بالمحادثة.',
          style: TextStyle(fontSize: 21, color: gold)),
      const SizedBox(height: 16),
      ...store.connectors.keys.map((k) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextFormField(
              key: ValueKey('connector-$k'),
              initialValue: store.connectors[k],
              obscureText: true,
              style: const TextStyle(fontSize: 22, color: Colors.white),
              decoration: InputDecoration(
                  labelText: k,
                  hintText: 'الصق المفتاح هنا',
                  suffixIcon: (store.connectors[k] ?? '').isNotEmpty
                      ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                      : null,
                  helperText: (store.connectors[k] ?? '').isNotEmpty
                      ? 'محفوظ ✅'
                      : 'ينحفظ تلقائياً من تكتب'),
              onChanged: (v) {
                store.connectors[k] = v.trim();
                store.save();
                setState(() {});
              },
              onFieldSubmitted: (v) {
                store.connectors[k] = v.trim();
                store.log('انحفظ موصل $k');
                store.save();
                store.refresh();
                setState(() {});
              },
            ),
          )),
      const SizedBox(height: 10),
      const GatewaySyncCard(),
      const SizedBox(height: 12),
      ElevatedButton.icon(
        key: const ValueKey('publish-gateway'),
        icon: busy
            ? const SizedBox(
                width: 30, height: 30, child: CircularProgressIndicator(color: Colors.black))
            : const Icon(Icons.cloud_upload, size: 32),
        label: Text(busy ? 'دا يشتغل… انتظر' : '🚀 انشر بوابة Cloudflare الثابتة'),
        onPressed: busy ? null : _publish,
      ),
      const SizedBox(height: 12),
      ElevatedButton.icon(
        key: const ValueKey('sync-gateway'),
        icon: const Icon(Icons.sync, size: 32),
        label: const Text('🔄 زامن ويا البوابة'),
        onPressed: busy ? null : _sync,
      ),
      if (status.isNotEmpty)
        bigCard(
            child: SelectableText(status,
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white))),
      if (store.tunnelUrl.isNotEmpty) ...[
        bigCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('🌐 رابط البوابة الثابت:',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: gold)),
          const SizedBox(height: 8),
          SelectableText('${store.tunnelUrl}/mcp',
              style: const TextStyle(fontSize: 24, color: Colors.white)),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('copy-gateway'),
            icon: const Icon(Icons.copy, size: 30),
            label: const Text('انسخ رابط البوابة'),
            onPressed: () =>
                copyText(context, '${store.tunnelUrl}/mcp', 'اننسخ رابط البوابة ✅'),
          ),
        ])),
      ],
    ]);
  }
}
