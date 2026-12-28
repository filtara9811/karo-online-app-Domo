import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Karo Online (grahak) ki floating patti — doosre ऐप ke upar, kinare se nikli.
/// Upar taarikh · beech me kaam ki baat (order / OTP / offer / spin / samay) · neeche rangeen patti.
/// Data web se aata hai (KoPatti channel → prefs 'kpData'); asli order ki haalat patti khud server se leti hai.
const kActivity = 'com.filipra.karo_online.MainActivity';
const _sb = 'https://goyvhgpfxjpxkytpeigr.supabase.co';
const _key = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImdveXZoZ3BmeGpweGt5dHBlaWdyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTI2MDU4NzMsImV4cCI6MjEwODE4MTg3M30.5IYnhNkUtzjr8IvPoKezo-qnU1cLbXLbND9Kh6wOcmg';

const _wS = 58, _hS = 62, _wP = 226, _hP = 92, _wO = 336, _hO = 480;

Future<dynamic> _rpc(String fn, Map<String, dynamic> p) async {
  final r = await http
      .post(Uri.parse('$_sb/rest/v1/rpc/$fn'), headers: {'apikey': _key, 'Authorization': 'Bearer $_key', 'Content-Type': 'application/json'}, body: jsonEncode(p))
      .timeout(const Duration(seconds: 12));
  if (r.statusCode >= 300 || r.body.isEmpty) return null;
  return jsonDecode(utf8.decode(r.bodyBytes));
}

class Patti {
  static Future<bool> ok() async {
    try {
      return await FlutterOverlayWindow.isPermissionGranted();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ask() async {
    try {
      return await FlutterOverlayWindow.requestPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// web se aaya data rakh lo
  static Future<void> save(String raw) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('kpData', raw);
    } catch (_) {}
  }

  static Future<void> show() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!(p.getBool('kpOn') ?? true)) return;
      final d = jsonDecode(p.getString('kpData') ?? '{}') as Map;
      if (d['off'] is Map && d['off']['patti'] == false) return;
      if (!await ok()) return;
      if (await FlutterOverlayWindow.isActive()) return;
      final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
      await FlutterOverlayWindow.showOverlay(
        width: (_wS * dpr).round(),
        height: (_hS * dpr).round(),
        alignment: OverlayAlignment.centerRight,
        enableDrag: true,
        positionGravity: PositionGravity.none,
        flag: OverlayFlag.defaultFlag,
        startPosition: OverlayPosition(0, (p.getDouble('kpY') ?? 120)),
        overlayTitle: 'Karo Online',
        overlayContent: 'Aapke order aur aaj ke offer',
      );
    } catch (_) {}
  }

  static Future<void> hide() async {
    try {
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  /// patti se ऐप khulne par kya kholna hai (web me koPattiOpen)
  static Future<String?> takeOpen() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final t = p.getString('kpOpen');
      if (t != null) await p.remove('kpOpen');
      return t;
    } catch (_) {
      return null;
    }
  }
}

class PattiApp extends StatelessWidget {
  const PattiApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(debugShowCheckedModeBanner: false, home: _P());
}

class _P extends StatefulWidget {
  const _P();
  @override
  State<_P> createState() => _PS();
}

enum _M { small, peek, open }

class _T {
  final String em, sub, strip, c, title, body, tap;
  final int st, n;
  final bool glow;
  const _T({this.em = '', this.sub = '', this.strip = '', this.c = 'o', this.title = '', this.body = '', this.tap = '', this.st = -2, this.n = 0, this.glow = false});
}

class _PS extends State<_P> with TickerProviderStateMixin {
  Map<String, dynamic> d = {};
  _M mode = _M.small;
  Timer? t, rot, peekT, trk;
  int r = 0;
  double y = 120;
  double? yOpen;
  final Map<String, Map<String, dynamic>> live = {}; // asli order: server ki taaza haalat
  late final AnimationController glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

  @override
  void initState() {
    super.initState();
    _read();
    t = Timer.periodic(const Duration(seconds: 3), (_) => _read());
    rot = Timer.periodic(const Duration(seconds: 12), (_) => mounted ? setState(() => r++) : null);
    trk = Timer.periodic(const Duration(seconds: 25), (_) => _track());
    Future.delayed(const Duration(seconds: 2), _track);
  }

  @override
  void dispose() {
    t?.cancel();
    rot?.cancel();
    peekT?.cancel();
    trk?.cancel();
    glow.dispose();
    super.dispose();
  }

  double get _h {
    final v = ui.PlatformDispatcher.instance.views.first;
    return v.display.size.height / v.display.devicePixelRatio;
  }

  Future<void> _stick() async {
    if (mode == _M.open) return;
    try {
      final pos = await FlutterOverlayWindow.getOverlayPosition();
      final lim = (_h - 160) / 2;
      final ny = pos.y.clamp(-lim, lim).toDouble();
      if (pos.x.abs() > 1 || (ny - pos.y).abs() > 1) await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, ny));
      if ((ny - y).abs() > 1) {
        y = ny;
        (await SharedPreferences.getInstance()).setDouble('kpY', y);
      }
    } catch (_) {}
  }

  Future<void> _read() async {
    _stick();
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final m = Map<String, dynamic>.from(jsonDecode(p.getString('kpData') ?? '{}') as Map);
      y = p.getDouble('kpY') ?? y;
      if (!mounted) return;
      setState(() => d = m);
      final g = _cur().glow;
      if (g && !glow.isAnimating) glow.repeat(reverse: true);
      if (!g && glow.isAnimating) {
        glow.stop();
        glow.value = 0;
      }
    } catch (_) {}
  }

  /// asli dukaan ke order: dukaandaar ne jo step dabaya
  Future<void> _track() async {
    try {
      final L = ((d['real'] as List?) ?? []).cast<Map>();
      if (L.isEmpty) return;
      final res = await _rpc('ko_order_track', {'p_list': L.map((o) => {'id': o['id'], 'key': o['key']}).toList()});
      if (res is! List) return;
      for (final x in res) {
        final lg = ((x['log'] as List?) ?? []);
        if (lg.isEmpty) continue;
        final l = '${(lg.last as Map)['l'] ?? ''}'.toLowerCase();
        int st = 1;
        if (RegExp(r'mana|reject').hasMatch(l)) st = -1;
        else if (RegExp(r'deliver|mil gaya|le liya').hasMatch(l)) st = 4;
        else if (RegExp(r'pick|way|nikla|raste|ready|rdy').hasMatch(l)) st = 3;
        else if (RegExp(r'pack|taiyar|kaam').hasMatch(l)) st = 2;
        else if (RegExp(r'accept').hasMatch(l)) st = 2;
        live['${x['id']}'] = {'st': st, 'l': (lg.last as Map)['l']};
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  int get _now {
    final n = DateTime.now();
    return n.hour * 60 + n.minute;
  }

  int _m(String s) {
    final p = s.split(':');
    return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
  }

  String get _today {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  List<Map<String, dynamic>> get _slots {
    if ('${d['day']}' != _today) return [];
    final off = ((d['off'] is Map ? d['off']['kinds'] : null) as List?)?.map((e) => '$e').toSet() ?? {};
    final t = _now;
    return ((d['slots'] as List?) ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).where((s) {
      final a = _m('${s['from'] ?? '0:0'}'), b = _m('${s['to'] ?? '23:59'}');
      final inT = a <= b ? (t >= a && t <= b) : (t >= a || t <= b);
      return inT && !off.contains('${s['kind']}');
    }).toList();
  }

  List<Map<String, dynamic>> get _ords {
    final L = ((d['orders'] as List?) ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    // asli order ki taaza haalat jodo
    for (final rr in ((d['real'] as List?) ?? []).cast<Map>()) {
      final lv = live['${rr['id']}'];
      if (lv == null) continue;
      for (final o in L) {
        if ('${o['shop']}' == '${rr['shop']}' && '${o['pin']}' == '${rr['pin']}') {
          final st = lv['st'] as int;
          o['st'] = st;
          if (st == 2) {
            o['em'] = '📦 pack';
            o['strip'] = '● LIVE';
            o['c'] = 'gr';
          } else if (st == 3) {
            o['em'] = '🛵 raste me';
            o['i'] = 'OTP ${o['pin']}';
            o['strip'] = '🔐 OTP ${o['pin']}';
            o['c'] = 'bl';
          } else if (st == 4) {
            o['em'] = '⭐ rating';
            o['strip'] = '+10 COIN';
            o['c'] = 'go';
          }
        }
      }
    }
    return L.where((o) => (o['st'] as num? ?? 0) >= -1).toList();
  }

  _T _cur() {
    final O = _ords;
    if (O.isNotEmpty) {
      final o = O.first;
      final st = (o['st'] as num?)?.toInt() ?? 0;
      final shop = '${o['shop'] ?? 'Order'}';
      const S = ['Verify ho raha', 'Dukaan dekh rahi', 'Packing', 'Raste me', 'Mil gaya'];
      return _T(
          em: '${o['em']}', sub: '${o['i'] ?? ''}', strip: '${o['strip']}', c: '${o['c'] ?? 'o'}', st: st, n: O.length, glow: st == 3,
          title: '🛍️ $shop', body: st == 3 ? 'OTP ${o['pin']} · rider raste me' : (st == -1 ? '${o['strip']}' : '${st >= 0 && st < 5 ? S[st] : ''}${(o['tot'] ?? 0) != 0 ? ' · ₹${o['tot']}' : ''}'), tap: 'o:${o['id']}');
    }
    final S = _slots.take(3).toList();
    final n = DateTime.now();
    const wd = ['Somvar', 'Mangal', 'Budhvar', 'Guruvar', 'Shukra', 'Shanivar', 'Ravivar'];
    final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
    final samay = _T(em: '$h:${n.minute.toString().padLeft(2, '0')}', sub: wd[n.weekday - 1], strip: '✦ AI', c: 'o', title: '🙏 Namaste! Karo Live', body: 'Order, offer, spin — sab yahan', tap: 'lv:');
    final pool = [
      ...S.map((s) => _T(
          em: '${s['em'] ?? '✨'}', sub: '${s['sub'] ?? ''}', strip: '${s['strip'] ?? ''}', c: '${s['c'] ?? 'o'}', glow: s['kind'] == 'spin' && d['spun'] != true,
          title: '${s['title'] ?? ''}', body: '${(s['sponsor'] ?? '') != '' ? '${s['sponsor']} · ' : ''}${s['body'] ?? ''}', tap: 'sl:${s['id']}')),
      samay
    ];
    return pool[r % pool.length];
  }

  Future<void> _size(_M m) async {
    if (!mounted) return;
    final was = mode;
    setState(() => mode = m);
    try {
      if (m == _M.open) {
        yOpen = y;
        final lim = (_h - _hO) / 2 - 8;
        await FlutterOverlayWindow.resizeOverlay(_wO, _hO, false);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y.clamp(-lim, lim).toDouble()));
        return;
      }
      await FlutterOverlayWindow.resizeOverlay(m == _M.small ? _wS : _wP, m == _M.small ? _hS : _hP, m == _M.small);
      if (was == _M.open && yOpen != null) {
        y = yOpen!;
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
      }
    } catch (_) {}
  }

  void _tap() {
    if (mode == _M.open) {
      _size(_M.small);
    } else if (mode == _M.peek) {
      peekT?.cancel();
      _size(_M.open);
      final x = _cur();
      if (x.tap.startsWith('sl:')) _hit(int.tryParse(x.tap.substring(3)) ?? 0);
    } else {
      _size(_M.peek);
      peekT?.cancel();
      peekT = Timer(const Duration(seconds: 6), () {
        if (mode == _M.peek) _size(_M.small);
      });
    }
  }

  void _hit(int id) {
    if (id <= 0) return;
    _rpc('ko_slot_hit', {'p_id': id, 'p_who': '${d['dev'] ?? ''}', 'p_kind': 'tap', 'p_city': '', 'p_phone': null}).catchError((_) => null);
  }

  Future<void> _app([String? target]) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (target != null) await p.setString('kpOpen', target);
    } catch (_) {}
    try {
      final pk = (await PackageInfo.fromPlatform()).packageName;
      await AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: pk,
        componentName: kActivity,
        flags: const [Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_REORDER_TO_FRONT],
      ).launch();
    } catch (_) {}
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  Future<void> _offPatti() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('kpOn', false);
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  // ---------------- UI ----------------
  static const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A);
  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none, height: 1.15);
  List<Color> _col(String c) => switch (c) {
        'gr' => const [Color(0xFF16A34A), Color(0xFF4ADE80)],
        'rd' => const [Color(0xFFDC2626), Color(0xFFF87171)],
        'go' => const [Color(0xFFD4A017), Color(0xFFFFE08A)],
        'pu' => const [Color(0xFF7C3AED), Color(0xFFC4B5FD)],
        'sk' => const [Color(0xFF0284C7), Color(0xFF7DD3FC)],
        'bl' => const [Color(0xFF1D4ED8), Color(0xFF93C5FD)],
        'te' => const [Color(0xFF0F766E), Color(0xFF5EEAD4)],
        'pk' => const [Color(0xFFDB2777), Color(0xFFF9A8D4)],
        'gy' => const [Color(0xFF57534E), Color(0xFFA8A29E)],
        _ => const [Color(0xFFEE6A0D), Color(0xFFFFB066)],
      };

  Widget _tile(_T x) {
    final cc = _col(x.c);
    return AnimatedBuilder(
      animation: glow,
      builder: (_, ch) => Container(
        width: 42,
        height: 46,
        decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(9), boxShadow: [
          const BoxShadow(color: Colors.black38, blurRadius: 5, offset: Offset(0, 2)),
          if (glow.value > 0) BoxShadow(color: Color.fromRGBO(245, 197, 66, .7 * glow.value), blurRadius: 10, spreadRadius: 2.5 * glow.value),
        ]),
        child: ch,
      ),
      child: Stack(clipBehavior: Clip.none, children: [
        Column(children: [
          Expanded(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${DateTime.now().day}', style: _ts(11.5, FontWeight.w800, Colors.white)),
                Text(x.em, maxLines: 1, overflow: TextOverflow.clip, style: _ts(8, FontWeight.w800, const Color(0xFFFFB27A))),
                Text(x.sub, maxLines: 1, overflow: TextOverflow.clip, style: _ts(6.5, FontWeight.w600, const Color(0xFFD9CFC0))),
              ]),
            ),
          ),
          Container(
            height: 7,
            width: double.infinity,
            decoration: BoxDecoration(gradient: LinearGradient(colors: cc), borderRadius: const BorderRadius.vertical(bottom: Radius.circular(9))),
            alignment: Alignment.center,
            child: Text(x.strip, maxLines: 1, overflow: TextOverflow.clip, style: _ts(5.3, FontWeight.w900, x.c == 'go' ? const Color(0xFF4A3300) : Colors.white).copyWith(letterSpacing: .3, height: 1)),
          ),
        ]),
        if (x.n > 1)
          Positioned(
              top: -6,
              left: -6,
              child: Container(
                  constraints: const BoxConstraints(minWidth: 14),
                  height: 14,
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white, width: 1.3)),
                  alignment: Alignment.center,
                  child: Text('${x.n}', style: _ts(7.5, FontWeight.w800, Colors.white).copyWith(height: 1)))),
      ]),
    );
  }

  Widget _bar(int st, {bool dark = true}) => Row(
      children: List.generate(5, (i) => Expanded(
            child: Container(
                height: 4,
                margin: EdgeInsets.only(right: i < 4 ? 2 : 0),
                decoration: BoxDecoration(
                    color: i < st ? const Color(0xFF22C55E) : (i == st ? const Color(0xFFF59E0B) : (dark ? const Color(0x44FFFFFF) : const Color(0xFFE7DFCF))),
                    borderRadius: BorderRadius.circular(2))),
          )));

  Widget _tab() {
    final x = _cur();
    return GestureDetector(
      onTap: _tap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
        decoration: BoxDecoration(color: Color.fromRGBO(60, 60, 60, mode == _M.peek ? .85 : .34), borderRadius: const BorderRadius.horizontal(left: Radius.circular(12))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _tile(x),
          if (mode == _M.peek)
            Container(
              width: 156,
              padding: const EdgeInsets.only(left: 8),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w800, Colors.white)),
                Text(x.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, const Color(0xFFEDE6D6))),
                if (x.st >= 0) Padding(padding: const EdgeInsets.only(top: 4), child: _bar(x.st)),
                const SizedBox(height: 3),
                Text(x.st == 4 ? 'Dobara tap → rating, +10 coin' : 'Dobara tap → kholein', maxLines: 1, style: _ts(9, FontWeight.w700, const Color(0xFFFFD27A))),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _row(String ic, String t, String s, String go, String tgt, {int st = -2}) => GestureDetector(
        onTap: () => _app(tgt),
        child: Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFFEFE5D2))),
          child: Row(children: [
            Container(width: 34, height: 34, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(10)), alignment: Alignment.center, child: Text(ic, style: _ts(14, FontWeight.w800, const Color(0xFFFFB27A)))),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink)),
                Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
                if (st >= 0) Padding(padding: const EdgeInsets.only(top: 4), child: _bar(st, dark: false)),
              ]),
            ),
            const SizedBox(width: 6),
            Text('$go ›', style: _ts(10.5, FontWeight.w800, const Color(0xFFC2410C))),
          ]),
        ),
      );

  Widget _chip(String e, String t, String tgt) => Expanded(
        child: GestureDetector(
          onTap: () => _app(tgt),
          child: Container(
            margin: const EdgeInsets.all(3),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFE8DCC5))),
            child: Column(children: [Text(e, style: const TextStyle(fontSize: 16, decoration: TextDecoration.none)), Text(t, style: _ts(9.5, FontWeight.w700, const Color(0xFF3D3426)))]),
          ),
        ),
      );

  Widget _btn(String t, Color bg, Color fg, String tgt) => Expanded(
        child: GestureDetector(
          onTap: () => _app(tgt),
          child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), height: 36, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text(t, style: _ts(11.5, FontWeight.w800, fg))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (mode != _M.open) return Material(color: Colors.transparent, child: Align(alignment: Alignment.centerRight, child: _tab()));
    final O = _ords, S = _slots;
    return Material(
      color: Colors.transparent,
      child: Row(children: [
        Expanded(
          child: Container(
            height: _hO.toDouble(),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFDFAF3), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 20)]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 30, height: 30, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFFF9A5A), Color(0xFFEE6A0D)])), alignment: Alignment.center, child: Text('✦', style: _ts(13, FontWeight.w900, Colors.white))),
                const SizedBox(width: 7),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Karo Live', style: _ts(15, FontWeight.w800, _ink)), Text('Order · offer · spin', style: _ts(9.5, FontWeight.w600, _mut))])),
                GestureDetector(onTap: _offPatti, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(9)), child: Text('Patti band', style: _ts(9.5, FontWeight.w700, _ink)))),
                const SizedBox(width: 6),
                GestureDetector(onTap: () => _size(_M.small), child: Container(width: 28, height: 28, decoration: const BoxDecoration(color: Color(0xFFEFE7D6), shape: BoxShape.circle), alignment: Alignment.center, child: const Icon(Icons.close_rounded, size: 17, color: _ink))),
              ]),
              const SizedBox(height: 6),
              Row(children: [_chip('🔧', 'Plumber', 'lv:'), _chip('⚡', 'Electrician', 'lv:'), _chip('❄️', 'AC', 'lv:'), _chip('🍱', 'Khana', 'lv:')]),
              Expanded(
                child: ListView(padding: EdgeInsets.zero, children: [
                  if (O.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: Text('CHAL RAHA · ${O.length}', style: _ts(10, FontWeight.w800, const Color(0xFFB45309)))),
                  ...O.map((o) {
                    final st = (o['st'] as num?)?.toInt() ?? 0;
                    return _row(st == 3 ? '🛵' : st == 2 ? '📦' : st == 4 ? '⭐' : '⏳', '${o['shop'] ?? 'Order'}${(o['tot'] ?? 0) != 0 ? ' · ₹${o['tot']}' : ''}', '${o['strip']}${st == 3 ? ' · rider ko batayein' : ''}', st == 4 ? 'Rating' : 'Dekhein', 'o:${o['id']}', st: st);
                  }),
                  Padding(padding: const EdgeInsets.fromLTRB(2, 10, 2, 0), child: Text(S.isEmpty ? 'ABHI KOI OFFER NAHI' : 'ABHI · ${S.length}', style: _ts(10, FontWeight.w800, const Color(0xFFB45309)))),
                  ...S.map((s) => _row('${s['em'] ?? '✨'}'.split(' ').first, '${s['title'] ?? ''}', '${(s['sponsor'] ?? '') != '' ? '${s['sponsor']} · ' : ''}${s['body'] ?? ''}', '${s['cta'] ?? 'Dekhein'}', 'sl:${s['id']}')),
                ]),
              ),
              const SizedBox(height: 6),
              Row(children: [_btn(d['spun'] == true ? '🎡 Spin ✓' : '🎡 Roz ka spin', const Color(0xFFEE6A0D), Colors.white, 'sp:'), _btn('🪙 Wallet', _ink, const Color(0xFFF7D98C), 'wl:'), _btn('🎁 Refer', const Color(0xFF7C3AED), Colors.white, 'rf:')]),
              const SizedBox(height: 6),
              GestureDetector(
                  onTap: () => _app('lv:'),
                  child: Container(height: 34, decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('🏬 Saari dukaan ऐप me ›', style: _ts(11.5, FontWeight.w800, _ink)))),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        _tab(),
      ]),
    );
  }
}
