import 'dart:async';
import 'dart:convert';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'ring.dart';

/// Floating patti — kinare se chipki halki grey patti, andar "Today" tile
/// (aaj ki tareekh, aaj ki sale, aaj ke order). Naya order / basket / lead aaye to
/// patti badi hoti hai + laal gintee + chhoti hari patti. Tap → ek ke neeche ek list,
/// har ek par Accept (seedha ऐप me wahi khulta hai) / Reject (yahin se).
const kAppId = 'com.filipra.karoonline.business';
const kActivity = 'com.filipra.karoonline.karo_business.MainActivity';

// window ke naap (dp) — window hamesha DAAYEN kinare se chipki (gravity centerRight, drag band:
// drag chalu karne par plugin window ko baayein kone par le jaata tha)
const _wSmall = 82, _hSmall = 84; // aaram: tile poora + patti kinare tak
const _wBig = 96, _hBig = 98; // naya aaya — thodi badi
const _wPing = 270, _hPing = 98; // halke tap / naye order par: patti aur bahar, sandesh padhne layak
const _hOpen = 620; // list khuli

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

  /// ऐप peeche gaya → patti dikhao (dukaan online + login + permission ho)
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
      final n = _items(p).length;
      await FlutterOverlayWindow.showOverlay(
        height: n > 0 ? _hBig : _hSmall,
        width: n > 0 ? _wBig : _wSmall,
        alignment: OverlayAlignment.centerRight,
        enableDrag: false,
        positionGravity: PositionGravity.none,
        flag: OverlayFlag.defaultFlag,
        overlayTitle: 'Karo Business',
        overlayContent: 'Dukaan online — aaj ki sale aur naye order',
      );
    } catch (_) {}
  }

  /// Test: bina login bhi patti (3 demo order) + 6 sec me test ghanti
  static Future<void> test() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('bubbleTest', true);
      await p.setString(
          'ovItems',
          jsonEncode([
            {'k': 'o', 'id': 'demo1', 't': 'Ashiq Qureshi', 's': 'Anarkali Gown ×1 · Kurta ×2', 'a': '₹5,397', 'x': 'Bara Hindu Rao · COD'},
            {'k': 'b', 'id': 'demo2', 't': '#7 Scan & Go basket', 's': '4 item · counter par', 'a': '₹6,597', 'x': 'Grahak counter par intezaar me'},
            {'k': 'l', 'id': 'demo3', 't': 'Nayi lead: Plumber', 's': 'Nal theek karna · aaj shaam', 'a': '3 coin', 'x': 'Bara Hindu Rao'},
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
      }
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _items(SharedPreferences p) {
    try {
      final gone = (p.getStringList('ovGone') ?? []).toSet();
      final L = (jsonDecode(p.getString('ovItems') ?? '[]') as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      return L.where((e) => !gone.contains('${e['k']}:${e['id']}')).toList();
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

enum _M { small, big, ping, open }

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  List<Map<String, dynamic>> items = [];
  String sale = '₹0';
  int orders = 0;
  _M mode = _M.small;
  Timer? t, pingT;
  int lastN = -1;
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
    pingT?.cancel();
    glow.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final L = Bubble._items(p);
      // aaj ka hisaab (ऐप khulne par web se aata hai)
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
        sale = s;
        orders = n;
      });
      if (lastN < 0) {
        lastN = L.length;
        if (mode != _M.open) _size(L.isEmpty ? _M.small : _M.big);
        return;
      }
      lastN = L.length;
      if (grew && mode != _M.open) {
        _ping();
      } else if (mode == _M.big && L.isEmpty) {
        _size(_M.small);
      } else if (mode == _M.small && L.isNotEmpty) {
        _size(_M.big);
      } else if (mode == _M.open && L.isEmpty) {
        // sab ho gaya — list band
        Future.delayed(const Duration(milliseconds: 600), () => _size(_M.small));
      }
    } catch (_) {}
  }

  Future<void> _size(_M m) async {
    if (!mounted) return;
    setState(() => mode = m);
    try {
      switch (m) {
        case _M.small:
          await FlutterOverlayWindow.resizeOverlay(_wSmall, _hSmall, false);
          break;
        case _M.big:
          await FlutterOverlayWindow.resizeOverlay(_wBig, _hBig, false);
          break;
        case _M.ping:
          await FlutterOverlayWindow.resizeOverlay(_wPing, _hPing, false);
          break;
        case _M.open:
          await FlutterOverlayWindow.resizeOverlay(WindowSize.matchParent, _hOpen, false);
          break;
      }
    } catch (_) {}
  }

  /// halka tap: patti aur bahar — sandesh dikhe (5 sec, phir wapas)
  void _peek() {
    _size(_M.ping);
    pingT?.cancel();
    pingT = Timer(const Duration(seconds: 5), () {
      if (mode == _M.ping) _size(items.isEmpty ? _M.small : _M.big);
    });
  }

  void _ping() {
    _size(_M.ping);
    glow.repeat(reverse: true);
    pingT?.cancel();
    pingT = Timer(const Duration(seconds: 6), () {
      glow.stop();
      glow.value = 0;
      if (mode == _M.ping) _size(items.isEmpty ? _M.small : _M.big);
    });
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
    await p.setStringList('ovGone', g.reversed.take(200).toList().reversed.toList());
  }

  /// Accept → seedha ऐप me wahi order / basket / lead (wahan accept pakka hota hai)
  Future<void> _accept(Map<String, dynamic> e) async {
    final key = '${e['k']}:${e['id']}';
    await _gone(key);
    await _openApp('${e['k']}a:${e['id']}');
  }

  /// Reject → yahin se, ऐप khole bina
  Future<void> _reject(Map<String, dynamic> e) async {
    final key = '${e['k']}:${e['id']}';
    if (busy.contains(key)) return;
    setState(() => busy.add(key));
    try {
      final p = await SharedPreferences.getInstance();
      final ph = p.getString('shopPhone') ?? '';
      final pin = p.getString('shopPin') ?? '';
      final id = int.tryParse('${e['id']}');
      if (ph.isNotEmpty && pin.isNotEmpty && id != null) {
        if (e['k'] == 'o') {
          await Api.rpc('ko_order_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': id, 'p_step': -1, 'p_label': '❌ Dukaan ne mana kiya'});
        } else if (e['k'] == 'b') {
          await Api.rpc('ko_sg_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': id, 'p_status': 'cancel'});
        }
        // lead: bas yahan se hatao (coin nahi katte)
      }
    } catch (_) {}
    await _gone(key);
    busy.remove(key);
    _read();
  }

  static const _ink = Color(0xFF1D1A14);
  static const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  Widget _tile(double s) {
    final now = DateTime.now();
    return Container(
      width: 52 * s,
      height: 62 * s,
      decoration: BoxDecoration(color: const Color(0xFF1F3A2A), borderRadius: BorderRadius.circular(11 * s), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))]),
      child: Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Today', style: TextStyle(fontSize: 8.5 * s, fontWeight: FontWeight.w700, color: const Color(0xFFCFE3D5), decoration: TextDecoration.none)),
            Text('${now.day}', style: TextStyle(fontSize: 18 * s, height: 1.05, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
            Text(sale, style: TextStyle(fontSize: 9 * s, fontWeight: FontWeight.w800, color: const Color(0xFF4ADE80), decoration: TextDecoration.none)),
            Text('$orders order', style: TextStyle(fontSize: 7.5 * s, fontWeight: FontWeight.w600, color: const Color(0xFFCFE3D5), decoration: TextDecoration.none)),
          ]),
        ),
        Positioned(
          left: 6 * s,
          bottom: 3 * s,
          child: Container(width: (40 * s) * (orders.clamp(0, 10) / 10).clamp(.15, 1.0), height: 2.5 * s, decoration: BoxDecoration(color: const Color(0xFF22C55E), borderRadius: BorderRadius.circular(2))),
        ),
      ]),
    );
  }

  Widget _tab() {
    final n = items.length;
    final big = n > 0;
    final s = big ? 1.18 : 1.0;
    return GestureDetector(
      onTap: () {
        if (mode == _M.open) {
          _size(items.isEmpty ? _M.small : _M.big);
        } else if (mode == _M.ping) {
          pingT?.cancel();
          glow.stop();
          glow.value = 0;
          _size(_M.open);
        } else {
          _peek();
        }
      },
      child: AnimatedBuilder(
        animation: glow,
        builder: (_, child) => Container(
          padding: EdgeInsets.fromLTRB(7 * s, 6 * s, 6 * s, 6 * s),
          decoration: BoxDecoration(
            color: Color.fromRGBO(70, 70, 70, mode == _M.ping ? .78 : (big ? .5 : .36)),
            borderRadius: BorderRadius.horizontal(left: Radius.circular(14 * s)),
            boxShadow: [
              const BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(-3, 5)),
              if (glow.value > 0) BoxShadow(color: Color.fromRGBO(34, 197, 94, .55 * glow.value), blurRadius: 10, spreadRadius: 3 * glow.value),
            ],
          ),
          child: child,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
          _tile(s),
          if (n > 0)
            Positioned(
              top: -9,
              left: -9,
              child: Container(
                constraints: const BoxConstraints(minWidth: 22),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white, width: 2)),
                alignment: Alignment.center,
                child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
              ),
            ),
          ]),
          if (mode == _M.ping) _msg(),
          const SizedBox(width: 8), // patti kinare ke andar tak jaati dikhe
        ]),
      ),
    );
  }

  /// patti bahar sarakne par tile ke bagal me sandesh
  Widget _msg() {
    final n = items.length;
    final e = n > 0 ? items.last : null;
    String sub = '';
    if (n > 1) {
      int sum = 0;
      for (final x in items) {
        sum += int.tryParse('${x['a'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      }
      sub = '$n naye${sum > 0 ? ' · ₹$sum' : ''}';
    }
    return Container(
      width: 150,
      padding: const EdgeInsets.only(left: 10),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e == null ? 'Koi naya order nahi' : '${_ic('${e['k']}')} ${e['t'] ?? ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
        const SizedBox(height: 2),
        Text(e == null ? 'Aaj ki sale: $sale' : '${e['a'] ?? ''}  ${e['s'] ?? ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFEDE6D6), fontSize: 11, fontWeight: FontWeight.w600, decoration: TextDecoration.none)),
        if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Color(0xFFFFD27A), fontSize: 10.5, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(99)),
          child: Text(n > 0 ? 'Dekhein ›' : 'Orders ›', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
        ),
      ]),
    );
  }

  String _ic(String k) => k == 'o' ? '🛍️' : (k == 'b' ? '🛒' : '⚡');
  String _kind(String k) => k == 'o' ? 'ONLINE ORDER' : (k == 'b' ? 'SCAN & GO' : 'QUICK SERVICE LEAD');

  Widget _card(Map<String, dynamic> e) {
    final key = '${e['k']}:${e['id']}';
    final b = busy.contains(key);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFFFAF0), borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 8))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: e['k'] == 'l' ? const Color(0xFFE0E7FF) : const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(99)),
          child: Text('${_ic('${e['k']}')} ${_kind('${e['k']}')}',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: e['k'] == 'l' ? const Color(0xFF3730A3) : const Color(0xFF92400E), decoration: TextDecoration.none)),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e['t'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink, decoration: TextDecoration.none)),
              Text('${e['s'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF8A7A5A), decoration: TextDecoration.none)),
            ]),
          ),
          Text('${e['a'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink, decoration: TextDecoration.none)),
        ]),
        if ('${e['x'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('📍 ${e['x']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF8A7A5A), decoration: TextDecoration.none)),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _btn(b ? '…' : '✕ Reject', const Color(0xFFF2EEE5), const Color(0xFF3D3426), b ? null : () => _reject(e)),
          ),
          const SizedBox(width: 8),
          Expanded(child: _btn('✓ Accept', const Color(0xFF16A34A), Colors.white, b ? null : () => _accept(e))),
        ]),
      ]),
    );
  }

  Widget _btn(String t, Color bg, Color fg, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          alignment: Alignment.center,
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg, decoration: TextDecoration.none)),
        ),
      );

  /// patti ke upar thoda aur bahar nikla "Orders ›" — seedha ऐप
  Widget _ordersBtn() => GestureDetector(
        onTap: () => _openApp('om:'),
        child: Container(
          height: 30,
          padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
          decoration: const BoxDecoration(color: _ink, borderRadius: BorderRadius.horizontal(left: Radius.circular(15)), boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 8)]),
          alignment: Alignment.center,
          child: const Text('📦 Orders ›', style: TextStyle(color: Color(0xFFF7D98C), fontSize: 12, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (mode != _M.open) {
      return Material(
        color: Colors.transparent,
        child: Align(
          alignment: Alignment.centerRight,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            _tab(),
          ]),
        ),
      );
    }
    final n = items.length;
    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: GestureDetector(onTap: () => _size(n == 0 ? _M.small : _M.big), child: Container(color: const Color(0x55000000)))),
        Positioned(
          right: 0,
          top: 16,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [_ordersBtn(), const SizedBox(height: 8), _tab()]),
        ),
        Positioned(
          left: 12,
          right: 104,
          top: 16,
          bottom: 12,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(99)),
                child: Text(n > 0 ? '🔔 Naye  $n' : '🔔 Koi naya nahi',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
              ),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: n == 0
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(color: const Color(0xFFFFFAF0), borderRadius: BorderRadius.circular(18)),
                        child: const Text('Sab order dekh liye ✓\nNaya aate hi ghanti bajegi.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink, height: 1.4, decoration: TextDecoration.none)),
                      ),
                    )
                  : ListView(padding: EdgeInsets.zero, children: items.reversed.map(_card).toList()),
            ),
          ]),
        ),
      ]),
    );
  }
}
