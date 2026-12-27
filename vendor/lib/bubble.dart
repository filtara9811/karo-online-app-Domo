import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'ring.dart';

/// Floating patti (flutter_overlay_window 0.4.5 ke hisaab se):
/// - gravity CENTER|RIGHT → x = daayen kinare se doori (hamesha 0), y = screen ke beech se doori (dp)
/// - plugin ka positionGravity "right" baayen kinare se naapta hai → patti baayein kood jaati thi, isliye "none"
/// - drag plugin karta hai; chhodne ke baad hum x ko wapas 0 kar dete hain aur y yaad rakhte hain
/// - resizeOverlay dp me, showOverlay px me (isliye show me density se guna)
const kAppId = 'com.filipra.karoonline.business';
const kActivity = 'com.filipra.karoonline.karo_business.MainActivity';

const _wSmall = 64, _hSmall = 72; // aaram — chhoti
const _wBig = 74, _hBig = 82; // naya aaya
const _wPeek = 236, _hPeek = 96; // halka tap — sandesh + progress
const _wOpen = 330, _hOpen = 460; // popup (patti ke bagal me)

class Bubble {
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

  static Future<void> show() async {
    try {
      final p = await SharedPreferences.getInstance();
      final test = p.getBool('bubbleTest') ?? false;
      if (!test) {
        if (!(p.getBool('online') ?? true) || !(p.getBool('bubble') ?? true)) return;
        if ((p.getString('shopPhone') ?? '').isEmpty) return;
      }
      if (!await ok()) return;
      if (await FlutterOverlayWindow.isActive()) return;
      final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
      await FlutterOverlayWindow.showOverlay(
        width: (_wSmall * dpr).round(),
        height: (_hSmall * dpr).round(),
        alignment: OverlayAlignment.centerRight,
        enableDrag: true,
        positionGravity: PositionGravity.none,
        flag: OverlayFlag.defaultFlag,
        startPosition: OverlayPosition(0, (p.getDouble('ovY') ?? 0)),
        overlayTitle: 'Karo Business',
        overlayContent: 'Dukaan online — aaj ki sale aur naye order',
      );
    } catch (_) {}
  }

  static Future<void> test() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('bubbleTest', true);
      await p.setString(
          'ovItems',
          jsonEncode([
            {'k': 'o', 'id': 'demo1', 't': 'Ashiq Qureshi', 's': 'Anarkali Gown ×1 · Kurta ×2', 'a': '₹5,397', 'x': 'Bara Hindu Rao · COD'},
            {'k': 'b', 'id': 'demo2', 't': '#7 Rahul ki basket', 's': '4 tarah ka saaman · counter par', 'a': '₹6,597', 'x': 'Grahak counter par intezaar me'},
            {'k': 'l', 'id': 'demo3', 't': 'Nayi lead: Plumber', 's': 'Nal theek karna · aaj shaam', 'a': '3 coin', 'x': 'Bara Hindu Rao'},
          ]));
      await p.setString(
          'ovProg',
          jsonEncode([
            {'id': 'd4', 't': 'Sana Khan', 'a': '₹2,199', 'st': 2, 'l': 'Packing'},
            {'id': 'd5', 't': 'Imran', 'a': '₹899', 'st': 3, 'l': 'Delivery par'},
          ]));
      await p.remove('ovGone');
      if (!await ok()) {
        await ask();
        if (!await ok()) return;
      }
      await Ring.i.testRingAfter(6);
    } catch (_) {}
  }

  static Future<void> hide() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool('bubbleTest') ?? false) {
        await p.setBool('bubbleTest', false);
        await p.remove('ovItems');
        await p.remove('ovProg');
      }
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _list(SharedPreferences p, String key, {bool gone = true}) {
    try {
      final g = gone ? (p.getStringList('ovGone') ?? []).toSet() : <String>{};
      final L = (jsonDecode(p.getString(key) ?? '[]') as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      return L.where((e) => !g.contains('${e['k']}:${e['id']}')).toList();
    } catch (_) {
      return [];
    }
  }
}

class BubbleApp extends StatelessWidget {
  const BubbleApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(debugShowCheckedModeBanner: false, home: _Patti());
}

class _Patti extends StatefulWidget {
  const _Patti();
  @override
  State<_Patti> createState() => _PattiState();
}

enum _M { small, big, peek, open }

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  List<Map<String, dynamic>> items = [], prog = [];
  String sale = '₹0';
  int orders = 0;
  _M mode = _M.small;
  Timer? t, peekT;
  int lastN = -1;
  double y = 0;
  double? yBeforeOpen;
  String? rejecting;
  final Set<String> busy = {};
  late final AnimationController glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    _read();
    t = Timer.periodic(const Duration(seconds: 2), (_) => _read());
  }

  @override
  void dispose() {
    t?.cancel();
    peekT?.cancel();
    glow.dispose();
    super.dispose();
  }

  double get _screenH {
    final v = ui.PlatformDispatcher.instance.views.first;
    return v.display.size.height / v.display.devicePixelRatio;
  }

  /// drag ke baad: x hamesha 0 (kinare se chipki), y screen ke andar, aur yaad rakho
  Future<void> _stick() async {
    if (mode == _M.open) return;
    try {
      final pos = await FlutterOverlayWindow.getOverlayPosition();
      final lim = (_screenH - 160) / 2;
      final ny = pos.y.clamp(-lim, lim).toDouble();
      if (pos.x.abs() > 1 || (ny - pos.y).abs() > 1) await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, ny));
      if ((ny - y).abs() > 1) {
        y = ny;
        (await SharedPreferences.getInstance()).setDouble('ovY', y);
      }
    } catch (_) {}
  }

  Future<void> _read() async {
    _stick();
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final L = Bubble._list(p, 'ovItems');
      final P = Bubble._list(p, 'ovProg', gone: false);
      String s = '₹0';
      int n = 0;
      try {
        final d = jsonDecode(p.getString('ovToday') ?? '{}') as Map;
        final now = DateTime.now();
        final key = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        if (d['d'] == key) {
          s = '${d['s'] ?? '₹0'}';
          n = (d['n'] as num?)?.toInt() ?? 0;
        }
      } catch (_) {}
      if (!mounted) return;
      final grew = lastN >= 0 && L.length > lastN;
      setState(() {
        items = L;
        prog = P;
        sale = s;
        orders = n;
      });
      if (lastN < 0) {
        lastN = L.length;
        y = p.getDouble('ovY') ?? 0;
        _size(L.isEmpty ? _M.small : _M.big);
        return;
      }
      lastN = L.length;
      if (grew && mode != _M.open) {
        _peek(ping: true);
      } else if (mode == _M.big && L.isEmpty) {
        _size(_M.small);
      } else if (mode == _M.small && L.isNotEmpty) {
        _size(_M.big);
      }
    } catch (_) {}
  }

  Future<void> _size(_M m) async {
    if (!mounted) return;
    final was = mode;
    setState(() => mode = m);
    try {
      if (m == _M.open) {
        yBeforeOpen = y;
        final lim = (_screenH - _hOpen) / 2 - 8;
        final oy = y.clamp(-lim, lim).toDouble();
        await FlutterOverlayWindow.resizeOverlay(_wOpen, _hOpen, false);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, oy));
        return;
      }
      final w = m == _M.small ? _wSmall : (m == _M.big ? _wBig : _wPeek);
      final h = m == _M.small ? _hSmall : (m == _M.big ? _hBig : _hPeek);
      await FlutterOverlayWindow.resizeOverlay(w, h, m != _M.peek);
      if (was == _M.open && yBeforeOpen != null) {
        y = yBeforeOpen!;
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
      }
    } catch (_) {}
  }

  void _peek({bool ping = false}) {
    _size(_M.peek);
    if (ping) glow.repeat(reverse: true);
    peekT?.cancel();
    peekT = Timer(Duration(seconds: ping ? 7 : 5), () {
      glow.stop();
      glow.value = 0;
      if (mode == _M.peek) _size(items.isEmpty ? _M.small : _M.big);
    });
  }

  void _close() {
    rejecting = null;
    _size(items.isEmpty ? _M.small : _M.big);
  }

  Future<void> _openApp([String? target]) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (target != null) await p.setString('ovOpen', target);
    } catch (_) {}
    try {
      await const AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: kAppId,
        componentName: kActivity,
        flags: [Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_REORDER_TO_FRONT],
      ).launch();
    } catch (_) {}
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  Future<void> _gone(String key) async {
    final p = await SharedPreferences.getInstance();
    final g = (p.getStringList('ovGone') ?? []).toList()..add(key);
    await p.setStringList('ovGone', g.length > 200 ? g.sublist(g.length - 200) : g);
  }

  Future<void> _accept(Map<String, dynamic> e) async {
    await _gone('${e['k']}:${e['id']}');
    await _openApp('${e['k']}a:${e['id']}');
  }

  Future<void> _reject(Map<String, dynamic> e, String why) async {
    final key = '${e['k']}:${e['id']}';
    setState(() {
      busy.add(key);
      rejecting = null;
    });
    try {
      final p = await SharedPreferences.getInstance();
      final ph = p.getString('shopPhone') ?? '';
      final pin = p.getString('shopPin') ?? '';
      final id = int.tryParse('${e['id']}');
      if (ph.isNotEmpty && pin.isNotEmpty && id != null) {
        if (e['k'] == 'o') {
          await Api.rpc('ko_order_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': id, 'p_step': -1, 'p_label': '❌ Dukaan ne mana kiya: $why'});
        } else if (e['k'] == 'b') {
          await Api.rpc('ko_sg_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': id, 'p_status': 'cancel'});
        }
      }
    } catch (_) {}
    await _gone(key);
    busy.remove(key);
    await _read();
    if (mounted && items.isEmpty && mode == _M.open) Future.delayed(const Duration(milliseconds: 700), _close);
  }

  // ---------------- UI ----------------
  static const _ink = Color(0xFF1D1A14);
  static const _st = ['Naya', 'Accept', 'Packing', 'Delivery', 'Mil gaya'];
  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none);

  Widget _tile(double s) {
    final now = DateTime.now();
    return Container(
      width: 46 * s,
      height: 56 * s,
      decoration: BoxDecoration(color: const Color(0xFF1F3A2A), borderRadius: BorderRadius.circular(10 * s), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(0, 2))]),
      child: Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Today', style: _ts(7.5 * s, FontWeight.w700, const Color(0xFFCFE3D5))),
            Text('${now.day}', style: _ts(16 * s, FontWeight.w800, Colors.white).copyWith(height: 1.05)),
            Text(sale, style: _ts(8.5 * s, FontWeight.w800, const Color(0xFF4ADE80))),
            Text('$orders order', style: _ts(7 * s, FontWeight.w600, const Color(0xFFCFE3D5))),
          ]),
        ),
        Positioned(
          left: 5 * s,
          bottom: 3 * s,
          child: Container(width: (36 * s) * (orders.clamp(0, 10) / 10).clamp(.15, 1.0), height: 2.2 * s, decoration: BoxDecoration(color: const Color(0xFF22C55E), borderRadius: BorderRadius.circular(2))),
        ),
      ]),
    );
  }

  Widget _badge(int n) => Container(
        constraints: const BoxConstraints(minWidth: 19),
        height: 19,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.6)),
        alignment: Alignment.center,
        child: Text('$n', style: _ts(10, FontWeight.w800, Colors.white)),
      );

  void _tap() {
    if (mode == _M.open) {
      _close();
    } else if (mode == _M.peek) {
      peekT?.cancel();
      glow.stop();
      glow.value = 0;
      _size(_M.open);
    } else {
      _peek();
    }
  }

  Widget _tab() {
    final n = items.length;
    final s = n > 0 ? 1.12 : 1.0;
    return GestureDetector(
      onTap: _tap,
      child: AnimatedBuilder(
        animation: glow,
        builder: (_, child) => AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: EdgeInsets.fromLTRB(6 * s, 5 * s, 6, 5 * s),
          decoration: BoxDecoration(
            color: Color.fromRGBO(60, 60, 60, mode == _M.peek ? .8 : (n > 0 ? .48 : .34)),
            borderRadius: BorderRadius.horizontal(left: Radius.circular(13 * s)),
            boxShadow: [
              const BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(-3, 4)),
              if (glow.value > 0) BoxShadow(color: Color.fromRGBO(34, 197, 94, .55 * glow.value), blurRadius: 9, spreadRadius: 3 * glow.value),
            ],
          ),
          child: child,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            _tile(s),
            if (n > 0) Positioned(top: -8, left: -8, child: _badge(n)),
          ]),
          if (mode == _M.peek) _peekMsg(),
        ]),
      ),
    );
  }

  Widget _peekMsg() {
    final n = items.length;
    final e = n > 0 ? items.last : null;
    final pr = prog.isNotEmpty ? prog.first : null;
    return Container(
      width: 150,
      padding: const EdgeInsets.only(left: 9),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e != null ? '${_ic('${e['k']}')} ${e['t']}' : (pr != null ? '📦 ${pr['t']}' : 'Koi naya order nahi'), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, Colors.white)),
        Text(
            e != null
                ? '${e['a'] ?? ''} · ${n > 1 ? '$n naye' : 'naya'}${prog.isNotEmpty ? ' · ${prog.length} chal rahe' : ''}'
                : (pr != null ? '${pr['a'] ?? ''} · ${pr['l'] ?? ''}' : 'Aaj: $sale · $orders order'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _ts(10.5, FontWeight.w600, const Color(0xFFEDE6D6))),
        const SizedBox(height: 5),
        _bar(e != null ? 0 : ((pr?['st'] as num?)?.toInt() ?? -1)),
        const SizedBox(height: 3),
        Text(e != null ? 'Dobara tap → Accept / Reject' : (pr != null ? '${_st[((pr['st'] as num?)?.toInt() ?? 0).clamp(0, 4)]} chal raha' : 'Dobara tap → list'),
            style: _ts(9.5, FontWeight.w700, const Color(0xFFFFD27A))),
      ]),
    );
  }

  Widget _bar(int st, {double w = 140, bool dark = true}) => SizedBox(
        width: w,
        child: Row(
            children: List.generate(5, (i) {
          final done = st >= 0 && i <= st;
          return Expanded(
            child: Container(
              height: 4,
              margin: EdgeInsets.only(right: i < 4 ? 3 : 0),
              decoration: BoxDecoration(
                color: done ? (i == st ? const Color(0xFFF59E0B) : const Color(0xFF22C55E)) : (dark ? const Color(0x44FFFFFF) : const Color(0xFFE7DFCF)),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          );
        })),
      );

  String _ic(String k) => k == 'o' ? '🛍️' : (k == 'b' ? '🛒' : '⚡');
  String _kind(String k) => k == 'o' ? 'ONLINE ORDER' : (k == 'b' ? 'SCAN & GO' : 'QUICK SERVICE LEAD');
  List<String> _why(String k) => k == 'l' ? ['Abhi busy', 'Door hai', 'Ye kaam nahi'] : (k == 'b' ? ['Saaman khatam', 'Counter band', 'Baad me'] : ['Stock nahi', 'Dukaan band', 'Delivery nahi', 'Daam badla']);

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: _ts(10.5, FontWeight.w800, fg)),
      );

  Widget _card(Map<String, dynamic> e) {
    final key = '${e['k']}:${e['id']}';
    final b = busy.contains(key);
    final rj = rejecting == key;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFFFFAF0), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 5))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _chip('${_ic('${e['k']}')} ${_kind('${e['k']}')}', e['k'] == 'l' ? const Color(0xFFE0E7FF) : const Color(0xFFFEF3C7), e['k'] == 'l' ? const Color(0xFF3730A3) : const Color(0xFF92400E)),
          const Spacer(),
          Text('${e['a'] ?? ''}', style: _ts(14, FontWeight.w800, _ink)),
        ]),
        const SizedBox(height: 5),
        Text('${e['t'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(13, FontWeight.w800, _ink)),
        Text('${e['s'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11, FontWeight.w600, const Color(0xFF8A7A5A))),
        if ('${e['x'] ?? ''}'.isNotEmpty) Text('📍 ${e['x']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, const Color(0xFF8A7A5A))),
        const SizedBox(height: 6),
        _bar(0, w: double.infinity, dark: false),
        const SizedBox(height: 8),
        if (rj) ...[
          Text('Mana kyon kar rahe hain?', style: _ts(11.5, FontWeight.w800, _ink)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final w in _why('${e['k']}')) GestureDetector(onTap: () => _reject(e, w), child: _chip(w, const Color(0xFFFEE2E2), const Color(0xFFB91C1C))),
            GestureDetector(onTap: () => setState(() => rejecting = null), child: _chip('← Wapas', const Color(0xFFF2EEE5), const Color(0xFF3D3426))),
          ]),
        ] else
          Row(children: [
            Expanded(child: _btn(b ? '…' : '✕ Reject', const Color(0xFFF2EEE5), const Color(0xFF3D3426), b ? null : () => setState(() => rejecting = key))),
            const SizedBox(width: 8),
            Expanded(child: _btn('✓ Accept', const Color(0xFF16A34A), Colors.white, b ? null : () => _accept(e))),
          ]),
      ]),
    );
  }

  Widget _progRow(Map<String, dynamic> e) {
    final st = ((e['st'] as num?)?.toInt() ?? 1).clamp(0, 4);
    return GestureDetector(
      onTap: () => _openApp('o:${e['id']}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(color: const Color(0xFFFFFAF0), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('📦 ${e['t'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink))),
            Text('${_st[st]} ›', style: _ts(10.5, FontWeight.w800, const Color(0xFFB45309))),
          ]),
          const SizedBox(height: 5),
          _bar(st, w: double.infinity, dark: false),
        ]),
      ),
    );
  }

  Widget _btn(String t, Color bg, Color fg, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 36,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)),
          alignment: Alignment.center,
          child: Text(t, style: _ts(12.5, FontWeight.w800, fg)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (mode != _M.open) {
      return Material(color: Colors.transparent, child: Align(alignment: Alignment.centerRight, child: _tab()));
    }
    final n = items.length;
    return Material(
      color: Colors.transparent,
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Container(
            height: _hOpen.toDouble(),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xEE24201A), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 20)]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _chip('🔔 $n naye', const Color(0xFFEF4444), Colors.white),
                const SizedBox(width: 5),
                _chip('⏳ ${prog.length} chal rahe', const Color(0x33FFFFFF), Colors.white),
                const SizedBox(width: 5),
                _chip('✅ $orders aaj', const Color(0x33FFFFFF), Colors.white),
                const Spacer(),
                GestureDetector(onTap: _close, child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, color: Colors.white70, size: 20))),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(padding: EdgeInsets.zero, children: [
                  if (n == 0) Padding(padding: const EdgeInsets.all(14), child: Text('Koi naya order nahi ✓\nNaya aate hi ghanti bajegi.', textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, Colors.white70))),
                  ...items.reversed.map(_card),
                  if (prog.isNotEmpty) ...[
                    Padding(padding: const EdgeInsets.fromLTRB(2, 6, 2, 6), child: Text('CHAL RAHE ORDER', style: _ts(10.5, FontWeight.w800, const Color(0xFFFFD27A)))),
                    ...prog.take(6).map(_progRow),
                  ],
                ]),
              ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => _openApp('om:'),
                child: Container(height: 38, decoration: BoxDecoration(color: const Color(0xFFF7D98C), borderRadius: BorderRadius.circular(12)), alignment: Alignment.center, child: Text('📦 Saare orders ऐप me kholein ›', style: _ts(12.5, FontWeight.w800, _ink))),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        _tab(),
      ]),
    );
  }
}
