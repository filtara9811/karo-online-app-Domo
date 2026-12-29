import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Floating patti ke andar Quick Bill — ऐप jaisa: baayein category, upar filter,
/// 3-column products, neeche kaali patti (total + grahak), bill sheet, invoice, WhatsApp.
class QuickBill extends StatefulWidget {
  final VoidCallback onClose;
  final void Function(String target) onApp;
  final Future<void> Function(String q) queue;
  final void Function(bool on)? onKb;
  final VoidCallback? onOrders;
  final Future<void> Function()? onMin;
  const QuickBill({super.key, required this.onClose, required this.onApp, required this.queue, this.onKb, this.onOrders, this.onMin});
  @override
  State<QuickBill> createState() => _QBState();
}

class _P {
  final String n, im, un, cat;
  final double p, step;
  final int st;
  final List<Map<String, dynamic>> sz;
  final List<String> codes;
  _P(this.n, this.cat, this.p, this.im, this.un, this.step, this.st, this.sz, this.codes);
}

class _QBState extends State<QuickBill> {
  static const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _grn = Color(0xFF16A34A), _org = Color(0xFFEE6A0D), _bg = Color(0xFFFBF7EF), _line = Color(0xFFEFE5D2);
  List<_P> cat = [];
  List<Map<String, dynamic>> bl = [_nb()];
  int cur = 0;
  static Map<String, dynamic> _nb() => {'c': <String, double>{}, 'pay': 'Cash', 'cn': '', 'cm': '', 'dd': 0, 'st': '', 'sx': -1.0};
  Map<String, double> get cart => bl[cur]['c'] as Map<String, double>;
  String get pay => '${bl[cur]['pay']}';
  set pay(String v) => bl[cur]['pay'] = v;
  String get cn => '${bl[cur]['cn']}';
  set cn(String v) => bl[cur]['cn'] = v;
  String get cm => '${bl[cur]['cm']}';
  set cm(String v) => bl[cur]['cm'] = v;
  String get st => '${bl[cur]['st'] ?? ''}';
  set st(String v) => bl[cur]['st'] = v;
  double get sx => ((bl[cur]['sx'] as num?) ?? -1).toDouble();
  set sx(double v) => bl[cur]['sx'] = v;
  int get dd => (bl[cur]['dd'] as int?) ?? 0;
  set dd(int v) => bl[cur]['dd'] = v;
  final Map<String, Uint8List> _img = {};
  Map<String, dynamic> si = {};
  String q = '', ccat = 'All', flt = 'all';
  int billNo = 0;
  _P? pick;
  bool sheet = false, custSheet = false, calSheet = false, paid = false;
  List<Map<String, dynamic>> custs = [];
  List<String> staff = [];
  String upi = '', lastStaff = '';
  final sxc = TextEditingController();
  final fx = FocusNode();
  final GlobalKey invKey = GlobalKey();
  Map<String, dynamic>? done;
  final tc = TextEditingController(), nc = TextEditingController(), mc = TextEditingController(), wc = TextEditingController();
  final fs = FocusNode(), fn = FocusNode(), fm = FocusNode(), fw = FocusNode();
  Timer? t;
  bool focus = false;
  String? flash;

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none, height: 1.2);

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(milliseconds: 1200), (_) => _scans());
    for (final f in [fs, fn, fm, fw, fx]) {
      f.addListener(() => _focus(fs.hasFocus || fn.hasFocus || fm.hasFocus || fw.hasFocus || fx.hasFocus));
    }
  }

  @override
  void dispose() {
    t?.cancel();
    _focus(false);
    for (final c in [tc, nc, mc, wc]) {
      c.dispose();
    }
    for (final f in [fs, fn, fm, fw]) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _focus(bool on) async {
    if (focus == on) return;
    focus = on;
    try {
      await FlutterOverlayWindow.updateFlag(on ? OverlayFlag.focusPointer : OverlayFlag.defaultFlag);
    } catch (_) {}
    widget.onKb?.call(on);
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    try {
      final j = jsonDecode(p.getString('ovCat') ?? '{}') as Map;
      si = Map<String, dynamic>.from((j['si'] as Map?) ?? {'nm': j['shop'] ?? ''});
      if (upi.isEmpty) upi = '${si['upi'] ?? ''}';
      final no = (j['no'] as num?)?.toInt() ?? 0;
      billNo = (p.getInt('ovBillNo') ?? 0) > no ? p.getInt('ovBillNo')! : no;
      cat = ((j['items'] as List?) ?? []).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return _P('${m['n']}', '${m['cat'] ?? 'Other'}', (m['p'] as num?)?.toDouble() ?? 0, '${m['im'] ?? ''}', '${m['un'] ?? 'pc'}', (m['step'] as num?)?.toDouble() ?? 1,
            (m['st'] as num?)?.toInt() ?? 0, ((m['sz'] as List?) ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList(), ((m['c'] as List?) ?? []).map((x) => '$x').toList());
      }).toList();
    } catch (_) {}
    try {
      final x = jsonDecode(p.getString('ovCx') ?? '{}') as Map;
      custs = ((x['cu'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      upi = '${x['upi'] ?? ''}';
      staff = ((x['st'] as List?) ?? []).map((e) => '$e').toList();
      lastStaff = p.getString('ovStaff') ?? (staff.isNotEmpty ? staff.first : '');
    } catch (_) {}
    try {
      final b = jsonDecode(p.getString('ovBills') ?? '{}') as Map;
      final l = (b['b'] as List?) ?? [];
      if (l.isNotEmpty) {
        bl = l.map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          final c = <String, double>{};
          (m['c'] as Map? ?? {}).forEach((k, v) => c['$k'] = (v as num).toDouble());
          return {'c': c, 'pay': '${m['pay'] ?? 'Cash'}', 'cn': '${m['cn'] ?? ''}', 'cm': '${m['cm'] ?? ''}', 'dd': (m['dd'] as num?)?.toInt() ?? 0, 'st': '${m['st'] ?? ''}', 'sx': (m['sx'] as num?)?.toDouble() ?? -1.0};
        }).toList();
        cur = ((b['cur'] as num?)?.toInt() ?? 0).clamp(0, bl.length - 1);
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    double tot = 0;
    int n = 0;
    for (final b in bl) {
      final c = b['c'] as Map<String, double>;
      if (c.isEmpty) continue;
      n++;
      c.forEach((k, v) => tot += _price(k) * v);
    }
    final nm = cn.isNotEmpty ? cn.split(' ').first : (_phone.length == 10 ? '••${_phone.substring(6)}' : '');
    await p.setString('ovBills', jsonEncode({'b': bl, 'cur': cur, 'tot': tot, 'n': n, 'nm': nm}));
  }

  Future<void> _scans() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final l = p.getStringList('ovScan') ?? [];
      if (l.isEmpty) return;
      await p.remove('ovScan');
      for (final c in l) {
        _code(c, quiet: true);
      }
    } catch (_) {}
  }

  _P? _byName(String n) {
    for (final x in cat) {
      if (x.n == n) return x;
    }
    return null;
  }

  double _price(String key) {
    final parts = key.split(' · ');
    final p = _byName(parts.first);
    if (p == null) return 0;
    if (parts.length > 1) {
      for (final s in p.sz) {
        if ('${s['l']}' == parts[1] && (s['p'] as num? ?? 0) > 0) return (s['p'] as num).toDouble();
      }
    }
    return p.p;
  }

  int _stock(String key) {
    final parts = key.split(' · ');
    final p = _byName(parts.first);
    if (p == null) return 0;
    if (parts.length > 1) {
      for (final s in p.sz) {
        if ('${s['l']}' == parts[1]) return (s['s'] as num?)?.toInt() ?? 0;
      }
    }
    return p.st;
  }

  double _inC(_P p) => cart.entries.where((e) => e.key == p.n || e.key.startsWith('${p.n} · ')).fold<double>(0, (a, e) => a + e.value);

  void _add(String key, double d) {
    final p = _byName(key.split(' · ').first);
    final step = p?.step ?? 1;
    final nq = (((cart[key] ?? 0) + d * step) * 100).round() / 100;
    if (nq <= 0) {
      cart.remove(key);
    } else {
      if (nq > _stock(key)) {
        _flash('Stock sirf ${_stock(key)} hai');
        return;
      }
      cart[key] = nq;
    }
    HapticFeedback.selectionClick();
    _save();
    setState(() {});
  }

  void _flash(String m) {
    setState(() => flash = m);
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && flash == m) setState(() => flash = null);
    });
  }

  bool _code(String c, {bool quiet = false}) {
    c = c.replaceAll(RegExp(r'\s'), '');
    if (c.isEmpty) return false;
    for (final p in cat) {
      for (final s in p.sz) {
        if ('${s['c']}' == c) {
          _add('${p.n} · ${s['l']}', 1);
          _flash('✓ ${_short(p.n)} (${s['l']}) juda');
          return true;
        }
      }
      if (p.codes.contains(c)) {
        _add(p.n, 1);
        _flash('✓ ${_short(p.n)} juda');
        return true;
      }
    }
    if (!quiet) _flash('Ye barcode kisi product par nahi');
    return false;
  }

  String _short(String n) => n.split(' – ').first;
  double get _total => cart.entries.fold(0, (a, e) => a + _price(e.key) * e.value);
  double get _qty => cart.values.fold(0, (a, v) => a + v);
  String _r(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';
  String _qs(double v) => v % 1 == 0 ? '${v.toInt()}' : '$v';
  String get _phone => cm.replaceAll(RegExp(r'\D'), '');

  double get _cashPart => pay == 'Split' ? (sx < 0 ? (_total / 2).roundToDouble() : sx.clamp(0, _total).toDouble()) : (pay == 'Cash' ? _total : 0);
  double get _upiPart => pay == 'UPI' ? _total : (pay == 'Split' ? _total - _cashPart : 0);

  Future<void> _bill() async {
    if (cart.isEmpty) return;
    if (upi.isEmpty) {
      try {
        final p = await SharedPreferences.getInstance();
        await p.reload();
        upi = '${(jsonDecode(p.getString('ovCx') ?? '{}') as Map)['upi'] ?? ''}';
      } catch (_) {}
    }
    final stf = st.isNotEmpty ? st : lastStaff;
    final cashP = _cashPart, upiP = _upiPart;
    if (pay == 'Udhaar' && _phone.length != 10) {
      setState(() => custSheet = true);
      _flash('Udhaar ke liye grahak ka mobile likhein');
      return;
    }
    billNo = billNo + 1;
    final no = billNo;
    final items = cart.entries.map((e) => {'k': e.key, 'q': e.value, 'u': _price(e.key)}).toList();
    await widget.queue('qb|${jsonEncode({'it': items, 'pay': pay, 'cn': cn, 'cm': _phone, 'dd': dd, 'st': stf, 'sx': cashP, 'ts': DateTime.now().millisecondsSinceEpoch})}');
    final now = DateTime.now().subtract(Duration(days: dd));
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    done = {
      'no': '#B-$no',
      'dt': '${now.day} ${mo[now.month - 1]} ${now.year}, $h:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'am' : 'pm'}',
      'it': items,
      't': _total,
      'q': _qty,
      'pay': pay,
      'cn': cn,
      'cm': _phone,
      'st': stf,
      'cashP': cashP,
      'upiP': upiP,
    };
    wc.text = _phone;
    if (bl.length > 1) {
      bl.removeAt(cur);
      cur = cur.clamp(0, bl.length - 1);
    } else {
      bl[0] = _nb();
    }
    nc.clear();
    mc.clear();
    sheet = false;
    await _save();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('ovBillNo', no);
      final d = jsonDecode(p.getString('ovToday') ?? '{}') as Map;
      final s = double.tryParse('${d['s'] ?? '0'}'.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0;
      await p.setString('ovToday', jsonEncode({...d, 's': _r(s + (done!['t'] as double)), 'n': ((d['n'] as num?) ?? 0) + 1}));
    } catch (_) {}
    HapticFeedback.mediumImpact();
    setState(() {});
  }

  String _txt() {
    final d = done!;
    final lines = (d['it'] as List).map((e) => '• ${e['k']} × ${_qs((e['q'] as num).toDouble())} = ${_r((e['u'] as num) * (e['q'] as num))}').join('\n');
    return '🧾 *${si['nm'] ?? 'Bill'}*\nBill ${d['no']} · ${d['dt']}\n$lines\n━━━━━━━━\n*Total: ${_r(d['t'] as num)}* · ${d['pay']}\nDhanyavaad 🙏${(si['ph'] ?? '').toString().isNotEmpty ? '\n📞 ${si['ph']}' : ''}';
  }

  /// WhatsApp: number ho to seedha usi grahak ki chat khulti hai
  Future<void> _wa() async {
    final num = wc.text.replaceAll(RegExp(r'\D'), '');
    if (num.isNotEmpty && num.length != 10) {
      _flash('Mobile 10 ank ka likhein');
      return;
    }
    await widget.onMin?.call();
    await Future.delayed(const Duration(milliseconds: 250));
    final txt = Uri.encodeComponent(_txt());
    final url = num.length == 10 ? 'https://wa.me/91$num?text=$txt' : 'https://wa.me/?text=$txt';
    for (final pkg in ['com.whatsapp', 'com.whatsapp.w4b', null]) {
      try {
        await AndroidIntent(action: 'action_view', data: url, package: pkg, flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
        return;
      } catch (_) {}
    }
    _flash('WhatsApp nahi khula');
  }

  // ---------- chhote widgets ----------
  Widget _thumb(_P? p, double w, double h, {double r = 10}) {
    Uint8List? b = p == null ? null : _img[p.n];
    if (p != null && b == null && p.im.startsWith('data:')) {
      try {
        b = base64Decode(p.im.split(',').last);
        _img[p.n] = b;
      } catch (_) {}
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: Container(
        width: w,
        height: h,
        color: Colors.white,
        alignment: Alignment.center,
        child: b != null
            ? Image.memory(b, width: w, height: h, fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true)
            : Text((p?.n ?? '?').split(RegExp(r'\s+')).take(2).map((x) => x.isEmpty ? '' : x[0]).join().toUpperCase(), style: _ts(w * .26, FontWeight.w800, const Color(0xFF8A6A3A))),
      ),
    );
  }

  Widget _btn(String t, Color bg, Color fg, VoidCallback? f, {double h = 42, IconData? ic}) => GestureDetector(
        onTap: f,
        child: Container(
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(13)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (ic != null) ...[Icon(ic, size: 18, color: fg), const SizedBox(width: 6)],
              Text(t, style: _ts(13.5, FontWeight.w800, fg)),
            ])),
      );

  Widget _step(String key) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0xFFBBF0CF))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _mini(Icons.remove_rounded, () => _add(key, -1)),
          SizedBox(width: 30, child: Text(_qs(cart[key] ?? 0), textAlign: TextAlign.center, style: _ts(13, FontWeight.w800, const Color(0xFF15803D)))),
          _mini(Icons.add_rounded, () => _add(key, 1)),
        ]),
      );

  Widget _mini(IconData i, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(width: 24, height: 24, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(7)), child: Icon(i, size: 15, color: const Color(0xFF15803D))),
      );

  Widget _field(TextEditingController c, FocusNode f, String hint, {TextInputType? kb, IconData? ic, ValueChanged<String>? onSub, ValueChanged<String>? onCh, Widget? tail}) => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.5)),
        child: Row(children: [
          if (ic != null) ...[Icon(ic, size: 17, color: _mut), const SizedBox(width: 6)],
          Expanded(
            child: TextField(
              controller: c,
              focusNode: f,
              keyboardType: kb,
              style: _ts(13, FontWeight.w700, _ink),
              decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: hint, hintStyle: _ts(12.5, FontWeight.w600, const Color(0xFFB5A98F))),
              onChanged: onCh,
              onSubmitted: onSub,
            ),
          ),
          if (tail != null) tail,
        ]),
      );

  // ---------- main ----------
  @override
  Widget build(BuildContext context) {
    if (done != null) return _invoice();
    final cats = <String>['All', ...{for (final p in cat) p.cat}];
    final ql = q.toLowerCase();
    var list = cat.where((p) => (ccat == 'All' || p.cat == ccat) && (ql.isEmpty || p.n.toLowerCase().contains(ql))).toList();
    if (flt == 'stk') list = list.where((p) => p.st > 0).toList();
    if (flt == 'cart') list = list.where((p) => _inC(p) > 0).toList();
    if (flt == 'lo') list.sort((a, b) => a.p.compareTo(b.p));
    if (flt == 'hi') list.sort((a, b) => b.p.compareTo(a.p));
    return Container(
      color: _bg,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // header
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Row(children: [
              GestureDetector(onTap: widget.onClose, child: const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.arrow_back_rounded, size: 20, color: _ink))),
              Expanded(
                child: _field(tc, fs, 'Naam ya barcode…', ic: Icons.search_rounded, tail: GestureDetector(onTap: () => widget.onApp('scan:'), child: Container(width: 28, height: 28, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white))), onCh: (v) => setState(() => q = v), onSub: (v) {
                  if (_code(v)) {
                    tc.clear();
                    setState(() => q = '');
                  }
                  fs.requestFocus();
                }),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => widget.onApp('om:'),
                child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(11)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.inventory_2_outlined, size: 15, color: Color(0xFFF5D58A)),
                      const SizedBox(width: 4),
                      Text('Orders', style: _ts(11, FontWeight.w800, const Color(0xFFF5D58A))),
                    ])),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => widget.onApp('bill:'),
                child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(11)),
                    child: Text('ऐप ›', style: _ts(11, FontWeight.w800, _ink))),
              ),
            ]),
          ),
          Expanded(
            child: cat.isEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Products abhi nahi aaye — Karo Business ek baar kholein', textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, _mut))))
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // baayein category
                    Container(
                      width: 56,
                      margin: const EdgeInsets.only(left: 6, bottom: 60),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        children: cats.map((c) {
                          final on = c == ccat;
                          final first = cat.firstWhere((p) => c == 'All' || p.cat == c, orElse: () => cat.first);
                          final n = c == 'All' ? cat.length : cat.where((p) => p.cat == c).length;
                          return GestureDetector(
                            onTap: () => setState(() => ccat = c),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(color: on ? const Color(0xFFFFF7E8) : Colors.transparent, border: Border(right: BorderSide(color: on ? _grn : Colors.transparent, width: 3))),
                              child: Column(children: [
                                Stack(clipBehavior: Clip.none, children: [
                                  _thumb(first, 34, 34, r: 17),
                                  Positioned(
                                      right: -6,
                                      top: -4,
                                      child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(8)),
                                          child: Text('$n', style: _ts(8.5, FontWeight.w800, _ink)))),
                                ]),
                                const SizedBox(height: 3),
                                Text(c == 'All' ? 'All' : c, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(9.5, on ? FontWeight.w800 : FontWeight.w600, on ? _ink : _mut)),
                              ]),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    // daayein filter + products
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SizedBox(
                          height: 34,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            children: [['all', 'Sab'], ['stk', 'Stock me'], ['lo', 'Daam ↑'], ['hi', 'Daam ↓'], ['cart', 'Bill me']].map((f) {
                              final on = flt == f[0];
                              return GestureDetector(
                                onTap: () => setState(() => flt = f[0]),
                                child: Container(
                                  margin: const EdgeInsets.only(right: 5),
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: on ? _ink : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? _ink : const Color(0xFFE3D6BD), width: 1.5)),
                                  child: Text(f[1], style: _ts(11, FontWeight.w700, on ? Colors.white : const Color(0xFF3D3426))),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: GridView.builder(
                            padding: const EdgeInsets.fromLTRB(5, 0, 6, 64),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 5, crossAxisSpacing: 4, childAspectRatio: .56),
                            itemCount: list.length,
                            itemBuilder: (_, i) => _card(list[i]),
                          ),
                        ),
                      ]),
                    ),
                  ]),
          ),
        ]),
        // neeche kaali patti
        Positioned(left: 8, right: 8, bottom: 8, child: _bar()),
        if (sheet) _billSheet(),
        if (custSheet) _custSheet(),
        if (calSheet) _calSheet(),
        if (pick != null) _sizes(pick!),
        if (flash != null)
          Positioned(
            left: 20,
            right: 20,
            top: 60,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
              child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
            ),
          ),
      ]),
    );
  }

  Widget _card(_P p) {
    final inC = _inC(p);
    final out = p.st <= 0;
    return GestureDetector(
      onTap: out
          ? null
          : () {
              if (p.sz.isNotEmpty) {
                setState(() => pick = p);
              } else {
                _add(p.n, 1);
              }
            },
      child: Opacity(
        opacity: out ? .45 : 1,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: inC > 0 ? _grn : const Color(0xFFF0E4C8), width: 1.5)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: LayoutBuilder(builder: (_, c) => _thumb(p, c.maxWidth, c.maxHeight))),
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                        gradient: inC > 0 ? null : const LinearGradient(colors: [Color(0xFFFFD36B), Color(0xFFF5A623)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
                        color: inC > 0 ? _grn : null,
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 4, offset: Offset(0, 2))]),
                    child: Text(inC > 0 ? '✓ ${_qs(inC)}' : '+ Add', style: _ts(10, FontWeight.w900, inC > 0 ? Colors.white : const Color(0xFF3B2A00))),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(_short(p.n), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w800, _ink)),
            Text(out ? 'khatam' : (p.st <= 3 ? '${_r(p.p)} · ⚠️ bas ${p.st}' : '${_r(p.p)} · ${p.st} pcs'), maxLines: 1, style: _ts(9.5, FontWeight.w800, p.st <= 3 ? const Color(0xFFDC2626) : const Color(0xFFC2410C))),
          ]),
        ),
      ),
    );
  }

  double _billTot(Map<String, dynamic> b) => (b['c'] as Map<String, double>).entries.fold(0, (a, e) => a + _price(e.key) * e.value);

  /// Neeche kaali patti: kai bill ek saath (Bill 1, Bill 2 …) + naya bill
  Widget _bar() {
    return Container(
      height: 54,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4))]),
      child: Row(children: [
        Expanded(
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < bl.length; i++) _chip(i),
            ],
          ),
        ),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: () {
            if (bl.length >= 5) {
              _flash('Ek saath 5 bill tak');
              return;
            }
            setState(() {
              bl.add(_nb());
              cur = bl.length - 1;
            });
            _save();
            _flash('Bill ${bl.length} shuru');
          },
          child: Container(width: 42, height: 42, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.add_rounded, size: 24, color: _ink)),
        ),
      ]),
    );
  }

  Widget _chip(int i) {
    final b = bl[i];
    final c = b['c'] as Map<String, double>;
    final on = i == cur;
    final q = c.values.fold<double>(0, (a, v) => a + v);
    final who = '${b['cn']}'.isNotEmpty ? '${b['cn']}' : ('${b['cm']}'.isNotEmpty ? '${b['cm']}' : 'Bill ${i + 1}');
    _P? th;
    if (c.isNotEmpty) th = _byName(c.keys.last.split(' · ').first);
    return GestureDetector(
      onTap: () {
        if (on) {
          if (c.isNotEmpty) setState(() => sheet = true);
        } else {
          setState(() => cur = i);
          _save();
        }
      },
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.fromLTRB(4, 0, 6, 0),
        decoration: BoxDecoration(
            color: on ? const Color(0x1FFFFFFF) : Colors.transparent, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? Colors.white : Colors.white24, width: on ? 1.5 : 1)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          c.isEmpty
              ? const SizedBox(width: 30, child: Icon(Icons.receipt_long_rounded, color: Colors.white54, size: 18))
              : Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)), child: _thumb(th, 28, 28, r: 14)),
          const SizedBox(width: 6),
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.isEmpty ? who : _r(_billTot(b)), style: _ts(c.isEmpty ? 11.5 : 14, FontWeight.w900, Colors.white)),
            Text(c.isEmpty ? 'khaali' : '${c.length} itm · ${_qs(q)} qty', style: _ts(9, FontWeight.w600, Colors.white60)),
          ]),
          if (on && (c.isNotEmpty || bl.length > 1)) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () {
                setState(() {
                  if (bl.length > 1) {
                    bl.removeAt(i);
                    cur = cur.clamp(0, bl.length - 1);
                  } else {
                    bl[0] = _nb();
                  }
                });
                _save();
              },
              child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: Color(0x33FFFFFF), shape: BoxShape.circle), child: const Icon(Icons.close_rounded, size: 13, color: Colors.white)),
            ),
          ],
        ]),
      ),
    );
  }

  String _dlab(int d) {
    final t = DateTime.now().subtract(Duration(days: d));
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${t.day} ${mo[t.month - 1]}${d == 0 ? ' · Aaj' : d == 1 ? ' · Kal' : ' · $d din pehle'}';
  }

  Widget _dateRow() => GestureDetector(onTap: () => setState(() => calSheet = true), child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
        decoration: BoxDecoration(color: dd > 0 ? const Color(0xFFFFF7ED) : Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: dd > 0 ? _org : const Color(0xFFE8DCC5), width: 1.5)),
        child: Row(children: [
          const Icon(Icons.event_rounded, size: 17, color: _mut),
          const SizedBox(width: 8),
          Expanded(child: Text('Date: ${_dlab(dd)}', style: _ts(12, FontWeight.w800, dd > 0 ? const Color(0xFFC2410C) : _ink))),
          _mini(Icons.chevron_left_rounded, () {
            if (dd < 60) setState(() => dd = dd + 1);
            _save();
          }),
          const SizedBox(width: 4),
          _mini(Icons.chevron_right_rounded, () {
            if (dd > 0) setState(() => dd = dd - 1);
            _save();
          }),
          const SizedBox(width: 4),
          _mini(Icons.calendar_month_rounded, () => setState(() => calSheet = true)),
        ]),
      ));

  /// app jaisa UPI QR
  Widget _qrBox(double amt, String note, {bool small = false}) {
    if (upi.isEmpty) {
      return GestureDetector(
        onTap: () => widget.onApp('upi:'),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFED7AA))),
          child: Text('⚠️ UPI ID nahi dali — QR ke liye ऐप me "Apni UPI ID daalein" ›', textAlign: TextAlign.center, style: _ts(11, FontWeight.w800, const Color(0xFFC2410C))),
        ),
      );
    }
    final data = 'upi://pay?pa=$upi&pn=${Uri.encodeComponent('${si['nm'] ?? ''}')}&am=${amt.toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent(note)}';
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
      child: small
          ? Row(children: [
              QrImageView(data: data, size: 92, backgroundColor: Colors.white, padding: EdgeInsets.zero),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Scan karke ${_r(amt)} pay karein', style: _ts(12.5, FontWeight.w800, _ink)),
                  const SizedBox(height: 2),
                  Text('UPI: $upi', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
                  Text('PhonePe · GPay · Paytm · BHIM', style: _ts(9.5, FontWeight.w600, _mut)),
                ]),
              ),
            ])
          : Column(children: [
              QrImageView(data: data, size: 170, backgroundColor: Colors.white, padding: EdgeInsets.zero),
              const SizedBox(height: 6),
              Text('Scan karke ${_r(amt)} pay karein', style: _ts(13, FontWeight.w800, Colors.black)),
              Text('UPI: $upi', style: _ts(10, FontWeight.w600, const Color(0xFF444444))),
              Text('PhonePe · GPay · Paytm · BHIM', style: _ts(9.5, FontWeight.w600, const Color(0xFF666666))),
            ]),
    );
  }

  Widget _calSheet() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _sheetWrap(
      onClose: () => setState(() => calSheet = false),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Bill ki date chunein', style: _ts(14.5, FontWeight.w800, _ink)),
        SizedBox(
          height: 300,
          child: Theme(
            data: ThemeData(colorScheme: const ColorScheme.light(primary: _org)),
            child: CalendarDatePicker(
              initialDate: today.subtract(Duration(days: dd)),
              firstDate: today.subtract(const Duration(days: 365)),
              lastDate: today,
              onDateChanged: (d) {
                setState(() {
                  dd = today.difference(DateTime(d.year, d.month, d.day)).inDays;
                  calSheet = false;
                });
                _save();
              },
            ),
          ),
        ),
        Row(children: [
          Expanded(child: _btn('Aaj', const Color(0xFFF2EEE5), _ink, () => setState(() { dd = 0; calSheet = false; _save(); }), h: 38)),
          const SizedBox(width: 6),
          Expanded(child: _btn('Kal', const Color(0xFFF2EEE5), _ink, () => setState(() { dd = 1; calSheet = false; _save(); }), h: 38)),
        ]),
      ]),
    );
  }

  Widget _sheetWrap({required Widget child, required VoidCallback onClose}) => Positioned.fill(
        child: GestureDetector(
          onTap: onClose,
          child: Container(
            color: const Color(0x73000000),
            alignment: focus ? Alignment.topCenter : Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () {},
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: BoxDecoration(color: const Color(0xFFFDFAF3), borderRadius: focus ? BorderRadius.circular(20) : const BorderRadius.vertical(top: Radius.circular(20))),
                child: child,
              ),
            ),
          ),
        ),
      );

  Widget _billSheet() => _sheetWrap(
        onClose: () => setState(() => sheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: const Color(0xFFE3D6BD), borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('Bill · ${cart.length} item · ${_qs(_qty)} qty', style: _ts(14.5, FontWeight.w800, _ink))),
            GestureDetector(onTap: () => setState(() => sheet = false), child: const Icon(Icons.close_rounded, size: 20, color: _mut)),
          ]),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: (pay == 'UPI' || pay == 'Split') ? 120 : 220),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: cart.keys.toList().reversed.map((k) {
                final p = _byName(k.split(' · ').first);
                final sz = k.contains(' · ') ? k.split(' · ')[1] : '';
                return Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.fromLTRB(5, 5, 8, 5),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
                  child: Row(children: [
                    _thumb(p, 36, 42, r: 8),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_short(k.split(' · ').first), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w800, _ink)),
                        Text('${sz.isNotEmpty ? 'Size $sz · ' : ''}${_r(_price(k))}', style: _ts(10, FontWeight.w600, _mut)),
                      ]),
                    ),
                    _step(k),
                    SizedBox(width: 60, child: Text(_r(_price(k) * (cart[k] ?? 0)), textAlign: TextAlign.right, style: _ts(12, FontWeight.w800, _ink))),
                  ]),
                );
              }).toList(),
            ),
          ),
          GestureDetector(
            onTap: () {
              nc.text = cn;
              mc.text = cm;
              setState(() => custSheet = true);
            },
            child: Container(
              margin: const EdgeInsets.only(top: 4, bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.5)),
              child: Row(children: [
                const Icon(Icons.person_outline_rounded, size: 18, color: _mut),
                const SizedBox(width: 8),
                Expanded(child: Text(cn.isEmpty && _phone.isEmpty ? 'Grahak jodein (naam / mobile)' : '${cn.isEmpty ? 'Grahak' : cn} · ${_phone.isEmpty ? 'mobile nahi' : _phone}', style: _ts(12, FontWeight.w700, cn.isEmpty && _phone.isEmpty ? _mut : _ink))),
                Text('›', style: _ts(14, FontWeight.w800, _org)),
              ]),
            ),
          ),
          _dateRow(),
          if (staff.isNotEmpty) ...[
            SizedBox(
              height: 30,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(padding: const EdgeInsets.only(right: 6, top: 7), child: Text('Kisne becha:', style: _ts(10.5, FontWeight.w700, _mut))),
                ...staff.map((n) {
                  final on = (st.isNotEmpty ? st : lastStaff) == n;
                  return GestureDetector(
                    onTap: () async {
                      setState(() {
                        st = n;
                        lastStaff = n;
                      });
                      _save();
                      final p = await SharedPreferences.getInstance();
                      await p.setString('ovStaff', n);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(right: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: on ? const Color(0xFF7C5CFF) : Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? const Color(0xFF7C5CFF) : const Color(0xFFE3D6BD))),
                      child: Text(n, style: _ts(11, FontWeight.w800, on ? Colors.white : _ink)),
                    ),
                  );
                }),
              ]),
            ),
            const SizedBox(height: 8),
          ],
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(12)),
            child: Row(
                children: [['Cash', '💵 Cash'], ['UPI', '📲 Online'], ['Split', '½ Aadha'], ['Udhaar', '📒 Udhaar']].map((m) {
              final on = pay == m[0];
              return Expanded(
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      pay = m[0];
                      if (m[0] == 'Split' && sx < 0) sxc.text = '${(_total / 2).round()}';
                    });
                    _save();
                  },
                  child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: on ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                      child: Text(m[1], maxLines: 1, style: _ts(10.5, FontWeight.w800, on ? const Color(0xFFF5D58A) : _mut))),
                ),
              );
            }).toList()),
          ),
          if (pay == 'Split') ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: _field(sxc, fx, 'Cash kitna', ic: Icons.payments_outlined, kb: TextInputType.number, onCh: (v) {
                  setState(() => sx = (double.tryParse(v) ?? 0).clamp(0, _total).toDouble());
                  _save();
                }),
              ),
              const SizedBox(width: 6),
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(11)),
                child: Text('Online ${_r(_upiPart)}', style: _ts(12, FontWeight.w800, const Color(0xFF15803D))),
              ),
            ]),
          ],
          if ((pay == 'UPI' || pay == 'Split') && _upiPart > 0) ...[
            const SizedBox(height: 6),
            _qrBox(_upiPart, 'Bill', small: true),
          ],
          const SizedBox(height: 8),
          _btn('✓ Bill banayein · ${_r(_total)}', _grn, Colors.white, _bill, h: 46),
        ]),
      );

  Widget _custSheet() => _sheetWrap(
        onClose: () => setState(() => custSheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Grahak', style: _ts(15, FontWeight.w800, _ink)),
          const SizedBox(height: 2),
          Text('Mobile likhne se bill seedha usi ke WhatsApp par jayega', style: _ts(11, FontWeight.w600, _mut)),
          const SizedBox(height: 10),
          _field(nc, fn, 'Naam (optional)', ic: Icons.person_outline_rounded, onCh: (_) => setState(() {})),
          const SizedBox(height: 6),
          _field(mc, fm, 'Mobile — 10 ank', ic: Icons.phone_iphone_rounded, kb: TextInputType.phone, onCh: (v) {
            final m = v.replaceAll(RegExp(r'\D'), '');
            if (m.length == 10) {
              final c = _custBy(m);
              if (c != null && nc.text.trim().isEmpty) nc.text = '${c['n']}';
            }
            setState(() {});
          }),
          ..._custHints(),
          const SizedBox(height: 10),
          _btn('✓ Jodein', _ink, const Color(0xFFF5D58A), () {
            final m = mc.text.replaceAll(RegExp(r'\D'), '');
            if (m.isNotEmpty && m.length != 10) {
              _flash('Mobile 10 ank ka likhein');
              return;
            }
            cn = nc.text.trim();
            cm = m;
            FocusScope.of(context).unfocus();
            _save();
            setState(() => custSheet = false);
          }),
        ]),
      );

  Map<String, dynamic>? _custBy(String m) {
    for (final c in custs) {
      if ('${c['m']}'.replaceAll(RegExp(r'\D'), '').endsWith(m) && m.length >= 10) return c;
    }
    return null;
  }

  /// purana grahak: baaki aur pichhli khareed
  List<Widget> _custHints() {
    final m = mc.text.replaceAll(RegExp(r'\D'), '');
    final nq = nc.text.trim().toLowerCase();
    final exact = m.length == 10 ? _custBy(m) : null;
    if (exact != null) {
      final due = (exact['due'] as num?)?.toDouble() ?? 0;
      return [
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: due > 0 ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(12), border: Border.all(color: due > 0 ? const Color(0xFFFECACA) : const Color(0xFFBBF7D0))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('✓ Purane grahak · ${exact['n']}', style: _ts(12.5, FontWeight.w800, _ink)),
            if (due > 0) Text('⚠️ Pichhla baaki: ${_r(due)}', style: _ts(12, FontWeight.w800, const Color(0xFFDC2626))),
            if ('${exact['last'] ?? ''}'.isNotEmpty) Text('Pichhli baar: ${exact['last']}${(exact['la'] as num? ?? 0) > 0 ? ' · ${_r(exact['la'] as num)}' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, _mut)),
          ]),
        ),
      ];
    }
    if (m.length < 3 && nq.length < 2) return [];
    final hits = custs.where((c) => (m.length >= 3 && '${c['m']}'.contains(m)) || (nq.length >= 2 && '${c['n']}'.toLowerCase().contains(nq))).take(3).toList();
    return hits
        .map((c) => GestureDetector(
              onTap: () {
                nc.text = '${c['n']}';
                mc.text = '${c['m']}'.replaceAll(RegExp(r'\D'), '');
                setState(() {});
              },
              child: Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
                child: Row(children: [
                  Expanded(child: Text('${c['n']} · ${c['m']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w700, _ink))),
                  if ((c['due'] as num? ?? 0) > 0) Text('Baaki ${_r(c['due'] as num)}', style: _ts(10.5, FontWeight.w800, const Color(0xFFDC2626))),
                ]),
              ),
            ))
        .toList();
  }

  /// invoice ki photo bana kar WhatsApp par
  Future<void> _waPhoto() async {
    try {
      final b = invKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return _wa();
      final img = await b.toImage(pixelRatio: 2.5);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return _wa();
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/bill-${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(bd.buffer.asUint8List());
      await widget.onMin?.call();
      await Future.delayed(const Duration(milliseconds: 250));
      await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], text: _txt());
    } catch (_) {
      _flash('Photo nahi bani — text bhej rahe hain');
      await _wa();
    }
  }

  Widget _sizes(_P p) => _sheetWrap(
        onClose: () => setState(() => pick = null),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _thumb(p, 44, 52, r: 9),
            const SizedBox(width: 8),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.n, maxLines: 2, overflow: TextOverflow.ellipsis, style: _ts(13, FontWeight.w800, _ink)),
              Text('${_r(p.p)} · size chunein', style: _ts(10.5, FontWeight.w600, _mut)),
            ])),
          ]),
          const SizedBox(height: 8),
          ...p.sz.map((s) {
            final key = '${p.n} · ${s['l']}';
            final st = (s['s'] as num?)?.toInt() ?? 0;
            final on = (cart[key] ?? 0) > 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(color: on ? const Color(0xFFFFF7ED) : Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: on ? _org : _line, width: 1.5)),
              child: Row(children: [
                SizedBox(width: 40, child: Text('${s['l']}', style: _ts(14, FontWeight.w800, _ink))),
                Expanded(child: Text(st > 0 ? '$st stock' : 'khatam', style: _ts(10.5, FontWeight.w600, st > 0 ? _mut : const Color(0xFFDC2626)))),
                if (st > 0) _step(key),
              ]),
            );
          }),
          const SizedBox(height: 4),
          _btn('✓ Ho gaya', _ink, const Color(0xFFF5D58A), () => setState(() => pick = null), h: 40),
        ]),
      );

  // ---------- invoice (ऐप jaisa) ----------
  Widget _kv(String k, String v, {bool b = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(children: [Text(k, style: _ts(10.5, FontWeight.w500, const Color(0xFF555555))), const Spacer(), Text(v, style: _ts(10.5, b ? FontWeight.w800 : FontWeight.w700, Colors.black))]),
      );

  Widget _dash() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
            builder: (_, c) => Row(children: List.generate((c.maxWidth / 6).floor(), (i) => Container(width: 3, height: 1, margin: const EdgeInsets.only(right: 3), color: const Color(0xFFBBBBBB))))),
      );

  Widget _invoice() {
    final d = done!;
    final it = (d['it'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return Container(
      color: const Color(0xFFEDE6D8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
          child: Row(children: [
            Container(width: 34, height: 34, decoration: const BoxDecoration(color: _grn, shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: Colors.white, size: 22)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Bill ban gaya! · ${_r(d['t'] as num)}', style: _ts(14.5, FontWeight.w800, _ink)),
                Text('${d['no']} · ${d['pay']} · ${(d['cn'] as String).isNotEmpty ? d['cn'] : 'Walk-in'}', style: _ts(10.5, FontWeight.w600, const Color(0xFFB45309))),
              ]),
            ),
            GestureDetector(onTap: () => setState(() => done = null), child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.close_rounded, size: 20, color: _ink))),
          ]),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: RepaintBoundary(key: invKey, child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4), boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 10, offset: Offset(0, 3))]),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Container(width: 34, height: 34, decoration: const BoxDecoration(color: Color(0xFFF3EBDD), shape: BoxShape.circle), child: const Icon(Icons.checkroom_rounded, size: 19, color: Color(0xFFB45309)))),
                const SizedBox(height: 5),
                Text('${si['nm'] ?? ''}', textAlign: TextAlign.center, style: _ts(15, FontWeight.w800, Colors.black)),
                if ('${si['addr'] ?? ''}'.isNotEmpty) Text('${si['addr']}', textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                if ('${si['ph'] ?? ''}'.isNotEmpty) Text('📞 ${si['ph']}', textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                if ('${si['gst'] ?? ''}'.isNotEmpty) Text('GSTIN: ${si['gst']}', textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                const SizedBox(height: 8),
                Container(
                    color: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text('${'${si['gst'] ?? ''}'.isNotEmpty ? 'TAX ' : ''}INVOICE', textAlign: TextAlign.center, style: _ts(10.5, FontWeight.w800, Colors.white).copyWith(letterSpacing: 2))),
                const SizedBox(height: 6),
                _kv('Bill no.', '${d['no']}', b: true),
                _kv('Date', '${d['dt']}'),
                _kv('Payment', '${d['pay'] == 'UPI' ? 'Online' : (d['pay'] == 'Split' ? 'Aadha Cash · Aadha Online' : d['pay'])}'),
                _dash(),
                Text('BILL TO', style: _ts(9, FontWeight.w800, const Color(0xFF888888)).copyWith(letterSpacing: 1)),
                Text((d['cn'] as String).isNotEmpty ? '${d['cn']}' : ((d['cm'] as String).isNotEmpty ? 'Grahak' : 'Walk-in customer'), style: _ts(12.5, FontWeight.w800, Colors.black)),
                if ((d['cm'] as String).isNotEmpty) Text('📱 +91 ${d['cm']}', style: _ts(10, FontWeight.w500, const Color(0xFF444444))),
                _dash(),
                Row(children: [Text('Item · Qty × Rate', style: _ts(9, FontWeight.w800, const Color(0xFF888888))), const Spacer(), Text('Amount', style: _ts(9, FontWeight.w800, const Color(0xFF888888)))]),
                const SizedBox(height: 4),
                ...it.map((e) {
                  final k = '${e['k']}';
                  final p = _byName(k.split(' · ').first);
                  final sz = k.contains(' · ') ? k.split(' · ')[1] : '';
                  final qq = (e['q'] as num).toDouble(), u = (e['u'] as num).toDouble();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _thumb(p, 34, 40, r: 6),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(k.split(' · ').first, style: _ts(11, FontWeight.w800, Colors.black)),
                          if (sz.isNotEmpty) Text('Size: $sz', style: _ts(9.5, FontWeight.w500, const Color(0xFF666666))),
                          Text('${_qs(qq)} × ${_r(u)}', style: _ts(10, FontWeight.w800, Colors.black)),
                        ]),
                      ),
                      Text(_r(qq * u), style: _ts(11, FontWeight.w800, Colors.black)),
                    ]),
                  );
                }),
                _dash(),
                _kv('Subtotal (${_qs((d['q'] as num).toDouble())} pcs)', _r(d['t'] as num)),
                const SizedBox(height: 6),
                Container(
                  color: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(children: [Text('TOTAL', style: _ts(12, FontWeight.w800, Colors.white)), const Spacer(), Text(_r(d['t'] as num), style: _ts(14, FontWeight.w900, Colors.white))]),
                ),
                const SizedBox(height: 8),
                if (d['pay'] == 'Split') _kv('Cash · Online', '${_r(d['cashP'] as num)} · ${_r(d['upiP'] as num)}'),
                if ('${d['st'] ?? ''}'.isNotEmpty) _kv('Becha', '${d['st']}'),
                if ((d['upiP'] as num? ?? 0) > 0) ...[
                  _dash(),
                  _qrBox((d['upiP'] as num).toDouble(), 'Bill ${d['no']}'),
                  if (paid) Padding(padding: const EdgeInsets.only(top: 4), child: Text('✅ Paisa mil gaya', textAlign: TextAlign.center, style: _ts(11, FontWeight.w800, _grn))),
                ],
                const SizedBox(height: 8),
                Text('Dhanyavaad 🙏 Phir aaiye', textAlign: TextAlign.center, style: _ts(10, FontWeight.w700, const Color(0xFF666666))),
              ]),
            )),
          ),
        ),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(children: [
            Row(children: [
              Expanded(child: _field(wc, fw, 'Grahak ka mobile (WhatsApp)', ic: Icons.phone_iphone_rounded, kb: TextInputType.phone)),
            ]),
            const SizedBox(height: 8),
            if ((d['upiP'] as num? ?? 0) > 0 && upi.isNotEmpty && !paid) ...[
              _btn('✓ Paisa mil gaya', const Color(0xFFECFDF3), const Color(0xFF15803D), () => setState(() => paid = true), h: 36),
              const SizedBox(height: 6),
            ],
            Row(children: [
              Expanded(flex: 5, child: _btn('📷 Photo WhatsApp', _grn, Colors.white, _waPhoto, h: 44)),
              const SizedBox(width: 6),
              Expanded(flex: 4, child: _btn('💬 Text (number)', const Color(0xFFDCFCE7), const Color(0xFF15803D), _wa, h: 44)),
            ]),
            const SizedBox(height: 6),
            _btn('+ Naya bill', _ink, const Color(0xFFF5D58A), () => setState(() { done = null; paid = false; }), h: 40),
            const SizedBox(height: 4),
            GestureDetector(
                onTap: () => widget.onApp('bills:'),
                child: Padding(padding: const EdgeInsets.all(5), child: Text('Print / PDF ke liye ऐप me kholein ›', style: _ts(11, FontWeight.w800, _mut)))),
          ]),
        ),
      ]),
    );
  }
}
