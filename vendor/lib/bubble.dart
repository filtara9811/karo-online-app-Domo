import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'quickbill.dart';
import 'staff.dart';
import 'ring.dart';

/// Floating patti (flutter_overlay_window 0.4.5 ke hisaab se):
/// - gravity CENTER|RIGHT → x = daayen kinare se doori (hamesha 0), y = screen ke beech se doori (dp)
/// - plugin ka positionGravity "right" baayen kinare se naapta hai → patti baayein kood jaati thi, isliye "none"
/// - drag plugin karta hai; chhodne ke baad hum x ko wapas 0 kar dete hain aur y yaad rakhte hain
/// - resizeOverlay dp me, showOverlay px me (isliye show me density se guna)
const kAppId = 'com.filipra.karoonline.business';
const kActivity = 'com.filipra.karoonline.karo_business.MainActivity';

const _wSmall = 58, _hSmall = 62; // aaram — chhoti
const _wBig = 64, _hBig = 68; // naya aaya
const _wPeek = 226, _hPeek = 92; // halka tap — sandesh + progress
const _wOpen = 336, _hOpen = 480; // popup = Requests (patti ke bagal me)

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
        if ((p.getString('shopPhone') ?? '').isEmpty && !(p.getBool('staffMode') ?? false)) return;
        if ((p.getInt('ovHideUntil') ?? 0) > DateTime.now().millisecondsSinceEpoch) return;
      }
      if (!await ok()) return;
      if (await FlutterOverlayWindow.isActive()) return;
      // background service me screen (view) nahi hoti — pichhli baar ka dpr lo
      final views = ui.PlatformDispatcher.instance.views;
      final dpr = views.isNotEmpty ? views.first.devicePixelRatio : (p.getDouble('dpr') ?? 2.75);
      if (views.isNotEmpty) await p.setDouble('dpr', dpr);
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
      final ex = DateTime.now().millisecondsSinceEpoch;
      await p.setString(
          'ovReq',
          jsonEncode({
            'l': [
              {'id': '#T1', 'nm': 'Rahul', 'sv': '❄️ AC repair', 'ad': 'Bara Hindu Rao, Delhi', 'km': '0.2', 'tt': 'AC thanda nahi kar raha', 'coin': 1, 'sl': 3, 'ex': ex + 1193000},
              {'id': '#T2', 'nm': 'Priya', 'sv': '🔧 Plumber', 'ad': 'Sadar Bazar, Delhi', 'km': '0.6', 'tt': 'Ghar par visit chahiye', 'coin': 2, 'sl': 2, 'ex': ex + 1090000},
            ],
            'o': [
              {'id': '#T3', 'ko': 0, 'c': 'Ashiq Qureshi', 'it': [['Anarkali Gown', 1], ['Cotton Kurta', 2]], 'n': 2, 'amt': 5397, 'ad': 'Bara Hindu Rao', 'tm': '2 min', 'w': 'Cotton Kurta: sirf 2 bache'},
            ],
            'p': [],
            'low': [
              {'n': 'Cotton Kurta', 's': 2},
              {'n': 'Anarkali Gown', 's': 1},
            ],
            'plan': 'trial',
            'pl': 'TRIAL · 5 DIN',
          }));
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

/// Popup ki ek request: k = L (web lead) · O (web order) · l (server lead) · o (server order) · b (Scan & Go basket)
class _R {
  final String k, id, nm, sub, ad, tt, info, amt, tm, w;
  final int ko, ex;
  final List items;
  _R({required this.k, required this.id, this.nm = '', this.sub = '', this.ad = '', this.tt = '', this.info = '', this.amt = '', this.tm = '', this.w = '', this.ko = 0, this.ex = 0, this.items = const []});
  bool get lead => k == 'L' || k == 'l';
  String get key => '$k:$id';
}

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  List<_R> leads = [], ords = [];
  List<Map<String, dynamic>> prog = [], low = [], slots = [];
  bool spun = false;
  String sale = '₹0', plan = 'free', planL = 'FREE';
  int orders = 0;
  bool mute = false, online = true, vib = true, menu = false;
  int tab = -1; // 0 leads · 1 orders
  _M mode = _M.small;
  Timer? t, peekT, sec;
  int lastN = -1;
  double y = 0;
  double? yBeforeOpen;
  String? rejecting;
  final Set<String> busy = {};
  bool qb = false; // popup me Quick bill
  bool stMon = false; // staff commission: aaj / mahina
  String pane = ''; // 'staff' | 'orders' — popup ke andar
  StaffMe? me; // स्टाफ वाला फ़ोन
  Timer? stT;
  String? leadAsk, note;
  Map<String, dynamic>? sum;
  double? hQb, hReq;
  String pbNm = '';
  bool get _bigPane => qb || pane.isNotEmpty || me != null;
  int get _hNow => (_bigPane ? (hQb ?? 580) : (hReq ?? _hOpen)).round();
  int get _wNow => _bigPane ? 360 : _wOpen;
  double pbTot = 0;
  int pbN = 0;
  double? _kbY;
  double get _screenW {
    try {
      final v = ui.PlatformDispatcher.instance.views.first;
      return v.display.size.width / v.display.devicePixelRatio;
    } catch (_) {
      return 380;
    }
  }
  late final AnimationController glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  int get n => leads.length + ords.length;

  @override
  void initState() {
    super.initState();
    _read();
    t = Timer.periodic(const Duration(seconds: 2), (_) => _read());
    StaffMe.load().then((m) {
      if (mounted) setState(() => me = m);
    });
    // दुकानदार: स्टाफ के बिल हर मिनट उठाओ (ऐप खुलने पर स्टॉक/खाते में जुड़ेंगे)
    // स्टाफ: रुके हुए बिल भेजो
    stT = Timer.periodic(const Duration(seconds: 60), (_) => _staffTick());
    Future.delayed(const Duration(seconds: 8), _staffTick);
  }

  void _paneSet(String v) {
    setState(() {
      pane = v;
      menu = false;
    });
    _size(_M.open);
  }

  Future<void> _staffTick() async {
    try {
      if (me != null) {
        await me!.flush();
        return;
      }
      final p = await SharedPreferences.getInstance();
      if (!(p.getBool('hasStaff') ?? false)) return;
      final r = await Api.rpc('ko_staff_bills_pull', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? ''});
      for (final b in (r as List? ?? [])) {
        await _q('qb|${jsonEncode(b)}');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    t?.cancel();
    stT?.cancel();
    peekT?.cancel();
    sec?.cancel();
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

  static List<Map<String, dynamic>> _maps(dynamic v) {
    try {
      return (v as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _read() async {
    _stick();
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final g = (p.getStringList('ovGone') ?? []).toSet();
      final nat = Bubble._list(p, 'ovItems');
      final natP = Bubble._list(p, 'ovProg', gone: false);
      Map<String, dynamic> w = {};
      try {
        w = Map<String, dynamic>.from(jsonDecode(p.getString('ovReq') ?? '{}') as Map);
      } catch (_) {}
      final L = <_R>[], O = <_R>[];
      for (final e in _maps(w['l'])) {
        L.add(_R(k: 'L', id: '${e['id']}', nm: '${e['nm'] ?? 'Grahak'}', sub: '${e['sv'] ?? ''}', ad: '${e['ad'] ?? ''}${'${e['km'] ?? ''}'.isNotEmpty ? ' · ${e['km']} km' : ''}', tt: '${e['tt'] ?? ''}', info: '${e['coin'] ?? 1} coin · ${e['sl'] ?? 1} slot left', ex: (e['ex'] as num?)?.toInt() ?? 0));
      }
      final webKo = <String>{};
      for (final e in _maps(w['o'])) {
        final ko = (e['ko'] as num?)?.toInt() ?? 0;
        if (ko > 0) webKo.add('$ko');
        O.add(_R(k: 'O', id: '${e['id']}', ko: ko, nm: '${e['c'] ?? 'Grahak'}', sub: '🛍️ Order · ${e['id']}', ad: '${e['ad'] ?? ''}', items: (e['it'] as List?) ?? const [], info: '${e['n'] ?? 0}', amt: '₹${e['amt'] ?? ''}', tm: '${e['tm'] ?? ''}', w: '${e['w'] ?? ''}'));
      }
      for (final e in nat) {
        final k = '${e['k']}';
        if (k == 'l') {
          L.add(_R(k: 'l', id: '${e['id']}', nm: '${e['t'] ?? 'Nayi lead'}'.replaceFirst('Nayi lead: ', ''), sub: '⚡ Lead Bazar', ad: '${e['x'] ?? ''}', tt: '${e['s'] ?? ''}', info: '${e['a'] ?? ''}'));
        } else if (k == 'o' && !webKo.contains('${e['id']}')) {
          O.add(_R(k: 'o', id: '${e['id']}', ko: int.tryParse('${e['id']}') ?? 0, nm: '${e['t'] ?? 'Grahak'}', sub: '🛍️ Online order', ad: '${e['x'] ?? ''}', tt: '${e['s'] ?? ''}', amt: '${e['a'] ?? ''}'));
        } else if (k == 'b') {
          O.add(_R(k: 'b', id: '${e['id']}', nm: '${e['t'] ?? 'Basket'}', sub: '🛒 Scan & Go · counter', ad: '${e['x'] ?? ''}', tt: '${e['s'] ?? ''}', amt: '${e['a'] ?? ''}'));
        }
      }
      try {
        final pb = jsonDecode(p.getString('ovBills') ?? '{}') as Map;
        pbTot = (pb['tot'] as num?)?.toDouble() ?? 0;
        pbN = (pb['n'] as num?)?.toInt() ?? 0;
        pbNm = '${pb['nm'] ?? ''}';
        hQb ??= p.getDouble('ovHqb');
        hReq ??= p.getDouble('ovHreq');
      } catch (_) {}
      final P = _maps(w['p']);
      final pk = P.map((e) => '${e['ko']}').toSet();
      P.addAll(natP.where((e) => !pk.contains('${e['id']}')));
      try {
        final run = Map<String, dynamic>.from(jsonDecode(p.getString('ovRun') ?? '{}') as Map);
        final now = DateTime.now().millisecondsSinceEpoch;
        run.removeWhere((k, v) => (v['st'] as num? ?? 0) >= 4 && now - ((v['ts'] as num?)?.toInt() ?? 0) > 120000);
        await p.setString('ovRun', jsonEncode(run));
        run.forEach((ko, v) {
          final i = P.indexWhere((e) => '${e['ko']}' == ko);
          final st = (v['st'] as num?)?.toInt() ?? 1;
          if (i >= 0) {
            if (((P[i]['st'] as num?)?.toInt() ?? 0) < st) P[i] = {...P[i], 'st': st, 'l': ''};
          } else {
            P.insert(0, {'ko': int.tryParse(ko) ?? 0, 't': v['t'], 'a': v['a'], 'st': st});
          }
        });
      } catch (_) {}
      String s = '₹0';
      int nn = 0;
      try {
        final d = jsonDecode(p.getString('ovToday') ?? '{}') as Map;
        final now = DateTime.now();
        final key = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        if (d['d'] == key) {
          s = '${d['s'] ?? '₹0'}';
          nn = (d['n'] as num?)?.toInt() ?? 0;
        }
      } catch (_) {}
      if (!mounted) return;
      final LL = L.where((r) => !g.contains(r.key)).toList(), OO = O.where((r) => !g.contains(r.key)).toList();
      final total = LL.length + OO.length;
      final grew = lastN >= 0 && total > lastN;
      setState(() {
        leads = LL;
        ords = OO;
        prog = P;
        low = _maps(w['low']);
        try {
          final sj = jsonDecode(p.getString('ovSlots') ?? '{}') as Map;
          final tn = DateTime.now().hour * 60 + DateTime.now().minute;
          int mm(String x) => (int.tryParse(x.split(':').first) ?? 0) * 60 + (int.tryParse(x.split(':').length > 1 ? x.split(':')[1] : '0') ?? 0);
          slots = _maps(sj['slots']).where((s) {
            final a = mm('${s['from'] ?? '0:0'}'), b = mm('${s['to'] ?? '23:59'}');
            return a <= b ? (tn >= a && tn <= b) : (tn >= a || tn <= b);
          }).toList();
          spun = sj['spun'] == true;
        } catch (_) {}
        plan = '${w['plan'] ?? 'free'}';
        planL = '${w['pl'] ?? 'FREE'}';
        sale = s;
        orders = nn;
        mute = p.getBool('ovMute') ?? false;
        vib = p.getBool('ovVib') ?? true;
        online = p.getBool('online') ?? true;
        if (tab < 0 || (tab == 0 && LL.isEmpty && OO.isNotEmpty) || (tab == 1 && OO.isEmpty && LL.isNotEmpty)) tab = OO.isNotEmpty ? 1 : 0;
      });
      if (lastN < 0) {
        lastN = total;
        y = p.getDouble('ovY') ?? 0;
        if (p.getBool('ovBillOn') ?? false) {
          qb = true;
          _size(_M.open);
          return;
        }
        _size(total == 0 ? _M.small : _M.big);
        return;
      }
      lastN = total;
      if (grew && mode != _M.open) {
        _peek(ping: true);
      } else if (mode == _M.big && total == 0) {
        _size(_M.small);
      } else if (mode == _M.small && total > 0) {
        _size(_M.big);
      }
    } catch (_) {}
  }

  Future<void> _size(_M m) async {
    if (!mounted) return;
    final was = mode;
    setState(() {
      mode = m;
      if (m != _M.open) menu = false;
    });
    sec?.cancel();
    if (m == _M.open) sec = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    try {
      if (m == _M.open) {
        yBeforeOpen = y;
        final lim = (_screenH - _hNow) / 2 - 8;
        final oy = y.clamp(-lim, lim).toDouble();
        await FlutterOverlayWindow.resizeOverlay(_wNow, _hNow, false);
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
      if (mode == _M.peek) _size(n == 0 ? _M.small : _M.big);
    });
  }

  void _close() {
    rejecting = null;

    _size(n == 0 ? _M.small : _M.big);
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

  /// ऐप khulne par web me lagu hoga (Reject ka kaaran, Duty, Awaaz)
  Future<void> _q(String s) async {
    final p = await SharedPreferences.getInstance();
    final q = (p.getStringList('ovQ') ?? []).toList()..add(s);
    await p.setStringList('ovQ', q.length > 50 ? q.sublist(q.length - 50) : q);
  }

  /// Order ke steps patti me hi (ऐप khole bina). st: 1 Accept · 2 Packing · 3 Delivery · 4 Mil gaya
  static const _stLab = ['', '✅ Dukaan ne order accept kiya', '📦 Packing ho gaya', '🛵 Delivery ke liye nikla', '✅ Grahak ko mil gaya'];
  static const _stWeb = ['', 'acc', 'pack', 'out', 'done'];
  Future<Map<String, dynamic>> _runs() async {
    final p = await SharedPreferences.getInstance();
    try {
      return Map<String, dynamic>.from(jsonDecode(p.getString('ovRun') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  Future<bool> _step(int ko, int st, {String? nm, String? amt}) async {
    try {
      final p = await SharedPreferences.getInstance();
      final ph = p.getString('shopPhone') ?? '', pin = p.getString('shopPin') ?? '';
      if (ph.isEmpty || pin.isEmpty || ko <= 0) return false;
      await Api.rpc('ko_order_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': ko, 'p_step': st + 1, 'p_label': _stLab[st]});
      final run = await _runs();
      final old = Map<String, dynamic>.from((run['$ko'] as Map?) ?? {});
      run['$ko'] = {'t': nm ?? old['t'] ?? 'Order', 'a': amt ?? old['a'] ?? '', 'st': st, 'ts': DateTime.now().millisecondsSinceEpoch};
      await p.setString('ovRun', jsonEncode(run));
      await _q('os|$ko|${_stWeb[st]}');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _adv(Map<String, dynamic> e) async {
    final ko = (e['ko'] as num?)?.toInt() ?? 0;
    final st = ((e['st'] as num?)?.toInt() ?? 1).clamp(1, 4);
    if (ko <= 0 || st >= 4) return _openApp(ko > 0 ? 'o:$ko' : 'om:');
    setState(() => busy.add('p:$ko'));
    final ok = await _step(ko, st + 1);
    busy.remove('p:$ko');
    if (!ok) return _openApp('o:$ko');
    await _read();
  }

  /// popup ko pakadkar upar-neeche khiskana
  Future<void> _dragBy(double dy) async {
    final lim = (_screenH - _hNow) / 2 - 8;
    y = (y + dy).clamp(-lim, lim).toDouble();
    try {
      await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
    } catch (_) {}
  }

  Future<void> _dragEnd() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('ovY', y);
  }

  /// keyboard khule to popup upar chala jaye, band ho to wapas
  Future<void> _kb(bool on) async {
    final lim = (_screenH - _hNow) / 2 - 8;
    try {
      if (on) {
        _kbY ??= y;
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, -lim));
      } else if (_kbY != null) {
        y = _kbY!;
        _kbY = null;
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
      }
    } catch (_) {}
  }

  /// neeche ki patti khinchkar popup chhota-bada
  Future<void> _resizeBy(double dy) async {
    final h = (_hNow + dy).clamp(380.0, _screenH - 30).toDouble();
    setState(() {
      if (qb) {
        hQb = h;
      } else {
        hReq = h;
      }
    });
    try {
      await FlutterOverlayWindow.resizeOverlay(_wNow, h.round(), false);
    } catch (_) {}
  }

  Future<void> _resizeEnd() async {
    final p = await SharedPreferences.getInstance();
    if (hQb != null) await p.setDouble('ovHqb', hQb!);
    if (hReq != null) await p.setDouble('ovHreq', hReq!);
  }

  Widget _rsz() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => _resizeBy(d.delta.dy),
        onVerticalDragEnd: (_) => _resizeEnd(),
        child: Container(
          height: 14,
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 18, height: 3, decoration: BoxDecoration(color: const Color(0xFFD6CBB4), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 3),
            const Icon(Icons.unfold_more_rounded, size: 12, color: Color(0xFFB5A98F)),
            const SizedBox(width: 3),
            Container(width: 18, height: 3, decoration: BoxDecoration(color: const Color(0xFFD6CBB4), borderRadius: BorderRadius.circular(3))),
          ]),
        ),
      );

  Widget _grab() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
        onVerticalDragEnd: (_) => _dragEnd(),
        child: Container(height: 16, alignment: Alignment.center, child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0xFFD6CBB4), borderRadius: BorderRadius.circular(5)))),
      );

  String _rs(dynamic v) {
    final n = ((v as num?) ?? 0).round();
    return '₹${n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';
  }

  /// shaam ka hisaab: ek nazar me
  Widget _sumCard() {
    final s0 = sum!;
    Widget row(String a, String b, {Color c = _ink, bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [Text(a, style: _ts(big ? 13.5 : 12.5, FontWeight.w700, _mut)), const Spacer(), Text(b, style: _ts(big ? 17 : 13.5, FontWeight.w900, c))]),
        );
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => sum = null),
        child: Container(
          color: const Color(0x66000000),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(14),
          child: GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('📊 आज का हिसाब', style: _ts(15, FontWeight.w800, _ink))),
                  GestureDetector(onTap: () => setState(() => sum = null), child: const Icon(Icons.close_rounded, size: 20, color: _mut)),
                ]),
                const SizedBox(height: 6),
                row('कुल बिक्री · ${s0['n'] ?? 0} bill', _rs(s0['s']), big: true),
                const Divider(height: 10),
                row('💵 कैश', _rs(s0['cash'])),
                row('📲 ऑनलाइन / UPI', _rs(s0['upi'])),
                row('📒 उधार', _rs(s0['ud']), c: const Color(0xFFDC2626)),
                const Divider(height: 10),
                row('मुनाफ़ा', _rs(s0['pr']), c: const Color(0xFF15803D), big: true),
                ..._staffRows(s0),
                if ((s0['pend'] as int? ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('+ ${s0['pend']} patti ke bill ऐप khulte hi judenge', style: _ts(10.5, FontWeight.w700, const Color(0xFFB45309))),
                  ),
                const SizedBox(height: 4),
                Text('हिसाब तब तक का है जब ऐप आख़िरी बार खुला था', style: _ts(9.5, FontWeight.w600, _mut)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// staff ki bikri + commission (% par tap karke badlein)
  List<Widget> _staffRows(Map<String, dynamic> s0) {
    final sts = ((stMon ? s0['stm'] : s0['sts']) as Map<String, double>?) ?? {};
    if (((s0['stm'] as Map?) ?? {}).isEmpty && sts.isEmpty) return [];
    final cm = (s0['cm'] as Map<String, dynamic>?) ?? {};
    final l = sts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    double totC = 0;
    final rows = <Widget>[];
    for (final e in l) {
      final pc = ((cm[e.key] as num?) ?? 0).toDouble();
      final c = e.value * pc / 100;
      totC += c;
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFF7C5CFF), shape: BoxShape.circle),
              child: Text(e.key.isEmpty ? '?' : e.key[0].toUpperCase(), style: _ts(11, FontWeight.w800, Colors.white))),
          const SizedBox(width: 7),
          Expanded(child: Text('${e.key} · ${_rs(e.value)}', style: _ts(12, FontWeight.w700, _ink))),
          GestureDetector(
            onTap: () async {
              const steps = [0, 1, 2, 3, 5, 10];
              final i = steps.indexOf(pc.round());
              final nx = steps[(i + 1) % steps.length];
              cm[e.key] = nx;
              final p = await SharedPreferences.getInstance();
              await p.setString('ovComm', jsonEncode(cm));
              setState(() => sum = {...s0, 'cm': cm});
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(8)),
              child: Text('${pc.round()}% ▾', style: _ts(11, FontWeight.w800, _ink)),
            ),
          ),
          SizedBox(width: 62, child: Text(_rs(c), textAlign: TextAlign.right, style: _ts(12.5, FontWeight.w900, const Color(0xFF7C5CFF)))),
        ]),
      ));
    }
    return [
      const Divider(height: 14),
      Row(children: [
        Expanded(child: Text('👥 स्टाफ · कमीशन', style: _ts(12.5, FontWeight.w800, _ink))),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final m in [false, true])
              GestureDetector(
                onTap: () => setState(() => stMon = m),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: stMon == m ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(6)),
                  child: Text(m ? 'महीना' : 'आज', style: _ts(10.5, FontWeight.w800, stMon == m ? Colors.white : _mut)),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 8),
        Text(_rs(totC), style: _ts(13, FontWeight.w900, const Color(0xFF7C5CFF))),
      ]),
      Text('% पर दबाकर कमीशन बदलें', style: _ts(9.5, FontWeight.w600, _mut)),
      ...rows,
    ];
  }

  Future<void> _qbSet(bool on) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('ovBillOn', on);
    setState(() {
      qb = on;
      menu = false;
    });
    await _size(_M.open);
  }

  void _note(String m) {
    setState(() => note = m);
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && note == m) setState(() => note = null);
    });
  }

  Future<void> _accept(_R r) async {
    if (r.k == 'l') {
      if (leadAsk != r.key) {
        setState(() => leadAsk = r.key);
        return;
      }
      setState(() {
        busy.add(r.key);
        leadAsk = null;
      });
      try {
        final p = await SharedPreferences.getInstance();
        final ph = p.getString('shopPhone') ?? '', pin = p.getString('shopPin') ?? '';
        final d = await Api.rpc('ko_lead_accept_shop', {'p_phone': ph, 'p_pin': pin, 'p_lead': int.tryParse(r.id) ?? 0});
        busy.remove(r.key);
        if (d is Map && d['ok'] == true) {
          await _gone(r.key);
          _note('✅ Lead mil gayi · ${d['held'] ?? ''} coin roke · grahak ka number ऐप me');
          await _read();
          return;
        }
        _note('❌ ${d is Map ? (d['msg'] ?? 'Lead nahi mili') : 'Lead nahi mili'}');
        setState(() {});
        return;
      } catch (_) {
        busy.remove(r.key);
      }
    }
    if ((r.k == 'O' || r.k == 'o') && r.ko > 0) {
      setState(() => busy.add(r.key));
      final ok = await _step(r.ko, 1, nm: r.nm, amt: r.amt);
      busy.remove(r.key);
      if (ok) {
        await _gone(r.key);
        tab = 1;
        await _read();
        return;
      }
    }
    await _gone(r.key);
    final tgt = switch (r.k) {
      'L' => 'ia:L|${r.id}',
      'O' => r.ko > 0 ? 'oa:${r.ko}' : 'ia:O|${r.id}',
      'o' => 'oa:${r.id}',
      'b' => 'ba:${r.id}',
      _ => 'la:${r.id}',
    };
    await _openApp(tgt);
  }

  Future<void> _reject(_R r, String why) async {
    setState(() {
      busy.add(r.key);
      rejecting = null;
    });
    try {
      final p = await SharedPreferences.getInstance();
      final ph = p.getString('shopPhone') ?? '';
      final pin = p.getString('shopPin') ?? '';
      final oid = r.k == 'o' || r.k == 'O' ? r.ko : (r.k == 'b' ? int.tryParse(r.id) ?? 0 : 0);
      if (ph.isNotEmpty && pin.isNotEmpty && oid > 0) {
        if (r.k == 'b') {
          await Api.rpc('ko_sg_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': oid, 'p_status': 'cancel'});
        } else {
          await Api.rpc('ko_order_set', {'p_phone': ph, 'p_pin': pin, 'p_code': null, 'p_id': oid, 'p_step': -1, 'p_label': '❌ Dukaan ne mana kiya: $why'});
        }
      }
      if (r.k == 'L') await _q('r|L|${r.id}|$why');
      if (r.k == 'O') await _q('r|O|${r.id}|$why');
    } catch (_) {}
    await _gone(r.key);
    busy.remove(r.key);
    await _read();
    if (mounted && n == 0 && mode == _M.open) Future.delayed(const Duration(milliseconds: 700), _close);
  }

  Future<void> _setMute(bool m) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('ovMute', m);
    await _q('snd|${m ? 0 : 1}');
    setState(() => mute = m);
  }

  Future<void> _setVib(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('ovVib', v);
    setState(() => vib = v);
  }

  Future<void> _setOnline(bool on) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('online', on);
    await _q('duty|${on ? 1 : 0}');
    setState(() => online = on);
  }

  Future<void> _hideHour() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('ovHideUntil', DateTime.now().millisecondsSinceEpoch + 3600000);
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  // ---------------- UI ----------------
  static const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _org = Color(0xFFC2571A);
  static const _st = ['Naya', 'Accept', 'Packing', 'Delivery', 'Mil gaya'];
  static const _av = [Color(0xFF3B2E22), Color(0xFF33404D), Color(0xFF5B3B2A), Color(0xFF2F4A3A), Color(0xFF4A3A5B), Color(0xFF5A4A1E)];
  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none);

  (Color, Color) get _planC => switch (plan) {
        'pro' => (const Color(0xFFF5C542), const Color(0xFF4A3300)),
        'trial' => (const Color(0xFF7DD3FC), const Color(0xFF0C3B57)),
        _ => (const Color(0xFF86EFAC), const Color(0xFF10301D)),
      };

  Widget _tile(double s) {
    final now = DateTime.now();
    final pc = online ? _planC : (const Color(0xFFCBBFA8), const Color(0xFF3D3426));
    return Container(
      width: 42 * s,
      height: 46 * s,
      decoration: BoxDecoration(color: pbN > 0 ? const Color(0xFFC2410C) : (online ? const Color(0xFF1F3A2A) : const Color(0xFF4A453C)), borderRadius: BorderRadius.circular(10 * s), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(0, 2))]),
      child: Column(children: [
        Expanded(
          child: Center(
            child: pbN > 0
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('🧾 बिल', style: _ts(7 * s, FontWeight.w900, const Color(0xFFFFD58A)).copyWith(height: 1.0)),
                    Text(pbTot >= 1000 ? '₹${(pbTot / 1000).toStringAsFixed(1)}k' : '₹${pbTot.round()}', style: _ts(9 * s, FontWeight.w900, Colors.white).copyWith(height: 1.15)),
                    Text(pbN > 1 ? '$pbN बिल' : (pbNm.isNotEmpty ? pbNm : 'चालू'), maxLines: 1, overflow: TextOverflow.clip, style: _ts(6.5 * s, FontWeight.w700, const Color(0xFFFFE7C2)).copyWith(height: 1.1)),
                  ])
                : Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${now.day}', style: _ts(11.5 * s, FontWeight.w800, Colors.white).copyWith(height: 1.0)),
              Text(sale, style: _ts(8 * s, FontWeight.w800, const Color(0xFF4ADE80)).copyWith(height: 1.1)),
              Text('$orders ऑर्डर', style: _ts(6.5 * s, FontWeight.w600, const Color(0xFFCFE3D5)).copyWith(height: 1.1)),
            ]),
          ),
        ),
        Container(
          height: 7 * s,
          width: double.infinity,
          decoration: BoxDecoration(color: pc.$1, borderRadius: BorderRadius.vertical(bottom: Radius.circular(10 * s))),
          alignment: Alignment.center,
          child: Text(online ? planL : 'OFFLINE', maxLines: 1, overflow: TextOverflow.clip, style: _ts(5.5 * s, FontWeight.w900, pc.$2).copyWith(letterSpacing: .4, height: 1)),
        ),
      ]),
    );
  }

  Widget _badge(int c) => Container(
        constraints: const BoxConstraints(minWidth: 15),
        height: 15,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white, width: 1.3)),
        alignment: Alignment.center,
        child: Text('$c', style: _ts(8, FontWeight.w800, Colors.white).copyWith(height: 1)),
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
    final s = n > 0 ? 1.08 : 1.0;
    return GestureDetector(
      onTap: _tap,
      onVerticalDragUpdate: mode == _M.open ? (d) => _dragBy(d.delta.dy) : null,
      onVerticalDragEnd: mode == _M.open ? (_) => _dragEnd() : null,
      child: AnimatedBuilder(
        animation: glow,
        builder: (_, child) => AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: EdgeInsets.fromLTRB(5 * s, 4 * s, 5, 4 * s),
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
            if (n > 0) Positioned(top: -6, left: -6, child: _badge(n)),
          ]),
          if (mode == _M.peek) _peekMsg(),
        ]),
      ),
    );
  }

  Widget _peekMsg() {
    final e = ords.isNotEmpty ? ords.first : (leads.isNotEmpty ? leads.first : null);
    final pr = prog.isNotEmpty ? prog.first : null;
    final cnt = [if (ords.isNotEmpty) '${ords.length} order', if (leads.isNotEmpty) '${leads.length} lead', if (prog.isNotEmpty) '${prog.length} chal rahe'].join(' · ');
    final sl = slots.isNotEmpty ? slots[(DateTime.now().minute ~/ 1) % slots.length] : null;
    if (e == null && pr == null && sl != null && online) {
      return Container(
        width: 150,
        padding: const EdgeInsets.only(left: 9),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${'${sl['em'] ?? '✨'}'.split(' ').first} ${sl['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, Colors.white)),
          Text('${sl['body'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, const Color(0xFFEDE6D6))),
          const SizedBox(height: 5),
          Text('आज: $sale · $orders ऑर्डर', maxLines: 1, style: _ts(9.5, FontWeight.w700, const Color(0xFF4ADE80))),
          const SizedBox(height: 4),
          _peekBtns(false),
        ]),
      );
    }
    return Container(
      width: 150,
      padding: const EdgeInsets.only(left: 9),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e != null ? '${e.lead ? '⚡' : '🛍️'} ${e.nm}' : (pr != null ? '📦 ${pr['t']}' : (online ? 'Koi naya order nahi' : '⏸ Aap offline hain')), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, Colors.white)),
        Text(e != null ? '${e.amt.isNotEmpty ? '${e.amt} · ' : ''}$cnt' : (pr != null ? '${pr['a'] ?? ''} · ${pr['l'] ?? ''}' : 'Aaj: $sale · $orders order'),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, const Color(0xFFEDE6D6))),
        const SizedBox(height: 5),
        _bar(e != null ? 0 : ((pr?['st'] as num?)?.toInt() ?? -1)),
        const SizedBox(height: 4),
        _peekBtns(e != null),
      ]),
    );
  }

  /// peek patti par seedhe raaste: Bill (POS) aur Requests
  Widget _peekBtns(bool hot) {
    Widget b(String t, Color bg, Color fg, VoidCallback f) => Expanded(
          child: GestureDetector(
            onTap: () {
              peekT?.cancel();
              glow.stop();
              glow.value = 0;
              f();
            },
            child: Container(height: 22, alignment: Alignment.center, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)), child: Text(t, maxLines: 1, style: _ts(9.5, FontWeight.w800, fg))),
          ),
        );
    return SizedBox(
      width: 141,
      child: Row(children: [
        b(pbN > 0 ? '🧾 Bill ${pbN > 1 ? '($pbN)' : '›'}' : '🧾 Bill', const Color(0xFF16A34A), Colors.white, () => _qbSet(true)),
        const SizedBox(width: 4),
        b(hot ? '✓ Accept ›' : '📋 Orders', hot ? const Color(0xFFEE6A0D) : const Color(0xFFF7D98C), hot ? Colors.white : _ink, () {
          setState(() {
            qb = false;
            tab = hot ? (ords.isNotEmpty ? 1 : 0) : 1;
          });
          SharedPreferences.getInstance().then((p) => p.setBool('ovBillOn', false));
          _size(_M.open);
        }),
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

  List<String> _why(_R r) => r.lead ? ['Abhi busy', 'Door hai', 'Ye kaam nahi'] : (r.k == 'b' ? ['Saaman khatam', 'Counter band', 'Baad me'] : ['Stock nahi', 'Dukaan band', 'Delivery nahi', 'Daam badla']);

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: _ts(10.5, FontWeight.w800, fg)),
      );

  String _left(int ex) {
    final s = ((ex - DateTime.now().millisecondsSinceEpoch) / 1000).floor();
    if (s <= 0) return '0:00';
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _card(_R r) {
    final b = busy.contains(r.key);
    final rj = rejecting == r.key;
    final c = _av[(r.nm.isEmpty ? 0 : r.nm.codeUnitAt(0) + r.nm.length) % _av.length];
    final its = r.items.whereType<List>().toList();
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFEFE5D2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(radius: 15, backgroundColor: c, child: Text(r.nm.isEmpty ? '?' : r.nm.characters.first.toUpperCase(), style: _ts(13, FontWeight.w800, Colors.white))),
          const SizedBox(width: 7),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [TextSpan(text: r.nm, style: _ts(12.5, FontWeight.w800, _ink)), if (r.k == 'L' || r.k == 'O') TextSpan(text: ' ✔', style: _ts(10, FontWeight.w800, const Color(0xFF2563EB)))]), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (r.sub.isNotEmpty) Text(r.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w800, const Color(0xFFB45309))),
              if (r.ad.isNotEmpty) Text('📍 ${r.ad}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
            ]),
          ),
          if (r.ex > 0) Text(_left(r.ex), style: _ts(10.5, FontWeight.w800, const Color(0xFFC2410C))) else if (!r.lead) Text(r.tm.isNotEmpty ? r.tm : 'New', style: _ts(10.5, FontWeight.w800, const Color(0xFF15803D))),
        ]),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          decoration: BoxDecoration(color: const Color(0xFFFAF4E6), borderRadius: BorderRadius.circular(10)),
          child: r.lead || its.isEmpty
              ? Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.tt.isEmpty ? '—' : r.tt, maxLines: 2, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w800, _ink)),
                      if (r.lead && r.info.isNotEmpty) Text(r.info, style: _ts(10, FontWeight.w600, _mut)),
                    ]),
                  ),
                  if (!r.lead && r.amt.isNotEmpty) Text(r.amt, style: _ts(13, FontWeight.w800, _ink)),
                ])
              : Column(children: [
                  for (final m in its.take(3))
                    Row(children: [
                      Expanded(child: Text('${m.isNotEmpty ? m[0] : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, const Color(0xFF3D3426)))),
                      Text('× ${m.length > 1 ? m[1] : 1}', style: _ts(10.5, FontWeight.w600, const Color(0xFF3D3426))),
                    ]),
                  if ((int.tryParse(r.info) ?? 0) > 3) Align(alignment: Alignment.centerLeft, child: Text('+${(int.tryParse(r.info) ?? 0) - 3} और', style: _ts(10, FontWeight.w600, _mut))),
                  Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 3), color: const Color(0xFFE3D6BD)),
                  Row(children: [
                    Expanded(child: Text('कुल · COD', style: _ts(10.5, FontWeight.w800, _ink))),
                    Text(r.amt, style: _ts(12, FontWeight.w800, _ink)),
                  ]),
                ]),
        ),
        if (r.w.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('⚠️ ${r.w}', style: _ts(10, FontWeight.w800, const Color(0xFFB91C1C)))),
        if (!r.lead) Padding(padding: const EdgeInsets.only(top: 6), child: _bar(0, w: double.infinity, dark: false)),
        const SizedBox(height: 7),
        if (rj) ...[
          Text('मना क्यों कर रहे हैं?', style: _ts(11.5, FontWeight.w800, _ink)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final w in _why(r)) GestureDetector(onTap: () => _reject(r, w), child: _chip(w, const Color(0xFFFEE2E2), const Color(0xFFB91C1C))),
            GestureDetector(onTap: () => setState(() => rejecting = null), child: _chip('← Wapas', const Color(0xFFF2EEE5), const Color(0xFF3D3426))),
          ]),
        ] else
          Row(children: [
            Expanded(flex: 10, child: _btn(b ? '…' : 'Reject', Colors.white, const Color(0xFF9A3412), b ? null : () => setState(() => rejecting = r.key), border: true)),
            const SizedBox(width: 6),
            Expanded(flex: 16, child: _btn(leadAsk == r.key ? 'Pakka? ${r.info.isNotEmpty ? r.info : 'coin'} katenge ✓' : 'Accept', leadAsk == r.key ? const Color(0xFF16A34A) : _org, Colors.white, b ? null : () => _accept(r))),
          ]),
      ]),
    );
  }

  static const _nxt = ['', '📦 Packing ho gaya', '🛵 Delivery ke liye nikla', '✅ Grahak ko mil gaya', ''];
  Widget _progRow(Map<String, dynamic> e) {
    final st = ((e['st'] as num?)?.toInt() ?? 1).clamp(0, 4);
    final ko = (e['ko'] as num?)?.toInt() ?? 0;
    final b = busy.contains('p:$ko');
    return GestureDetector(
      onTap: () => _openApp(ko > 0 ? 'o:$ko' : (e['ko'] == null ? 'o:${e['id']}' : 'om:')),
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFEFE5D2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('📦 ${e['t'] ?? ''}  ${e['a'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink))),
            Text('${'${e['l'] ?? ''}'.isNotEmpty ? e['l'] : _st[st]} ›', maxLines: 1, style: _ts(10.5, FontWeight.w800, const Color(0xFFB45309))),
          ]),
          const SizedBox(height: 5),
          _bar(st, w: double.infinity, dark: false),
          if (ko > 0) ...[
            const SizedBox(height: 7),
            Row(children: [
              Expanded(
                child: st >= 4
                    ? Container(height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(9)), child: Text('✅ पूरा हो गया', style: _ts(11.5, FontWeight.w800, const Color(0xFF15803D))))
                    : GestureDetector(
                        onTap: b ? null : () => _adv(e),
                        child: Container(height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(9)), child: Text(b ? '…' : _nxt[st.clamp(1, 3)], style: _ts(11.5, FontWeight.w800, Colors.white))),
                      ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openApp('o:$ko'),
                child: Container(height: 30, padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(9)), child: Text('ऐप ›', style: _ts(11, FontWeight.w800, _ink))),
              ),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _btn(String t, Color bg, Color fg, VoidCallback? f, {bool border = false}) => GestureDetector(
        onTap: f,
        child: Container(
          height: 32,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: border ? Border.all(color: const Color(0xFFE3D6BD), width: 1.5) : null),
          alignment: Alignment.center,
          child: Text(t, style: _ts(12.5, FontWeight.w800, fg)),
        ),
      );

  Widget _round(Widget c, VoidCallback f, {bool dark = false}) => GestureDetector(
        onTap: f,
        child: Container(width: 32, height: 32, decoration: BoxDecoration(color: dark ? _ink : const Color(0xFFEFE7D6), shape: BoxShape.circle), alignment: Alignment.center, child: c),
      );

  Widget _segBtn(int i, String t, int c, Color cc) {
    final on = tab == i;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          tab = i;
          rejecting = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 34,
          decoration: BoxDecoration(color: on ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(t, style: _ts(12.5, FontWeight.w800, on ? const Color(0xFFF7E9C8) : _mut)),
            const SizedBox(width: 5),
            Container(
              constraints: const BoxConstraints(minWidth: 18),
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: cc, borderRadius: BorderRadius.circular(9)),
              alignment: Alignment.center,
              child: Text('$c', style: _ts(10, FontWeight.w800, Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _menuRow(String t, {bool? val, ValueChanged<bool>? on, VoidCallback? tap}) => GestureDetector(
        onTap: tap ?? (val != null && on != null ? () => on(!val) : null),
        child: Container(
          color: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Row(children: [
            Expanded(child: Text(t, style: _ts(12, FontWeight.w700, _ink))),
            if (val != null)
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 34,
                height: 19,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: val ? const Color(0xFF16A34A) : const Color(0xFFCBBFA8), borderRadius: BorderRadius.circular(10)),
                alignment: val ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(width: 15, height: 15, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
          ]),
        ),
      );

  Widget _menu() => Container(
        width: 205,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 20, offset: Offset(0, 6))]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _menuRow('🔊 आवाज़', val: !mute, on: (v) => _setMute(!v)),
          if (mute) _menuRow('📳 वाइब्रेट करें', val: vib, on: _setVib),
          _menuRow(online ? '🟢 ऑनलाइन (ऑर्डर लें)' : '⏸ ऑफ़लाइन', val: online, on: _setOnline),
          _menuRow('🙈 पट्टी 1 घंटा छुपाएँ', tap: _hideHour),
          _menuRow('🧾 बिल बनाएँ (यहीं)', tap: () => _qbSet(true)),
          if (me == null) _menuRow('📊 आज का हिसाब', tap: () async {
            final p = await SharedPreferences.getInstance();
            await p.reload();
            Map<String, dynamic> td = {};
            try {
              td = Map<String, dynamic>.from((jsonDecode(p.getString('ovCx') ?? '{}') as Map)['td'] as Map? ?? {});
            } catch (_) {}
            int pend = 0;
            final sts = <String, double>{};
            try {
              (td['sts'] as Map? ?? {}).forEach((k, v) => sts['$k'] = (v as num).toDouble());
            } catch (_) {}
            try {
              final qq = (p.getStringList('ovQ') ?? []).where((x) => x.startsWith('qb|')).toList();
              pend = qq.length;
              for (final x in qq) {
                final j = jsonDecode(x.substring(3)) as Map;
                if (((j['dd'] as num?) ?? 0) > 0) continue;
                final n = '${j['st'] ?? ''}';
                if (n.isEmpty) continue;
                sts[n] = (sts[n] ?? 0) + ((j['g'] as num?) ?? 0).toDouble();
              }
            } catch (_) {}
            final stm = <String, double>{};
            try {
              final n = DateTime.now();
              final mon = '${n.year}-${n.month.toString().padLeft(2, '0')}-';
              final day = '$mon${n.day.toString().padLeft(2, '0')}';
              final h = Map<String, dynamic>.from(jsonDecode(p.getString('ovStaffHist') ?? '{}') as Map);
              h.forEach((k, v) {
                if (!k.startsWith(mon) || k == day) return;
                (v as Map).forEach((a, b) => stm['$a'] = (stm['$a'] ?? 0) + (b as num).toDouble());
              });
              sts.forEach((a, b) => stm[a] = (stm[a] ?? 0) + b);
            } catch (_) {}
            Map<String, dynamic> cm = {};
            try {
              cm = Map<String, dynamic>.from(jsonDecode(p.getString('ovComm') ?? '{}') as Map);
            } catch (_) {}
            setState(() {
              menu = false;
              sum = {...td, 'pend': pend, 'sts': sts, 'stm': stm, 'cm': cm};
            });
          }),
          _menuRow('📦 My Orders (पूरा)', tap: () => _paneSet('orders')),
          if (me == null) _menuRow('👥 स्टाफ और रोल', tap: () => _paneSet('staff')),
          if (me == null) _menuRow('📷 स्कैन से स्टॉक इन / आउट', tap: () => _openApp('nscan:in')),
          if (me == null) _menuRow('🏷️ बारकोड स्टिकर छापें', tap: () => _openApp('nstk:')),
          _menuRow('📱 ऐप खोलें', tap: () => _openApp(tab == 0 ? 'l:' : 'om:')),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (mode != _M.open) {
      return Material(color: Colors.transparent, child: Align(alignment: Alignment.centerRight, child: _tab()));
    }
    final list = tab == 0 ? leads : ords;
    final lowTxt = low.take(2).map((e) => '${e['n']} (${e['s']})').join(', ') + (low.length > 2 ? ' +${low.length - 2}' : '');
    return Material(
      color: Colors.transparent,
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Container(
            height: _hNow.toDouble(),
            decoration: BoxDecoration(color: const Color(0xFFFDFAF3), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 20)]),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              _grab(),
              Expanded(
                child: pane == 'staff'
                ? StaffAdmin(onClose: () => _paneSet(''), onKb: _kb)
                : pane == 'orders'
                ? OrdersPane(onClose: () => _paneSet(''), staff: me, queue: me == null ? _q : null)
                : qb
                ? QuickBill(
                    onClose: () => _qbSet(false),
                    onApp: _openApp,
                    queue: me == null
                        ? _q
                        : (s) async {
                            if (s.startsWith('qb|')) {
                              await StaffMe.queue(s.substring(3));
                              unawaited(me!.flush());
                            }
                          },
                    onKb: _kb,
                    onMin: () async => _close(),
                    perms: me?.perms,
                    staffName: me?.name ?? '',
                    onOrders: () {
                      _paneSet('orders');
                    })
                : me != null
                ? StaffHome(me: me!, onClose: _close, onBill: () => _qbSet(true), onOrders: () => _paneSet('orders'))
                : Stack(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Requests', style: _ts(17, FontWeight.w800, _ink)),
                        Row(children: [
                          Container(width: 7, height: 7, decoration: BoxDecoration(color: online ? const Color(0xFF22C55E) : const Color(0xFFA8A29E), shape: BoxShape.circle)),
                          const SizedBox(width: 4),
                          Text('${online ? 'ऑनलाइन' : 'ऑफ़लाइन'} · ${mute ? (vib ? 'सिर्फ़ वाइब्रेट' : 'आवाज़ बंद') : 'आवाज़ चालू'}', style: _ts(10, FontWeight.w700, _mut)),
                        ]),
                      ]),
                    ),
                    _round(Icon(Icons.more_vert_rounded, size: 19, color: menu ? Colors.white : _ink), () => setState(() => menu = !menu), dark: menu),
                    const SizedBox(width: 6),
                    _round(const Icon(Icons.close_rounded, size: 19, color: _ink), _close),
                  ]),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(13)),
                    child: Row(children: [
                      _segBtn(0, 'Leads', leads.length, const Color(0xFFEF4444)),
                      _segBtn(1, 'Orders', ords.length, const Color(0xFF16A34A)),
                    ]),
                  ),
                  if (low.isNotEmpty)
                    GestureDetector(
                      onTap: () => _openApp('st:'),
                      child: Container(
                        margin: const EdgeInsets.only(top: 7),
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                        decoration: BoxDecoration(color: const Color(0xFFFFF1F0), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFECACA))),
                        child: Row(children: [
                          Expanded(child: Text('⚠️ स्टॉक कम: $lowTxt', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w700, const Color(0xFF991B1B)))),
                          Text(' ›', style: _ts(12, FontWeight.w800, const Color(0xFF991B1B))),
                        ]),
                      ),
                    ),
                  Expanded(
                    child: ListView(padding: const EdgeInsets.only(bottom: 4), children: [
                      if (list.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 26, 10, 10),
                          child: Column(children: [
                            Container(width: 44, height: 44, decoration: const BoxDecoration(color: Color(0xFFDCFCE7), shape: BoxShape.circle), alignment: Alignment.center, child: const Icon(Icons.check_rounded, color: Color(0xFF16A34A))),
                            const SizedBox(height: 8),
                            Text('सब साफ़ है', style: _ts(13, FontWeight.w800, _ink)),
                            Text('कोई नई ${tab == 0 ? 'लीड' : 'ऑर्डर'} नहीं। आते ही घंटी बजेगी।', textAlign: TextAlign.center, style: _ts(11, FontWeight.w600, _mut)),
                          ]),
                        ),
                      if (list.isEmpty) ...[
                        Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 0), child: Text('💰 कमाई और इनाम', style: _ts(10.5, FontWeight.w800, const Color(0xFF7C3AED)))),
                        GestureDetector(
                          onTap: () => _openApp('sp:'),
                          child: Container(
                            margin: const EdgeInsets.only(top: 6),
                            height: 36,
                            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFEE6A0D), Color(0xFFF59E0B)]), borderRadius: BorderRadius.circular(11)),
                            alignment: Alignment.center,
                            child: Text(spun ? '🎡 Aaj ka spin ✓' : '🎡 Roz ka spin — lead coin', style: _ts(12, FontWeight.w800, Colors.white)),
                          ),
                        ),
                        ...slots.where((s) => s['kind'] != 'spin').take(3).map((s) => GestureDetector(
                              onTap: () => _openApp('sl:${s['id']}'),
                              child: Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFEFE5D2))),
                                child: Row(children: [
                                  Text('${s['em'] ?? '✨'}'.split(' ').first, style: const TextStyle(fontSize: 16, decoration: TextDecoration.none)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text('${s['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w800, _ink)),
                                    Text('${s['body'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
                                  ])),
                                  Text('${s['cta'] ?? 'Kholein'} ›', style: _ts(10, FontWeight.w800, const Color(0xFFC2410C))),
                                ]),
                              ),
                            )),
                        GestureDetector(
                          onTap: () => _openApp('km:'),
                          child: Padding(padding: const EdgeInsets.only(top: 8), child: Text('🎁 दुकान बुलाओ, 50 लीड कॉइन पाओ ›', textAlign: TextAlign.center, style: _ts(11, FontWeight.w800, const Color(0xFF7C3AED)))),
                        ),
                      ],
                      ...list.map(_card),
                      if (tab == 1 && prog.isNotEmpty) ...[
                        Padding(padding: const EdgeInsets.fromLTRB(2, 10, 2, 0), child: Text('चल रहे ऑर्डर · ${prog.length}', style: _ts(10.5, FontWeight.w800, const Color(0xFFB45309)))),
                        ...prog.take(6).map(_progRow),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () => _openApp(tab == 0 ? 'l:' : 'om:'),
                    child: const SizedBox.shrink(),
                  ),
                  Row(children: [
                    Expanded(
                      flex: 5,
                      child: GestureDetector(
                        onTap: () => _qbSet(true),
                        child: Container(height: 38, decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('🧾 बिल बनाएँ', style: _ts(12.5, FontWeight.w800, Colors.white))),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 4,
                      child: GestureDetector(
                        onTap: () => _openApp(tab == 0 ? 'l:' : 'om:'),
                        child: Container(height: 38, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(11)), alignment: Alignment.center, child: Text('ऐप में ›', style: _ts(12.5, FontWeight.w800, const Color(0xFFF7D98C)))),
                      ),
                    ),
                  ]),
                ]),
              ),
              if (note != null)
                Positioned(
                  left: 14,
                  right: 14,
                  top: 54,
                  child: Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)), child: Text(note!, textAlign: TextAlign.center, style: _ts(11.5, FontWeight.w800, Colors.white))),
                ),
              if (sum != null) _sumCard(),
              if (menu) ...[
                Positioned.fill(child: GestureDetector(onTap: () => setState(() => menu = false), child: Container(color: const Color(0x22000000)))),
                Positioned(right: 10, top: 48, child: _menu()),
              ],
            ]),
              ),
              _rsz(),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        _tab(),
      ]),
    );
  }
}
