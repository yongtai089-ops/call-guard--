import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'subscription_panel.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://fqrcycsthmnwhvkmzowy.supabase.co');
const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY', defaultValue: 'sb_publishable_5OX1L-X4XG5lbzQ-_39rag_GjmrJ0Sg');

const authRedirectUrl = 'jp.callguard.app://auth-callback';

const callGuardChannel = MethodChannel('jp.callguard/native');

bool isModerationPermissionError(Object error) =>
    error is PostgrestException && error.code == '42501';

Future<void> refreshCallCache() async {
  try {
    // Fetch in small pages because Supabase projects commonly enforce a
    // server-side row cap lower than the total local cache limit.
    const pageSize = 500;
    const maxRows = 5000;
    final numbers = <String>{};
    for (var offset = 0; offset < maxRows; offset += pageSize) {
      final rows = await Supabase.instance.client.from('published_reports')
        .select('phone_number')
        .order('created_at', ascending: false)
        .range(offset, offset + pageSize - 1);
      for (final row in rows) {
        final number = normalizePhone(row['phone_number'].toString());
        if (number.length >= 7 && number.length <= 20) {
          numbers.add(number);
        }
      }
      if (rows.length < pageSize || numbers.length >= maxRows) break;
    }
    await callGuardChannel.invokeMethod('updateCallCache', numbers.toList());
  } catch (_) {
    // Keep the last successfully synchronized on-device cache when offline
    // or when a page fails; never replace a good cache with partial results.
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  runApp(const CallGuardApp());
}

class CallGuardScrollBehavior extends MaterialScrollBehavior {
  const CallGuardScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const ClampingScrollPhysics();
}

class CallGuardApp extends StatelessWidget {
  const CallGuardApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Call Guard',
    debugShowCheckedModeBanner: false,
    scrollBehavior: const CallGuardScrollBehavior(),
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF101827),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF67D5FF), brightness: Brightness.dark),
      cardTheme: CardThemeData(color: const Color(0xFF202E43), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFF202E43),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
    ),
    home: const MainShell(),
  );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}
class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int index = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshCallCache();
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshCallCache();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Row(children: [
      Icon(Icons.shield_outlined, color: Color(0xFF67D5FF)), SizedBox(width: 10),
      Text('Call Guard', style: TextStyle(fontWeight: FontWeight.w800)),
    ])),
    body: IndexedStack(index: index, children: const [SearchPage(), ReportPage(), HistoryPage(), AccountPage()]),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (v) => setState(() => index = v),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.search), label: '番号検索'),
        NavigationDestination(icon: Icon(Icons.campaign_outlined), label: '情報投稿'),
        NavigationDestination(icon: Icon(Icons.history), label: '投稿履歴'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'アカウント'),
      ],
    ),
  );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}
class _SearchPageState extends State<SearchPage> {
  final phone = TextEditingController();
  bool loading = false;
  bool searched = false;
  String? error;
  List<Map<String, dynamic>> results = [];
  @override
  void dispose() { phone.dispose(); super.dispose(); }

  Future<void> search() async {
    if (loading) return;
    final number = normalizePhone(phone.text);
    if (number.length < 7 || number.length > 20) {
      setState(() => error = '電話番号を確認してください。'); return;
    }
    setState(() { loading = true; error = null; searched = true; results = []; });
    try {
      final rows = await Supabase.instance.client.from('published_reports')
        .select('id,phone_number,category,description,company_name,created_at')
        .inFilter('phone_number', phoneSearchVariants(number)).order('created_at', ascending: false).limit(50);
      if (!mounted) return;
      setState(() => results = List<Map<String, dynamic>>.from(rows));
    } catch (_) {
      if (mounted) setState(() => error = '検索に失敗しました。通信状況を確認してください。');
    } finally { if (mounted) setState(() => loading = false); }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
    const IntroPanel(),
    const SizedBox(height: 16),
    Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('電話番号を検索', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      TextField(controller: phone, keyboardType: TextInputType.phone, textInputAction: TextInputAction.search,
        onSubmitted: (_) => search(), decoration: const InputDecoration(hintText: '電話番号を入力', prefixIcon: Icon(Icons.phone))),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: loading ? null : search,
        icon: loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search),
        label: const Text('検索する')),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
      if (searched && !loading && error == null) ...[
        const SizedBox(height: 14),
        if (results.isEmpty) const Notice(title: '承認済みの報告は見つかりませんでした', detail: '報告がない番号でも安全とは限りません。')
        else ...[
          Notice(title: '報告情報が見つかりました', detail: '報告件数：${results.length}件', warning: true),
          ...results.map((r) => ReportCard(row: r)),
        ],
      ],
    ]))),
    const SizedBox(height: 10),
    const Text('検索結果は利用者からの報告に基づきます。内容の正確性や番号の安全性を保証するものではありません。',
      style: TextStyle(color: Colors.white60, fontSize: 12)),
  ]);
}

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}
class _ReportPageState extends State<ReportPage> {
  final phone = TextEditingController();
  final details = TextEditingController();
  String category = '営業電話';
  String? message;
  bool sending = false;
  bool success = false;
  static const categories = ['営業電話', '詐欺の疑い', '無言電話', 'しつこい勧誘', 'その他'];
  @override
  void dispose() { phone.dispose(); details.dispose(); super.dispose(); }

  Future<void> submit() async {
    if (sending) return;
    final number = normalizePhone(phone.text);
    final description = details.text.trim();
    if (number.length < 7 || number.length > 20) {
      setState(() { message = '電話番号を確認してください。'; success = false; }); return;
    }
    if (description.length > 1000) {
      setState(() { message = '説明は1000文字以内で入力してください。'; success = false; }); return;
    }
    setState(() { sending = true; message = null; });
    try {
      final user = Supabase.instance.client.auth.currentUser;
      await Supabase.instance.client.from('reports').insert(
        buildReportInsertPayload(
          phoneNumber: number,
          category: category,
          description: description,
          userId: user?.id,
        ),
      );
      if (!mounted) return;
      setState(() { success = true; message = '報告を受け付けました。審査・承認後に検索結果へ表示されます。'; phone.clear(); details.clear(); });
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          success = false;
          message = reportSubmissionError(e.message);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          success = false;
          message = '送信できませんでした。通信状況を確認してください。';
        });
      }
    } finally { if (mounted) setState(() => sending = false); }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
    Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('迷惑電話を報告', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('投稿内容は審査待ちとして保存され、承認後に公開されます。', style: TextStyle(color: Colors.white70)),
      const SizedBox(height: 14),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: '電話番号', prefixIcon: Icon(Icons.phone))),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: category, decoration: const InputDecoration(labelText: '報告カテゴリ'),
        items: categories.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) { if (v != null) setState(() => category = v); }),
      const SizedBox(height: 12),
      TextField(controller: details, maxLength: 1000, maxLines: 5,
        decoration: const InputDecoration(labelText: '電話の内容（任意）', hintText: '個人名・住所などの個人情報は入力しないでください。')),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: sending ? null : submit,
        icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
        label: const Text('報告を送信'))),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(title: message!, warning: !success)),
    ]))),
  ]);
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}
class _HistoryPageState extends State<HistoryPage> {
  Future<void> deleteOwnReport(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('投稿を削除しますか？'),
        content: const Text('この投稿を削除します。承認済みの場合、公開検索結果からも削除されます。この操作は取り消せません。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除する')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    try {
      final deleted = await Supabase.instance.client.from('reports')
        .delete().eq('id', id).eq('user_id', user.id).select('id');
      if (!mounted) return;
      if (deleted.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('削除できませんでした。ログイン状態を確認してください。')),
        );
        return;
      }
      await refreshCallCache();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('投稿を削除しました。')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('削除に失敗しました。通信状況を確認してください。')),
        );
      }
    }
  }

  Future<List<Map<String, dynamic>>> load() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return [];
    final rows = await Supabase.instance.client.from('reports')
      .select('id,phone_number,category,description,status,created_at')
      .eq('user_id', user.id).order('created_at', ascending: false).limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder: (context, authSnapshot) {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) {
        return const Center(child: Padding(padding: EdgeInsets.all(28),
          child: Notice(title: '履歴を見るにはログインしてください', detail: 'ログインすると自分の投稿と審査状況を確認できます。')));
      }
      return FutureBuilder<List<Map<String, dynamic>>>(
        key: ValueKey(user.id),
        future: load(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return const Center(child: Text('履歴を読み込めませんでした。'));
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) return RefreshIndicator(
            onRefresh: () async { if (mounted) setState(() {}); },
            child: ListView(children: const [SizedBox(height: 180), Center(child: Text('投稿履歴はまだありません。'))]));
          return RefreshIndicator(onRefresh: () async { if (mounted) setState(() {}); },
            child: ListView.builder(padding: const EdgeInsets.all(18), itemCount: rows.length,
              itemBuilder: (_, i) {
                final id = (rows[i]['id'] as num).toInt();
                return Column(children: [
                  ReportCard(row: rows[i], showStatus: true),
                  Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: () => deleteOwnReport(id),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('この投稿を削除'),
                  )),
                ]);
              }));
        });
    });
}

class CallProtectionPanel extends StatefulWidget {
  const CallProtectionPanel({super.key});
  @override
  State<CallProtectionPanel> createState() => _CallProtectionPanelState();
}
class _CallProtectionPanelState extends State<CallProtectionPanel> with WidgetsBindingObserver {
  bool supported = false;
  bool enabled = false;
  bool notificationsEnabled = true;
  bool busy = true;
  bool postRoleSetupDone = false;
  String status = '端末の対応状況を確認しています。';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    checkStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkStatus().then((_) async {
        if (enabled && !postRoleSetupDone) {
          postRoleSetupDone = true;
          await callGuardChannel.invokeMethod('requestNotificationPermission');
          await refreshCallCache();
        }
      });
    }
  }

  Future<void> checkStatus() async {
    try {
      final ok = await callGuardChannel.invokeMethod<bool>('isCallScreeningSupported') ?? false;
      final held = ok ? (await callGuardChannel.invokeMethod<bool>('hasCallScreeningRole') ?? false) : false;
      final notificationAccess = await callGuardChannel.invokeMethod<bool>('hasNotificationPermission') ?? false;
      if (!mounted) return;
      setState(() {
        supported = ok;
        enabled = held;
        notificationsEnabled = notificationAccess;
        busy = false;
        status = !ok ? 'この端末では着信識別機能を利用できません。' :
          !held ? '着信識別を使うには、Androidの確認画面でCall Guardを選択してください。' :
          !notificationAccess ? '着信識別は有効ですが、通知が許可されていません。通知を許可すると警告を受け取れます。' :
          '着信識別は有効です。承認済み報告データを使って警告します。';
      });
    } catch (_) {
      if (mounted) setState(() { busy = false; status = '着信識別の状態を確認できませんでした。'; });
    }
  }

  Future<void> enable() async {
    setState(() => busy = true);
    try {
      await callGuardChannel.invokeMethod('requestCallScreeningRole');
    } catch (_) {
      // The user may cancel the Android system confirmation dialog.
    }
    await checkStatus();
  }

  Future<void> requestNotifications() async {
    setState(() => busy = true);
    try {
      await callGuardChannel.invokeMethod<bool>('requestNotificationPermission');
    } catch (_) {
      // Permission may be denied or unavailable on this Android version.
    }
    await checkStatus();
  }

  Future<void> sync() async {
    setState(() => busy = true);
    await refreshCallCache();
    await checkStatus();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(18), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.phone_callback, color: Color(0xFF67D5FF)),
          SizedBox(width: 9),
          Text('着信時の迷惑電話識別', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 8),
        Text(status, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: busy || !supported || enabled ? null : enable,
            icon: const Icon(Icons.shield_outlined),
            label: Text(enabled ? '有効化済み' : '着信識別を有効にする'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : sync,
            icon: const Icon(Icons.sync),
            label: const Text('識別データを更新'),
          ),
          if (enabled && !notificationsEnabled)
            OutlinedButton.icon(
              onPressed: busy ? null : requestNotifications,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('通知を許可する'),
            ),
        ]),
        if (busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        const SizedBox(height: 6),
        const Text('着信を自動拒否・消音せず、一致した番号の着信時だけ警告します。連絡先に登録済みの番号は識別されない場合があります。',
          style: TextStyle(fontSize: 12, color: Colors.white60)),
      ],
    )),
  );
}

class AdminModerationPanel extends StatefulWidget {
  const AdminModerationPanel({super.key});
  @override
  State<AdminModerationPanel> createState() => _AdminModerationPanelState();
}
class _AdminModerationPanelState extends State<AdminModerationPanel> {
  bool checked = false;
  bool isAdmin = false;
  bool loading = false;
  String? error;
  List<Map<String, dynamic>> pending = [];

  @override
  void initState() {
    super.initState();
    loadQueue();
  }

  Future<void> loadQueue() async {
    setState(() { loading = true; error = null; });
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) {
        if (mounted) setState(() { checked = true; isAdmin = false; pending = []; loading = false; });
        return;
      }
      final membership = await Supabase.instance.client.from('admin_users')
        .select('user_id').eq('user_id', user.id).maybeSingle();
      if (membership == null) {
        if (mounted) setState(() { checked = true; isAdmin = false; pending = []; loading = false; });
        return;
      }
      final rows = await Supabase.instance.client.from('reports')
        .select('id,phone_number,category,description,created_at')
        .eq('status', 'pending').order('created_at', ascending: true).limit(100);
      if (!mounted) return;
      setState(() {
        checked = true;
        isAdmin = true;
        pending = List<Map<String, dynamic>>.from(rows);
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { checked = true; loading = false; error = '審査待ち一覧を読み込めませんでした。'; });
    }
  }

  Future<void> review(int id, String status) async {
    setState(() { loading = true; error = null; });
    try {
      final updated = await Supabase.instance.client.from('reports')
        .update({'status': status})
        .eq('id', id)
        .eq('status', 'pending')
        .select('id');
      if (updated.isEmpty) {
        if (mounted) {
          setState(() {
            loading = false;
            error = 'この投稿は既に審査済みか、更新権限がありません。一覧を更新してください。';
          });
        }
        return;
      }
      await refreshCallCache();
      await loadQueue();
    } on PostgrestException catch (exception) {
      if (isModerationPermissionError(exception)) {
        // A previous review may have changed the pending row before this
        // request arrived. Refresh the queue and explain the stale action.
        await loadQueue();
        if (mounted) {
          setState(() {
            error = 'この投稿は既に審査済みか、審査権限がありません。一覧を更新しました。';
          });
        }
      } else if (mounted) {
        setState(() {
          loading = false;
          error = '投稿を更新できませんでした。通信状況を確認してください。';
        });
      }
    } catch (_) {
      if (mounted) setState(() { loading = false; error = '更新できませんでした。通信状況を確認してください。'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!checked || !isAdmin) return const SizedBox.shrink();
    return Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('管理者：投稿審査', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          IconButton(onPressed: loading ? null : loadQueue, icon: const Icon(Icons.refresh), tooltip: '更新'),
        ]),
        Text('審査待ち：${pending.length}件', style: const TextStyle(color: Colors.white70)),
        if (loading) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
        if (!loading && pending.isEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Text('審査待ちの投稿はありません。')),
        ...pending.map((row) {
          final id = (row['id'] as num).toInt();
          return Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFF172438), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row['phone_number']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              Text(row['category']?.toString() ?? 'その他'),
              Text((row['description']?.toString().isNotEmpty ?? false) ? row['description'].toString() : '詳細なし'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                FilledButton(onPressed: loading ? null : () => review(id, 'approved'), child: const Text('承認')),
                OutlinedButton(onPressed: loading ? null : () => review(id, 'rejected'), child: const Text('却下')),
              ]),
            ]),
          );
        }),
      ],
    )));
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}
class _AccountPageState extends State<AccountPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  StreamSubscription<AuthState>? _authSubscription;
  String? message;
  bool busy = false;
  bool _passwordRecoveryPending = false;

  @override
  void initState() {
    super.initState();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (!mounted) return;
      if (state.event == AuthChangeEvent.passwordRecovery ||
          state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.signedOut ||
          state.event == AuthChangeEvent.userUpdated) {
        setState(() {
          if (state.event == AuthChangeEvent.passwordRecovery) {
            _passwordRecoveryPending = true;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> changeRecoveredPassword() async {
    if (busy || !_passwordRecoveryPending) return;
    final nextPassword = TextEditingController();
    final confirmation = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('新しいパスワードを設定'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nextPassword, obscureText: true,
            decoration: const InputDecoration(labelText: '新しいパスワード（8文字以上）')),
          const SizedBox(height: 10),
          TextField(controller: confirmation, obscureText: true,
            decoration: const InputDecoration(labelText: '新しいパスワード（確認）')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('後で')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('変更する')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      nextPassword.dispose();
      confirmation.dispose();
      return;
    }
    if (nextPassword.text.length < 8 || nextPassword.text != confirmation.text) {
      setState(() => message = '8文字以上の同じパスワードを2回入力してください。');
      nextPassword.dispose();
      confirmation.dispose();
      return;
    }
    setState(() { busy = true; message = null; });
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password: nextPassword.text));
      if (mounted) {
        setState(() {
          _passwordRecoveryPending = false;
          message = 'パスワードを変更しました。新しいパスワードでログインできます。';
        });
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => message = authMessage(e));
    } catch (_) {
      if (mounted) setState(() => message = 'パスワードを変更できませんでした。通信状況を確認してください。');
    } finally {
      nextPassword.dispose();
      confirmation.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> authenticate({required bool create}) async {
    if (!isValidEmailAddress(email.text.trim()) || password.text.length < 8) {
      setState(() => message = '有効なメールアドレスと8文字以上のパスワードを入力してください。'); return;
    }
    setState(() { busy = true; message = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (create) {
        final response = await auth.signUp(email: email.text.trim(), password: password.text, emailRedirectTo: authRedirectUrl);
        if (mounted) setState(() => message = response.session == null
          ? '確認メールを送信しました。メール内のリンクから登録を完了してください。' : 'アカウントを作成しました。');
      } else {
        await auth.signInWithPassword(email: email.text.trim(), password: password.text);
        if (mounted) setState(() => message = 'ログインしました。');
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => message = authMessage(e));
    } catch (_) {
      if (mounted) setState(() => message = '認証に失敗しました。時間をおいて再度お試しください。');
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> resetPassword() async {
    final address = email.text.trim();
    if (!isValidEmailAddress(address)) {
      setState(() => message = '有効なメールアドレスを入力してください。');
      return;
    }
    if (busy) return;
    setState(() { busy = true; message = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(address, redirectTo: authRedirectUrl);
      if (mounted) {
        setState(() => message = '再設定メールを送信しました。メールをご確認ください。');
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => message = authMessage(e));
    } catch (_) {
      if (mounted) setState(() => message = '再設定メールを送信できませんでした。通信状況を確認してください。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  // Destructive account removal is performed only by the JWT-verified server function.
  Future<void> deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('アカウントを削除しますか？'),
        content: const Text(
          'アカウントを完全に削除します。自分の投稿履歴と、承認済みの公開報告も削除されます。この操作は取り消せません。\n\n注意：アカウント削除だけではGoogle Playの定期購入は解約されません。継続課金を停止する場合は、先にGoogle Playの「お支払いと定期購入」から解約してください。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('完全に削除する'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() { busy = true; message = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('delete-account');
      final data = response.data;
      if (response.status != 200 || data is! Map || data['success'] != true) {
        throw Exception('Account deletion was not confirmed by the server.');
      }
      // The server has already deleted the Auth identity. Clear the stale local
      // session first, then refresh the public cache using the anonymous client.
      try {
        await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        // The Auth identity has already been deleted; continue with cache refresh.
      }
      await refreshCallCache();
      if (mounted) {
        setState(() {
          busy = false;
          message = 'アカウントと関連する投稿を削除しました。';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          message = '削除を完了できませんでした。通信状況を確認して再度お試しください。';
        });
      }
    }
  }

  Future<void> logout() async {
    await Supabase.instance.client.auth.signOut();
    if (mounted) setState(() => message = 'ログアウトしました。');
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    return ListView(padding: const EdgeInsets.all(18), children: [
      const CallProtectionPanel(),
      if (user != null) SubscriptionPanel(userId: user.id),
      if (user != null) const AdminModerationPanel(),
      Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('アカウント', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        if (user != null) ...[
          const Icon(Icons.account_circle_outlined, size: 48),
          Text(user.email ?? 'ログイン中'),
          if (_passwordRecoveryPending) ...[
            const SizedBox(height: 8),
            const Notice(title: 'パスワード再設定リンクを確認しました', detail: '新しいパスワードを設定してください。'),
            OutlinedButton.icon(
              onPressed: busy ? null : changeRecoveredPassword,
              icon: const Icon(Icons.lock_reset),
              label: const Text('新しいパスワードを設定'),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: busy ? null : logout, child: const Text('ログアウト')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : deleteAccount,
            icon: const Icon(Icons.delete_forever_outlined, color: Colors.redAccent),
            label: const Text('アカウントを完全に削除', style: TextStyle(color: Colors.redAccent)),
          ),
        ] else ...[
          const Text('ログインすると投稿履歴をアカウントに保存できます。', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'メールアドレス')),
          const SizedBox(height: 10),
          TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'パスワード（8文字以上）')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            FilledButton(onPressed: busy ? null : () => authenticate(create: false), child: const Text('ログイン')),
            OutlinedButton(onPressed: busy ? null : () => authenticate(create: true), child: const Text('新規登録')),
            TextButton(onPressed: busy ? null : resetPassword, child: const Text('パスワード再設定')),
          ]),
        ],
        if (busy) const LinearProgressIndicator(),
        if (message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(message!, style: const TextStyle(color: Color(0xFF67D5FF)))),
      ]))),
      const SizedBox(height: 12),
      const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Call Guardは、利用者の報告を共有して迷惑電話への対応を支援するサービスです。報告の正確性や安全性を保証するものではありません。'))),
    ]);
  }
}

class IntroPanel extends StatelessWidget {
  const IntroPanel({super.key});
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(18),
    child: Row(children: [
      Icon(Icons.shield_outlined, size: 44, color: Color(0xFF67D5FF)), SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('迷惑電話から、あなたを守る。', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        SizedBox(height: 5), Text('知らない番号を検索して、みんなの報告を確認しましょう。', style: TextStyle(color: Colors.white70)),
      ])),
    ])));
}

class Notice extends StatelessWidget {
  const Notice({super.key, required this.title, this.detail, this.warning = false});
  final String title;
  final String? detail;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: warning ? const Color(0xFF4B2C32) : const Color(0xFF263C54), borderRadius: BorderRadius.circular(12)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(warning ? Icons.warning_amber_rounded : Icons.info_outline, color: warning ? Colors.orangeAccent : const Color(0xFF67D5FF)),
      const SizedBox(width: 10), Expanded(child: Text(title + (detail == null ? '' : '\n$detail'))),
    ]),
  );
}

class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.row, this.showStatus = false});
  final Map<String, dynamic> row;
  final bool showStatus;
  @override
  Widget build(BuildContext context) {
    final status = row['status']?.toString();
    final label = switch (status) {
      'pending' => '審査待ち', 'approved' => '承認済み', 'rejected' => '却下', _ => '状態不明'
    };
    final date = DateTime.tryParse(row['created_at']?.toString() ?? '');
    return Card(margin: const EdgeInsets.only(top: 10), child: Padding(padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(row['phone_number']?.toString() ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Wrap(spacing: 6, children: [
          Chip(label: Text(row['category']?.toString() ?? 'その他')),
          if (showStatus) Chip(label: Text(label)),
        ]),
        Text((row['description']?.toString().isNotEmpty ?? false) ? row['description'].toString() : '詳細なし'),
        if (date != null) Text(date.toLocal().toString().substring(0, 16), style: const TextStyle(color: Colors.white60, fontSize: 12)),
      ])));
  }
}

Map<String, dynamic> buildReportInsertPayload({
  required String phoneNumber,
  required String category,
  required String description,
  String? userId,
}) => {
  // The reports INSERT policy requires a non-empty generic display label,
  // while company_name and reporter_name must remain NULL.
  'name': '匿名ユーザー',
  'phone_number': phoneNumber,
  'category': category,
  'description': description.isEmpty ? null : description,
  'status': 'pending',
  'user_id': userId,
};

String normalizePhone(String value) {
  // Normalize full-width Japanese digits before stripping punctuation.
  final asciiDigits = value.replaceAllMapped(
    RegExp(r'[０-９]'),
    (match) => String.fromCharCode(match.group(0)!.codeUnitAt(0) - 0xFEE0),
  );
  final digits = asciiDigits.replaceAll(RegExp(r'[^0-9]'), '');
  final international = value.trim().startsWith('+81') ||
      digits.startsWith('0081') ||
      (digits.startsWith('81') && digits.length >= 11);
  if (!international) return digits;
  var national = digits.startsWith('0081') ? digits.substring(4) : digits.substring(2);
  if (national.startsWith('0')) national = national.substring(1);
  return '0$national';
}
List<String> phoneSearchVariants(String normalized) {
  if (normalized.startsWith('0') && normalized.length >= 7) {
    return [
      normalized,
      '81${normalized.substring(1)}',
      '81${normalized}',
      '0081${normalized.substring(1)}',
      '0081${normalized}',
    ];
  }
  return [normalized];
}

bool isValidEmailAddress(String value) {
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());
}

String reportSubmissionError(String serverMessage) {
  if (serverMessage.contains('report_rate_limit_user')) {
    return '報告は1時間に5件までです。時間をおいて再度お試しください。';
  }
  if (serverMessage.contains('report_rate_limit_anonymous_phone')) {
    return '同じ電話番号への匿名報告は1時間に3件までです。時間をおいて再度お試しください。';
  }
  if (serverMessage.contains('report_user_mismatch')) {
    return 'ログイン状態を確認して、もう一度お試しください。';
  }
  return '送信できませんでした。入力内容と通信状況を確認してください。';
}

String authMessage(AuthException error) {
  final message = error.message.toLowerCase();
  if (message.contains('invalid login credentials')) return 'メールアドレスまたはパスワードが違います。';
  if (message.contains('already registered')) return 'このメールアドレスは既に登録されています。';
  if (message.contains('password')) return 'パスワードの条件を確認してください。';
  return '認証に失敗しました。入力内容を確認してください。';
}
