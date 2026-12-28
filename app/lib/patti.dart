import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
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

const _wS = 58, _hS = 62, _wP = 226, _hP = 92, _wO = 340, _hO = 540;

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

  static Future<void> show({bool force = false}) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!force && !(p.getBool('kpOn') ?? true)) return;
      final d = jsonDecode(p.getString('kpData') ?? '{}') as Map;
      if (d['off'] is Map && d['off']['patti'] == false) return;
      if (!await ok()) return;
      if (await FlutterOverlayWindow.isActive()) return;
      // chaukidaar (background) me screen nahi hoti — pichhla dpr lo
      final views = ui.PlatformDispatcher.instance.views;
      final dpr = views.isNotEmpty ? views.first.devicePixelRatio : (p.getDouble('kpDpr') ?? 2.75);
      if (views.isNotEmpty) await p.setDouble('kpDpr', dpr);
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
      await p.remove('kpErr');
    } catch (e) {
      try {
        (await SharedPreferences.getInstance()).setString('kpErr', '$e'.substring(0, '$e'.length.clamp(0, 160)));
      } catch (_) {}
    }
  }

  static Future<String> err() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      return p.getString('kpErr') ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> hide() async {
    try {
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  /// Chaukidaar: chhota background service — ऐप band ho aur Android patti hata de to wapas lagata hai
  static Future<void> guard(bool on) async {
    try {
      final svc = FlutterBackgroundService();
      if (!on) {
        if (await svc.isRunning()) svc.invoke('stop');
        return;
      }
      await svc.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: kpGuard,
          autoStart: false,
          autoStartOnBoot: true,
          isForegroundMode: true,
          initialNotificationTitle: 'Karo Live chalu hai',
          initialNotificationContent: 'Patti aapke order aur offer dikhati rahegi',
          foregroundServiceNotificationId: 7311,
          foregroundServiceTypes: [AndroidForegroundType.specialUse],
        ),
        iosConfiguration: IosConfiguration(autoStart: false),
      );
      if (!await svc.isRunning()) await svc.startService();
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

@pragma('vm:entry-point')
Future<void> kpGuard(ServiceInstance service) async {
  ui.DartPluginRegistrant.ensureInitialized();
  if (service is AndroidServiceInstance) service.setAsForegroundService();
  service.on('stop').listen((_) => service.stopSelf());
  String last = '';
  Timer.periodic(const Duration(seconds: 20), (_) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      if (!(p.getBool('kpOn') ?? true)) {
        service.stopSelf();
        return;
      }
      // ऐप khula hai to patti ऐप ke andar hai; band ho to bahar wali patti zinda rakho
      if (!(p.getBool('kpFg') ?? false) && !await FlutterOverlayWindow.isActive()) await Patti.show();
      // notification me bhi chal rahe order ki ek line
      if (service is AndroidServiceInstance) {
        String line = 'Patti aapke order aur offer dikhati rahegi';
        try {
          final d = jsonDecode(p.getString('kpData') ?? '{}') as Map;
          final o = ((d['orders'] as List?) ?? []).cast<Map>();
          if (o.isNotEmpty) line = '🛍️ ${o.first['shop'] ?? 'Order'} · ${o.first['strip'] ?? ''}';
        } catch (_) {}
        if (line != last) {
          last = line;
          service.setForegroundNotificationInfo(title: 'Karo Live', content: line);
        }
      }
    } catch (_) {}
  });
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
  // ---- Rani (popup ke andar) ----
  String tabK = 'r';
  final List<Map<String, dynamic>> msgs = [];
  final TextEditingController inp = TextEditingController();
  final FocusNode fn = FocusNode();
  final ScrollController sc = ScrollController();
  bool focusable = false, busy = false;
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
    inp.dispose();
    fn.dispose();
    sc.dispose();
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
      if (focusable) await _focus(false);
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
      tabK = _ords.any((o) => (o['st'] as num? ?? 0) == 3) ? 'o' : 'r';
      _greet();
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
        decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFF28A3A), Color(0xFFD9560A)]), borderRadius: BorderRadius.circular(9), boxShadow: [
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
                Text(x.em, maxLines: 1, overflow: TextOverflow.clip, style: _ts(8, FontWeight.w800, Colors.white)),
                Text(x.sub, maxLines: 1, overflow: TextOverflow.clip, style: _ts(6.5, FontWeight.w600, const Color(0xFFFFE6D3))),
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

  Widget _btn(String t, Color bg, Color fg, String tgt) => Expanded(
        child: GestureDetector(
          onTap: () => _app(tgt),
          child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), height: 36, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text(t, style: _ts(11.5, FontWeight.w800, fg))),
        ),
      );

  // ================= Rani (popup ke andar) =================
  Map<String, dynamic> get _me => d['me'] is Map ? Map<String, dynamic>.from(d['me'] as Map) : {};
  int _hs(String x) {
    var h = 7;
    for (final c in x.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  void _greet() {
    if (msgs.isNotEmpty) return;
    final n = '${_me['name'] ?? ''}'.trim().split(' ').first;
    msgs.add({'k': 'txt', 't': 'हाँ जी${n.isNotEmpty ? ' $n जी' : ''} 🙏 मैं रानी हूँ। बताइए क्या चाहिए — “प्लम्बर चाहिए”, “कपड़ा wholesale”, “AC repair”…'});
  }

  static final _svc = <List<dynamic>>[
    ['Plumber', '🔧', RegExp(r'plumb|plamb|प्लम्बर|प्लंबर|\bnal\b|नल|pipe|leak|tanki', caseSensitive: false), 260],
    ['Electrician', '⚡', RegExp(r'electric|bijli|बिजली|wiring|switch|\bfan\b|light', caseSensitive: false), 250],
    ['AC repair', '❄️', RegExp(r'\bac\b|a\.c|एसी|cooler|fridge|फ्रिज', caseSensitive: false), 450],
    ['Carpenter', '🪚', RegExp(r'carpent|badhai|बढ़ई|furniture|darwaza|दरवाज', caseSensitive: false), 350],
    ['Painter', '🎨', RegExp(r'paint|पेंट|putty|पुट्टी', caseSensitive: false), 500],
    ['Safai', '🧹', RegExp(r'clean|safai|सफाई|sofa|bathroom|kitchen clean', caseSensitive: false), 400],
    ['Silai / Darzi', '🧵', RegExp(r'silai|सिलाई|tailor|darzi|दर्जी|stitch|alter', caseSensitive: false), 200],
    ['Salon / Beauty', '💇', RegExp(r'salon|parlou?r|beauty|facial|haircut|makeup|मेकअप|massage|मसाज|mehendi', caseSensitive: false), 300],
    ['Mechanic', '🔩', RegExp(r'mechanic|मैकेनिक|bike|scooty|car repair|puncture|गाड़ी', caseSensitive: false), 300],
    ['Mobile repair', '📱', RegExp(r'mobile repair|phone repair|screen|battery', caseSensitive: false), 350],
    ['Pest control', '🐜', RegExp(r'pest|cockroach|termite|दीमक|keede', caseSensitive: false), 600],
    ['Packers & movers', '🚚', RegExp(r'packer|shifting|shift karna|tempo|samaan le jaana', caseSensitive: false), 1500],
    ['Tuition', '📚', RegExp(r'tutor|tuition|ट्यूशन|padhai', caseSensitive: false), 800],
    ['Vakil / Legal', '⚖️', RegExp(r'lawyer|vakil|वकील|legal|notary|affidavit', caseSensitive: false), 700],
    ['CA / GST', '🧾', RegExp(r'\bca\b|gst|\btax\b|itr|accountant', caseSensitive: false), 900],
  ];
  static final _shopKw = <List<dynamic>>[
    [RegExp(r'kapd|कपड़|cloth|garment|kurta|kurti|saree|साड़ी|suit|lehenga|jeans|shirt|readymade|fabric', caseSensitive: false), RegExp(r'cloth|garment|fashion|boutique|saree|textile|fabric', caseSensitive: false), '👗', 'Kapde'],
    [RegExp(r'kirana|किराना|grocery|aata|atta|dal|chawal|tel\b|cheeni', caseSensitive: false), RegExp(r'grocery|kirana|general|mart|provision', caseSensitive: false), '🛒', 'Kirana'],
    [RegExp(r'mithai|मिठाई|sweet|cake|bakery|बेकरी', caseSensitive: false), RegExp(r'sweet|bakery|cake|mithai', caseSensitive: false), '🍰', 'Mithai / Bakery'],
    [RegExp(r'khana|खाना|tiffin|restaurant|food|thali|biryani', caseSensitive: false), RegExp(r'food|restaurant|tiffin|dhaba|cafe', caseSensitive: false), '🍱', 'Khana'],
    [RegExp(r'dawai|दवा|medical|medicine|pharma|chemist', caseSensitive: false), RegExp(r'medical|pharma|health|clinic|chemist', caseSensitive: false), '💊', 'Dawai'],
    [RegExp(r'mobile|phone|charger|earphone|electronic', caseSensitive: false), RegExp(r'mobile|electronic|phone', caseSensitive: false), '📱', 'Mobile / Electronics'],
    [RegExp(r'jute|joote|shoe|chappal|sandal|footwear', caseSensitive: false), RegExp(r'foot|shoe', caseSensitive: false), '👟', 'Joote-chappal'],
    [RegExp(r'gold|sona|सोना|jewel|zevar', caseSensitive: false), RegExp(r'jewel|gold', caseSensitive: false), '💍', 'Gold / Jewellery'],
  ];

  Future<void> _focus(bool on) async {
    try {
      await FlutterOverlayWindow.updateFlag(on ? OverlayFlag.focusPointer : OverlayFlag.defaultFlag);
      focusable = on;
      if (on) {
        // keyboard neeche khulega — popup ko upar le jao
        final top = -((_h - _hO) / 2 - 24);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, top));
      } else if (mode == _M.open) {
        final lim = (_h - _hO) / 2 - 8;
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, (yOpen ?? y).clamp(-lim, lim).toDouble()));
      }
    } catch (_) {}
  }

  void _scroll() => Future.delayed(const Duration(milliseconds: 80), () {
        if (sc.hasClients) sc.animateTo(sc.position.maxScrollExtent, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
      });

  void _say(Map<String, dynamic> m) {
    setState(() => msgs.add(m));
    _scroll();
  }

  Future<void> _ask(String q) async {
    q = q.trim();
    if (q.isEmpty || busy) return;
    inp.clear();
    setState(() {
      msgs.add({'me': true, 't': q});
      busy = true;
    });
    _scroll();
    await Future.delayed(const Duration(milliseconds: 550));
    final low = q.toLowerCase();
    final rp = d['rp'] is Map ? Map<String, dynamic>.from(d['rp'] as Map) : <String, dynamic>{};
    // order ke baare me?
    if (RegExp(r'order|ऑर्डर|kahan hai|कहाँ|otp|delivery|rider').hasMatch(low) && !_svc.any((x) => (x[2] as RegExp).hasMatch(low))) {
      busy = false;
      final O = _ords;
      _say({'k': 'txt', 't': O.isEmpty ? 'अभी कोई order नहीं चल रहा 🙂' : 'आपके ${O.length} order चल रहे हैं — 📦 Order status टैब में देखें। पहला: ${O.first['shop']} · ${O.first['strip']}'});
      return;
    }
    final sv = _svc.firstWhere((x) => (x[2] as RegExp).hasMatch(low), orElse: () => const []);
    final wholesale = RegExp(r'wholesale|whole sale|thok|थोक|bulk|godown').hasMatch(low);
    if (sv.isNotEmpty && !wholesale) {
      final name = sv[0] as String, ic = sv[1] as String, base = sv[3] as int;
      final pool = ((rp['v'] as List?) ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (pool.isEmpty) {
        pool.addAll([
          {'n': 'Giddu', 'e': '🧔', 'r': 4.8, 'km': 0.0},
          {'n': 'Abdulla', 'e': '👨', 'r': 4.8, 'km': 0.1},
          {'n': 'Filtara', 'e': '🧑', 'r': 4.7, 'km': 0.3},
          {'n': 'Sameer', 'e': '👨‍🍳', 'r': 4.7, 'km': 1.6},
          {'n': 'Rajesh Kumar', 'e': '👨‍🔧', 'r': 4.6, 'km': 0.6},
        ]);
      }
      pool.sort((a, b) => (_hs('${a['n']}$name') % 97).compareTo(_hs('${b['n']}$name') % 97));
      const etas = ['आज शाम', '1 घंटे में', 'कल सुबह', 'आज 2 घंटे में', 'कल शाम'];
      final V = pool.take(5).toList().asMap().entries.map((e) {
        final p = e.value, h = _hs('${p['n']}$name');
        return {
          'n': '${p['n']}',
          'e': '${p['e'] ?? '🧑'}',
          'r': (p['r'] as num?)?.toDouble() ?? 4.6,
          'km': ((p['km'] as num?)?.toDouble() ?? .5) + .1 + (h % 9) / 10,
          'p': ((base + (h % 5) * 40) / 10).round() * 10,
          'eta': etas[h % 5],
          'jobs': 40 + h % 260,
        };
      }).toList();
      busy = false;
      _say({'k': 'vend', 'svc': name, 'ic': ic, 'q': q, 'V': V, 'sel': 0, 'sent': ''});
      _lead(name, ic, q);
      return;
    }
    // dukaan / wholesaler
    final sk = _shopKw.firstWhere((x) => (x[0] as RegExp).hasMatch(low), orElse: () => const []);
    if (sk.isNotEmpty || wholesale) {
      final all = ((rp['s'] as List?) ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final re = sk.isNotEmpty ? sk[1] as RegExp : RegExp(r'.');
      var L = all.where((x) => re.hasMatch('${x['ty']} ${x['n']}')).toList();
      if (L.length < 3) L = [...L, ...all.where((x) => !L.contains(x))].take(5).toList();
      L.sort((a, b) => (double.tryParse('${b['r']}') ?? 0).compareTo(double.tryParse('${a['r']}') ?? 0));
      L = L.take(5).toList();
      final what = sk.isNotEmpty ? sk[3] as String : 'Saaman';
      busy = false;
      if (L.isEmpty) {
        _say({'k': 'txt', 't': 'माफ़ कीजिए, अभी पास में ${wholesale ? 'wholesaler' : 'दुकान'} नहीं मिली 🙏 ऐप में "सारी दुकानें" देखें।', 'go': 'lv:'});
        return;
      }
      _say({'k': 'shops', 'q': q, 'ic': sk.isNotEmpty ? sk[2] : '🏪', 'what': what, 'w': wholesale, 'S': L, 'sent': <String>[]});
      return;
    }
    busy = false;
    _say({'k': 'txt', 't': 'माफ़ कीजिए, समझ नहीं आया 🙏 ऐसे बोलिए: “प्लम्बर चाहिए”, “AC repair”, “कपड़ा wholesale”, “5 किलो आटा”…', 'go': 'rn:'});
  }

  /// asli Quick Service request (Lead Bazar ke online vendors tak)
  Future<void> _lead(String svc, String ic, String need, {String cat = ''}) async {
    final ph = '${_me['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (ph.length < 10) return;
    try {
      final j = await _rpc('ko_lead_create', {
        'p': {'customer_name': '${_me['name'] ?? ''}'.isEmpty ? 'Customer' : _me['name'], 'customer_phone': ph.substring(ph.length - 10), 'service': '$ic $svc', 'icon': ic, 'need': need, 'area': '${_me['city'] ?? 'Delhi'}', if (cat.isNotEmpty) 'category': cat}
      });
      if (j is Map && (j['vendors'] ?? 0) is num && (j['vendors'] as num) > 0) _say({'k': 'txt', 't': '📡 ${j['vendors']} asli vendor online hain — unko bhi request chali gayi 🔔'});
    } catch (_) {}
  }

  Widget _bubble(Map<String, dynamic> m) {
    if (m['me'] == true) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 6, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: const Color(0xFFE8F5EE), border: Border.all(color: const Color(0xFFCFE9D9)), borderRadius: const BorderRadius.only(topLeft: Radius.circular(13), bottomLeft: Radius.circular(13), bottomRight: Radius.circular(13), topRight: Radius.circular(4))),
          child: Text('${m['t']}', style: _ts(11.5, FontWeight.w700, _ink)),
        ),
      );
    }
    final k = m['k'];
    Widget body;
    if (k == 'vend') {
      body = _vend(m);
    } else if (k == 'shops') {
      body = _shops(m);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${m['t']}', style: _ts(11, FontWeight.w600, _ink).copyWith(height: 1.45)),
        if (m['go'] != null)
          GestureDetector(
              onTap: () => _app('${m['go']}'),
              child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(m['go'] == 'rn:' ? 'Poori Rani ऐप me kholein ›' : 'ऐप me dekhein ›', style: _ts(10.5, FontWeight.w800, const Color(0xFFC2410C))))),
      ]);
    }
    return Container(
      margin: EdgeInsets.only(top: 6, right: k == 'txt' ? 24 : 0),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFEFE5D2)), borderRadius: const BorderRadius.only(topRight: Radius.circular(13), bottomLeft: Radius.circular(13), bottomRight: Radius.circular(13), topLeft: Radius.circular(4))),
      child: body,
    );
  }

  Widget _vend(Map<String, dynamic> m) {
    final V = (m['V'] as List).cast<Map<String, dynamic>>();
    final sel = (m['sel'] as int).clamp(0, V.length - 1).toInt();
    final cheap = V.reduce((a, b) => (a['p'] as int) <= (b['p'] as int) ? a : b), top = V.reduce((a, b) => (a['r'] as double) >= (b['r'] as double) ? a : b);
    final v = V[sel], sent = '${m['sent']}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(width: 22, height: 22, decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle), alignment: Alignment.center, child: const Icon(Icons.check_rounded, size: 14, color: Colors.white)),
        const SizedBox(width: 7),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${m['ic']} ${m['svc']} — ${V.length} मिले', style: _ts(12, FontWeight.w800, _ink)),
          Text('खिसकाकर देखें · दबाकर चुनें', style: _ts(9.5, FontWeight.w700, const Color(0xFFB45309))),
        ])),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        height: 100,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: V.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, j) {
            final x = V[j], on = j == sel;
            final tg = x == cheap ? '💰 सस्ता' : (x == top ? '⭐ टॉप' : '');
            return GestureDetector(
              onTap: () => setState(() => m['sel'] = j),
              child: Container(
                width: 72,
                padding: const EdgeInsets.fromLTRB(3, 8, 3, 5),
                decoration: BoxDecoration(color: on ? const Color(0xFFFFF7ED) : const Color(0xFFFAF6EE), border: Border.all(color: on ? const Color(0xFFEE6A0D) : const Color(0xFFEFE5D2), width: 1.5), borderRadius: BorderRadius.circular(12)),
                child: Column(children: [
                  if (tg.isNotEmpty)
                    Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), decoration: BoxDecoration(color: x == cheap ? const Color(0xFF16A34A) : const Color(0xFF2563EB), borderRadius: BorderRadius.circular(6)), child: Text(tg, style: _ts(7.5, FontWeight.w800, Colors.white)))
                  else
                    const SizedBox(height: 12),
                  Text('${x['e']}', style: const TextStyle(fontSize: 20, decoration: TextDecoration.none)),
                  Text('${x['n']}'.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w800, _ink)),
                  Text('⭐${x['r']} · ${(x['km'] as double).toStringAsFixed(1)}km', maxLines: 1, style: _ts(8, FontWeight.w600, _mut)),
                  Text('₹${x['p']}', style: _ts(11, FontWeight.w900, _ink)),
                ]),
              ),
            );
          },
        ),
      ),
      Container(
        margin: const EdgeInsets.only(top: 7),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFFFAF4E6), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${v['e']} ${v['n']}', style: _ts(12, FontWeight.w800, _ink)),
          Text('📍 ${(v['km'] as double).toStringAsFixed(1)} km · ${v['eta']} · ✅ ${v['jobs']} काम पूरे · ₹${v['p']} se', style: _ts(9.5, FontWeight.w600, _mut)),
        ]),
      ),
      const SizedBox(height: 7),
      if (sent.isEmpty)
        GestureDetector(
          onTap: () {
            setState(() => m['sent'] = '${v['n']}');
            _say({'k': 'txt', 't': '✅ ${v['n']} को request भेज दी! वो हाँ कहते ही आपको घंटी आएगी 🔔 बात करने के लिए नीचे दबाएँ।', 'go': 'rq:${m['svc']}|${m['ic']}|${V.map((x) => x['n']).join(',')}|$sel'});
          },
          child: Container(height: 36, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFEE6A0D), Color(0xFFF59E0B)]), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('✓ ${'${v['n']}'.split(' ').first} को request भेजें', style: _ts(12, FontWeight.w800, Colors.white))),
        )
      else
        Container(height: 34, decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('✓ $sent को भेज दी', style: _ts(11.5, FontWeight.w800, const Color(0xFF15803D)))),
    ]);
  }

  Widget _shops(Map<String, dynamic> m) {
    final S = (m['S'] as List).cast<Map<String, dynamic>>();
    final sent = (m['sent'] as List).cast<String>();
    void send(Map<String, dynamic> x) {
      if (sent.contains('${x['i']}')) return;
      setState(() => sent.add('${x['i']}'));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${m['ic']} ${S.length} ${m['w'] == true ? 'wholesaler' : 'दुकानें'} मिलीं आपके पास — किसे request भेजूँ?', style: _ts(11.5, FontWeight.w800, _ink)),
      ...S.map((x) {
        final on = sent.contains('${x['i']}');
        return Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: const Color(0xFFFAF6EE), border: Border.all(color: const Color(0xFFEFE5D2)), borderRadius: BorderRadius.circular(11)),
          child: Row(children: [
            Container(width: 32, height: 32, decoration: BoxDecoration(color: const Color(0xFFFFF3E2), borderRadius: BorderRadius.circular(9)), alignment: Alignment.center, child: Text('${x['ic']}', style: const TextStyle(fontSize: 16, decoration: TextDecoration.none))),
            const SizedBox(width: 7),
            Expanded(
              child: GestureDetector(
                onTap: () => _app('sh:${x['i']}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11, FontWeight.w800, _ink)),
                  Text('⭐${x['r']} · ${x['km']} · ${x['ty']}${x['on'] == 1 ? ' · 🟢 खुला' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(9, FontWeight.w600, _mut)),
                ]),
              ),
            ),
            GestureDetector(
              onTap: () => send(x),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(color: on ? const Color(0xFFECFDF3) : const Color(0xFFEE6A0D), borderRadius: BorderRadius.circular(8)),
                child: Text(on ? '✓ गया' : 'भेजें', style: _ts(10, FontWeight.w800, on ? const Color(0xFF15803D) : Colors.white)),
              ),
            ),
          ]),
        );
      }),
      const SizedBox(height: 7),
      if (sent.length < S.length)
        GestureDetector(
          onTap: () {
            setState(() => sent
              ..clear()
              ..addAll(S.map((x) => '${x['i']}')));
            _lead('${m['what']}${m['w'] == true ? ' wholesale' : ''}', '${m['ic']}', '${m['q']}', cat: '${m['what']}');
            _say({'k': 'txt', 't': '✅ ${S.length} दुकानों को भेज दिया! जो हाँ कहेगा उसका जवाब घंटी के साथ आएगा 🔔 किसी दुकान पर दबाकर उसकी दुकान देखें।'});
          },
          child: Container(height: 36, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFEE6A0D), Color(0xFFF59E0B)]), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('📡 सबको एक साथ request भेजें', style: _ts(12, FontWeight.w800, Colors.white))),
        ),
    ]);
  }

  Widget _raniTab() {
    const ch = ['Plumber chahiye', 'AC repair', 'Kapda wholesale', 'Silai karwani hai', 'Electrician', 'Kirana dukaan'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: ListView.builder(controller: sc, padding: const EdgeInsets.only(bottom: 4), itemCount: msgs.length + (busy ? 1 : 0), itemBuilder: (_, j) => j < msgs.length ? _bubble(msgs[j]) : Padding(padding: const EdgeInsets.only(top: 8, left: 4), child: Text('Rani dhoondh rahi hai…', style: _ts(10.5, FontWeight.w700, _mut))))),
      SizedBox(
        height: 30,
        child: ListView(
            scrollDirection: Axis.horizontal,
            children: ch
                .map((c) => GestureDetector(
                    onTap: () => _ask(c),
                    child: Container(
                        margin: const EdgeInsets.only(right: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE8DCC5)), borderRadius: BorderRadius.circular(99)),
                        child: Text(c, style: _ts(10, FontWeight.w700, const Color(0xFF3D3426))))))
                .toList()),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: GestureDetector(
            onTap: () async {
              if (!focusable) await _focus(true);
              fn.requestFocus();
            },
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE8DCC5)), borderRadius: BorderRadius.circular(20)),
              alignment: Alignment.centerLeft,
              child: focusable
                  ? TextField(
                      controller: inp,
                      focusNode: fn,
                      autofocus: true,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _ask,
                      style: _ts(12, FontWeight.w600, _ink),
                      decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Kya chahiye? (keyboard ka 🎤 bhi)'),
                    )
                  : Text('Kya chahiye? likhein ya 🎤 bolein', style: _ts(11, FontWeight.w600, const Color(0xFFA99A7C))),
            ),
          ),
        ),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: () async {
            if (inp.text.trim().isNotEmpty) {
              await _ask(inp.text);
              if (focusable) {
                fn.unfocus();
                await _focus(false);
              }
            } else {
              if (!focusable) await _focus(true);
              fn.requestFocus();
            }
          },
          child: Container(width: 40, height: 40, decoration: const BoxDecoration(color: Color(0xFFEE6A0D), shape: BoxShape.circle), alignment: Alignment.center, child: const Icon(Icons.send_rounded, size: 18, color: Colors.white)),
        ),
      ]),
    ]);
  }

  Widget _ordTab() {
    final O = _ords, S = _slots;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          if (O.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 0), child: Text('CHAL RAHA · ${O.length}', style: _ts(10, FontWeight.w800, const Color(0xFFB45309)))),
          ...O.map((o) {
            final st = (o['st'] as num?)?.toInt() ?? 0;
            return _row(st == 3 ? '🛵' : st == 2 ? '📦' : st == 4 ? '⭐' : '⏳', '${o['shop'] ?? 'Order'}${(o['tot'] ?? 0) != 0 ? ' · ₹${o['tot']}' : ''}', '${o['strip']}${st == 3 ? ' · rider ko batayein' : ''}', st == 4 ? 'Rating' : 'Dekhein', 'o:${o['id']}', st: st);
          }),
          if (O.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 4), child: Text('Abhi koi order nahi chal raha 🙂', style: _ts(11.5, FontWeight.w700, _mut))),
          Padding(padding: const EdgeInsets.fromLTRB(2, 10, 2, 0), child: Text(S.isEmpty ? 'ABHI KOI OFFER NAHI' : 'ABHI · ${S.length}', style: _ts(10, FontWeight.w800, const Color(0xFFB45309)))),
          ...S.map((s) => _row('${s['em'] ?? '✨'}'.split(' ').first, '${s['title'] ?? ''}', '${(s['sponsor'] ?? '') != '' ? '${s['sponsor']} · ' : ''}${s['body'] ?? ''}', '${s['cta'] ?? 'Dekhein'}', 'sl:${s['id']}')),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [_btn(d['spun'] == true ? '🎡 Spin ✓' : '🎡 Spin', const Color(0xFFEE6A0D), Colors.white, 'sp:'), _btn('🪙 Wallet', _ink, const Color(0xFFF7D98C), 'wl:'), _btn('🎁 Refer', const Color(0xFF7C3AED), Colors.white, 'rf:')]),
      const SizedBox(height: 6),
      GestureDetector(
          onTap: () => _app('lv:'),
          child: Container(height: 34, decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('🏬 Saari dukaan ऐप me ›', style: _ts(11.5, FontWeight.w800, _ink)))),
      GestureDetector(onTap: _offPatti, child: Padding(padding: const EdgeInsets.only(top: 6), child: Text('Patti band karein', textAlign: TextAlign.center, style: _ts(10, FontWeight.w700, _mut)))),
    ]);
  }

  Widget _tabBtn(String k, String t, int n) {
    final on = tabK == k;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          if (k == 'o' && focusable) {
            fn.unfocus();
            await _focus(false);
          }
          setState(() => tabK = k);
          if (k == 'r') _scroll();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 32,
          decoration: BoxDecoration(color: on ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(9)),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(t, style: _ts(11.5, FontWeight.w800, on ? const Color(0xFFF7E9C8) : _mut)),
            if (n > 0) Container(margin: const EdgeInsets.only(left: 5), padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(8)), child: Text('$n', style: _ts(9.5, FontWeight.w800, Colors.white))),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (mode != _M.open) return Material(color: Colors.transparent, child: Align(alignment: Alignment.centerRight, child: _tab()));
    final O = _ords;
    final r = tabK == 'r';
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
                Container(
                  width: 32,
                  height: 32,
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [Color(0xFFEE6A0D), Color(0xFFDB2777), Color(0xFF7C3AED), Color(0xFFEE6A0D)])),
                  child: Container(decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), alignment: Alignment.center, child: Text('✦', style: _ts(14, FontWeight.w900, const Color(0xFFEE6A0D)))),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r ? 'Rani' : 'Karo Live', style: _ts(15, FontWeight.w800, _ink)),
                  Text(r ? 'Aapki madadgaar · bolkar poochhein' : (O.isEmpty ? 'Order · offer · spin' : '${O.length} order chal rahe'), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(9.5, FontWeight.w600, _mut)),
                ])),
                GestureDetector(
                    onTap: () async {
                      fn.unfocus();
                      if (focusable) await _focus(false);
                      _size(_M.small);
                    },
                    child: Container(width: 30, height: 30, decoration: const BoxDecoration(color: Color(0xFFEFE7D6), shape: BoxShape.circle), alignment: Alignment.center, child: const Icon(Icons.close_rounded, size: 17, color: _ink))),
              ]),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [_tabBtn('r', '✦ Rani', 0), const SizedBox(width: 3), _tabBtn('o', '📦 Order status', O.length)]),
              ),
              const SizedBox(height: 6),
              Expanded(child: r ? _raniTab() : _ordTab()),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        _tab(),
      ]),
    );
  }
}
