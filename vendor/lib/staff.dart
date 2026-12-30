import 'dart:async';
import 'dart:convert';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

/// स्टाफ और रोल — दुकानदार स्टाफ जोड़ता है, टिक से अनुमति देता है।
/// सारी अनुमति सर्वर पर भी जाँची जाती है (ko_staff_* functions)।

const kApk = 'https://github.com/filtara9811/karo-online-app-Domo/releases/download/business-latest/karo-business.apk';

const kPerms = <List<String>>[
  // key, नाम, समूह
  ['bill', 'बिल / इनवॉइस बनाना', 'billing'],
  ['dc', 'डिस्काउंट देना', 'billing'],
  ['pr', 'दाम बदलना (रकम डालना)', 'billing'],
  ['ud', 'उधार लिखना', 'billing'],
  ['bd', 'पिछली तारीख का बिल', 'billing'],
  ['ov', 'My Orders देखना', 'orders'],
  ['oe', 'ऑर्डर आगे बढ़ाना / रद्द करना', 'orders'],
  ['sk', 'स्टॉक डालना / बदलना', 'stock'],
];

const kRoles = <String, List<dynamic>>{
  'bill': ['🧾 सिर्फ़ बिलिंग', {'bill': true, 'dc': true, 'dm': 10, 'ov': true}],
  'stock': ['📦 बिलिंग + स्टॉक', {'bill': true, 'dc': true, 'dm': 10, 'ov': true, 'oe': true, 'sk': true}],
  'mgr': ['⭐ मैनेजर', {'bill': true, 'dc': true, 'dm': 30, 'pr': true, 'ud': true, 'bd': true, 'ov': true, 'oe': true, 'sk': true}],
  'own': ['✏️ अपना', null],
};

String roleName(String r) => (kRoles[r]?[0] as String?)?.split(' ').skip(1).join(' ') ?? 'स्टाफ';

const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _grn = Color(0xFF16A34A), _line = Color(0xFFEFE5D2), _gold = Color(0xFFB7791F), _bg = Color(0xFFFDFAF3);
TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none, height: 1.25);
Widget _tap(Widget c, VoidCallback? f) => GestureDetector(behavior: HitTestBehavior.opaque, onTap: f, child: c);
String _rs(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';

Widget _hd(String t, String sub, VoidCallback close, {VoidCallback? back}) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(children: [
        if (back != null) _tap(const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.arrow_back_rounded, size: 20, color: _ink)), back),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: _ts(16, FontWeight.w800, _ink)),
          if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w700, _gold)),
        ])),
        _tap(Container(width: 30, height: 30, decoration: const BoxDecoration(color: Color(0xFFF0E8D8), shape: BoxShape.circle), child: const Icon(Icons.close_rounded, size: 17, color: _ink)), close),
      ]),
    );

Widget _btn(String t, Color bg, Color fg, VoidCallback? f, {double h = 44}) => _tap(
      Container(height: h, alignment: Alignment.center, decoration: BoxDecoration(color: f == null ? const Color(0xFFCFC6B4) : bg, borderRadius: BorderRadius.circular(14)), child: Text(t, style: _ts(14, FontWeight.w800, fg))),
      f,
    );

const _avc = [Color(0xFF7C5CFF), Color(0xFF0EA5E9), Color(0xFFF59E0B), Color(0xFFEC4899), Color(0xFF10B981), Color(0xFFEF4444)];
Widget _av(String n, int i, {double s = 38}) => Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _avc[i % _avc.length], shape: BoxShape.circle),
      child: Text(n.isEmpty ? '?' : n[0].toUpperCase(), style: _ts(s * .42, FontWeight.w800, Colors.white)),
    );

Future<void> _openUrl(String url) async {
  try {
    await AndroidIntent(action: 'action_view', data: url, flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
  } catch (_) {}
}

String _err(Object e) {
  final m = '$e';
  if (m.contains('galat PIN')) return 'PIN गलत है';
  if (m.contains('staff band')) return 'आपका खाता दुकानदार ने बंद किया है';
  if (m.contains('anumati')) return 'इसकी अनुमति नहीं है — दुकानदार से पूछें';
  if (m.contains('seema')) return 'डिस्काउंट आपकी सीमा से ज़्यादा है';
  if (m.contains('10 ank')) return 'मोबाइल 10 अंक का लिखें';
  if (m.contains('naam')) return 'नाम लिखें';
  if (m.contains('duplicate')) return 'ये मोबाइल पहले से जुड़ा है';
  if (m.contains('Socket') || m.contains('Timeout') || m.contains('Failed host')) return 'इंटरनेट नहीं है';
  return 'कुछ गड़बड़ हुई — दोबारा करें';
}

/// स्टाफ की जानकारी (स्टाफ वाले फ़ोन पर)
class StaffMe {
  final String shop, phone, pin, name, shopName;
  final Map<String, dynamic> perms;
  StaffMe(this.shop, this.phone, this.pin, this.name, this.shopName, this.perms);
  bool can(String k) => perms[k] == true;
  int get maxDisc => ((perms['dm'] as num?) ?? 0).toInt();
  Map<String, dynamic> get auth => {'p_shop': shop, 'p_sphone': phone, 'p_spin': pin};

  static Future<StaffMe?> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    if (!(p.getBool('staffMode') ?? false)) return null;
    Map<String, dynamic> pm = {};
    try {
      pm = Map<String, dynamic>.from(jsonDecode(p.getString('stPerms') ?? '{}') as Map);
    } catch (_) {}
    return StaffMe(p.getString('stShop') ?? '', p.getString('stPhone') ?? '', p.getString('stPin') ?? '', p.getString('stName') ?? '', p.getString('stShopName') ?? 'दुकान', pm);
  }

  /// सर्वर से नया सामान + अनुमति, और रुके हुए बिल भेजना
  Future<String?> sync() async {
    final p = await SharedPreferences.getInstance();
    try {
      final d = await Api.rpc('ko_staff_cat_pull', auth) as Map;
      if (d['perms'] is Map) {
        perms
          ..clear()
          ..addAll(Map<String, dynamic>.from(d['perms'] as Map));
        await p.setString('stPerms', jsonEncode(perms));
      }
      if (d['cat'] is Map) await p.setString('ovCat', jsonEncode(d['cat']));
    } catch (e) {
      final m = _err(e);
      if (m.startsWith('आपका खाता') || m.startsWith('PIN')) return m;
    }
    await flush();
    return null;
  }

  Future<int> flush() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final q = (p.getStringList('stQ') ?? []).toList();
    final left = <String>[];
    for (final s in q) {
      try {
        await Api.rpc('ko_staff_bill_push', {...auth, 'p_bill': jsonDecode(s)});
      } catch (e) {
        final m = '$e';
        // अनुमति वाली गलती पर बिल वापस नहीं भेजते (रुकेगा नहीं)
        if (!m.contains('anumati') && !m.contains('seema')) left.add(s);
      }
    }
    await p.setStringList('stQ', left);
    return left.length;
  }

  static Future<void> queue(String json) async {
    final p = await SharedPreferences.getInstance();
    final q = (p.getStringList('stQ') ?? []).toList()..add(json);
    await p.setStringList('stQ', q.length > 200 ? q.sublist(q.length - 200) : q);
  }
}

/// दुकानदार: स्टाफ की लिस्ट + जोड़ना/बदलना (पॉपअप के अंदर)
class StaffAdmin extends StatefulWidget {
  final VoidCallback onClose;
  final void Function(bool on)? onKb;
  const StaffAdmin({super.key, required this.onClose, this.onKb});
  @override
  State<StaffAdmin> createState() => _StaffAdminState();
}

class _StaffAdminState extends State<StaffAdmin> {
  List<Map<String, dynamic>> list = [];
  bool loading = true;
  String? msg, flash;
  Map<String, dynamic>? edit; // null = list
  String role = 'bill';
  Map<String, dynamic> pm = {};
  final nc = TextEditingController(), mc = TextEditingController();
  final fn = FocusNode(), fm = FocusNode();
  bool focus = false, saving = false;
  Map<String, dynamic>? made; // नया PIN दिखाने के लिए

  @override
  void initState() {
    super.initState();
    for (final f in [fn, fm]) {
      f.addListener(() => _focus(fn.hasFocus || fm.hasFocus));
    }
    _load();
  }

  @override
  void dispose() {
    _focus(false);
    nc.dispose();
    mc.dispose();
    fn.dispose();
    fm.dispose();
    super.dispose();
  }

  Future<void> _focus(bool on) async {
    if (focus == on) return;
    focus = on;
    try {
      await FlutterOverlayWindow.updateFlag(on ? OverlayFlag.focusPointer : OverlayFlag.defaultFlag);
    } catch (_) {}
    widget.onKb?.call(on);
  }

  Future<Map<String, String>> _own() async {
    final p = await SharedPreferences.getInstance();
    return {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? ''};
  }

  void _flash(String m) {
    setState(() => flash = m);
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted && flash == m) setState(() => flash = null);
    });
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final r = await Api.rpc('ko_staff_list', await _own()) as List;
      list = r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      msg = null;
      final p = await SharedPreferences.getInstance();
      await p.setBool('hasStaff', list.isNotEmpty);
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() => loading = false);
  }

  void _open(Map<String, dynamic>? s) {
    made = null;
    if (s == null) {
      nc.text = '';
      mc.text = '';
      role = 'bill';
      pm = Map<String, dynamic>.from(kRoles['bill']![1] as Map);
      edit = {};
    } else {
      nc.text = '${s['name']}';
      mc.text = '${s['phone']}';
      role = '${s['role']}';
      pm = Map<String, dynamic>.from((s['perms'] as Map?) ?? {});
      edit = s;
    }
    setState(() {});
  }

  Future<void> _save({bool newPin = false}) async {
    final m = mc.text.replaceAll(RegExp(r'\D'), '');
    if (nc.text.trim().isEmpty) return _flash('नाम लिखें');
    if (m.length != 10) return _flash('मोबाइल 10 अंक का लिखें');
    FocusScope.of(context).unfocus();
    setState(() => saving = true);
    try {
      final r = await Api.rpc('ko_staff_save', {
        ...await _own(),
        'p_id': edit?['id'],
        'p_name': nc.text.trim(),
        'p_sphone': m,
        'p_role': role,
        'p_perms': pm,
        'p_newpin': newPin,
      }) as Map;
      final p = await SharedPreferences.getInstance();
      await p.setBool('hasStaff', true);
      await p.setBool('stCatPush', true);
      try {
        final c = p.getString('ovCat');
        if (c != null) {
          await Api.rpc('ko_staff_cat_push', {...await _own(), 'p_data': jsonDecode(c)});
          await p.remove('stCatPush');
        }
      } catch (_) {}
      if (r['pin'] != null) {
        made = {'name': nc.text.trim(), 'phone': m, 'pin': '${r['pin']}', 'shop': p.getString('shopPhone') ?? ''};
      } else {
        edit = null;
        _flash('✓ बदलाव सेव हो गया');
      }
      await _load();
    } catch (e) {
      _flash(_err(e));
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _active(Map<String, dynamic> s, bool on) async {
    try {
      await Api.rpc('ko_staff_active', {...await _own(), 'p_id': s['id'], 'p_on': on});
      _flash(on ? '✓ ${s['name']} फिर से चालू' : '⛔ ${s['name']} बंद — अब बिल नहीं बना पाएगा');
      await _load();
    } catch (e) {
      _flash(_err(e));
    }
  }

  Future<void> _del(Map<String, dynamic> s) async {
    try {
      await Api.rpc('ko_staff_delete', {...await _own(), 'p_id': s['id']});
      edit = null;
      _flash('${s['name']} हटा दिया');
      await _load();
    } catch (e) {
      _flash(_err(e));
    }
  }

  String _loginText(Map<String, dynamic> m) => '🙏 नमस्ते ${m['name']},\n'
      'आप हमारी दुकान के स्टाफ में जुड़ गए हैं।\n\n'
      '1) Karo Business ऐप डाउनलोड करें:\n$kApk\n'
      '2) खोलें › "मैं स्टाफ हूँ" दबाएँ\n'
      '3) दुकान का नंबर: ${m['shop']}\n'
      '   आपका नंबर: ${m['phone']}\n'
      '   PIN: ${m['pin']}\n\n'
      'PIN किसी को न बताएँ।';

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _bg,
      child: Stack(children: [
        Positioned.fill(child: edit == null ? _listView() : (made != null ? _madeView() : _form())),
        if (flash != null)
          Positioned(
            left: 18,
            right: 18,
            top: 52,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
                child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _listView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hd('स्टाफ और रोल', loading ? 'लोड हो रहा है…' : '${list.length} स्टाफ', widget.onClose, back: widget.onClose),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
            if (msg != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
                child: Text('$msg\nदोबारा खोलकर देखें।', textAlign: TextAlign.center, style: _ts(12, FontWeight.w700, const Color(0xFFC2410C))),
              ),
            if (!loading && list.isEmpty && msg == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text('अभी कोई स्टाफ नहीं है।\nनीचे "+ स्टाफ जोड़ें" दबाएँ।', textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, _mut)),
              ),
            for (var i = 0; i < list.length; i++) _card(list[i], i),
            const SizedBox(height: 4),
            _tap(
                Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFFFFF8E6), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFC9963A), width: 1.4)),
                  child: Text('+ स्टाफ जोड़ें', style: _ts(14, FontWeight.w800, const Color(0xFF8A5A00))),
                ),
                () => _open(null)),
            const SizedBox(height: 8),
            Text('कार्ड दबाएँ = रोल बदलें · ⛔ = तुरंत बंद', textAlign: TextAlign.center, style: _ts(10, FontWeight.w600, _mut)),
          ]),
        ),
      ]);

  Widget _card(Map<String, dynamic> s, int i) {
    final pmx = Map<String, dynamic>.from((s['perms'] as Map?) ?? {});
    final on = s['active'] == true;
    final ph = '${s['phone']}';
    return _tap(
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Opacity(opacity: on ? 1 : .45, child: _av('${s['name']}', i)),
            const SizedBox(width: 9),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s['name']}', style: _ts(13.5, FontWeight.w800, _ink)),
              Text('${ph.length == 10 ? '${ph.substring(0, 5)} •••${ph.substring(8)}' : ph} · ${roleName('${s['role']}')}', style: _ts(10.5, FontWeight.w600, _mut)),
            ])),
            _tap(
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: !on ? const Color(0xFFFEE2E2) : (s['online'] == true ? const Color(0xFFDCFCE7) : const Color(0xFFF2EEE5)), borderRadius: BorderRadius.circular(99)),
                  child: Text(!on ? '⛔ बंद' : (s['online'] == true ? '● ऑनलाइन' : 'ऑफ़लाइन'),
                      style: _ts(10, FontWeight.w800, !on ? const Color(0xFFDC2626) : (s['online'] == true ? const Color(0xFF15803D) : _mut))),
                ),
                () => _active(s, !on)),
          ]),
          if (((s['today'] as num?) ?? 0) > 0) Padding(padding: const EdgeInsets.only(top: 5), child: Text('आज के बिल: ${_rs(s['today'] as num)}', style: _ts(11, FontWeight.w800, const Color(0xFF7C5CFF)))),
          const SizedBox(height: 6),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final p in kPerms)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                    color: pmx[p[0]] == true ? const Color(0xFFF0FDF4) : const Color(0xFFF6F2EA),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: pmx[p[0]] == true ? const Color(0xFFBBF7D0) : const Color(0xFFEEE5D3))),
                child: Text(p[0] == 'dc' && pmx['dc'] == true ? 'डिस्काउंट ${pmx['dm'] ?? 0}%' : p[1].split(' (').first,
                    style: _ts(9.5, FontWeight.w800, pmx[p[0]] == true ? const Color(0xFF15803D) : const Color(0xFFB5A98F))
                        .copyWith(decoration: pmx[p[0]] == true ? TextDecoration.none : TextDecoration.lineThrough)),
              ),
          ]),
        ]),
      ),
      () => _open(s),
    );
  }

  Widget _form() {
    Widget fld(TextEditingController c, FocusNode f, String h, IconData ic, {TextInputType? kb}) => Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
          child: Row(children: [
            Icon(ic, size: 17, color: _mut),
            const SizedBox(width: 6),
            Expanded(
                child: TextField(
              controller: c,
              focusNode: f,
              keyboardType: kb,
              style: _ts(13, FontWeight.w700, _ink),
              decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: h, hintStyle: _ts(12.5, FontWeight.w600, const Color(0xFFB5A98F))),
            )),
          ]),
        );
    Widget lab(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 12, 0, 6), child: Text(t, style: _ts(10.5, FontWeight.w800, _mut)));
    Widget grp(String t, String g) => Container(
          margin: const EdgeInsets.only(bottom: 7),
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 5, bottom: 2), child: Text(t, style: _ts(12, FontWeight.w800, _ink))),
            for (final p in kPerms.where((x) => x[2] == g)) _permRow(p[0], p[1]),
            if (g == 'stock')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [
                  Container(width: 20, height: 20, decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(6)), child: const Icon(Icons.lock_rounded, size: 12, color: Color(0xFFB5A98F))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('खरीद दाम और मुनाफ़ा', style: _ts(12, FontWeight.w700, _mut)),
                    Text('स्टाफ को कभी नहीं दिखेगा', style: _ts(9.5, FontWeight.w600, const Color(0xFFB5A98F))),
                  ])),
                ]),
              ),
          ]),
        );
    final isNew = edit?['id'] == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _hd(isNew ? 'नया स्टाफ' : '${edit!['name']}', 'सिर्फ़ टिक वाले काम कर पाएगा', widget.onClose, back: () => setState(() => edit = null)),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          Row(children: [
            Expanded(flex: 4, child: fld(nc, fn, 'नाम', Icons.person_outline_rounded)),
            const SizedBox(width: 6),
            Expanded(flex: 5, child: fld(mc, fm, 'मोबाइल', Icons.phone_iphone_rounded, kb: TextInputType.phone)),
          ]),
          lab('रोल (जल्दी चुनें)'),
          Wrap(spacing: 5, runSpacing: 5, children: [
            for (final e in kRoles.entries)
              _tap(
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: role == e.key ? _ink : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: role == e.key ? _ink : const Color(0xFFE6DAC2), width: 1.3)),
                    child: Text('${e.value[0]}', style: _ts(11.5, FontWeight.w800, role == e.key ? const Color(0xFFF5D58A) : const Color(0xFF3D3426))),
                  ), () {
                setState(() {
                  role = e.key;
                  if (e.value[1] != null) pm = Map<String, dynamic>.from(e.value[1] as Map);
                });
              }),
          ]),
          lab('अनुमति (टिक = कर सकता है)'),
          grp('🧾 बिलिंग', 'billing'),
          grp('📦 ऑर्डर', 'orders'),
          grp('🗃 स्टॉक', 'stock'),
          if (!isNew) ...[
            const SizedBox(height: 4),
            Row(children: [
              Expanded(child: _btn('🔑 नया PIN', const Color(0xFFF2EEE5), _ink, saving ? null : () => _save(newPin: true), h: 40)),
              const SizedBox(width: 6),
              Expanded(child: _btn('🗑 हटाएँ', const Color(0xFFFEE2E2), const Color(0xFFDC2626), () => _del(edit!), h: 40)),
            ]),
          ],
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
        child: _btn(saving ? 'सेव हो रहा है…' : (isNew ? '✓ सेव करें · लॉगिन भेजें' : '✓ बदलाव सेव करें'), _grn, Colors.white, saving ? null : () => _save(), h: 46),
      ),
    ]);
  }

  Widget _permRow(String k, String t) {
    final on = pm[k] == true;
    return _tap(
      Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF5EEDF)))),
        child: Row(children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(color: on ? _grn : Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? _grn : const Color(0xFFD6CCB8), width: 1.8)),
            child: on ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: _ts(12, FontWeight.w700, const Color(0xFF3D3426)))),
          if (k == 'dc' && on)
            _tap(
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(7)),
                  child: Text('ज़्यादा से ज़्यादा ${pm['dm'] ?? 10}% ▾', style: _ts(10.5, FontWeight.w800, _ink)),
                ), () {
              const st = [5, 10, 15, 20, 30, 50];
              final i = st.indexOf(((pm['dm'] as num?) ?? 10).toInt());
              setState(() {
                pm['dm'] = st[(i + 1) % st.length];
                role = 'own';
              });
            }),
        ]),
      ),
      () => setState(() {
        pm[k] = !on;
        if (k == 'dc' && pm['dm'] == null) pm['dm'] = 10;
        role = 'own';
      }),
    );
  }

  Widget _madeView() {
    final m = made!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _hd('स्टाफ जुड़ गया ✓', '${m['name']} को लॉगिन भेजें', widget.onClose, back: () => setState(() {
            made = null;
            edit = null;
          })),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
            child: Column(children: [
              Text('${m['name']} का PIN', style: _ts(12, FontWeight.w800, _mut)),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final c in '${m['pin']}'.split(''))
                  Container(
                    width: 42,
                    height: 50,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFFFF8E6), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE9C46A), width: 1.5)),
                    child: Text(c, style: _ts(22, FontWeight.w900, _ink)),
                  ),
              ]),
              const SizedBox(height: 10),
              Text('दुकान का नंबर: ${m['shop']}\nस्टाफ का नंबर: ${m['phone']}', textAlign: TextAlign.center, style: _ts(12, FontWeight.w700, _ink)),
              const SizedBox(height: 6),
              Text('ये PIN सिर्फ़ अभी दिखेगा। भूल जाएँ तो "नया PIN" बनाएँ।', textAlign: TextAlign.center, style: _ts(10.5, FontWeight.w600, _mut)),
            ]),
          ),
          const SizedBox(height: 10),
          Text('स्टाफ के फ़ोन पर: Karo Business ऐप › "मैं स्टाफ हूँ" › नंबर और PIN डालें।', textAlign: TextAlign.center, style: _ts(11, FontWeight.w600, _mut)),
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        color: Colors.white,
        child: Column(children: [
          _btn('WhatsApp पर लॉगिन भेजें', _grn, Colors.white, () async {
            try {
              await FlutterOverlayWindow.resizeOverlay(1, 1, false);
            } catch (_) {}
            await _openUrl('https://wa.me/91${m['phone']}?text=${Uri.encodeComponent(_loginText(m))}');
          }, h: 46),
          const SizedBox(height: 6),
          _btn('हो गया', const Color(0xFFF2EEE5), _ink, () => setState(() {
                made = null;
                edit = null;
              }), h: 40),
        ]),
      ),
    ]);
  }
}

/// My Orders — दुकानदार (पूरा) या स्टाफ (अनुमति के हिसाब से)
class OrdersPane extends StatefulWidget {
  final VoidCallback onClose;
  final StaffMe? staff;
  final Future<void> Function(String q)? queue; // दुकानदार: वेब को भी बताना
  const OrdersPane({super.key, required this.onClose, this.staff, this.queue});
  @override
  State<OrdersPane> createState() => _OrdersPaneState();
}

class _OrdersPaneState extends State<OrdersPane> {
  static const lab = ['नया', '✅ दुकान ने ऑर्डर ले लिया', '📦 पैकिंग हो गई', '🛵 डिलीवरी के लिए निकला', '✅ ग्राहक को मिल गया'];
  static const btn = ['', 'ऑर्डर लें ✓', 'पैक हो गया ›', 'भेज दिया ›', 'मिल गया ✓'];
  static const web = ['', 'acc', 'pack', 'out', 'done'];
  List<Map<String, dynamic>> all = [];
  bool loading = true;
  String? msg, flash;
  int tab = 0;
  Timer? t;

  bool get canEdit => widget.staff == null || widget.staff!.can('oe');

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(seconds: 25), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => loading = true);
    try {
      dynamic r;
      if (widget.staff != null) {
        r = await Api.rpc('ko_staff_orders', widget.staff!.auth);
      } else {
        final p = await SharedPreferences.getInstance();
        r = await Api.rpc('ko_shop_orders', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? '', 'p_code': null});
      }
      all = ((r as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).where((o) => o['kind'] == null || o['kind'] == 'order').toList();
      msg = null;
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() => loading = false);
  }

  int _st(Map<String, dynamic> o) {
    final l = (o['olog'] as List?) ?? [];
    if (l.isEmpty) return 0;
    return ((l.first as Map)['s'] as num?)?.toInt() ?? 0;
  }

  String? _by(Map<String, dynamic> o) {
    final l = (o['olog'] as List?) ?? [];
    for (final x in l) {
      final b = (x as Map)['by'];
      if (b != null) return '$b';
    }
    return null;
  }

  Future<void> _set(Map<String, dynamic> o, int step) async {
    final label = step < 0 ? '❌ दुकान ने मना किया' : lab[step];
    try {
      if (widget.staff != null) {
        await Api.rpc('ko_staff_order_set', {...widget.staff!.auth, 'p_id': o['id'], 'p_step': step, 'p_label': label});
      } else {
        final p = await SharedPreferences.getInstance();
        await Api.rpc('ko_order_set', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? '', 'p_code': null, 'p_id': o['id'], 'p_step': step, 'p_label': label});
        if (step > 0) await widget.queue?.call('os|${o['id']}|${web[step]}');
      }
      setState(() => flash = step < 0 ? 'ऑर्डर रद्द' : '✓ ${lab[step]}');
      Future.delayed(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => flash = null);
      });
      await _load(quiet: true);
    } catch (e) {
      setState(() => flash = _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    bool cancelled(Map<String, dynamic> o) => _st(o) < 0;
    final groups = [
      all.where((o) => _st(o) == 0).toList(),
      all.where((o) => _st(o) == 1 || _st(o) == 2).toList(),
      all.where((o) => _st(o) == 3).toList(),
      all.where((o) => _st(o) >= 4 || cancelled(o)).toList(),
    ];
    const names = ['नए', 'तैयार', 'रास्ते में', 'पूरे'];
    final l = groups[tab];
    return Container(
      color: _bg,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('My Orders', loading ? 'लोड हो रहा है…' : '${groups[0].length} नए · ${groups[2].length} रास्ते में${canEdit ? '' : ' · सिर्फ़ देख सकते हैं'}', widget.onClose, back: widget.onClose),
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (var i = 0; i < 4; i++)
                _tap(
                    Container(
                      margin: const EdgeInsets.only(right: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: tab == i ? _ink : Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: tab == i ? _ink : const Color(0xFFE6DAC2), width: 1.3)),
                      child: Text('${names[i]} ${groups[i].length}', style: _ts(11.5, FontWeight.w800, tab == i ? const Color(0xFFF5D58A) : const Color(0xFF5A4A2E))),
                    ),
                    () => setState(() => tab = i)),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                if (msg != null) Padding(padding: const EdgeInsets.all(16), child: Text(msg!, textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, const Color(0xFFC2410C)))),
                if (!loading && msg == null && l.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('यहाँ अभी कोई ऑर्डर नहीं', textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, _mut))),
                ...l.map(_card),
              ]),
            ),
          ),
        ]),
        if (flash != null)
          Positioned(
            left: 18,
            right: 18,
            top: 52,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
                child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _card(Map<String, dynamic> o) {
    final st = _st(o);
    final by = _by(o);
    final at = DateTime.tryParse('${o['at']}')?.toLocal();
    final ago = at == null ? '' : _ago(at);
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: const Color(0xFFF3EBDD), borderRadius: BorderRadius.circular(9)), child: const Icon(Icons.shopping_bag_outlined, size: 18, color: _gold)),
          const SizedBox(width: 8),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('#${o['id']} · ${o['name'] ?? 'ग्राहक'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12.5, FontWeight.w800, _ink)),
            Text('${o['need'] ?? o['svc'] ?? ''}${ago.isNotEmpty ? ' · $ago' : ''}${by != null ? ' · $by' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
          ])),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 1; i <= 4; i++)
            Expanded(
              child: Container(
                height: 5,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(color: st < 0 ? const Color(0xFFFCA5A5) : (i <= st ? _grn : const Color(0xFFEEE5D3)), borderRadius: BorderRadius.circular(9)),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Text(st < 0 ? '❌ रद्द' : (st == 0 ? '🆕 नया ऑर्डर' : lab[st]), style: _ts(10.5, FontWeight.w800, st < 0 ? const Color(0xFFDC2626) : _ink)),
        if (canEdit && st >= 0 && st < 4) ...[
          const SizedBox(height: 7),
          Row(children: [
            Expanded(flex: 3, child: _btn(btn[st + 1], _grn, Colors.white, () => _set(o, st + 1), h: 34)),
            if (st == 0) ...[
              const SizedBox(width: 6),
              Expanded(flex: 2, child: _btn('मना करें', const Color(0xFFF2EEE5), _ink, () => _set(o, -1), h: 34)),
            ],
          ]),
        ],
      ]),
    );
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'अभी';
    if (d.inMinutes < 60) return '${d.inMinutes} मिनट पहले';
    if (d.inHours < 24) return '${d.inHours} घंटे पहले';
    return '${d.inDays} दिन पहले';
  }
}

/// स्टाफ के फ़ोन का पॉपअप — सिर्फ़ अनुमति वाले काम
class StaffHome extends StatefulWidget {
  final StaffMe me;
  final VoidCallback onClose, onBill, onOrders;
  const StaffHome({super.key, required this.me, required this.onClose, required this.onBill, required this.onOrders});
  @override
  State<StaffHome> createState() => _StaffHomeState();
}

class _StaffHomeState extends State<StaffHome> {
  Map<String, dynamic>? my;
  String? msg;
  int pend = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await widget.me.sync();
    final p = await SharedPreferences.getInstance();
    pend = (p.getStringList('stQ') ?? []).length;
    try {
      my = Map<String, dynamic>.from(await Api.rpc('ko_staff_my', widget.me.auth) as Map);
    } catch (_) {}
    if (mounted) setState(() => msg = m);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    Widget row(String ic, String t, String sub, VoidCallback? f, {int? badge}) => _tap(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF5EEDF)))),
            child: Row(children: [
              Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(10)), child: Text(ic, style: const TextStyle(fontSize: 16, decoration: TextDecoration.none))),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: _ts(13.5, FontWeight.w800, _ink)),
                Text(sub, style: _ts(10.5, FontWeight.w600, _mut)),
              ])),
              if (badge != null && badge > 0)
                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(99)), child: Text('$badge', style: _ts(10, FontWeight.w800, Colors.white))),
              if (f != null) const Icon(Icons.chevron_right_rounded, color: _mut),
            ]),
          ),
          f,
        );
    final locked = kPerms.where((p) => !me.can(p[0])).toList();
    return Container(
      color: _bg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(children: [
            _av(me.name, 0, s: 34),
            const SizedBox(width: 8),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${me.name} · स्टाफ', style: _ts(15, FontWeight.w800, _ink)),
              Text('${me.shopName} का स्टाफ', style: _ts(10.5, FontWeight.w700, _gold)),
            ])),
            _tap(Container(width: 30, height: 30, decoration: const BoxDecoration(color: Color(0xFFF0E8D8), shape: BoxShape.circle), child: const Icon(Icons.close_rounded, size: 17, color: _ink)), widget.onClose),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
            if (msg != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
                child: Text(msg!, textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w800, const Color(0xFFDC2626))),
              ),
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                if (me.can('bill'))
                  row('🧾', 'बिल बनाएँ', 'इनवॉइस · WhatsApp${me.can('dc') ? ' · डिस्काउंट ${me.maxDisc}% तक' : ''}', widget.onBill),
                if (me.can('ov')) row('📦', 'My Orders', me.can('oe') ? 'देखें और आगे बढ़ाएँ' : 'सिर्फ़ देख सकते हैं', widget.onOrders),
                row('📊', 'मेरे आज के बिल', my == null ? 'इंटरनेट आने पर दिखेगा' : '${my!['n']} बिल · ${_rs((my!['s'] as num?) ?? 0)}${pend > 0 ? ' · ⏳ $pend भेजने बाकी' : ''}', null),
              ]),
            ),
            if (locked.isNotEmpty) ...[
              Padding(padding: const EdgeInsets.fromLTRB(2, 14, 0, 6), child: Text('बंद है (दुकानदार से अनुमति लें)', style: _ts(10.5, FontWeight.w800, _mut))),
              for (final p in locked)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(color: const Color(0xFFF6F2EA), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE0D4BC))),
                  child: Text('🔒 ${p[1]}', style: _ts(12, FontWeight.w700, const Color(0xFFB5A98F))),
                ),
            ],
          ]),
        ),
      ]),
    );
  }
}
