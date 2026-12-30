import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api.dart';
import '../bubble.dart';
import '../staff.dart';

const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _grn = Color(0xFF16A34A), _bg = Color(0xFFFBF7EF), _line = Color(0xFFEFE5D2);

/// स्टाफ का लॉगिन — दुकान का नंबर + अपना नंबर + PIN
class StaffLoginScreen extends StatefulWidget {
  const StaffLoginScreen({super.key});
  @override
  State<StaffLoginScreen> createState() => _StaffLoginState();
}

class _StaffLoginState extends State<StaffLoginScreen> {
  final shop = TextEditingController(), me = TextEditingController(), pin = TextEditingController();
  bool busy = false;
  String? err;

  Future<void> _go() async {
    final s = shop.text.replaceAll(RegExp(r'\D'), ''), m = me.text.replaceAll(RegExp(r'\D'), ''), pn = pin.text.trim();
    if (s.length < 10 || m.length < 10) return setState(() => err = 'दोनों मोबाइल 10 अंक के लिखें');
    if (pn.length != 4) return setState(() => err = 'PIN 4 अंक का है');
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final r = Map<String, dynamic>.from(await Api.rpc('ko_staff_login', {'p_shop': s, 'p_sphone': m, 'p_spin': pn}) as Map);
      final p = await SharedPreferences.getInstance();
      await p.setBool('staffMode', true);
      await p.setString('stShop', '${r['shop']}');
      await p.setString('stPhone', m);
      await p.setString('stPin', pn);
      await p.setString('stName', '${r['name']}');
      await p.setString('stShopName', '${r['shop_name']}');
      await p.setString('stPerms', jsonEncode(r['perms'] ?? {}));
      await p.setBool('setupDone', true);
      await p.setBool('introDone', true);
      await p.setBool('online', false); // स्टाफ के फ़ोन पर ग्राहक की घंटी नहीं
      final st = await StaffMe.load();
      await st?.sync();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const StaffAppHome()), (_) => false);
    } catch (e) {
      final m0 = '$e';
      setState(() => err = m0.contains('galat PIN')
          ? 'नंबर या PIN गलत है'
          : m0.contains('band')
              ? 'दुकानदार ने आपका खाता बंद किया है'
              : 'इंटरनेट देखें और दोबारा करें');
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _f(TextEditingController c, String h, IconData ic, {bool pw = false, int? max}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
        child: Row(children: [
          Icon(ic, color: _mut, size: 20),
          const SizedBox(width: 8),
          Expanded(
              child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            obscureText: pw,
            maxLength: max,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            decoration: InputDecoration(border: InputBorder.none, hintText: h, counterText: ''),
          )),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg, elevation: 0, title: const Text('स्टाफ लॉगिन', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 30), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(16)),
          child: const Text('दुकानदार ने WhatsApp पर जो नंबर और PIN भेजा है, वही यहाँ डालें।', style: TextStyle(color: Color(0xFFF2E6C8), height: 1.4, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 16),
        _f(shop, 'दुकान का मोबाइल नंबर', Icons.storefront_rounded, max: 10),
        _f(me, 'आपका मोबाइल नंबर', Icons.person_outline_rounded, max: 10),
        _f(pin, '4 अंक का PIN', Icons.lock_outline_rounded, pw: true, max: 4),
        if (err != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(err!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700))),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _grn, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: busy ? null : _go,
            child: Text(busy ? 'जाँच हो रही है…' : 'लॉगिन करें', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }
}

/// स्टाफ के फ़ोन की होम स्क्रीन
class StaffAppHome extends StatefulWidget {
  const StaffAppHome({super.key});
  @override
  State<StaffAppHome> createState() => _StaffAppHomeState();
}

class _StaffAppHomeState extends State<StaffAppHome> with WidgetsBindingObserver {
  StaffMe? me;
  Map<String, dynamic>? my;
  String? msg;
  int pend = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    setState(() => busy = true);
    me = await StaffMe.load();
    if (me != null) {
      msg = await me!.sync();
      try {
        my = Map<String, dynamic>.from(await Api.rpc('ko_staff_my', me!.auth) as Map);
      } catch (_) {}
    }
    final p = await SharedPreferences.getInstance();
    pend = (p.getStringList('stQ') ?? []).length;
    if (mounted) setState(() => busy = false);
  }

  Future<void> _bill() async {
    if (!await Bubble.ok()) {
      await Bubble.ask();
      return;
    }
    final p = await SharedPreferences.getInstance();
    await p.setBool('ovBillOn', true);
    await Bubble.show();
    SystemNavigator.pop();
  }

  Future<void> _logout() async {
    final p = await SharedPreferences.getInstance();
    for (final k in ['staffMode', 'stShop', 'stPhone', 'stPin', 'stName', 'stShopName', 'stPerms', 'ovCat', 'ovBills', 'setupDone']) {
      await p.remove(k);
    }
    await Bubble.hide();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const StaffLoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final m = me;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 30), children: [
            Row(children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Color(0xFF7C5CFF), shape: BoxShape.circle),
                child: Text((m?.name.isNotEmpty ?? false) ? m!.name[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m?.name ?? '', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
                Text('${m?.shopName ?? ''} का स्टाफ', style: const TextStyle(color: Color(0xFFB7791F), fontWeight: FontWeight.w700)),
              ])),
              if (busy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 16),
            if (msg != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(14)),
                child: Text(msg!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w800)),
              ),
            if (m != null && m.can('bill'))
              SizedBox(
                height: 64,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _grn, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                  onPressed: _bill,
                  icon: const Icon(Icons.receipt_long_rounded, size: 26),
                  label: const Text('बिल बनाएँ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
              ),
            const SizedBox(height: 6),
            const Text('बिल फ़्लोटिंग पॉपअप में बनता है — इंटरनेट न हो तब भी।', textAlign: TextAlign.center, style: TextStyle(color: _mut, fontSize: 12)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
              child: Row(children: [
                const Text('📊', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('मेरे आज के बिल', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(my == null ? 'इंटरनेट आने पर दिखेगा' : '${my!['n']} बिल · ₹${((my!['s'] as num?) ?? 0).round()}', style: const TextStyle(color: _mut, fontWeight: FontWeight.w600)),
                  if (pend > 0) Text('⏳ $pend बिल भेजने बाकी — इंटरनेट आते ही चले जाएँगे', style: const TextStyle(color: Color(0xFFC2410C), fontWeight: FontWeight.w700, fontSize: 12)),
                ])),
              ]),
            ),
            const SizedBox(height: 12),
            if (m != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('आपकी अनुमति', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 8),
                  for (final p in kPerms)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text('${m.can(p[0]) ? '✅' : '🔒'}  ${p[1]}${p[0] == 'dc' && m.can('dc') ? ' (${m.maxDisc}% तक)' : ''}',
                          style: TextStyle(color: m.can(p[0]) ? _ink : const Color(0xFFB5A98F), fontWeight: FontWeight.w600)),
                    ),
                ]),
              ),
            const SizedBox(height: 18),
            TextButton(onPressed: _logout, child: const Text('लॉगआउट', style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w800))),
          ]),
        ),
      ),
    );
  }
}
