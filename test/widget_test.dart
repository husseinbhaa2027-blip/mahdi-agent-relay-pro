import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mahdi_agent_relay/main.dart';
import 'package:mahdi_agent_relay/store.dart';

void resetStore() {
  store.agents = [
    Agent('agent-miro', 'ميرو', 'agt_miro', 'المساعد الرئيسي', avatar: 0, x: .5, y: .3),
    Agent('agent-kooki', 'كوكي', 'agt_kooki', 'فيديو', avatar: 1, x: .22, y: .68),
  ];
  store.messages = [Msg('msg-1', 'agent-kooki', 'agent-miro', 'رسالة اختبار')];
  store.tasks = [TaskItem('task-1', 'مهمة اختبار', 'كوكي', status: 'دا يشتغل')];
  store.channels = [Channel('ch-main', 'الكل', ['agent-miro', 'agent-kooki'])];
  store.audit = ['بداية الاختبار'];
  store.connectors = {'OpenAI': '', 'Claude': '', 'Gemini': '', 'Webhook': '', 'Cloudflare': ''};
  store.guardrails = {
    'منع الروابط الخارجية': true,
    'حد الرسائل بالساعة': true,
    'تأكيد قبل الحذف': true,
    'منع الدفع بدون موافقة مهدي': true,
  };
  store.onboarded = false;
  store.arabic = true;
  store.serverOn = true;
  store.serverUrl = 'http://127.0.0.1:4242';
  store.tunnelUrl = '';
  store.gatewaySession = '';
}

Future<void> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const App());
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.textContaining(text).first;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetStore();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('mahdi/relay'), (call) async {
      if (call.method == 'filesDir') return null;
      return true;
    });
  });

  testWidgets('onboarding buttons + black miro model', (tester) async {
    await pumpApp(tester);
    expect(find.textContaining('أهلاً مهدي'), findsOneWidget);
    final images = tester.widgetList<Image>(find.byType(Image));
    expect(
        images.any((i) =>
            i.image is AssetImage &&
            (i.image as AssetImage).assetName == 'assets/images/miro_black.webp'),
        isTrue);
    await tapText(tester, 'يلا نبدأ');
    await tester.enterText(find.byType(TextField).first, 'ذهب');
    await tapText(tester, 'ضيف الوكيل وانسخ الرابط');
    expect(store.agents.any((a) => a.name == 'ذهب'), isTrue);
    await tapText(tester, 'ادخل المركز');
    expect(find.textContaining('وكلاء مهدي'), findsWidgets);
    expect(find.textContaining('ميرو'), findsWidgets);
  });

  testWidgets('skip onboarding button', (tester) async {
    await pumpApp(tester);
    await tapText(tester, 'تخطي');
    expect(store.onboarded, isTrue);
    expect(find.textContaining('وكلائك'), findsOneWidget);
  });

  testWidgets('dashboard, map, messages, tasks buttons', (tester) async {
    store.onboarded = true;
    await pumpApp(tester);

    // Dashboard copy + add agent
    await tapText(tester, 'انسخ رابط المركز');
    await tester.pump(const Duration(seconds: 4));
    await tapText(tester, 'ضيف وكيل جديد');
    await tester.enterText(find.byType(TextField).first, 'شهاب');
    await tapText(tester, 'ضيف وانسخ رابط الربط');
    expect(store.agents.any((a) => a.name == 'شهاب'), isTrue);
    await tester.pump(const Duration(seconds: 4));

    // Agent link icon + popup rotate
    await tester.tap(find.byIcon(Icons.link).first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    final oldToken = store.agents.first.token;
    await tester.ensureVisible(find.byType(PopupMenuButton<String>).first);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'تدوير التوكن');
    expect(store.agents.first.token, isNot(oldToken));

    // Map tab + tap agent copies link
    await tapText(tester, 'الخريطة');
    expect(find.textContaining('خريطة الوكلاء'), findsOneWidget);
    await tester.tap(find.textContaining('ميرو').first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));

    // Messages tab: gateway card asks for password, empty login errors clearly
    await tapText(tester, 'الرسائل');
    expect(find.byKey(const ValueKey('gateway-password')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('gateway-login')));
    await tester.pumpAndSettle();
    expect(find.textContaining('اكتب كلمة سر البوابة أولاً'), findsOneWidget);

    // chip, send, delete
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'سلام مهدي');
    await tapText(tester, 'ابعت');
    expect(store.messages.any((m) => m.text == 'سلام مهدي'), isTrue);
    final before = store.messages.length;
    await tester.tap(find.byIcon(Icons.delete).first);
    await tester.pumpAndSettle();
    expect(store.messages.length, before - 1);

    // Tasks tab: add, toggle, retry, cancel, delete
    await tapText(tester, 'المهام');
    await tapText(tester, 'مهمة جديدة');
    await tester.enterText(find.byType(TextField).last, 'مهمة جديدة للاختبار');
    await tapText(tester, 'ضيف المهمة');
    expect(store.tasks.any((t) => t.title == 'مهمة جديدة للاختبار'), isTrue);
    expect(find.textContaining('مهمة جديدة للاختبار'), findsOneWidget);
    await tester.ensureVisible(find.byIcon(Icons.play_circle).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_circle).first);
    await tester.pumpAndSettle();
    expect(store.tasks.first.status, 'خلصت');
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'إعادة محاولة');
    expect(store.tasks.first.status, 'دا يشتغل');
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'إلغاء');
    expect(store.tasks.first.status, 'ملغاة');
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'حذف');
    expect(store.tasks.any((t) => t.title == 'مهمة جديدة للاختبار'), isFalse);
  });

  testWidgets('more screen: every tile and gateway feedback', (tester) async {
    store.onboarded = true;
    await pumpApp(tester);
    await tapText(tester, 'المزيد');

    // Channels add + delete
    await tapText(tester, 'القنوات');
    final chBefore = store.channels.length;
    await tapText(tester, 'قناة جديدة');
    expect(store.channels.length, chBefore + 1);
    await tester.tap(find.byIcon(Icons.delete).last);
    await tester.pumpAndSettle();
    expect(store.channels.length, chBefore);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // Guardrails switch
    await tapText(tester, 'قواعد الحماية');
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(store.guardrails.values.first, isFalse);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // Skills + audit pages open
    await tapText(tester, 'المهارات');
    expect(find.textContaining('كتابة'), findsWidgets);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'سجل النشاط');
    expect(find.textContaining('بداية الاختبار'), findsOneWidget);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // Connectors: publish without token shows clear error, sync without gateway too
    await tapText(tester, 'الموصلات');
    await tester.ensureVisible(find.byKey(const ValueKey('publish-gateway')));
    await tester.tap(find.byKey(const ValueKey('publish-gateway')));
    await tester.pumpAndSettle();
    expect(find.textContaining('حط توكن Cloudflare أولاً'), findsWidgets);
    await tester.pump(const Duration(seconds: 7));
    await tester.ensureVisible(find.byKey(const ValueKey('sync-gateway')));
    await tester.tap(find.byKey(const ValueKey('sync-gateway')));
    await tester.pumpAndSettle();
    expect(find.textContaining('انشر البوابة أولاً'), findsWidgets);
    await tester.pump(const Duration(seconds: 7));

    // Typing a Cloudflare key saves it and shows saved mark
    await tester.ensureVisible(find.byKey(const ValueKey('connector-Cloudflare')));
    await tester.enterText(
        find.byKey(const ValueKey('connector-Cloudflare')), 'test-token-value');
    await tester.pumpAndSettle();
    expect(store.connectors['Cloudflare'], 'test-token-value');
    expect(find.textContaining('محفوظ'), findsWidgets);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // Files demo link
    await tapText(tester, 'الملفات والروابط');
    await tapText(tester, 'انسخ رابط ملف تجريبي');
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // Workspace invite, language toggle, update, backup
    await tapText(tester, 'مساحة العمل والدعوة');
    await tester.pump(const Duration(seconds: 4));
    await tapText(tester, 'English');
    expect(store.arabic, isFalse);
    await tapText(tester, 'العربية');
    expect(store.arabic, isTrue);
    await tapText(tester, 'تحديث التطبيق');
    await tapText(tester, 'نسخة احتياطية');
    await tester.pump(const Duration(seconds: 4));
  });
}
