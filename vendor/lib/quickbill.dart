import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Floating patti ke andar hi Quick Bill — ऐप khole bina.
/// Products web se aate hain (prefs `ovCat`), bill `ovQ` me `qb|…` banke jaata hai,
/// ऐप khulte hi web use asli bill me badal deta hai (bill no., stock, khata).
class QuickBill extends StatefulWidget {
  final VoidCallback onClose;
  final void Function(String target) onApp;
  final Future<void> Function(String q) queue;
  const QuickBill({super.key, required this.onClose, required this.onApp, required this.queue});
  @override
  State<QuickBill> createState() => _QBState();
}

class _P {
  final String n, im, un;
  final double p, step;
  final int st;
  final List<Map<String, dynamic>> sz;
  final List<String> codes;
  _P(this.n, this.p, this.im, this.un, this.step, this.st, this.sz, this.codes);
}

class _QBState extends State<QuickBill> {
  static const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _grn = Color(0xFF16A34A), _org = Color(0xFFEE6A0D);
  List<_P> cat = [];
  final Map<String, double> cart = {}; // key "Naam · M" -> qty
  final Map<String, Uint8List> _img = {};
  String q = '', pay = 'Cash', shop = '';
  _P? pick; // size chunne ke liye
  Map<String, dynamic>? done; // bill ban gaya
  final tc = TextEditingController();
  final fn = FocusNode();
  Timer? t;
  bool focus = false;
  String? flash;

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none);

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(milliseconds: 1200), (_) => _scans());
    fn.addListener(() => _focus(fn.hasFocus));
  }

  @override
  void dispose() {
    t?.cancel();
    _focus(false);
    tc.dispose();
    fn.dispose();
    super.dispose();
  }

  Future<void> _focus(bool on) async {
    if (focus == on) return;
    focus = on;
    try {
      await FlutterOverlayWindow.updateFlag(on ? OverlayFlag.focusPointer : OverlayFlag.defaultFlag);
    } catch (_) {}
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    try {
      final j = jsonDecode(p.getString('ovCat') ?? '{}') as Map;
      shop = '${j['shop'] ?? ''}';
      cat = ((j['items'] as List?) ?? []).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return _P('${m['n']}', (m['p'] as num?)?.toDouble() ?? 0, '${m['im'] ?? ''}', '${m['un'] ?? 'pc'}', (m['step'] as num?)?.toDouble() ?? 1, (m['st'] as num?)?.toInt() ?? 0,
            ((m['sz'] as List?) ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList(), ((m['c'] as List?) ?? []).map((x) => '$x').toList());
      }).toList();
    } catch (_) {}
    try {
      final b = jsonDecode(p.getString('ovBill') ?? '{}') as Map;
      (b['c'] as Map? ?? {}).forEach((k, v) => cart['$k'] = (v as num).toDouble());
      pay = '${b['pay'] ?? 'Cash'}';
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('ovBill', jsonEncode({'c': cart, 'pay': pay}));
  }

  /// Camera (ऐप wala scanner) se aaye codes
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

  void _add(String key, double d) {
    final p = _byName(key.split(' · ').first);
    final step = p?.step ?? 1;
    final nq = ((cart[key] ?? 0) + d * step * 100).round() / 100;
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
          _flash('✓ ${p.n.split(' – ').first} (${s['l']}) juda');
          return true;
        }
      }
      if (p.codes.contains(c)) {
        _add(p.n, 1);
        _flash('✓ ${p.n.split(' – ').first} juda');
        return true;
      }
    }
    if (!quiet) _flash('Ye barcode kisi product par nahi');
    return false;
  }

  void _tapP(_P p) {
    if (p.sz.isNotEmpty) {
      setState(() => pick = p);
    } else {
      _add(p.n, 1);
    }
  }

  double get _total => cart.entries.fold(0, (a, e) => a + _price(e.key) * e.value);
  String _r(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';

  Future<void> _bill() async {
    if (cart.isEmpty) return;
    final items = cart.entries.map((e) => {'k': e.key, 'q': e.value}).toList();
    final tot = _total;
    await widget.queue('qb|${jsonEncode({'it': items, 'pay': pay, 'ts': DateTime.now().millisecondsSinceEpoch})}');
    final lines = cart.entries.map((e) => '• ${e.key} × ${e.value % 1 == 0 ? e.value.toInt() : e.value} = ${_r(_price(e.key) * e.value)}').join('\n');
    done = {'t': tot, 'n': cart.length, 'txt': '🧾 ${shop.isEmpty ? 'Bill' : shop}\n$lines\n—————\nTotal: ${_r(tot)} · $pay\nDhanyavaad 🙏'};
    cart.clear();
    await _save();
    try {
      final p = await SharedPreferences.getInstance();
      final d = jsonDecode(p.getString('ovToday') ?? '{}') as Map;
      final s = double.tryParse('${d['s'] ?? '0'}'.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0;
      await p.setString('ovToday', jsonEncode({...d, 's': _r(s + tot), 'n': ((d['n'] as num?) ?? 0) + 1}));
    } catch (_) {}
    HapticFeedback.mediumImpact();
    setState(() {});
  }

  Future<void> _wa() async {
    try {
      await AndroidIntent(action: 'android.intent.action.SEND', type: 'text/plain', package: 'com.whatsapp', arguments: {'android.intent.extra.TEXT': '${done?['txt'] ?? ''}'}, flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
    } catch (_) {
      try {
        await AndroidIntent(action: 'android.intent.action.SEND', type: 'text/plain', arguments: {'android.intent.extra.TEXT': '${done?['txt'] ?? ''}'}, flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
      } catch (_) {}
    }
  }

  Widget _thumb(_P p, double s) {
    Uint8List? b = _img[p.n];
    if (b == null && p.im.startsWith('data:')) {
      try {
        b = base64Decode(p.im.split(',').last);
        _img[p.n] = b;
      } catch (_) {}
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(s * .22),
      child: Container(
        width: s,
        height: s,
        color: const Color(0xFFF3EBDD),
        alignment: Alignment.center,
        child: b != null
            ? Image.memory(b, width: s, height: s, fit: BoxFit.cover, gaplessPlayback: true)
            : Text(p.n.split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase(), style: _ts(s * .3, FontWeight.w800, const Color(0xFF8A6A3A))),
      ),
    );
  }

  Widget _btn(String t, Color bg, Color fg, VoidCallback f, {double h = 40}) => GestureDetector(
        onTap: f,
        child: Container(height: h, alignment: Alignment.center, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)), child: Text(t, style: _ts(13, FontWeight.w800, fg))),
      );

  Widget _step(String key) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0xFFBBF0CF))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _mini(Icons.remove_rounded, () => _add(key, -1)),
          SizedBox(
              width: 34,
              child: Text('${(cart[key] ?? 0) % 1 == 0 ? (cart[key] ?? 0).toInt() : cart[key]}', textAlign: TextAlign.center, style: _ts(13, FontWeight.w800, const Color(0xFF15803D)))),
          _mini(Icons.add_rounded, () => _add(key, 1)),
        ]),
      );

  Widget _mini(IconData i, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(width: 24, height: 24, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(7)), child: Icon(i, size: 15, color: const Color(0xFF15803D))),
      );

  @override
  Widget build(BuildContext context) {
    if (done != null) return _done();
    final ql = q.toLowerCase();
    final list = cat.where((p) => ql.isEmpty || p.n.toLowerCase().contains(ql)).toList();
    return Stack(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            GestureDetector(onTap: widget.onClose, child: const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.arrow_back_rounded, size: 20, color: _ink))),
            Expanded(child: Text('🧾 Quick bill', style: _ts(16, FontWeight.w800, _ink))),
            GestureDetector(
              onTap: () => widget.onApp('bill:'),
              child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(8)),
                  child: Text('ऐप ›', style: _ts(11, FontWeight.w800, _ink))),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.5)),
                child: Row(children: [
                  const Icon(Icons.search_rounded, size: 17, color: _mut),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: tc,
                      focusNode: fn,
                      style: _ts(13, FontWeight.w700, _ink),
                      decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Naam ya barcode…', hintStyle: _ts(12.5, FontWeight.w600, const Color(0xFFB5A98F))),
                      onChanged: (v) => setState(() => q = v),
                      onSubmitted: (v) {
                        if (_code(v)) {
                          tc.clear();
                          setState(() => q = '');
                        }
                        fn.requestFocus();
                      },
                    ),
                  ),
                  if (q.isNotEmpty)
                    GestureDetector(
                        onTap: () {
                          tc.clear();
                          setState(() => q = '');
                        },
                        child: const Icon(Icons.close_rounded, size: 16, color: _mut)),
                ]),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => widget.onApp('scan:'),
              child: Container(width: 38, height: 38, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.qr_code_scanner_rounded, size: 20, color: Colors.white)),
            ),
          ]),
          const SizedBox(height: 8),
          Expanded(
            flex: cart.isEmpty ? 10 : 5,
            child: cat.isEmpty
                ? Center(child: Text('Products load nahi hue — ek baar ऐप kholein', textAlign: TextAlign.center, style: _ts(12, FontWeight.w700, _mut)))
                : GridView.builder(
                    padding: EdgeInsets.zero,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: .72),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final inC = cart.entries.where((e) => e.key == p.n || e.key.startsWith('${p.n} · ')).fold<double>(0, (a, e) => a + e.value);
                      final out = p.st <= 0;
                      return GestureDetector(
                        onTap: out ? null : () => _tapP(p),
                        child: Opacity(
                          opacity: out ? .4 : 1,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: inC > 0 ? _grn : const Color(0xFFF0E4C8), width: 1.5)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Stack(children: [
                                _thumb(p, 66),
                                if (inC > 0)
                                  Positioned(
                                      right: 2,
                                      top: 2,
                                      child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(color: _grn, borderRadius: BorderRadius.circular(8)),
                                          child: Text('✓${inC % 1 == 0 ? inC.toInt() : inC}', style: _ts(9.5, FontWeight.w800, Colors.white)))),
                              ]),
                              const SizedBox(height: 2),
                              Text(p.n.split(' – ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(9.5, FontWeight.w800, _ink)),
                              Text(out ? 'khatam' : _r(p.p), style: _ts(9.5, FontWeight.w800, const Color(0xFFC2410C))),
                            ]),
                          ),
                        ),
                      );
                    }),
          ),
          if (cart.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Row(children: [
                Text('BILL · ${cart.length} item', style: _ts(10.5, FontWeight.w800, const Color(0xFFB45309))),
                const Spacer(),
                GestureDetector(
                    onTap: () {
                      cart.clear();
                      _save();
                      setState(() {});
                    },
                    child: Text('Saaf karein', style: _ts(10.5, FontWeight.w800, _mut))),
              ]),
            ),
            Expanded(
              flex: 4,
              child: ListView(
                padding: EdgeInsets.zero,
                children: cart.keys.toList().reversed.map((k) {
                  final p = _byName(k.split(' · ').first);
                  final sz = k.contains(' · ') ? k.split(' · ')[1] : '';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.fromLTRB(5, 5, 8, 5),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFEFE5D2))),
                    child: Row(children: [
                      if (p != null) _thumb(p, 34),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(k.split(' · ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w800, _ink)),
                          Text('${sz.isNotEmpty ? 'Size $sz · ' : ''}${_r(_price(k))}${p != null && p.un != 'pc' ? '/${p.un}' : ''}', style: _ts(10, FontWeight.w600, _mut)),
                        ]),
                      ),
                      _step(k),
                      SizedBox(width: 58, child: Text(_r(_price(k) * (cart[k] ?? 0)), textAlign: TextAlign.right, style: _ts(12, FontWeight.w800, _ink))),
                    ]),
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(11)),
            child: Row(
                children: [['Cash', '💵 Cash'], ['UPI', '📲 Online'], ['Udhaar', '📒 Udhaar']].map((m) {
              final on = pay == m[0];
              return Expanded(
                child: GestureDetector(
                  onTap: () {
                    setState(() => pay = m[0]);
                    _save();
                  },
                  child: Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: on ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                      child: Text(m[1], style: _ts(11.5, FontWeight.w800, on ? const Color(0xFFF5D58A) : _mut))),
                ),
              );
            }).toList()),
          ),
          const SizedBox(height: 6),
          _btn(cart.isEmpty ? 'Product chunein ya scan karein' : '✓ Bill banayein · ${_r(_total)}', cart.isEmpty ? const Color(0xFFD6CDBA) : _grn, Colors.white, _bill, h: 44),
        ]),
      ),
      if (pick != null) _sizes(pick!),
      if (flash != null)
        Positioned(
          left: 20,
          right: 20,
          top: 92,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
            child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
          ),
        ),
    ]);
  }

  Widget _sizes(_P p) => Positioned.fill(
        child: GestureDetector(
          onTap: () => setState(() => pick = null),
          child: Container(
            color: const Color(0x66000000),
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () {},
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(color: Color(0xFFFDFAF3), borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    _thumb(p, 44),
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
                    return Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                      decoration: BoxDecoration(
                          color: (cart[key] ?? 0) > 0 ? const Color(0xFFFFF7ED) : Colors.white,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: (cart[key] ?? 0) > 0 ? _org : const Color(0xFFEFE5D2), width: 1.5)),
                      child: Row(children: [
                        SizedBox(width: 38, child: Text('${s['l']}', style: _ts(14, FontWeight.w800, _ink))),
                        Expanded(child: Text(st > 0 ? '$st stock' : 'khatam', style: _ts(10.5, FontWeight.w600, st > 0 ? _mut : const Color(0xFFDC2626)))),
                        if (st > 0) _step(key),
                      ]),
                    );
                  }),
                  const SizedBox(height: 4),
                  _btn('✓ Ho gaya', _ink, const Color(0xFFF5D58A), () => setState(() => pick = null), h: 38),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _done() => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Spacer(),
          Container(width: 64, height: 64, alignment: Alignment.center, decoration: const BoxDecoration(color: Color(0xFFDCFCE7), shape: BoxShape.circle), child: const Icon(Icons.check_rounded, size: 38, color: _grn)),
          const SizedBox(height: 10),
          Text('Bill ban gaya', textAlign: TextAlign.center, style: _ts(18, FontWeight.w800, _ink)),
          Text('${_r(done!['t'] as num)} · $pay · ${done!['n']} item', textAlign: TextAlign.center, style: _ts(13, FontWeight.w700, _mut)),
          const SizedBox(height: 6),
          Text('Bill number aur stock ऐप khulte hi apne-aap lag jayega', textAlign: TextAlign.center, style: _ts(10.5, FontWeight.w600, _mut)),
          const Spacer(),
          _btn('WhatsApp par bhejein', _grn, Colors.white, _wa, h: 46),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _btn('+ Naya bill', _ink, const Color(0xFFF5D58A), () => setState(() => done = null))),
            const SizedBox(width: 8),
            Expanded(child: _btn('ऐप me dekhein ›', const Color(0xFFF2EEE5), _ink, () => widget.onApp('bills:'))),
          ]),
          const SizedBox(height: 6),
          GestureDetector(onTap: widget.onClose, child: Padding(padding: const EdgeInsets.all(6), child: Text('← Requests par wapas', textAlign: TextAlign.center, style: _ts(11.5, FontWeight.w800, _mut)))),
        ]),
      );
}
