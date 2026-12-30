import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ko_share/ko_share.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const kBillUrl = 'https://filtara9811.github.io/karo-online-app-Domo/bill.html#d=';

/// Floating patti ke andar POS — poora native (bina internet chalta hai), design ऐप ke bill jaisa.
class QuickBill extends StatefulWidget {
  final VoidCallback onClose;
  final void Function(String target) onApp;
  final Future<void> Function(String q) queue;
  final void Function(bool on)? onKb;
  final VoidCallback? onOrders;
  final Future<void> Function()? onMin;
  /// स्टाफ के फ़ोन पर: अनुमति (null = दुकानदार, सब चालू)
  final Map<String, dynamic>? perms;
  final String staffName;
  const QuickBill({super.key, required this.onClose, required this.onApp, required this.queue, this.onKb, this.onOrders, this.onMin, this.perms, this.staffName = ''});
  @override
  State<QuickBill> createState() => _QBState();
}

class _P {
  final String n, im, un, cat;
  final double p, step, b, wp;
  final int st;
  final List<Map<String, dynamic>> sz;
  final List<Map<String, dynamic>> bulk;
  final List<String> codes;
  final String hsn;
  final double g; // सामान का GST %
  _P(this.n, this.cat, this.p, this.im, this.un, this.step, this.st, this.sz, this.codes, this.b, this.wp, this.bulk, {this.hsn = '', this.g = 0});
}

class _T {
  double sub = 0, disc = 0, gst = 0, ex = 0, cp = 0, q = 0, cg = 0, sg = 0, ig = 0;
  bool incl = false; // GST दाम में शामिल
  bool inter = false;
  Map<double, double> byR = {}; // रेट → GST (सामान के हिसाब से)
  double get grand => (sub - disc + (incl ? 0 : gst) + ex - cp).clamp(0, double.infinity).roundToDouble();
  double get taxable => incl ? sub - disc - gst : sub - disc;
}

/// GST राज्य कोड → नाम
const kStates = {
  '01': 'जम्मू-कश्मीर', '02': 'हिमाचल प्रदेश', '03': 'पंजाब', '04': 'चंडीगढ़', '05': 'उत्तराखंड', '06': 'हरियाणा', '07': 'दिल्ली', '08': 'राजस्थान',
  '09': 'उत्तर प्रदेश', '10': 'बिहार', '11': 'सिक्किम', '12': 'अरुणाचल प्रदेश', '13': 'नागालैंड', '14': 'मणिपुर', '15': 'मिज़ोरम', '16': 'त्रिपुरा',
  '17': 'मेघालय', '18': 'असम', '19': 'पश्चिम बंगाल', '20': 'झारखंड', '21': 'ओडिशा', '22': 'छत्तीसगढ़', '23': 'मध्य प्रदेश', '24': 'गुजरात',
  '26': 'दादरा नगर हवेली, दमन दीव', '27': 'महाराष्ट्र', '29': 'कर्नाटक', '30': 'गोवा', '31': 'लक्षद्वीप', '32': 'केरल', '33': 'तमिलनाडु', '34': 'पुडुचेरी',
  '35': 'अंडमान निकोबार', '36': 'तेलंगाना', '37': 'आंध्र प्रदेश', '38': 'लद्दाख',
};

class _QBState extends State<QuickBill> {
  static const _ink = Color(0xFF1D1A14), _mut = Color(0xFF8A7A5A), _grn = Color(0xFF16A34A), _org = Color(0xFFEE6A0D), _bg = Color(0xFFF7F2E8), _line = Color(0xFFEFE5D2), _gold = Color(0xFFB7791F);
  List<_P> cat = [];
  List<Map<String, dynamic>> bl = [_nb()];
  int cur = 0;
  static String defGm = 'incl'; // आख़िरी बार जो चुना
  static Map<String, dynamic> _nb() => {
        'c': <String, double>{},
        'pay': 'Cash',
        'cn': '',
        'cm': '',
        'dd': 0,
        'st': '',
        'sx': -1.0,
        'ws': false,
        'io': <String, double>{},
        'gr': 0,
        'dt': 'amt',
        'dv': 0.0,
        'del': 0.0,
        'pk': 0.0,
        'cpc': '',
        'cpa': 0.0,
        'cpp': 0.0,
        'gm': defGm, // incl = दाम में शामिल (बिल उतना ही), extra = ऊपर से जुड़े
        'gi': '', // ग्राहक GSTIN
        'ca': '', // ग्राहक पता
        'cs': '', // ग्राहक राज्य कोड
      };
  Map<String, dynamic> get B => bl[cur];
  Map<String, double> get cart => B['c'] as Map<String, double>;
  Map<String, double> get io => B['io'] as Map<String, double>;
  String get pay => '${B['pay']}';
  set pay(String v) => B['pay'] = v;
  String get cn => '${B['cn']}';
  set cn(String v) => B['cn'] = v;
  String get cm => '${B['cm']}';
  set cm(String v) => B['cm'] = v;
  String get st => '${B['st'] ?? ''}';
  set st(String v) => B['st'] = v;
  double get sx => ((B['sx'] as num?) ?? -1).toDouble();
  set sx(double v) => B['sx'] = v;
  int get dd => (B['dd'] as int?) ?? 0;
  set dd(int v) => B['dd'] = v;
  bool get ws => B['ws'] == true;
  double _n(String k) => ((B[k] as num?) ?? 0).toDouble();

  final Map<String, Uint8List> _img = {};
  Map<String, dynamic> si = {};
  Map<String, dynamic> siEd = {}; // बिल पर दुकान की जानकारी (बदली हुई)
  int get _rd {
    final v = siEd['rd'] ?? si['rd'];
    return v == null ? 7 : (int.tryParse('$v') ?? 7);
  }

  int rdEdit = -1;
  String _dHi(DateTime d) {
    const mo = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नवं', 'दिसं'];
    return '${d.day} ${mo[d.month - 1]} ${d.year}';
  }

  /// बिल पर वापसी का QR — दुकान पर स्कैन करते ही पूरा बिल खुलेगा
  Widget _retBox(Map d) {
    final bd = DateTime.fromMillisecondsSinceEpoch(((d['bd'] ?? d['ts']) as num).toInt());
    final last = bd.add(Duration(days: _rd));
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
      child: Row(children: [
        QrImageView(data: 'KOB|T${d['ts']}', size: 64, backgroundColor: Colors.white, padding: EdgeInsets.zero),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('↩️ वापसी / बदलने के लिए', style: _ts(11.5, FontWeight.w800, Colors.black)),
            Text('दुकान पर ये QR दिखाएँ — पूरा बिल खुल जाएगा', style: _ts(9.5, FontWeight.w600, const Color(0xFF555555))),
            const SizedBox(height: 2),
            Text('आख़िरी तारीख़: ${_dHi(last)} ($_rd दिन)', style: _ts(10, FontWeight.w800, const Color(0xFFB45309))),
          ]),
        ),
      ]),
    );
  }

  String _sv(String k) => '${siEd[k] ?? ''}'.isNotEmpty ? '${siEd[k]}' : '${si[k] ?? ''}';
  String q = '', ccat = 'All';
  int billNo = 0;
  _P? pick;
  bool ivMenu = false, upiAsk = false, custInv = false, gOpen = false, stSheet = false, ewSheet = false, shopSheet = false;
  String csEdit = '';
  int pend = 0;
  bool cpPct = false, cpSave = true;
  List<Map<String, dynamic>> coupons = [];
  bool sheet = false, chk = false, custSheet = false, calSheet = false, paySheet = false, staffSheet = false, paid = false;
  String tray = '', editK = '';
  List<Map<String, dynamic>> custs = [];
  List<String> staff = [];
  String upi = '', lastStaff = '';
  final GlobalKey invKey = GlobalKey();
  Map<String, dynamic>? done;
  final tc = TextEditingController(), nc = TextEditingController(), mc = TextEditingController(), wc = TextEditingController();
  final wn = TextEditingController(), uc = TextEditingController(), gc = TextEditingController(), ac = TextEditingController();
  final bc = TextEditingController(), pc = TextEditingController(), xc = TextEditingController(), cc = TextEditingController(), sxc = TextEditingController();
  final List<FocusNode> _fns = [];
  late final FocusNode fs = _fnode(), fn = _fnode(), fm = _fnode(), fw = _fnode(), fb = _fnode(), fp = _fnode(), fx = _fnode(), fc = _fnode(), fsx = _fnode(), fwn = _fnode(), fu = _fnode(), fg = _fnode(), fa = _fnode();
  final barSc = ScrollController();
  Timer? t;
  bool focus = false;
  String? flash;

  bool get isStaff => widget.perms != null;
  bool can(String k) => !isStaff || widget.perms![k] == true;
  static const _no = 'इसकी अनुमति नहीं है — दुकानदार से पूछें';

  FocusNode _fnode() {
    final f = FocusNode();
    f.addListener(() => _focus(_fns.any((x) => x.hasFocus)));
    _fns.add(f);
    return f;
  }

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, decoration: TextDecoration.none, height: 1.2);

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(milliseconds: 1200), (_) => _scans());
  }

  @override
  void dispose() {
    t?.cancel();
    _focus(false);
    for (final c in [tc, nc, mc, wc, bc, pc, xc, cc, sxc, wn, uc, gc, ac]) {
      c.dispose();
    }
    for (final f in _fns) {
      f.dispose();
    }
    barSc.dispose();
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

  void _unfocus() {
    FocusScope.of(context).unfocus();
  }

  // ---------- data ----------
  Map<String, double> _dm(dynamic m) {
    final r = <String, double>{};
    if (m is Map) m.forEach((k, v) => r['$k'] = (v as num).toDouble());
    return r;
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
        List<Map<String, dynamic>> ml(dynamic x) => ((x as List?) ?? []).map((y) => Map<String, dynamic>.from(y as Map)).toList();
        return _P(
            '${m['n']}',
            '${m['cat'] ?? 'Other'}',
            (m['p'] as num?)?.toDouble() ?? 0,
            '${m['im'] ?? ''}',
            '${m['un'] ?? 'pc'}',
            (m['step'] as num?)?.toDouble() ?? 1,
            (m['st'] as num?)?.toInt() ?? 0,
            ml(m['sz']),
            ((m['c'] as List?) ?? []).map((x) => '$x').toList(),
            (m['b'] as num?)?.toDouble() ?? 0,
            (m['wp'] as num?)?.toDouble() ?? 0,
            ml(m['bulk']),
            hsn: '${m['hsn'] ?? ''}',
            g: (m['g'] as num?)?.toDouble() ?? 0);
      }).toList();
    } catch (_) {}
    try {
      final x = jsonDecode(p.getString('ovCx') ?? '{}') as Map;
      custs = ((x['cu'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final u = '${x['upi'] ?? ''}';
      if (u.isNotEmpty) upi = u;
      staff = ((x['st'] as List?) ?? []).map((e) => '$e').toList();
      daySale = {};
      dayN = {};
      ((x['ds'] as Map?) ?? {}).forEach((k, v) {
        if (v is List && v.length >= 2) {
          daySale['$k'] = (v[0] as num).toDouble();
          dayN['$k'] = (v[1] as num).toInt();
        }
      });
    } catch (_) {}
    try {
      siEd = Map<String, dynamic>.from(jsonDecode(p.getString('ovSiEdit') ?? '{}') as Map);
    } catch (_) {}
    defGm = p.getString('ovGm') ?? 'incl';
    for (final b in bl) {
      if ((b['c'] as Map).isEmpty && (((b['gr'] as num?) ?? 0) == 0)) b['gm'] = defGm;
    }
    final u0 = p.getString('ovUpi') ?? '';
    if (u0.contains('@')) upi = u0;
    pend = (p.getStringList('ovQ') ?? []).where((x) => x.startsWith('qb|')).length;
    try {
      coupons = ((jsonDecode(p.getString('ovCoupons') ?? '[]') as List)).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {}
    if (staff.isEmpty) staff = ['Ashu', 'Rahul', 'Sana', 'Imran'];
    lastStaff = p.getString('ovStaff') ?? staff.first;
    if (isStaff) {
      lastStaff = widget.staffName;
      staff = [widget.staffName];
    }
    try {
      final b = jsonDecode(p.getString('ovBills') ?? '{}') as Map;
      final l = (b['b'] as List?) ?? [];
      if (l.isNotEmpty) {
        bl = l.map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          final n = _nb();
          n.addAll(m);
          n['c'] = _dm(m['c']);
          n['io'] = _dm(m['io']);
          n['dd'] = (m['dd'] as num?)?.toInt() ?? 0;
          n['gr'] = (m['gr'] as num?)?.toInt() ?? 0;
          for (final k in ['sx', 'dv', 'del', 'pk', 'cpa', 'cpp']) {
            n[k] = (m[k] as num?)?.toDouble() ?? (k == 'sx' ? -1.0 : 0.0);
          }
          return n;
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
    String nm = '';
    for (var i = 0; i < bl.length; i++) {
      final c = bl[i]['c'] as Map<String, double>;
      if (c.isEmpty) continue;
      n++;
      tot += _calc(bl[i]).grand;
      if (i == cur) nm = cn.isNotEmpty ? cn.split(' ').first : (_phone.length == 10 ? '••${_phone.substring(6)}' : '');
    }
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

  String _base(String k) => k.split(' · ').first;

  /// daam: size → wholesale → bulk slab (ऐप jaisa)
  double _auto(String key, [Map<String, dynamic>? b]) {
    b ??= B;
    final parts = key.split(' · ');
    final p = _byName(parts.first);
    if (p == null) return 0;
    double pr = p.p;
    if (parts.length > 1) {
      for (final s in p.sz) {
        if ('${s['l']}' == parts[1] && (s['p'] as num? ?? 0) > 0) pr = (s['p'] as num).toDouble();
      }
    }
    if (b['ws'] == true && p.wp > 0 && p.wp < pr) pr = p.wp;
    final c = b['c'] as Map<String, double>;
    final qb = c.entries.where((e) => _base(e.key) == p.n).fold<double>(0, (a, e) => a + e.value);
    double best = pr;
    for (final s in p.bulk) {
      final f = (s['f'] as num?)?.toDouble() ?? 0, sp = (s['p'] as num?)?.toDouble() ?? 0;
      if (f > 0 && sp > 0 && qb >= f && sp < best) best = sp;
    }
    return best;
  }

  double _unit(String key, [Map<String, dynamic>? b]) {
    b ??= B;
    final d = (b['io'] as Map<String, double>)[key] ?? 0;
    return (_auto(key, b) - d).clamp(0, double.infinity).toDouble();
  }

  _T _calc(Map<String, dynamic> b) {
    final t = _T();
    final c = b['c'] as Map<String, double>;
    c.forEach((k, v) {
      t.sub += _unit(k, b) * v;
      t.q += v;
    });
    final dv = ((b['dv'] as num?) ?? 0).toDouble();
    t.disc = b['dt'] == 'pct' ? t.sub * dv.clamp(0, 100) / 100 : dv.clamp(0, t.sub).toDouble();
    final gr = ((b['gr'] as num?) ?? 0).toDouble();
    final base = t.sub - t.disc;
    t.incl = b['gm'] == 'incl';
    t.inter = _inter(b);
    if (gr < 0) {
      // हर सामान का अपना GST रेट
      final f = t.sub > 0 ? base / t.sub : 0.0;
      c.forEach((k, v) {
        final r = _rateOf(k);
        if (r <= 0) return;
        final lb = _unit(k, b) * v * f;
        final g = t.incl ? lb - lb / (1 + r / 100) : lb * r / 100;
        t.byR[r] = (t.byR[r] ?? 0) + g;
      });
      t.gst = t.byR.values.fold(0.0, (a, x) => a + x);
    } else {
      t.gst = t.incl ? base - base / (1 + gr / 100) : base * gr / 100;
      if (gr > 0) t.byR[gr] = t.gst;
    }
    if (t.inter) {
      t.ig = t.gst;
    } else {
      t.cg = t.gst / 2;
      t.sg = t.gst / 2;
    }
    t.ex = ((b['del'] as num?) ?? 0).toDouble() + ((b['pk'] as num?) ?? 0).toDouble();
    final cpp = ((b['cpp'] as num?) ?? 0).toDouble();
    t.cp = cpp > 0 ? ((t.sub - t.disc) * cpp.clamp(0, 100) / 100).roundToDouble() : ((b['cpa'] as num?) ?? 0).toDouble();
    return t;
  }

  _T get tot => _calc(B);

  /// GST की लाइनें: हर रेट के लिए CGST+SGST (आधा-आधा) या IGST
  List<List<String>> _gl(Map<double, double> byR, bool inter, bool incl, String sfx) {
    final out = <List<String>>[];
    final ks = byR.keys.toList()..sort();
    for (final r in ks) {
      final g = byR[r]!;
      if (g <= 0) continue;
      final s = incl ? sfx : '', pre = incl ? '' : '+';
      if (inter) {
        out.add(['IGST ${_pc(r)}%$s', '$pre${_r(g)}']);
      } else {
        out.add(['CGST ${_pc(r / 2)}%$s', '$pre${_r(g / 2)}']);
        out.add(['SGST ${_pc(r / 2)}%$s', '$pre${_r(g / 2)}']);
      }
    }
    return out;
  }

  Map<double, double> _byRof(Map d) {
    final m = <double, double>{};
    final b = d['byR'];
    if (b is Map) {
      b.forEach((k, v) => m[double.tryParse('$k') ?? 0] = ((v as num?) ?? 0).toDouble());
    } else {
      final g = ((d['gst'] as num?) ?? 0).toDouble(), r = ((d['gr'] as num?) ?? 0).toDouble();
      if (g > 0 && r > 0) m[r] = g;
    }
    return m;
  }

  double _rateOf(String k) => (_byName(_base(k))?.g ?? 0).toDouble();
  bool get _anyRate => cat.any((p) => p.g > 0);

  String get _shopSt {
    final s0 = '${si['st'] ?? ''}';
    if (s0.length == 2) return s0;
    final g = _sv('gst');
    return g.length >= 2 ? g.substring(0, 2) : '';
  }

  /// दूसरे राज्य का ग्राहक → IGST
  bool _inter(Map<String, dynamic> b) {
    final cs = '${b['cs'] ?? ''}';
    final ss = _shopSt;
    return cs.length == 2 && ss.length == 2 && cs != ss;
  }

  String _pc(num r) => r % 1 == 0 ? '${r.toInt()}' : '$r';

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

  double _inC(_P p) => cart.entries.where((e) => _base(e.key) == p.n).fold<double>(0, (a, e) => a + e.value);

  void _add(String key, double d) {
    final p = _byName(_base(key));
    final step = p?.step ?? 1;
    final nq = (((cart[key] ?? 0) + d * step) * 100).round() / 100;
    if (nq <= 0) {
      cart.remove(key);
      io.remove(key);
    } else {
      if (nq > _stock(key)) {
        _flash('स्टॉक सिर्फ़ ${_stock(key)} है');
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
          _flash('✓ ${_short(p.n)} (${s['l']}) जुड़ा');
          return true;
        }
      }
      if (p.codes.contains(c)) {
        _add(p.n, 1);
        _flash('✓ ${_short(p.n)} जुड़ा');
        return true;
      }
    }
    if (!quiet) _flash('ये बारकोड किसी सामान पर नहीं');
    return false;
  }

  String _short(String n) => n.split(' – ').first;
  String _r(num n) {
    final neg = n < 0;
    final s = n.abs().round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},');
    return '${neg ? '−' : ''}₹$s';
  }

  String _qs(double v) => v % 1 == 0 ? '${v.toInt()}' : '$v';
  String get _phone => cm.replaceAll(RegExp(r'\D'), '');
  String _who(int i) {
    final b = bl[i];
    if ('${b['cn']}'.isNotEmpty) return '${b['cn']}';
    final m = '${b['cm']}';
    if (m.length == 10) return '••${m.substring(6)}';
    return 'ग्राहक ${i + 1}';
  }

  double get _cashPart {
    final g = tot.grand;
    return pay == 'Split' ? (sx < 0 ? (g / 2).roundToDouble() : sx.clamp(0, g).toDouble()) : (pay == 'Cash' ? g : 0);
  }

  double get _upiPart {
    final g = tot.grand;
    return pay == 'UPI' ? g : (pay == 'Split' ? g - _cashPart : 0);
  }

  String _payLab(String p) => p == 'UPI' ? 'ऑनलाइन' : (p == 'Split' ? 'आधा-आधा' : (p == 'Udhaar' ? 'उधार' : (p == 'Cash' ? 'कैश' : p)));

  // ---------- bill banana ----------
  Future<void> _bill() async {
    if (cart.isEmpty) return;
    if (upi.isEmpty) {
      try {
        final p = await SharedPreferences.getInstance();
        await p.reload();
        upi = '${(jsonDecode(p.getString('ovCx') ?? '{}') as Map)['upi'] ?? ''}';
        if (upi.isEmpty) upi = '${(jsonDecode(p.getString('ovCat') ?? '{}') as Map)['si']?['upi'] ?? ''}';
        final u0 = p.getString('ovUpi') ?? '';
        if (u0.contains('@')) upi = u0;
      } catch (_) {}
    }
    if (pay == 'Udhaar' && _phone.length != 10) {
      _openCust();
      _flash('उधार के लिए ग्राहक का मोबाइल लिखें');
      return;
    }
    final tt = tot;
    if (isStaff) {
      final mx = ((widget.perms!['dm'] as num?) ?? 0).toDouble();
      final dis = tt.disc + tt.cp;
      if (dis > 0 && (!can('dc') || (tt.sub > 0 && dis * 100 / tt.sub > mx + .5))) {
        _flash('डिस्काउंट ${mx.round()}% से ज़्यादा नहीं दे सकते');
        return;
      }
      if (io.isNotEmpty && !can('pr')) {
        _flash(_no);
        return;
      }
    }
    final stf = st.isNotEmpty ? st : lastStaff;
    final cashP = _cashPart, upiP = _upiPart;
    billNo = billNo + 1;
    final no = billNo;
    final items = cart.entries.map((e) => {'k': e.key, 'q': e.value, 'u': _unit(e.key), 'a': _auto(e.key)}).toList();
    final ad = {
      'gr': B['gr'],
      'dv': tt.disc,
      'del': _n('del'),
      'pk': _n('pk'),
      'cpc': '${B['cpc']}',
      'cpa': tt.cp,
      'io': io,
      'gm': B['gm'] ?? 'extra',
    };
    final tsNow = DateTime.now().millisecondsSinceEpoch;
    pend++;
    await widget.queue('qb|${jsonEncode({'it': items, 'pay': pay, 'cn': cn, 'cm': _phone, 'dd': dd, 'st': stf, 'sx': cashP, 'ws': ws, 'ad': ad, 'g': tt.grand, 'ts': tsNow, 'gi': '${B['gi'] ?? ''}', 'ca': '${B['ca'] ?? ''}', 'cs': '${B['cs'] ?? ''}'})}');
    final now = DateTime.now().subtract(Duration(days: dd));
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    done = {
      'no': '#B-$no',
      'dt': '${now.day} ${mo[now.month - 1]} ${now.year}, $h:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'am' : 'pm'}',
      'it': items,
      'sub': tt.sub,
      'disc': tt.disc,
      'gst': tt.gst,
      'gr': B['gr'],
      'del': _n('del'),
      'pk': _n('pk'),
      'cp': tt.cp,
      'cpc': '${B['cpc']}',
      't': tt.grand,
      'q': tt.q,
      'pay': pay,
      'cn': cn,
      'cm': _phone,
      'st': stf,
      'cashP': cashP,
      'upiP': upiP,
      'ts': tsNow,
      'bd': now.millisecondsSinceEpoch,
      'gm': B['gm'] ?? 'extra',
      'incl': tt.incl,
      'cg': tt.cg,
      'sg': tt.sg,
      'ig': tt.ig,
      'taxable': tt.taxable,
      'byR': tt.byR.map((k, v) => MapEntry('$k', v)),
      'gi': '${B['gi'] ?? ''}',
      'ca': '${B['ca'] ?? ''}',
      'cs': '${B['cs'] ?? ''}',
    };
    wc.text = _phone;
    wn.text = cn;
    // staff ki aaj ki bikri (commission ke liye)
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('ovBillNo', no);
      final d = jsonDecode(p.getString('ovToday') ?? '{}') as Map;
      final s = double.tryParse('${d['s'] ?? '0'}'.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0;
      await p.setString('ovToday', jsonEncode({...d, 's': _r(s + tt.grand), 'n': ((d['n'] as num?) ?? 0) + 1}));
      if (dd == 0) {
        final day = '${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}';
        Map sd = {};
        try {
          sd = jsonDecode(p.getString('ovStaffDay') ?? '{}') as Map;
        } catch (_) {}
        if (sd['d'] != day) sd = {'d': day, 'm': {}};
        final m = Map<String, dynamic>.from(sd['m'] as Map? ?? {});
        m[stf] = ((m[stf] as num?) ?? 0) + tt.grand;
        await p.setString('ovStaffDay', jsonEncode({'d': day, 'm': m}));
      }
    } catch (_) {}
    if (bl.length > 1) {
      bl.removeAt(cur);
      cur = cur.clamp(0, bl.length - 1);
    } else {
      bl[0] = _nb();
    }
    nc.clear();
    mc.clear();
    sheet = false;
    chk = false;
    tray = '';
    paid = false;
    await _save();
    HapticFeedback.mediumImpact();
    setState(() {});
  }

  // ---------- WhatsApp: link (bill + QR) seedha grahak ke number par ----------
  String _link() {
    final d = done!;
    final j = {
      's': '${si['nm'] ?? ''}',
      'a': '${si['addr'] ?? ''}',
      'p': '${si['ph'] ?? ''}',
      'g': '${si['gst'] ?? ''}',
      'u': upi,
      'n': d['no'],
      'd': d['dt'],
      'c': d['cn'],
      'i': (d['it'] as List).map((e) => [e['k'], e['q'], (e['u'] as num).round()]).toList(),
      'x': [
        if ((d['disc'] as num) > 0) ['Discount', -(d['disc'] as num).round()],
        if ((d['gst'] as num) > 0) ['GST${((d['gr'] as num?) ?? 0) > 0 ? ' ${d['gr']}%' : ''}', (d['gst'] as num).round()],
        if ((d['del'] as num) > 0) ['Delivery', (d['del'] as num).round()],
        if ((d['pk'] as num) > 0) ['Packing', (d['pk'] as num).round()],
        if ((d['cp'] as num) > 0) ['कूपन ${d['cpc']}', -(d['cp'] as num).round()],
      ],
      't': (d['t'] as num).round(),
      'y': d['pay'],
      'up': ((d['upiP'] as num) > 0 ? d['upiP'] as num : d['t'] as num).round(),
    };
    return kBillUrl + base64Url.encode(utf8.encode(jsonEncode(j))).replaceAll('=', '');
  }

  String _txt() {
    final d = done!;
    final lines = (d['it'] as List).take(6).map((e) => '• ${e['k']} × ${_qs((e['q'] as num).toDouble())} = ${_r((e['u'] as num) * (e['q'] as num))}').join('\n');
    final more = (d['it'] as List).length > 6 ? '\n…aur ${(d['it'] as List).length - 6} item' : '';
    return '🧾 *${si['nm'] ?? 'Bill'}*\nBill ${d['no']} · ${d['dt']}\n$lines$more\n━━━━━━━━\n*Total: ${_r(d['t'] as num)}* · ${_payLab('${d['pay']}')}\n\n👉 Poora bill${upi.isNotEmpty ? ' + QR se payment' : ''}:\n${_link()}\n\nDhanyavaad 🙏${(si['ph'] ?? '').toString().isNotEmpty ? '\n📞 ${si['ph']}' : ''}';
  }

  Future<void> _wa() async {
    final num = wc.text.replaceAll(RegExp(r'\D'), '');
    if (num.isNotEmpty && num.length != 10) {
      _flash('मोबाइल 10 अंक का लिखें');
      return;
    }
    _unfocus();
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
    _flash('WhatsApp नहीं खुला');
  }

  String _cap() {
    final d = done!;
    final nm = wn.text.trim();
    return '${nm.isNotEmpty ? 'नमस्ते $nm जी 🙏\n' : ''}🧾 *${si['nm'] ?? 'Bill'}* · बिल ${d['no']}\nकुल *${_r(d['t'] as num)}* · ${_payLab('${d['pay']}')}\nधन्यवाद, फिर आइए 🙏';
  }

  Future<File?> _png() async {
    try {
      final b = invKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return null;
      final img = await b.toImage(pixelRatio: 2.6);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return null;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/bill-${'${done!['no']}'.replaceAll(RegExp(r'[^\w-]'), '')}.png');
      await f.writeAsBytes(bd.buffer.asUint8List(), flush: true);
      return f;
    } catch (_) {
      return null;
    }
  }

  /// Bill ki photo seedha grahak ke WhatsApp chat me (number khud chuna hua)
  Future<void> _waPhoto() async {
    final num = wc.text.replaceAll(RegExp(r'\D'), '');
    if (num.isNotEmpty && num.length != 10) {
      _flash('मोबाइल 10 अंक का लिखें');
      return;
    }
    _unfocus();
    final f = await _png();
    if (f == null) {
      _flash('फ़ोटो नहीं बनी — दोबारा दबाएँ');
      return;
    }
    await widget.onMin?.call();
    await Future.delayed(const Duration(milliseconds: 250));
    final ok = await KoShare.waImage(f.path, phone: num.length == 10 ? '91$num' : '', text: _cap());
    if (!ok) {
      try {
        await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], text: _cap());
      } catch (_) {}
    }
  }

  Future<void> _savePhoto() async {
    final f = await _png();
    if (f == null) return _flash('फ़ोटो नहीं बनी');
    final ok = await KoShare.saveImage(f.path, 'Bill-${'${done!['no']}'.replaceAll(RegExp(r'[^\w-]'), '')}-${DateTime.now().millisecondsSinceEpoch ~/ 1000}.png');
    _flash(ok ? '✓ गैलरी में सेव (Karo Business)' : 'सेव नहीं हुआ');
  }

  Future<void> _pdf() async {
    final f = await _png();
    if (f == null) return _flash('PDF नहीं बनी');
    try {
      final bytes = await f.readAsBytes();
      final im = await decodeImageFromList(bytes);
      final w = 80 * PdfPageFormat.mm, h = w * im.height / im.width;
      final doc = pw.Document();
      final mi = pw.MemoryImage(bytes);
      doc.addPage(pw.Page(pageFormat: PdfPageFormat(w, h, marginAll: 0), build: (_) => pw.Image(mi, fit: pw.BoxFit.fill)));
      final out = File(f.path.replaceAll('.png', '.pdf'));
      await out.writeAsBytes(await doc.save(), flush: true);
      await widget.onMin?.call();
      await Future.delayed(const Duration(milliseconds: 250));
      final ok = await KoShare.share(out.path, 'application/pdf', text: _cap());
      if (!ok) await Share.shareXFiles([XFile(out.path, mimeType: 'application/pdf')]);
    } catch (_) {
      _flash('PDF नहीं बनी');
    }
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

  Widget _tap(Widget c, VoidCallback? f) => GestureDetector(behavior: HitTestBehavior.opaque, onTap: f, child: c);

  Widget _btn(String t, Color bg, Color fg, VoidCallback? f, {double h = 42, IconData? ic, double fs = 13.5}) => _tap(
        Container(
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (ic != null) ...[Icon(ic, size: 18, color: fg), const SizedBox(width: 6)],
              Text(t, style: _ts(fs, FontWeight.w800, fg)),
            ])),
        f,
      );

  Widget _round(IconData i, VoidCallback f, {double s = 34, Color bg = const Color(0xFFF0E8D8), Color fg = _ink}) => _tap(
        Container(width: s, height: s, decoration: BoxDecoration(color: bg, shape: BoxShape.circle), child: Icon(i, size: s * .55, color: fg)),
        f,
      );

  Widget _step(String key, {bool big = false}) {
    final p = _byName(_base(key));
    final un = p?.un ?? 'pc';
    return Container(
      height: big ? 32 : 26,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0xFFB7EBC8), width: 1.2)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _tap(SizedBox(width: big ? 26 : 21, height: big ? 32 : 26, child: Icon(Icons.remove_rounded, size: big ? 17 : 15, color: const Color(0xFF15803D))), () => _add(key, -1)),
        Text(_qs(cart[key] ?? 0), style: _ts(big ? 13.5 : 12.5, FontWeight.w800, const Color(0xFF15803D))),
        Text(' $un', style: _ts(8.5, FontWeight.w500, const Color(0xFF4D9A68))),
        _tap(SizedBox(width: big ? 26 : 21, height: big ? 32 : 26, child: Icon(Icons.add_rounded, size: big ? 17 : 15, color: const Color(0xFF15803D))), () => _add(key, 1)),
      ]),
    );
  }

  Widget _field(TextEditingController c, FocusNode f, String hint, {TextInputType? kb, IconData? ic, ValueChanged<String>? onSub, ValueChanged<String>? onCh, Widget? tail, double h = 40}) => Container(
        height: h,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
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
    final list = cat.where((p) => (ccat == 'All' || p.cat == ccat) && (ql.isEmpty || p.n.toLowerCase().contains(ql))).toList();
    return Container(
      color: _bg,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Row(children: [
              _tap(const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.arrow_back_rounded, size: 20, color: _ink)), widget.onClose),
              Expanded(
                  child: Row(children: [
                Flexible(child: Text('नया बिल', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(15, FontWeight.w800, _ink))),
                if (pend > 0) ...[
                  const SizedBox(width: 6),
                  _tap(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFFDBA74))),
                        child: Text('⏳ $pend', style: _ts(10.5, FontWeight.w800, const Color(0xFFC2410C))),
                      ),
                      () => _flash('$pend bill ऐप me judne baaki — ऐप khulte hi stock/khata me jud jayenge')),
                ],
              ])),
              _tap(
                  Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.inventory_2_outlined, size: 14, color: Color(0xFFF5D58A)),
                        const SizedBox(width: 4),
                        Text('ऑर्डर', style: _ts(11, FontWeight.w800, const Color(0xFFF5D58A))),
                      ])),
                  () => (isStaff && !can('ov')) ? _flash(_no) : (widget.onOrders != null ? widget.onOrders!() : widget.onApp('om:'))),
              const SizedBox(width: 6),
              _tap(
                  Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: _line)),
                      child: Text('ऐप ›', style: _ts(11, FontWeight.w800, _ink))),
                  () => isStaff ? _flash('ये दुकानदार के फ़ोन पर खुलता है') : widget.onApp('bill:')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: _field(tc, fs, 'सामान का नाम या बारकोड…', ic: Icons.search_rounded, h: 38,
                tail: _tap(Container(width: 28, height: 28, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white)), () => isStaff ? _flash('बारकोड नंबर लिखें — कैमरा जल्द') : widget.onApp('nscan:sale')),
                onCh: (v) => setState(() => q = v), onSub: (v) {
              if (_code(v)) {
                tc.clear();
                setState(() => q = '');
              }
            }),
          ),
          // category chips (ऐप jaisi)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: cats.map((c) {
                final on = c == ccat;
                final n = c == 'All' ? cat.length : cat.where((p) => p.cat == c).length;
                _P? first;
                if (c != 'All') {
                  for (final p in cat) {
                    if (p.cat == c) {
                      first = p;
                      break;
                    }
                  }
                }
                return _tap(
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: EdgeInsets.fromLTRB(c == 'All' ? 12 : 4, 3, 5, 3),
                      decoration: BoxDecoration(
                          gradient: on ? const LinearGradient(colors: [Color(0xFFF3D48A), Color(0xFFD9A84A)]) : null,
                          color: on ? null : Colors.white,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: on ? const Color(0xFFC9963A) : const Color(0xFFEADFC8), width: 1.3)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (first != null) ...[_thumb(first, 28, 28, r: 14), const SizedBox(width: 5)],
                        Text(c, style: _ts(12, FontWeight.w800, on ? const Color(0xFF3B2A00) : const Color(0xFF5A4A2E))),
                        const SizedBox(width: 5),
                        Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: on ? const Color(0x33FFFFFF) : const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(99)),
                            child: Text('$n', style: _ts(10, FontWeight.w800, const Color(0xFF5A4A2E)))),
                      ]),
                    ),
                    () => setState(() => ccat = c));
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: cat.isEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('सामान अभी नहीं आया — Karo Business एक बार खोलें', textAlign: TextAlign.center, style: _ts(12.5, FontWeight.w700, _mut))))
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 84),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 7, crossAxisSpacing: 6, childAspectRatio: .62),
                    itemCount: list.length,
                    itemBuilder: (_, i) => _card(list[i]),
                  ),
          ),
        ]),
        Positioned(left: 8, right: 8, bottom: 8, child: _bar()),
        if (sheet) _billSheet(),
        if (chk) _checkSheet(),
        if (custSheet) _custSheet(),
        if (stSheet) _stateSheet(),
        if (calSheet) _calSheet(),
        if (paySheet) _paySheet(),
        if (staffSheet) _staffSheet(),
        if (pick != null) _sizes(pick!),
        if (upiAsk) _upiSheet(),
        if (flash != null)
          Positioned(
            left: 20,
            right: 20,
            top: 50,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
                child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }

  void _tapProduct(_P p) {
    if (p.st <= 0) {
      _flash('स्टॉक ख़त्म');
      return;
    }
    if (p.sz.isNotEmpty) {
      setState(() => pick = p);
    } else {
      _add(p.n, 1);
    }
  }

  Widget _card(_P p) {
    final inC = _inC(p);
    final out = p.st <= 0;
    return _tap(
      Opacity(
        opacity: out ? .45 : 1,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: inC > 0 ? _grn : const Color(0xFFEFE3CB), width: inC > 0 ? 1.6 : 1.2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: LayoutBuilder(builder: (_, c) => _thumb(p, c.maxWidth, c.maxHeight))),
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                        gradient: inC > 0 ? null : const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFF5B83D)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
                        color: inC > 0 ? _grn : null,
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 4, offset: Offset(0, 2))]),
                    child: Text(inC > 0 ? '✓ ${_qs(inC)}' : '+ जोड़ें', style: _ts(10, FontWeight.w900, inC > 0 ? Colors.white : const Color(0xFF3B2A00))),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(_short(p.n), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11, FontWeight.w800, _ink)),
            Text(out ? 'ख़त्म' : '${_r(p.p)} · ${p.st} ${p.un == 'pc' ? 'पीस' : p.un}', maxLines: 1, style: _ts(10, FontWeight.w700, p.st <= 3 ? const Color(0xFFDC2626) : _gold)),
          ]),
        ),
      ),
      () => _tapProduct(p),
    );
  }

  /// Neeche kaali patti — ऐप jaisi: scan | grahak ke bill | + naya bill
  Widget _bar() {
    return Container(
      height: 66,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(22), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4))]),
      child: Row(children: [
        _tap(
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0xFF2A2620), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF22C55E), width: 1.5)),
              child: const Icon(Icons.qr_code_scanner_rounded, size: 21, color: Color(0xFF4ADE80)),
            ),
            () => isStaff ? _flash('बारकोड नंबर लिखें — कैमरा जल्द') : widget.onApp('nscan:sale')),
        const SizedBox(width: 8),
        Expanded(
          child: ListView(
            controller: barSc,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 4, right: 6),
            children: [for (var i = 0; i < bl.length; i++) _chip(i)],
          ),
        ),
        const SizedBox(width: 6),
        _tap(
          Container(width: 42, height: 42, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.add_rounded, size: 26, color: _ink)),
          _newBill,
        ),
      ]),
    );
  }

  void _newBill() {
    if (bl.length >= 6) {
      _flash('एक साथ 6 बिल तक');
      return;
    }
    setState(() {
      bl.add(_nb());
      cur = bl.length - 1;
    });
    _save();
    _flash('ग्राहक ${bl.length} का नया बिल शुरू');
    Future.delayed(const Duration(milliseconds: 60), () {
      if (barSc.hasClients) barSc.animateTo(barSc.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  void _dropBill(int i) {
    setState(() {
      if (bl.length > 1) {
        bl.removeAt(i);
        if (cur >= bl.length) cur = bl.length - 1;
        if (i < cur) cur--;
      } else {
        bl[0] = _nb();
      }
      sheet = false;
      chk = false;
    });
    _save();
    _flash('बिल हटा दिया');
  }

  Widget _chip(int i) {
    final b = bl[i];
    final c = b['c'] as Map<String, double>;
    final on = i == cur;
    final t = _calc(b);
    _P? th;
    if (c.isNotEmpty) th = _byName(_base(c.keys.last));
    return Stack(clipBehavior: Clip.none, children: [
      _tap(
        Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
          height: 50,
          decoration: BoxDecoration(color: on ? const Color(0x1AFFFFFF) : Colors.transparent, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? Colors.white : Colors.white24, width: on ? 1.6 : 1)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            c.isEmpty
                ? Container(width: 40, height: 40, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle))
                : Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)), child: _thumb(th, 38, 38, r: 19)),
            const SizedBox(width: 7),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_r(t.grand), style: _ts(14, FontWeight.w900, Colors.white)),
              Text(c.isEmpty ? 'खाली · ${_who(i)}' : '${_qs(t.q)} पीस · ${_who(i)}', style: _ts(9, FontWeight.w600, Colors.white60)),
            ]),
          ]),
        ),
        () {
          if (on) {
            if (c.isNotEmpty) {
              setState(() => sheet = true);
            } else {
              _flash('पहले सामान जोड़ें');
            }
          } else {
            setState(() => cur = i);
            _save();
          }
        },
      ),
      if (on && (c.isNotEmpty || bl.length > 1))
        Positioned(
          right: 2,
          top: -5,
          child: _tap(
            Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: const Color(0xFFEF4444), shape: BoxShape.circle, border: Border.all(color: _ink, width: 2)),
                child: const Icon(Icons.close_rounded, size: 12, color: Colors.white)),
            () => _dropBill(i),
          ),
        ),
    ]);
  }

  // ---------- sheets ----------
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

  Widget _hd(String t, VoidCallback close, {String? sub}) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: _ts(16, FontWeight.w800, _ink)),
          if (sub != null) Text(sub, style: _ts(11, FontWeight.w700, _gold)),
        ])),
        _round(Icons.close_rounded, close),
      ]);

  /// Bill sheet — ऐप ke bill jaisi
  Widget _billSheet() {
    final tt = tot;
    final keys = cart.keys.toList().reversed.toList();
    return Positioned.fill(
      child: Container(
        decoration: const BoxDecoration(color: Color(0xFFFDFAF3)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), children: [
              _hd('${_who(cur)} · ${cart.length} सामान', () {
                _unfocus();
                setState(() {
                  sheet = false;
                  tray = '';
                  editK = '';
                });
              }, sub: '${si['nm'] ?? ''}'),
              const SizedBox(height: 10),
              _tap(
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
                    child: Row(children: [
                      const Icon(Icons.person_outline_rounded, size: 17, color: _mut),
                      const SizedBox(width: 6),
                      Expanded(child: Text(cn.isEmpty && _phone.isEmpty ? 'ग्राहक चुनें' : (cn.isNotEmpty ? '$cn${_phone.isNotEmpty ? ' · $_phone' : ''}' : _phone), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w700, cn.isEmpty && _phone.isEmpty ? _mut : _ink))),
                    ]),
                  ), () {
                _openCust();
              }),
              const SizedBox(height: 7),
              Row(children: [
                Expanded(
                  child: _field(bc, fb, 'बारकोड नंबर लिखें', kb: TextInputType.number, h: 38,
                      tail: _tap(Container(width: 28, height: 28, decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white)), () => isStaff ? _flash('बारकोड नंबर लिखें — कैमरा जल्द') : widget.onApp('nscan:sale')),
                      onSub: (v) {
                    if (_code(v)) bc.clear();
                  }),
                ),
                const SizedBox(width: 6),
                _tap(
                    SizedBox(
                      width: 46,
                      height: 38,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 34,
                          height: 19,
                          padding: const EdgeInsets.all(2),
                          alignment: ws ? Alignment.centerRight : Alignment.centerLeft,
                          decoration: BoxDecoration(color: ws ? _grn : const Color(0xFFD6CCB8), borderRadius: BorderRadius.circular(10)),
                          child: Container(width: 15, height: 15, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
                        ),
                        const SizedBox(height: 2),
                        Text(ws ? 'होलसेल' : 'रिटेल', style: _ts(8.5, FontWeight.w800, ws ? const Color(0xFF15803D) : _mut)),
                      ]),
                    ), () {
                  setState(() => B['ws'] = !ws);
                  _save();
                  _flash(ws ? 'होलसेल दाम लग गए' : 'रिटेल दाम');
                }),
              ]),
              const SizedBox(height: 8),
              ..._groups(keys).map((g) => g.length == 1 && !g.first.contains(' · ') ? _row(g.first) : _grpRow(g)),
              const SizedBox(height: 4),
              _charges(tt),
              const SizedBox(height: 10),
              ..._reco(),
            ]),
          ),
          _foot(tt),
        ]),
      ),
    );
  }

  /// एक सामान के सारे साइज़ एक साथ (जोड़ने के क्रम में)
  List<List<String>> _groups(List<String> keys) {
    final m = <String, List<String>>{};
    for (final k in keys) {
      m.putIfAbsent(_base(k), () => []).add(k);
    }
    return m.values.toList();
  }

  /// एक कार्ड: फ़ोटो, नाम, दाम — नीचे साइज़ बगल-बगल (हर साइज़ का − 1 +)
  /// सामान का छोटा नाम (2-3 शब्द)
  String _sn(String n) {
    final b = _base(n).split(' – ').first.trim();
    final w = b.split(RegExp(r'\s+'));
    return w.length <= 3 ? b : w.take(3).join(' ');
  }

  Widget _grpRow(List<String> ks) {
    final base = _base(ks.first);
    final p = _byName(base);
    final u = _unit(ks.first), a = _auto(ks.first);
    final tot = ks.fold<double>(0, (t, k) => t + _unit(k) * (cart[k] ?? 0));
    final qn = ks.fold<double>(0, (t, k) => t + (cart[k] ?? 0));
    final editing = editK == ks.first;
    Widget szChip(String k) {
      final sz = k.split(' · ')[1];
      return Container(
        height: 26,
        padding: const EdgeInsets.only(left: 6),
        decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFB7EBC8), width: 1.2)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(sz, style: _ts(10.5, FontWeight.w900, _ink)),
          _tap(const SizedBox(width: 20, height: 26, child: Icon(Icons.remove_rounded, size: 13, color: Color(0xFF15803D))), () => _add(k, -1)),
          Text(_qs(cart[k] ?? 0), style: _ts(11.5, FontWeight.w800, const Color(0xFF15803D))),
          _tap(const SizedBox(width: 20, height: 26, child: Icon(Icons.add_rounded, size: 13, color: Color(0xFF15803D))), () => _add(k, 1)),
        ]),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(6, 5, 9, 6),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: _line)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _thumb(p, 34, 42, r: 8),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(_sn(base), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink))),
                  const SizedBox(width: 6),
                  Text(_r(tot), style: _ts(12.5, FontWeight.w800, _ink)),
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  editing
                      ? Container(
                          width: 70,
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: _org, width: 1.5)),
                          child: TextField(
                            controller: pc,
                            focusNode: fp,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: _ts(12.5, FontWeight.w800, const Color(0xFFC2410C)),
                            decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 5)),
                            onSubmitted: (v) => _setPriceAll(ks, v),
                            onTapOutside: (_) => _setPriceAll(ks, pc.text),
                          ),
                        )
                      : _tap(
                          Container(
                            padding: const EdgeInsets.only(bottom: 1),
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF4A261), width: 1))),
                            child: Text(_r(u), style: _ts(12.5, FontWeight.w800, const Color(0xFFC2410C))),
                          ), () {
                          if (!can('pr')) {
                            _flash(_no);
                            return;
                          }
                          pc.text = u % 1 == 0 ? '${u.toInt()}' : u.toStringAsFixed(2);
                          setState(() => editK = ks.first);
                        }),
                  if (u < a - .001) ...[const SizedBox(width: 4), Text(_r(a), style: _ts(10, FontWeight.w600, _mut).copyWith(decoration: TextDecoration.lineThrough))],
                  const SizedBox(width: 6),
                  Text('· ${_qs(qn)} पीस', style: _ts(10.5, FontWeight.w700, _mut)),
                ]),
                const SizedBox(height: 5),
                Wrap(spacing: 5, runSpacing: 5, children: [
                  ...ks.map(szChip),
                  if (p != null && p.sz.length > ks.length)
                    _tap(
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE6DAC2))),
                          child: const Icon(Icons.add_rounded, size: 16, color: Color(0xFF5A4A2E)),
                        ),
                        () => setState(() => pick = p)),
                ]),
              ]),
            ),
          ]),
        ),
        Positioned(
          right: -4,
          top: -6,
          child: _tap(
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFFCA5A5), width: 1.3)),
                child: const Icon(Icons.close_rounded, size: 13, color: Color(0xFFEF4444)),
              ), () {
            for (final k in ks) {
              cart.remove(k);
              io.remove(k);
            }
            _save();
            setState(() {
              if (cart.isEmpty) sheet = false;
            });
          }),
        ),
      ]),
    );
  }

  void _setPriceAll(List<String> ks, String v) {
    if (editK != ks.first) return;
    final x = double.tryParse(v.trim()) ?? 0;
    for (final k in ks) {
      editK = k;
      _setPrice(k, '$x');
    }
    setState(() => editK = '');
  }

  Widget _row(String k) {
    final p = _byName(_base(k));
    final sz = k.contains(' · ') ? k.split(' · ')[1] : '';
    final u = _unit(k), a = _auto(k);
    final editing = editK == k;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 9, 6),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
          child: Row(children: [
            _thumb(p, 38, 46, r: 8),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_sn(k), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink)),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  editing
                      ? Container(
                          width: 70,
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: _org, width: 1.5)),
                          child: TextField(
                            controller: pc,
                            focusNode: fp,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: _ts(12.5, FontWeight.w800, const Color(0xFFC2410C)),
                            decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 5)),
                            onSubmitted: (v) => _setPrice(k, v),
                            onTapOutside: (_) => _setPrice(k, pc.text),
                          ),
                        )
                      : _tap(
                          Container(
                            padding: const EdgeInsets.only(bottom: 1),
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF4A261), width: 1, style: BorderStyle.solid))),
                            child: Text(_r(u), style: _ts(12.5, FontWeight.w800, const Color(0xFFC2410C))),
                          ), () {
                          if (!can('pr')) {
                            _flash(_no);
                            return;
                          }
                          pc.text = u % 1 == 0 ? '${u.toInt()}' : u.toStringAsFixed(2);
                          setState(() => editK = k);
                        }),
                  if (u < a - .001) ...[const SizedBox(width: 4), Text(_r(a), style: _ts(10, FontWeight.w600, _mut).copyWith(decoration: TextDecoration.lineThrough))],
                  if (sz.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    _tap(
                        Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(7)),
                            child: Text(u < a - .001 ? '$sz ▾' : 'साइज़ $sz ▾', style: _ts(9.5, FontWeight.w800, const Color(0xFF5A4A2E)))),
                        p == null ? null : () => setState(() => pick = p)),
                  ],
                ])),
              ]),
            ),
            const SizedBox(width: 6),
            _step(k),
            SizedBox(width: 52, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(_r(u * (cart[k] ?? 0)), textAlign: TextAlign.right, style: _ts(12.5, FontWeight.w800, _ink)))),
          ]),
        ),
        Positioned(
          right: -4,
          top: -6,
          child: _tap(
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFFCA5A5), width: 1.3)),
                child: const Icon(Icons.close_rounded, size: 13, color: Color(0xFFEF4444)),
              ), () {
            cart.remove(k);
            io.remove(k);
            _save();
            setState(() {
              if (cart.isEmpty) sheet = false;
            });
          }),
        ),
      ]),
    );
  }

  void _setPrice(String k, String v) {
    if (editK != k) return;
    final a = _auto(k);
    var x = double.tryParse(v.trim()) ?? 0;
    final p = _byName(_base(k));
    setState(() => editK = '');
    _unfocus();
    if (x <= 0) return;
    if (p != null && p.b > 0 && x < p.b) {
      _flash('खरीद दाम ${_r(p.b)} से कम नहीं कर सकते');
      return;
    }
    if (x > a) {
      _flash('${_r(a)} se zyada nahi — product ka daam ऐप me badlein');
      x = a;
    }
    if (x >= a) {
      io.remove(k);
    } else {
      io[k] = ((a - x) * 100).round() / 100;
    }
    _save();
    setState(() {});
  }

  /// GST / Discount / Delivery / Packing / Coupon
  Widget _charges(_T tt) {
    Widget chip(String key, String txt, bool set) {
      final on = tray == key;
      return _tap(
          Container(
            margin: const EdgeInsets.only(right: 5),
            padding: const EdgeInsets.symmetric(horizontal: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: on ? _ink : (set ? const Color(0xFFECFDF3) : const Color(0xFFF2EBDD)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: on ? _ink : (set ? const Color(0xFF86EFAC) : const Color(0xFFE6DAC2)))),
            child: Text(txt, style: _ts(10.5, FontWeight.w800, on ? Colors.white : (set ? const Color(0xFF15803D) : const Color(0xFF3D3426)))),
          ), () {
        xc.text = '';
        if (key == 'disc' && _n('dv') > 0) xc.text = _qs(_n('dv'));
        if (key == 'del' && _n('del') > 0) xc.text = _qs(_n('del'));
        if (key == 'pk' && _n('pk') > 0) xc.text = _qs(_n('pk'));
        if (key == 'cp') {
          cc.text = '${B['cpc']}';
          cpPct = _n('cpp') > 0;
          if (_n('cpa') > 0) xc.text = _qs(_n('cpa'));
          if (cpPct) xc.text = _qs(_n('cpp'));
        }
        setState(() => tray = on ? '' : key);
      });
    }

    final gr = (B['gr'] as num?)?.toInt() ?? 0;
    Widget line(String a, String b, {bool z = false, Color? c, bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(children: [
            Text(a, style: _ts(big ? 14 : 12.5, big ? FontWeight.w800 : FontWeight.w600, z ? const Color(0xFFC9BDA3) : (big ? _ink : _mut))),
            const Spacer(),
            Text(b, style: _ts(big ? 15 : 12.5, FontWeight.w800, z ? const Color(0xFFC9BDA3) : (c ?? _ink))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 26,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            chip('gst', gr != 0 ? 'GST ${gr < 0 ? 'सामान अनुसार' : '$gr%'}${B['gm'] == 'incl' ? ' शामिल' : ''} ✓' : 'GST ▾', gr != 0),
            if (can('dc')) chip('disc', tt.disc > 0 ? 'डिस्काउंट −${_r(tt.disc)} ✓' : 'डिस्काउंट ▾', tt.disc > 0),
            if (can('dc')) chip('cp', tt.cp > 0 ? 'कूपन −${_r(tt.cp)} ✓' : 'कूपन', tt.cp > 0),
            chip('del', _n('del') > 0 ? 'डिलीवरी +${_r(_n('del'))} ✓' : 'डिलीवरी', _n('del') > 0),
            chip('pk', _n('pk') > 0 ? 'पैकिंग +${_r(_n('pk'))} ✓' : 'पैकिंग', _n('pk') > 0),
          ]),
        ),
        if (tray.isNotEmpty) _trayBox(gr),
        const SizedBox(height: 8),
        line('जोड़', _r(tt.sub), big: true),
        if (tt.gst <= 0) line('GST', '₹0', z: true),
        for (final g in _gl(tt.byR, tt.inter, tt.incl, ' (अंदर शामिल)')) line(g[0], g[1]),
        line('डिस्काउंट', tt.disc > 0 ? '−${_r(tt.disc)}' : '₹0', z: tt.disc <= 0, c: _grn),
        line('डिलीवरी / पैकिंग', tt.ex > 0 ? '+${_r(tt.ex)}' : '₹0', z: tt.ex <= 0),
        line('कूपन${'${B['cpc']}'.isNotEmpty ? ' (${B['cpc']})' : ''}', tt.cp > 0 ? '−${_r(tt.cp)}' : '₹0', z: tt.cp <= 0, c: _grn),
      ]),
    );
  }

  Widget _trayBox(int gr) {
    Widget seg(List<List<dynamic>> o, dynamic val, void Function(dynamic) f) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final x in o)
              _tap(
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(color: val == x[0] ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                    child: Text('${x[1]}', style: _ts(11.5, FontWeight.w800, val == x[0] ? Colors.white : _mut)),
                  ),
                  () => f(x[0])),
          ]),
        );
    void apply(String k) {
      final v = double.tryParse(xc.text.trim()) ?? 0;
      setState(() {
        B[k] = v < 0 ? 0.0 : v;
        if (k == 'cpa') {
          B['cpc'] = cc.text.trim().toUpperCase();
          if (cpPct) {
            B['cpp'] = v.clamp(0, 100).toDouble();
            B['cpa'] = 0.0;
          } else {
            B['cpp'] = 0.0;
          }
          final code = '${B['cpc']}';
          if (cpSave && code.isNotEmpty && v > 0) {
            coupons.removeWhere((c) => '${c['c']}' == code);
            coupons.insert(0, {'c': code, 'a': v, 'p': cpPct});
            if (coupons.length > 12) coupons = coupons.sublist(0, 12);
            SharedPreferences.getInstance().then((p) => p.setString('ovCoupons', jsonEncode(coupons)));
          }
        }
        tray = '';
      });
      _unfocus();
      _save();
    }

    Widget ok(String k) => _tap(
        Container(height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center, decoration: BoxDecoration(color: _grn, borderRadius: BorderRadius.circular(10)), child: Text('लगाएँ', style: _ts(12, FontWeight.w800, Colors.white))),
        () => apply(k));
    Widget body;
    if (tray == 'gst') {
      final r0 = gr == 0 ? (_anyRate ? -1 : 5) : gr;
      double prev(String gm) {
        final c = Map<String, dynamic>.from(B);
        c['gm'] = gm;
        c['gr'] = r0;
        return _calc(c).grand;
      }

      final gmNow = '${B['gm'] ?? 'incl'}';
      Widget card(String gm, String t, String sub) {
        final on = gmNow == gm;
        return Expanded(
          child: _tap(
              Container(
                padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                decoration: BoxDecoration(
                    color: on ? const Color(0xFF1D1A14) : Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: on ? _ink : const Color(0xFFE6DAC2), width: 1.4)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 16, color: on ? const Color(0xFFF5D58A) : _mut),
                    const SizedBox(width: 5),
                    Flexible(child: Text(t, style: _ts(12, FontWeight.w900, on ? const Color(0xFFF5D58A) : _ink))),
                  ]),
                  const SizedBox(height: 3),
                  Text(sub, style: _ts(10, FontWeight.w600, on ? Colors.white70 : _mut)),
                  const SizedBox(height: 2),
                  Text('बिल ${_r(prev(gm))}', style: _ts(13, FontWeight.w900, on ? Colors.white : _ink)),
                ]),
              ), () async {
            setState(() {
              B['gm'] = gm;
              if (gr == 0) B['gr'] = r0;
            });
            defGm = gm;
            _save();
            final p = await SharedPreferences.getInstance();
            await p.setString('ovGm', gm);
          }),
        );
      }

      final t2 = tot;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          card('incl', 'GST शामिल', 'दाम में GST अंदर'),
          const SizedBox(width: 6),
          card('extra', '+ GST ऊपर से', 'दाम के ऊपर जुड़ेगा'),
        ]),
        const SizedBox(height: 8),
        Text('रेट', style: _ts(11, FontWeight.w700, _mut)),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: seg([[0, 'नहीं'], if (_anyRate) [-1, 'सामान अनुसार'], [5, '5%'], [12, '12%'], [18, '18%']], gr, (v) {
            setState(() => B['gr'] = v);
            _save();
          }),
        ),
        if (gr < 0) ...[
          const SizedBox(height: 6),
          Text('हर सामान पर उसका अपना GST लगेगा (सामान में जो रेट भरा है)। जिस सामान में रेट नहीं, उस पर GST नहीं।', style: _ts(10, FontWeight.w600, _mut)),
        ],
        if (gr != 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(11)),
            child: Text(
                '${t2.incl ? 'बिल ${_r(t2.sub - t2.disc)} ही रहेगा — इसके अंदर' : 'बिल ${_r(t2.sub - t2.disc)} + GST'}: '
                '${_gl(t2.byR, t2.inter, false, '').map((g) => '${g[0]} ${g[1].replaceAll('+', '')}').join(' + ')}'
                '${t2.incl ? '\nटैक्स से पहले: ${_r(t2.taxable)}' : ''}',
                style: _ts(11, FontWeight.w700, const Color(0xFF14532D))),
          ),
        ],
        const SizedBox(height: 8),
        _tap(
            Container(height: 36, alignment: Alignment.center, decoration: BoxDecoration(color: _grn, borderRadius: BorderRadius.circular(10)), child: Text('✓ ठीक है', style: _ts(12.5, FontWeight.w800, Colors.white))),
            () => setState(() => tray = '')),
      ]);
    } else if (tray == 'disc') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('पूरे बिल पर डिस्काउंट', style: _ts(11, FontWeight.w700, _mut)),
        const SizedBox(height: 6),
        Row(children: [
          seg([['amt', '₹'], ['pct', '%']], B['dt'], (v) {
            setState(() => B['dt'] = v);
            _save();
          }),
          const SizedBox(width: 6),
          Expanded(child: _field(xc, fx, B['dt'] == 'pct' ? '% कितना' : '₹ कितना', kb: const TextInputType.numberWithOptions(decimal: true), h: 36, onSub: (_) => apply('dv'))),
          const SizedBox(width: 6),
          ok('dv'),
        ]),
      ]);
    } else if (tray == 'cp') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (coupons.isNotEmpty) ...[
          Text('सेव कूपन — दबाएँ = लगाएँ, दबाकर रखें = हटाएँ', style: _ts(10.5, FontWeight.w700, _mut)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: coupons.map((c) {
              final pc0 = c['p'] == true, a0 = ((c['a'] as num?) ?? 0).toDouble();
              final on = '${B['cpc']}' == '${c['c']}' && (_n('cpa') > 0 || _n('cpp') > 0);
              return GestureDetector(
                onTap: () {
                  setState(() {
                    B['cpc'] = '${c['c']}';
                    B['cpp'] = pc0 ? a0 : 0.0;
                    B['cpa'] = pc0 ? 0.0 : a0;
                    tray = '';
                  });
                  _save();
                  _flash('✓ कूपन ${c['c']} laga');
                },
                onLongPress: () {
                  setState(() => coupons.removeWhere((x) => x['c'] == c['c']));
                  SharedPreferences.getInstance().then((p) => p.setString('ovCoupons', jsonEncode(coupons)));
                  _flash('कूपन ${c['c']} hataya');
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(color: on ? const Color(0xFFECFDF3) : Colors.white, borderRadius: BorderRadius.circular(9), border: Border.all(color: on ? const Color(0xFF86EFAC) : const Color(0xFFE6DAC2), style: BorderStyle.solid)),
                  child: Text('🏷 ${c['c']} · ${pc0 ? '${_qs(a0)}%' : _r(a0)}', style: _ts(11, FontWeight.w800, on ? const Color(0xFF15803D) : _ink)),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
        ],
        Text('नया कूपन', style: _ts(11, FontWeight.w700, _mut)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(flex: 5, child: _field(cc, fc, 'कोड (जैसे DIWALI)', h: 36)),
          const SizedBox(width: 5),
          seg([[false, '₹'], [true, '%']], cpPct, (v) => setState(() => cpPct = v == true)),
          const SizedBox(width: 5),
          Expanded(flex: 3, child: _field(xc, fx, cpPct ? '%' : '₹', kb: TextInputType.number, h: 36, onSub: (_) => apply('cpa'))),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _tap(
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(cpSave ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 19, color: cpSave ? _grn : _mut),
                const SizedBox(width: 4),
                Text('आगे के लिए सेव करें', style: _ts(11, FontWeight.w700, _ink)),
              ]),
              () => setState(() => cpSave = !cpSave)),
          const Spacer(),
          ok('cpa'),
        ]),
      ]);
    } else {
      final k = tray == 'del' ? 'del' : 'pk';
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k == 'del' ? 'डिलीवरी चार्ज' : 'पैकिंग चार्ज', style: _ts(11, FontWeight.w700, _mut)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _field(xc, fx, '₹ कितना', kb: TextInputType.number, h: 36, onSub: (_) => apply(k))),
          const SizedBox(width: 6),
          ok(k),
        ]),
      ]);
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFFBF7EF), borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
      child: body,
    );
  }

  List<Widget> _reco() {
    final inCats = {for (final k in cart.keys) _byName(_base(k))?.cat};
    final inNames = {for (final k in cart.keys) _base(k)};
    final l = cat.where((p) => p.st > 0 && !inNames.contains(p.n)).toList()
      ..sort((a, b) {
        final x = inCats.contains(a.cat) ? 0 : 1, y = inCats.contains(b.cat) ? 0 : 1;
        return x != y ? x - y : b.st - a.st;
      });
    if (l.isEmpty) return [];
    return [
      Text('ये भी देखें', style: _ts(13, FontWeight.w800, _ink)),
      const SizedBox(height: 6),
      SizedBox(
        height: 150,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: l.take(10).map((p) => _tap(
                Container(
                  width: 96,
                  margin: const EdgeInsets.only(right: 7),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: _line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: Stack(children: [
                      Positioned.fill(child: LayoutBuilder(builder: (_, c) => _thumb(p, c.maxWidth, c.maxHeight))),
                      Positioned(
                          right: 3,
                          bottom: 3,
                          child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFF5B83D)]), borderRadius: BorderRadius.circular(99)),
                              child: Text('+ जोड़ें', style: _ts(9.5, FontWeight.w900, const Color(0xFF3B2A00))))),
                    ])),
                    const SizedBox(height: 3),
                    Text(_short(p.n), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w800, _ink)),
                    Text(_r(p.p), style: _ts(10, FontWeight.w800, _gold)),
                  ]),
                ),
                () => _tapProduct(p),
              )).toList(),
        ),
      ),
    ];
  }

  /// kaala footer: staff · total · Bill Now · payment
  Widget _foot(_T tt) {
    final stf = st.isNotEmpty ? st : lastStaff;
    _P? th;
    if (cart.isNotEmpty) th = _byName(_base(cart.keys.last));
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: const BoxDecoration(color: _ink, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _tap(
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFF7C5CFF), shape: BoxShape.circle, border: Border.all(color: const Color(0xFFF5D58A), width: 1.5)),
                  child: Text(stf.isEmpty ? '?' : stf[0].toUpperCase(), style: _ts(13, FontWeight.w800, Colors.white)),
                ),
                const SizedBox(width: 6),
                Text('$stf ▾', style: _ts(11.5, FontWeight.w800, const Color(0xFFF5D58A))),
              ]),
              () {
                if (!isStaff) setState(() => staffSheet = true);
              }),
          const Spacer(),
          _tap(
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFF2A2620), borderRadius: BorderRadius.circular(10)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.event_rounded, size: 14, color: Color(0xFFF5D58A)),
                  const SizedBox(width: 4),
                  Text(dd == 0 ? 'आज' : _dlab(dd).split(' · ').first, style: _ts(11, FontWeight.w800, dd == 0 ? const Color(0xFFF5D58A) : const Color(0xFFFB923C))),
                ]),
              ),
              () {
                if (can('bd')) {
                  final t0 = DateTime.now().subtract(Duration(days: dd));
                  calM = DateTime(t0.year, t0.month, 1);
                  setState(() => calSheet = true);
                } else {
                  _flash(_no);
                }
              }),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)), child: _thumb(th, 36, 36, r: 18)),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_r(tt.grand), style: _ts(18, FontWeight.w900, Colors.white)),
            Text('${cart.length} सामान · ${_qs(tt.q)} पीस', style: _ts(10, FontWeight.w600, Colors.white60)),
          ]),
          const SizedBox(width: 10),
          Expanded(
              child: _btn('बिल बनाएँ', _grn, Colors.white, () {
            _unfocus();
            setState(() {
              tray = '';
              editK = '';
              chk = true;
            });
          }, h: 46, fs: 16)),
        ]),
      ]),
    );
  }

  String _payIc(String p) => p == 'UPI' ? '📲' : (p == 'Split' ? '½' : (p == 'Udhaar' ? '📒' : '💵'));

  Widget _paySheet() => _sheetWrap(
        onClose: () => setState(() => paySheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('पैसे कैसे?', () => setState(() => paySheet = false)),
          const SizedBox(height: 8),
          for (final m in [
            ['Cash', '💵 कैश', 'हाथ में पैसा'],
            ['UPI', '📲 ऑनलाइन / UPI', 'QR बिल पर आ जाएगा'],
            ['Split', '½ आधा-आधा', 'थोड़ा कैश, बाकी ऑनलाइन'],
            ['Udhaar', '📒 उधार', 'खाते में लिखें (मोबाइल ज़रूरी)'],
          ].where((m) => m[0] != 'Udhaar' || can('ud')))
            _tap(
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: pay == m[0] ? const Color(0xFFFFF7E8) : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: pay == m[0] ? _gold : _line, width: 1.5)),
                  child: Row(children: [
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m[1], style: _ts(13, FontWeight.w800, _ink)),
                      Text(m[2], style: _ts(10.5, FontWeight.w600, _mut)),
                    ])),
                    if (pay == m[0]) const Icon(Icons.check_circle_rounded, color: _grn, size: 20),
                  ]),
                ), () {
              setState(() {
                pay = m[0];
                if (m[0] == 'Split' && sx < 0) sxc.text = '${(tot.grand / 2).round()}';
                paySheet = false;
              });
              _save();
            }),
        ]),
      );

  Widget _staffSheet() => _sheetWrap(
        onClose: () => setState(() => staffSheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('बिल कौन बना रहा है?', () => setState(() => staffSheet = false)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: staff.map((n) {
              final on = (st.isNotEmpty ? st : lastStaff) == n;
              return _tap(
                  Container(
                    padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                    decoration: BoxDecoration(color: on ? const Color(0xFF7C5CFF) : Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? const Color(0xFF7C5CFF) : _line, width: 1.5)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: on ? Colors.white24 : const Color(0xFFF2EBDD), shape: BoxShape.circle),
                          child: Text(n[0].toUpperCase(), style: _ts(12, FontWeight.w800, on ? Colors.white : _ink))),
                      const SizedBox(width: 6),
                      Text(n, style: _ts(12.5, FontWeight.w800, on ? Colors.white : _ink)),
                    ]),
                  ), () async {
                setState(() {
                  st = n;
                  lastStaff = n;
                  staffSheet = false;
                });
                _save();
                final p = await SharedPreferences.getInstance();
                await p.setString('ovStaff', n);
              });
            }).toList(),
          ),
          const SizedBox(height: 6),
        ]),
      );

  String _dlab(int d) {
    final t = DateTime.now().subtract(Duration(days: d));
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${t.day} ${mo[t.month - 1]}${d == 0 ? ' · आज' : d == 1 ? ' · कल' : ' · $d दिन पहले'}';
  }

  Widget _qrBox(double amt, String note, {bool small = false}) {
    if (upi.isEmpty) {
      return _tap(
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFED7AA))),
          child: Text('⚠️ UPI ID नहीं मिली — यहाँ दबाकर लिखें ›', textAlign: TextAlign.center, style: _ts(11, FontWeight.w800, const Color(0xFFC2410C))),
        ),
        () {
          if (isStaff) return _flash('UPI दुकानदार डालेंगे');
          uc.text = '';
          setState(() => upiAsk = true);
        },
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
                  Text('स्कैन करके ${_r(amt)} दें', style: _ts(12.5, FontWeight.w800, _ink)),
                  const SizedBox(height: 2),
                  Text('UPI: $upi', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(10, FontWeight.w600, _mut)),
                  Text('PhonePe · GPay · Paytm · BHIM', style: _ts(9.5, FontWeight.w600, _mut)),
                ]),
              ),
            ])
          : Column(children: [
              QrImageView(data: data, size: 170, backgroundColor: Colors.white, padding: EdgeInsets.zero),
              const SizedBox(height: 6),
              Text('स्कैन करके ${_r(amt)} दें', style: _ts(13, FontWeight.w800, Colors.black)),
              Text('UPI: $upi', style: _ts(10, FontWeight.w600, const Color(0xFF444444))),
              Text('PhonePe · GPay · Paytm · BHIM', style: _ts(9.5, FontWeight.w600, const Color(0xFF666666))),
            ]),
    );
  }

  /// Bill check — ऐप jaisa: date, payment, QR, phir pakka
  Widget _checkSheet() {
    final tt = tot;
    return Positioned.fill(
      child: Container(
        color: const Color(0xFFFDFAF3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), children: [
              _hd('बिल जाँचें', () => setState(() => chk = false), sub: '${_who(cur)} · ${cart.length} सामान · ${_qs(tt.q)} पीस'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
                child: Column(children: [
                  ...cart.keys.map((k) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          _thumb(_byName(_base(k)), 26, 30, r: 6),
                          const SizedBox(width: 8),
                          Expanded(child: Text('${_short(_base(k))}${k.contains(' · ') ? ' (${k.split(' · ')[1]})' : ''} × ${_qs(cart[k]!)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w700, _ink))),
                          Text(_r(_unit(k) * cart[k]!), style: _ts(11.5, FontWeight.w800, _ink)),
                        ]),
                      )),
                  const Divider(height: 14),
                  if (tt.disc > 0) _kv2('Discount', '−${_r(tt.disc)}', c: _grn),
                  if (tt.gst > 0) _kv2('GST${((B['gr'] as num?) ?? 0) > 0 ? ' ${B['gr']}%' : ''}', '${tt.incl ? '' : '+'}${_r(tt.gst)}'),
                  if (_n('del') > 0) _kv2('Delivery', '+${_r(_n('del'))}'),
                  if (_n('pk') > 0) _kv2('Packing', '+${_r(_n('pk'))}'),
                  if (tt.cp > 0) _kv2('कूपन ${B['cpc']}', '−${_r(tt.cp)}', c: _grn),
                  Row(children: [Text('कुल', style: _ts(14, FontWeight.w800, _ink)), const Spacer(), Text(_r(tt.grand), style: _ts(18, FontWeight.w900, _ink))]),
                ]),
              ),
              const SizedBox(height: 8),
              _tap(
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
                    child: Row(children: [
                      const Icon(Icons.person_outline_rounded, size: 18, color: _mut),
                      const SizedBox(width: 8),
                      Expanded(child: Text(cn.isEmpty && _phone.isEmpty ? 'ग्राहक जोड़ें (नाम / मोबाइल)' : '${cn.isEmpty ? 'Grahak' : cn} · ${_phone.isEmpty ? 'मोबाइल नहीं' : _phone}', style: _ts(12, FontWeight.w700, cn.isEmpty && _phone.isEmpty ? _mut : _ink))),
                      Text('›', style: _ts(15, FontWeight.w800, _org)),
                    ]),
                  ), () {
                _openCust();
              }),
              const SizedBox(height: 8),
              _tap(
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    decoration: BoxDecoration(color: dd > 0 ? const Color(0xFFFFF7ED) : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: dd > 0 ? _org : const Color(0xFFE8DCC5), width: 1.4)),
                    child: Row(children: [
                      const Icon(Icons.event_rounded, size: 18, color: _mut),
                      const SizedBox(width: 8),
                      Expanded(child: Text('तारीख: ${_dlab(dd)}', style: _ts(12, FontWeight.w800, dd > 0 ? const Color(0xFFC2410C) : _ink))),
                      Text('बदलें ›', style: _ts(11, FontWeight.w800, _org)),
                    ]),
                  ),
                  () {
                if (can('bd')) {
                  final t0 = DateTime.now().subtract(Duration(days: dd));
                  calM = DateTime(t0.year, t0.month, 1);
                  setState(() => calSheet = true);
                } else {
                  _flash(_no);
                }
              }),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(12)),
                child: Row(
                    children: [['Cash', '💵 कैश'], ['UPI', '📲 ऑनलाइन'], ['Split', '½ आधा'], ['Udhaar', '📒 उधार']].where((m) => m[0] != 'Udhaar' || can('ud')).map((m) {
                  final on = pay == m[0];
                  return Expanded(
                    child: _tap(
                        Container(
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: on ? _ink : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                            child: Text(m[1], maxLines: 1, style: _ts(10.5, FontWeight.w800, on ? const Color(0xFFF5D58A) : _mut))), () {
                      setState(() {
                        pay = m[0];
                        if (m[0] == 'Split' && sx < 0) sxc.text = '${(tt.grand / 2).round()}';
                      });
                      _save();
                    }),
                  );
                }).toList()),
              ),
              if (pay == 'Split') ...[
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: _field(sxc, fsx, 'कैश कितना', ic: Icons.payments_outlined, kb: TextInputType.number, onCh: (v) {
                      setState(() => sx = (double.tryParse(v) ?? 0).clamp(0, tt.grand).toDouble());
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
                const SizedBox(height: 8),
                _qrBox(_upiPart, 'Bill', small: true),
              ],
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            color: Colors.white,
            child: _btn('✓ बिल बनाएँ · ${_r(tt.grand)}', _grn, Colors.white, _bill, h: 48, fs: 14.5),
          ),
        ]),
      ),
    );
  }

  Widget _upiSheet() => _sheetWrap(
        onClose: () {
          _unfocus();
          setState(() => upiAsk = false);
        },
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('दुकान की UPI ID', () {
            _unfocus();
            setState(() => upiAsk = false);
          }, sub: 'इसी पर ग्राहक का पैसा आएगा — QR इसी से बनेगा'),
          const SizedBox(height: 10),
          _field(uc, fu, 'जैसे 98110xxxxx@ybl', ic: Icons.account_balance_wallet_outlined, kb: TextInputType.emailAddress),
          const SizedBox(height: 10),
          _btn('✓ सेव करें', _ink, const Color(0xFFF5D58A), () async {
            final v = uc.text.trim().replaceAll(' ', '');
            if (!RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(v)) {
              _flash('सही UPI ID लिखें (नाम@बैंक)');
              return;
            }
            final p = await SharedPreferences.getInstance();
            await p.setString('ovUpi', v);
            await widget.queue('upi|$v');
            _unfocus();
            setState(() {
              upi = v;
              upiAsk = false;
            });
            _flash('✓ UPI सेव — ऐप में भी लग जाएगी');
          }),
        ]),
      );

  Widget _kv2(String a, String b, {Color? c}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [Text(a, style: _ts(11.5, FontWeight.w600, _mut)), const Spacer(), Text(b, style: _ts(11.5, FontWeight.w800, c ?? _ink))]),
      );

  /// तारीख़: महीने का कैलेंडर — हर दिन की बिक्री दिखती है
  DateTime calM = DateTime(DateTime.now().year, DateTime.now().month, 1);
  Map<String, double> daySale = {};
  Map<String, int> dayN = {};
  String _dk(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  String _rk(double v) => v >= 100000 ? '₹${(v / 100000).toStringAsFixed(1)}L' : (v >= 1000 ? '₹${(v / 1000).toStringAsFixed(v >= 10000 ? 0 : 1)}k' : '₹${v.round()}');

  Widget _calSheet() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sel = today.subtract(Duration(days: dd));
    final first = calM;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final lead = first.weekday % 7; // रवि = 0
    double ms = 0;
    int mn = 0;
    for (var i = 1; i <= days; i++) {
      final k = _dk(DateTime(first.year, first.month, i));
      ms += daySale[k] ?? 0;
      mn += dayN[k] ?? 0;
    }
    const mo = ['जनवरी', 'फ़रवरी', 'मार्च', 'अप्रैल', 'मई', 'जून', 'जुलाई', 'अगस्त', 'सितंबर', 'अक्टूबर', 'नवंबर', 'दिसंबर'];
    const wd = ['रवि', 'सोम', 'मंगल', 'बुध', 'गुरु', 'शुक्र', 'शनि'];
    final canNext = DateTime(first.year, first.month + 1, 1).isBefore(DateTime(today.year, today.month, 1)) || DateTime(first.year, first.month + 1, 1) == DateTime(today.year, today.month, 1);
    final canPrev = first.isAfter(DateTime(today.year - 1, today.month, 1));
    Widget nav(IconData ic, bool on, int dm) => _tap(
        Container(width: 34, height: 34, decoration: BoxDecoration(color: on ? const Color(0xFFF0E8D8) : const Color(0xFFF7F3EA), borderRadius: BorderRadius.circular(10)), child: Icon(ic, size: 20, color: on ? _ink : const Color(0xFFCFC6B4))),
        on ? () => setState(() => calM = DateTime(first.year, first.month + dm, 1)) : null);
    final cells = <Widget>[];
    for (var i = 0; i < lead; i++) {
      cells.add(const SizedBox());
    }
    for (var i = 1; i <= days; i++) {
      final d = DateTime(first.year, first.month, i);
      final fut = d.isAfter(today);
      final isT = d == today, isS = d == sel;
      final v = daySale[_dk(d)] ?? 0;
      cells.add(_tap(
          Container(
            decoration: BoxDecoration(
                color: isT ? const Color(0xFF14532D) : (fut ? const Color(0xFFF7F3EA) : Colors.white),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isS ? _org : (isT ? const Color(0xFF14532D) : _line), width: isS ? 2 : 1)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('$i', style: _ts(13, FontWeight.w900, isT ? Colors.white : (fut ? const Color(0xFFCFC6B4) : _ink))),
              Text(fut ? '' : _rk(v), style: _ts(8.5, FontWeight.w800, isT ? const Color(0xFF86EFAC) : (v > 0 ? _grn : const Color(0xFFB5A98F)))),
            ]),
          ),
          fut
              ? null
              : () {
                  if (!can('bd') && d != today) return _flash(_no);
                  setState(() {
                    dd = today.difference(d).inDays;
                    calSheet = false;
                  });
                  _save();
                  if (dd > 0) _flash('बिल ${d.day} ${mo[d.month - 1]} की तारीख़ में बनेगा');
                }));
    }
    return _sheetWrap(
      onClose: () => setState(() => calSheet = false),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          nav(Icons.chevron_left_rounded, canPrev, -1),
          Expanded(child: Text('${mo[first.month - 1]} ${first.year}', textAlign: TextAlign.center, style: _ts(16, FontWeight.w900, _ink))),
          nav(Icons.chevron_right_rounded, canNext, 1),
          const SizedBox(width: 6),
          _round(Icons.close_rounded, () => setState(() => calSheet = false), s: 34),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: _line)),
            child: Column(children: [Text('बिक्री', style: _ts(9.5, FontWeight.w800, _mut)), Text(_r(ms), style: _ts(14, FontWeight.w900, _grn))]),
          )),
          const SizedBox(width: 6),
          Expanded(
              child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: _line)),
            child: Column(children: [Text('बिल', style: _ts(9.5, FontWeight.w800, _mut)), Text('$mn', style: _ts(14, FontWeight.w900, _ink))]),
          )),
        ]),
        const SizedBox(height: 8),
        Row(children: [for (final w in wd) Expanded(child: Text(w, textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w800, _mut)))]),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          childAspectRatio: .82,
          children: cells,
        ),
        const SizedBox(height: 6),
        Text('किसी भी दिन पर दबाएँ — बिल उसी तारीख़ में बनेगा', textAlign: TextAlign.center, style: _ts(10, FontWeight.w600, _mut)),
      ]),
    );
  }

  /// ग्राहक: नाम, मोबाइल + (GST बिल के लिए) GSTIN, पता, राज्य
  Widget _custSheet() {
    final gstOn = gOpen || gc.text.trim().isNotEmpty || ac.text.trim().isNotEmpty;
    final cs0 = csEdit;
    final inter = cs0.length == 2 && _shopSt.length == 2 && cs0 != _shopSt;
    return _sheetWrap(
      onClose: () => setState(() {
        custSheet = false;
        custInv = false;
      }),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hd(custInv ? 'ग्राहक बदलें' : 'ग्राहक', () {
          _unfocus();
          setState(() {
            custSheet = false;
            custInv = false;
          });
        }, sub: 'मोबाइल लिखने से बिल सीधा उसी के WhatsApp पर जाएगा'),
        const SizedBox(height: 10),
        _field(nc, fn, 'नाम / दुकान का नाम', ic: Icons.person_outline_rounded, onCh: (_) => setState(() {})),
        const SizedBox(height: 6),
        _field(mc, fm, 'मोबाइल — 10 अंक', ic: Icons.phone_iphone_rounded, kb: TextInputType.phone, onCh: (v) {
          final m = v.replaceAll(RegExp(r'\D'), '');
          if (m.length == 10) {
            final c = _custBy(m);
            if (c != null && nc.text.trim().isEmpty) nc.text = '${c['n']}';
          }
          setState(() {});
        }),
        if (!gstOn) ..._custHints(),
        const SizedBox(height: 8),
        _tap(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(color: gstOn ? const Color(0xFFEFF6FF) : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: gstOn ? const Color(0xFFBFDBFE) : _line)),
              child: Row(children: [
                Text('🧾', style: _ts(14, FontWeight.w700, _ink)),
                const SizedBox(width: 8),
                Expanded(child: Text('GST बिल (GSTIN, पता, राज्य)', style: _ts(12.5, FontWeight.w800, _ink))),
                Icon(gstOn ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: _mut),
              ]),
            ),
            () => setState(() => gOpen = !gOpen)),
        if (gstOn) ...[
          const SizedBox(height: 6),
          _field(gc, fg, 'ग्राहक का GSTIN', ic: Icons.receipt_long_outlined, onCh: (v) {
            final g = v.trim().toUpperCase();
            if (g.length >= 2 && kStates.containsKey(g.substring(0, 2))) csEdit = g.substring(0, 2);
            setState(() {});
          }, tail: gc.text.trim().length == 15 ? Text(_gstOk(gc.text) ? '✓ सही' : '✗ गलत', style: _ts(10.5, FontWeight.w800, _gstOk(gc.text) ? _grn : const Color(0xFFDC2626))) : null),
          const SizedBox(height: 6),
          _field(ac, fa, 'पता (PIN के साथ)', ic: Icons.place_outlined),
          const SizedBox(height: 6),
          _tap(
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DCC5), width: 1.4)),
                child: Row(children: [
                  const Icon(Icons.map_outlined, size: 17, color: _mut),
                  const SizedBox(width: 6),
                  Expanded(child: Text(cs0.isEmpty ? 'राज्य चुनें' : '${kStates[cs0] ?? ''} ($cs0)', style: _ts(13, FontWeight.w700, cs0.isEmpty ? _mut : _ink))),
                  const Icon(Icons.expand_more_rounded, color: _mut),
                ]),
              ),
              () => setState(() => stSheet = true)),
          if (cs0.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: inter ? const Color(0xFFEFF6FF) : const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(11)),
              child: Text(inter ? '🚚 दूसरा राज्य — बिल पर IGST लगेगा' : '✓ अपना राज्य — CGST + SGST आधा-आधा', style: _ts(11.5, FontWeight.w800, inter ? const Color(0xFF1E3A8A) : const Color(0xFF14532D))),
            ),
        ],
        const SizedBox(height: 10),
        _btn('✓ जोड़ें', _ink, const Color(0xFFF5D58A), () {
          final m = mc.text.replaceAll(RegExp(r'\D'), '');
          if (m.isNotEmpty && m.length != 10) {
            _flash('मोबाइल 10 अंक का लिखें');
            return;
          }
          final g = gc.text.trim().toUpperCase();
          if (g.isNotEmpty && !_gstOk(g)) {
            _flash('GSTIN 15 अक्षर का सही लिखें');
            return;
          }
          _unfocus();
          if (custInv && done != null) {
            done!['cn'] = nc.text.trim();
            done!['cm'] = m;
            done!['gi'] = g;
            done!['ca'] = ac.text.trim();
            done!['cs'] = csEdit;
            wn.text = nc.text.trim();
            wc.text = m;
            widget.queue('bcu|${jsonEncode({'ts': done!['ts'], 'no': done!['no'], 'cn': done!['cn'], 'cm': m, 'gi': g, 'ca': done!['ca'], 'cs': csEdit})}');
            setState(() {
              custSheet = false;
              custInv = false;
            });
            _flash('✓ ग्राहक बदल गया');
            return;
          }
          cn = nc.text.trim();
          cm = m;
          B['gi'] = g;
          B['ca'] = ac.text.trim();
          B['cs'] = csEdit;
          _save();
          setState(() => custSheet = false);
        }),
      ]),
    );
  }

  bool _gstOk(String g) => RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$').hasMatch(g.trim().toUpperCase());

  void _openCust({bool inv = false}) {
    custInv = inv;
    final src = inv && done != null ? done! : B;
    nc.text = '${src['cn'] ?? ''}';
    mc.text = '${src['cm'] ?? ''}';
    gc.text = '${src['gi'] ?? ''}';
    ac.text = '${src['ca'] ?? ''}';
    csEdit = '${src['cs'] ?? ''}';
    gOpen = gc.text.isNotEmpty || ac.text.isNotEmpty;
    setState(() => custSheet = true);
  }

  Widget _stateSheet() => _sheetWrap(
        onClose: () => setState(() => stSheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('राज्य चुनें', () => setState(() => stSheet = false)),
          const SizedBox(height: 6),
          SizedBox(
            height: 330,
            child: ListView(children: [
              for (final e in kStates.entries)
                _tap(
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(color: csEdit == e.key ? const Color(0xFFFFF7E8) : Colors.transparent, border: const Border(bottom: BorderSide(color: Color(0xFFF5EEDF)))),
                      child: Row(children: [
                        Expanded(child: Text(e.value, style: _ts(13, FontWeight.w700, _ink))),
                        Text(e.key, style: _ts(11, FontWeight.w800, _mut)),
                        if (e.key == _shopSt) Padding(padding: const EdgeInsets.only(left: 6), child: Text('अपना', style: _ts(10, FontWeight.w800, _grn))),
                      ]),
                    ), () {
                  setState(() {
                    csEdit = e.key;
                    stSheet = false;
                  });
                }),
            ]),
          ),
        ]),
      );

  Map<String, dynamic>? _custBy(String m) {
    for (final c in custs) {
      if ('${c['m']}'.replaceAll(RegExp(r'\D'), '').endsWith(m) && m.length >= 10) return c;
    }
    return null;
  }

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
            Text('✓ पुराने ग्राहक · ${exact['n']}', style: _ts(12.5, FontWeight.w800, _ink)),
            if (due > 0) Text('⚠️ पिछला बाकी: ${_r(due)}', style: _ts(12, FontWeight.w800, const Color(0xFFDC2626))),
            if ('${exact['last'] ?? ''}'.isNotEmpty) Text('Pichhli baar: ${exact['last']}${(exact['la'] as num? ?? 0) > 0 ? ' · ${_r(exact['la'] as num)}' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _ts(10.5, FontWeight.w600, _mut)),
          ]),
        ),
      ];
    }
    if (m.length < 3 && nq.length < 2) return [];
    final hits = custs.where((c) => (m.length >= 3 && '${c['m']}'.contains(m)) || (nq.length >= 2 && '${c['n']}'.toLowerCase().contains(nq))).take(3).toList();
    return hits
        .map((c) => _tap(
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
                child: Row(children: [
                  Expanded(child: Text('${c['n']} · ${c['m']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(11.5, FontWeight.w700, _ink))),
                  if ((c['due'] as num? ?? 0) > 0) Text('बाकी ${_r(c['due'] as num)}', style: _ts(10.5, FontWeight.w800, const Color(0xFFDC2626))),
                ]),
              ),
              () {
                nc.text = '${c['n']}';
                mc.text = '${c['m']}'.replaceAll(RegExp(r'\D'), '');
                setState(() {});
              },
            ))
        .toList();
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
              Text('${_r(p.p)} · साइज़ चुनें', style: _ts(10.5, FontWeight.w600, _mut)),
            ])),
            _round(Icons.close_rounded, () => setState(() => pick = null), s: 30),
          ]),
          const SizedBox(height: 8),
          ...p.sz.map((s) {
            final key = '${p.n} · ${s['l']}';
            final stq = (s['s'] as num?)?.toInt() ?? 0;
            final on = (cart[key] ?? 0) > 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(color: on ? const Color(0xFFFFF7ED) : Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: on ? _org : _line, width: 1.5)),
              child: Row(children: [
                SizedBox(width: 44, child: Text('${s['l']}', style: _ts(14, FontWeight.w800, _ink))),
                Expanded(child: Text(stq > 0 ? '$stq बचे${(s['p'] as num? ?? 0) > 0 ? ' · ${_r(s['p'] as num)}' : ''}' : 'ख़त्म', style: _ts(10.5, FontWeight.w600, stq > 0 ? _mut : const Color(0xFFDC2626)))),
                if (stq > 0)
                  on
                      ? _step(key, big: true)
                      : _tap(
                          Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFF5B83D)]), borderRadius: BorderRadius.circular(99)),
                              child: Text('+ जोड़ें', style: _ts(11, FontWeight.w900, const Color(0xFF3B2A00)))),
                          () => _add(key, 1)),
              ]),
            );
          }),
          const SizedBox(height: 4),
          _btn('✓ हो गया', _ink, const Color(0xFFF5D58A), () => setState(() => pick = null), h: 40),
        ]),
      );

  // ---------- invoice (ऐप jaisa) ----------
  Widget _invoice() {
    Widget it(IconData ic, String t, String sub, VoidCallback f, {bool hi = false}) => _tap(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            margin: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(color: hi ? const Color(0xFFF0FDF4) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Container(width: 30, height: 30, decoration: BoxDecoration(color: hi ? const Color(0xFFDCFCE7) : const Color(0xFFF2EBDD), borderRadius: BorderRadius.circular(9)), child: Icon(ic, size: 17, color: hi ? _grn : _ink)),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: _ts(13, FontWeight.w800, _ink)),
                Text(sub, style: _ts(9.5, FontWeight.w600, _mut)),
              ])),
            ]),
          ), () {
        setState(() => ivMenu = false);
        f();
      });
    return Stack(children: [
      Positioned.fill(child: _invoiceBody()),
      if (ivMenu)
        Positioned.fill(child: GestureDetector(onTap: () => setState(() => ivMenu = false), child: Container(color: const Color(0x55000000)))),
      if (ivMenu)
        Positioned(
          right: 10,
          bottom: 66,
          width: 230,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))]),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              it(Icons.send_rounded, 'WhatsApp (photo)', 'सीधा नंबर की चैट में', _waPhoto, hi: true),
              it(Icons.print_rounded, 'प्रिंट (3 इंच / 4 इंच)', 'ऐप में प्रिंटर से', () => isStaff ? _flash('प्रिंट दुकानदार के फ़ोन से') : widget.onApp('bills:')),
              it(Icons.picture_as_pdf_outlined, 'PDF बनाएँ', 'भेजें या सेव करें', _pdf),
              it(Icons.photo_outlined, 'फ़ोटो सेव', 'गैलरी › Karo Business', _savePhoto),
              it(Icons.local_shipping_outlined, 'e-way बिल', ((done?['t'] as num?) ?? 0) >= 50000 ? '₹50,000 से ज़्यादा — ज़रूरी' : 'माल भेजने के लिए', _openEw),
              it(Icons.add_rounded, 'नया बिल', 'अगला ग्राहक', () {
                setState(() {
                  done = null;
                  paid = false;
                });
              }),
            ]),
          ),
        ),
      if (upiAsk) _upiSheet(),
      if (custSheet) _custSheet(),
      if (stSheet) _stateSheet(),
      if (shopSheet) _shopSheet(),
      if (ewSheet) _ewSheet(),
      if (flash != null)
        Positioned(
          left: 20,
          right: 20,
          top: 60,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(12)),
              child: Text(flash!, textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, Colors.white)),
            ),
          ),
        ),
    ]);
  }

  Widget _kv(String k, String v, {bool b = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(children: [Text(k, style: _ts(10.5, FontWeight.w500, const Color(0xFF555555))), const Spacer(), Text(v, style: _ts(10.5, b ? FontWeight.w800 : FontWeight.w700, Colors.black))]),
      );

  Widget _dash() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
            builder: (_, c) => Row(children: List.generate((c.maxWidth / 6).floor(), (i) => Container(width: 3, height: 1, margin: const EdgeInsets.only(right: 3), color: const Color(0xFFBBBBBB))))),
      );

  List<List<Map<String, dynamic>>> _invGroups(List<Map<String, dynamic>> it) {
    final m = <String, List<Map<String, dynamic>>>{};
    for (final e in it) {
      m.putIfAbsent(_base('${e['k']}'), () => []).add(e);
    }
    return m.values.toList();
  }

  // ---------- दुकान की जानकारी (बिल पर) ----------
  final sn = TextEditingController(), sa = TextEditingController(), sp = TextEditingController(), sg = TextEditingController();
  late final FocusNode fsn = _fnode(), fsa = _fnode(), fsp = _fnode(), fsg = _fnode();
  void _openShop() {
    if (isStaff) return _flash('दुकान की जानकारी दुकानदार बदलेंगे');
    sn.text = _sv('nm');
    sa.text = _sv('addr');
    sp.text = _sv('ph');
    sg.text = _sv('gst');
    rdEdit = -1;
    setState(() => shopSheet = true);
  }

  Widget _shopSheet() => _sheetWrap(
        onClose: () => setState(() => shopSheet = false),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _hd('बिल पर दुकान की जानकारी', () {
            _unfocus();
            setState(() => shopSheet = false);
          }, sub: 'यहाँ बदलने से हर बिल पर यही छपेगा'),
          const SizedBox(height: 10),
          _field(sn, fsn, 'दुकान का नाम', ic: Icons.storefront_outlined),
          const SizedBox(height: 6),
          _field(sa, fsa, 'पता (PIN के साथ)', ic: Icons.place_outlined),
          const SizedBox(height: 6),
          _field(sp, fsp, 'फ़ोन', ic: Icons.phone_outlined, kb: TextInputType.phone),
          const SizedBox(height: 6),
          _field(sg, fsg, 'दुकान का GSTIN (हो तो)', ic: Icons.receipt_long_outlined),
          const SizedBox(height: 10),
          Text('सामान कितने दिन में वापस ले सकते हैं?', style: _ts(11, FontWeight.w700, _mut)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final dd in [0, 3, 7, 15, 30])
              _tap(
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: (rdEdit < 0 ? _rd : rdEdit) == dd ? _ink : const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(9)),
                    child: Text(dd == 0 ? 'वापसी नहीं' : '$dd दिन', style: _ts(11.5, FontWeight.w800, (rdEdit < 0 ? _rd : rdEdit) == dd ? Colors.white : _mut)),
                  ),
                  () => setState(() => rdEdit = dd)),
          ]),
          const SizedBox(height: 10),
          _btn('✓ सेव करें', _ink, const Color(0xFFF5D58A), () async {
            final g = sg.text.trim().toUpperCase();
            if (g.isNotEmpty && !_gstOk(g)) return _flash('GSTIN 15 अक्षर का सही लिखें');
            siEd = {'nm': sn.text.trim(), 'addr': sa.text.trim(), 'ph': sp.text.trim(), 'gst': g, 'rd': rdEdit < 0 ? _rd : rdEdit};
            final p = await SharedPreferences.getInstance();
            await p.setString('ovSiEdit', jsonEncode(siEd));
            await widget.queue('si|${jsonEncode(siEd)}');
            _unfocus();
            setState(() => shopSheet = false);
            _flash('✓ दुकान की जानकारी सेव — ऐप में भी लगेगी');
          }),
        ]),
      );

  // ---------- e-way बिल ----------
  final ev = TextEditingController(), etn = TextEditingController(), eti = TextEditingController(), ed = TextEditingController();
  late final FocusNode fev = _fnode(), fetn = _fnode(), feti = _fnode(), fed = _fnode();
  int ewMode = 1; // 1 सड़क 2 रेल 3 हवाई 4 जहाज़
  void _openEw() {
    if (_sv('gst').isEmpty) return _flash('पहले दुकान का GSTIN डालें — ऊपर दुकान के नाम पर दबाएँ');
    setState(() => ewSheet = true);
  }

  String _pin(String a) => RegExp(r'\b\d{6}\b').firstMatch(a)?.group(0) ?? '';

  Future<void> _ewFile() async {
    final d = done!;
    final veh = ev.text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final km = int.tryParse(ed.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (ewMode == 1 && veh.length < 6) return _flash('गाड़ी नंबर लिखें');
    if (km <= 0) return _flash('दूरी (km) लिखें');
    final now = DateTime.now();
    final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final from = _sv('gst'), fs = from.length >= 2 ? int.tryParse(from.substring(0, 2)) ?? 0 : 0;
    final to = '${d['gi'] ?? ''}';
    final cs = '${d['cs'] ?? ''}';
    final ts = cs.length == 2 ? int.tryParse(cs) ?? fs : (to.length >= 2 ? int.tryParse(to.substring(0, 2)) ?? fs : fs);
    final gr = ((d['gr'] as num?) ?? 0).toDouble();
    final inter = ((d['ig'] as num?) ?? 0) > 0;
    final it = (d['it'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final sub = ((d['sub'] as num?) ?? 0).toDouble();
    final taxable = ((d['taxable'] as num?) ?? sub).toDouble();
    final f = sub > 0 ? taxable / sub : 1.0;
    final items = _invGroups(it).map((g) {
      final base = _base('${g.first['k']}');
      final p = _byName(base);
      final q = g.fold<double>(0, (t, e) => t + (e['q'] as num).toDouble());
      final a = g.fold<double>(0, (t, e) => t + (e['q'] as num).toDouble() * (e['u'] as num).toDouble());
      final r = gr < 0 ? (p?.g ?? 0).toDouble() : gr;
      final fd = sub > 0 ? (sub - ((d['disc'] as num?) ?? 0).toDouble()) / sub : 1.0;
      final tx = d['incl'] == true ? a * fd / (1 + r / 100) : a * fd;
      return {
        'productName': base,
        'productDesc': base,
        'hsnCode': int.tryParse(p?.hsn ?? '') ?? 0,
        'quantity': q,
        'qtyUnit': 'PCS',
        'taxableAmount': double.parse((gr < 0 ? tx : a * f).toStringAsFixed(2)),
        'sgstRate': inter ? 0 : r / 2,
        'cgstRate': inter ? 0 : r / 2,
        'igstRate': inter ? r : 0,
        'cessRate': 0,
      };
    }).toList();
    final bill = {
      'userGstin': from,
      'supplyType': 'O',
      'subSupplyType': 1,
      'docType': 'INV',
      'docNo': '${d['no']}'.replaceAll('#', ''),
      'docDate': dt,
      'fromGstin': from,
      'fromTrdName': _sv('nm'),
      'fromAddr1': _sv('addr'),
      'fromPlace': '',
      'fromPincode': int.tryParse(_pin(_sv('addr'))) ?? 0,
      'fromStateCode': fs,
      'actualFromStateCode': fs,
      'toGstin': to.isEmpty ? 'URP' : to,
      'toTrdName': '${d['cn'] ?? ''}',
      'toAddr1': '${d['ca'] ?? ''}',
      'toPlace': '',
      'toPincode': int.tryParse(_pin('${d['ca'] ?? ''}')) ?? 0,
      'toStateCode': ts,
      'actualToStateCode': ts,
      'transactionType': 1,
      'totalValue': double.parse(taxable.toStringAsFixed(2)),
      'cgstValue': double.parse(((d['cg'] as num?) ?? 0).toStringAsFixed(2)),
      'sgstValue': double.parse(((d['sg'] as num?) ?? 0).toStringAsFixed(2)),
      'igstValue': double.parse(((d['ig'] as num?) ?? 0).toStringAsFixed(2)),
      'cessValue': 0,
      'totInvValue': ((d['t'] as num?) ?? 0).toDouble(),
      'transporterId': eti.text.trim().toUpperCase(),
      'transporterName': etn.text.trim(),
      'transDocNo': '',
      'transMode': ewMode,
      'transDistance': km,
      'transDocDate': '',
      'vehicleNo': ewMode == 1 ? veh : '',
      'vehicleType': ewMode == 1 ? 'R' : '',
      'itemList': items,
    };
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/eway-${'${d['no']}'.replaceAll(RegExp(r'[^\w-]'), '')}.json');
      await file.writeAsString(jsonEncode({'version': '1.0.0621', 'billLists': [bill]}), flush: true);
      await widget.onMin?.call();
      await Future.delayed(const Duration(milliseconds: 250));
      final ok = await KoShare.share(file.path, 'application/json', text: 'e-way बिल फ़ाइल · ${d['no']}');
      if (!ok) await Share.shareXFiles([XFile(file.path, mimeType: 'application/json')]);
    } catch (_) {
      _flash('फ़ाइल नहीं बनी');
    }
  }

  Widget _ewSheet() {
    final d = done!;
    Widget seg2() => Wrap(spacing: 5, runSpacing: 5, children: [
          for (final m in [[1, '🚛 सड़क'], [2, '🚆 रेल'], [3, '✈️ हवाई'], [4, '🚢 जहाज़']])
            _tap(
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(color: ewMode == m[0] ? _ink : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: ewMode == m[0] ? _ink : const Color(0xFFE6DAC2))),
                  child: Text('${m[1]}', style: _ts(11.5, FontWeight.w800, ewMode == m[0] ? const Color(0xFFF5D58A) : _ink)),
                ),
                () => setState(() => ewMode = m[0] as int)),
        ]);
    return _sheetWrap(
      onClose: () => setState(() => ewSheet = false),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hd('e-way बिल', () {
          _unfocus();
          setState(() => ewSheet = false);
        }, sub: '${d['no']} · ${_r(d['t'] as num)}'),
        const SizedBox(height: 8),
        seg2(),
        const SizedBox(height: 8),
        if (ewMode == 1) ...[_field(ev, fev, 'गाड़ी नंबर (DL1LAB1234)', ic: Icons.local_shipping_outlined), const SizedBox(height: 6)],
        _field(etn, fetn, 'ट्रांसपोर्टर का नाम (हो तो)', ic: Icons.business_outlined),
        const SizedBox(height: 6),
        _field(eti, feti, 'ट्रांसपोर्टर ID (हो तो)', ic: Icons.badge_outlined),
        const SizedBox(height: 6),
        _field(ed, fed, 'दूरी (km)', ic: Icons.straighten_rounded, kb: TextInputType.number),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(12)),
          child: Text('बिल, GSTIN, सामान, HSN और रकम अपने आप भर जाएँगे।\nफ़ाइल को सरकारी पोर्टल (ewaybillgst.gov.in) पर "Bulk Generation" में अपलोड करें।${'${d['gi'] ?? ''}'.isEmpty ? '\nग्राहक का GSTIN नहीं है — "URP" लिखा जाएगा।' : ''}',
              style: _ts(11, FontWeight.w600, const Color(0xFF1E3A8A))),
        ),
        const SizedBox(height: 10),
        _btn('📄 e-way फ़ाइल बनाएँ (JSON)', _grn, Colors.white, _ewFile, h: 44),
        const SizedBox(height: 6),
        _btn('🌐 पोर्टल खोलें', const Color(0xFFF2EEE5), _ink, () async {
          await widget.onMin?.call();
          try {
            await AndroidIntent(action: 'action_view', data: 'https://ewaybillgst.gov.in', flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
          } catch (_) {}
        }, h: 40),
      ]),
    );
  }

  Widget _invoiceBody() {
    final d = done!;
    final it = (d['it'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    num z(String k) => (d[k] as num?) ?? 0;
    return Container(
      color: const Color(0xFFEDE6D8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 6, 10, 8),
          child: Row(children: [
            Container(width: 34, height: 34, decoration: const BoxDecoration(color: _grn, shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: Colors.white, size: 22)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('बिल बन गया! · ${_r(d['t'] as num)}', style: _ts(14.5, FontWeight.w800, _ink)),
                Text('${d['no']} · ${_payLab('${d['pay']}')} · ${(d['cn'] as String).isNotEmpty ? d['cn'] : 'ग्राहक'}', style: _ts(10.5, FontWeight.w600, const Color(0xFFB45309))),
              ]),
            ),
            _round(Icons.close_rounded, () => setState(() => done = null), s: 32),
          ]),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: RepaintBoundary(
                key: invKey,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4), boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 10, offset: Offset(0, 3))]),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _tap(
                        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Center(child: Container(width: 34, height: 34, decoration: const BoxDecoration(color: Color(0xFFF3EBDD), shape: BoxShape.circle), child: const Icon(Icons.storefront_rounded, size: 19, color: Color(0xFFB45309)))),
                          const SizedBox(height: 5),
                          Text(_sv('nm'), textAlign: TextAlign.center, style: _ts(15, FontWeight.w800, Colors.black)),
                          if (_sv('addr').isNotEmpty) Text(_sv('addr'), textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                          if (_sv('ph').isNotEmpty) Text('📞 ${_sv('ph')}', textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                          if (_sv('gst').isNotEmpty) Text('GSTIN: ${_sv('gst')}', textAlign: TextAlign.center, style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                        ]),
                        _openShop),
                    const SizedBox(height: 8),
                    Container(
                        color: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Text(_sv('gst').isNotEmpty ? 'TAX INVOICE' : 'बिल', textAlign: TextAlign.center, style: _ts(10.5, FontWeight.w800, Colors.white).copyWith(letterSpacing: 2))),
                    const SizedBox(height: 6),
                    _kv('बिल नंबर', '${d['no']}', b: true),
                    _kv('तारीख़', '${d['dt']}'),
                    _kv('पैसे', d['pay'] == 'Split' ? 'आधा कैश · आधा ऑनलाइन' : _payLab('${d['pay']}')),
                    if ('${d['cs'] ?? ''}'.length == 2) _kv('सप्लाई का राज्य', '${kStates['${d['cs']}'] ?? ''} (${d['cs']})'),
                    _dash(),
                    _tap(
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text('ग्राहक', style: _ts(9, FontWeight.w800, const Color(0xFF888888)).copyWith(letterSpacing: 1)),
                            const Spacer(),
                            Text('✏️ बदलें', style: _ts(9, FontWeight.w800, const Color(0xFFB45309))),
                          ]),
                          Text('${d['cn'] ?? ''}'.isNotEmpty ? '${d['cn']}' : 'ग्राहक', style: _ts(12.5, FontWeight.w800, Colors.black)),
                          if ('${d['cm'] ?? ''}'.isNotEmpty) Text('📱 +91 ${d['cm']}', style: _ts(10, FontWeight.w500, const Color(0xFF444444))),
                          if ('${d['gi'] ?? ''}'.isNotEmpty) Text('GSTIN: ${d['gi']}', style: _ts(10, FontWeight.w700, const Color(0xFF222222))),
                          if ('${d['ca'] ?? ''}'.isNotEmpty) Text('📍 ${d['ca']}', style: _ts(9.5, FontWeight.w500, const Color(0xFF444444))),
                        ]),
                        () => _openCust(inv: true)),
                    _dash(),
                    Row(children: [Text('सामान · मात्रा × दाम', style: _ts(9, FontWeight.w800, const Color(0xFF888888))), const Spacer(), Text('रकम', style: _ts(9, FontWeight.w800, const Color(0xFF888888)))]),
                    const SizedBox(height: 4),
                    ..._invGroups(it).map((g) {
                      final base = _base('${g.first['k']}');
                      final p = _byName(base);
                      final qq = g.fold<double>(0, (t, e) => t + (e['q'] as num).toDouble());
                      final amt = g.fold<double>(0, (t, e) => t + (e['q'] as num).toDouble() * (e['u'] as num).toDouble());
                      final us = g.map((e) => (e['u'] as num).toDouble()).toSet();
                      final sizes = g.where((e) => '${e['k']}'.contains(' · ')).map((e) => '${'${e['k']}'.split(' · ')[1]}×${_qs((e['q'] as num).toDouble())}').join(' · ');
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _thumb(p, 32, 38, r: 6),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(base, style: _ts(11, FontWeight.w800, Colors.black)),
                              if (sizes.isNotEmpty) Text('साइज़: $sizes', style: _ts(9.5, FontWeight.w600, const Color(0xFF555555))),
                              Text('${_qs(qq)} × ${us.length == 1 ? _r(us.first) : 'अलग दाम'}${(p?.hsn ?? '').isNotEmpty ? '  ·  HSN ${p!.hsn}' : ''}', style: _ts(10, FontWeight.w800, Colors.black)),
                            ]),
                          ),
                          Text(_r(amt), style: _ts(11, FontWeight.w800, Colors.black)),
                        ]),
                      );
                    }),
                    _dash(),
                    _kv('जोड़ (${_qs(z('q').toDouble())} पीस)', _r(z('sub'))),
                    if (z('disc') > 0) _kv('डिस्काउंट', '−${_r(z('disc'))}'),
                    if (z('gst') > 0) _kv('टैक्स से पहले (taxable)', _r(z('taxable'))),
                    for (final g in _gl(_byRof(d), z('ig') > 0, d['incl'] == true, ' (शामिल)')) _kv(g[0], g[1]),
                    if (z('del') > 0) _kv('डिलीवरी', '+${_r(z('del'))}'),
                    if (z('pk') > 0) _kv('पैकिंग', '+${_r(z('pk'))}'),
                    if (z('cp') > 0) _kv('कूपन ${d['cpc']}', '−${_r(z('cp'))}'),
                    const SizedBox(height: 6),
                    Container(
                      color: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Row(children: [Text('कुल', style: _ts(12, FontWeight.w800, Colors.white)), const Spacer(), Text(_r(d['t'] as num), style: _ts(14, FontWeight.w900, Colors.white))]),
                    ),
                    const SizedBox(height: 8),
                    if (d['pay'] == 'Split') _kv('कैश · ऑनलाइन', '${_r(z('cashP'))} · ${_r(z('upiP'))}'),
                    if ('${d['st'] ?? ''}'.isNotEmpty) _kv('बेचा', '${d['st']}'),
                    ...[
                      _dash(),
                      _qrBox((z('upiP') > 0 ? z('upiP') : z('t')).toDouble(), 'Bill ${d['no']}'),
                      if (paid) Padding(padding: const EdgeInsets.only(top: 4), child: Text('✅ पैसा मिल गया', textAlign: TextAlign.center, style: _ts(11, FontWeight.w800, _grn))),
                    ],
                    if (_rd > 0) _retBox(d),
                    const SizedBox(height: 8),
                    Text('धन्यवाद 🙏 फिर आइए', textAlign: TextAlign.center, style: _ts(10, FontWeight.w700, const Color(0xFF666666))),
                  ]),
                )),
          ),
        ),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(children: [
            Row(children: [
              Expanded(flex: 4, child: _field(wn, fwn, 'नाम', ic: Icons.person_outline_rounded, h: 38)),
              const SizedBox(width: 6),
              Expanded(flex: 5, child: _field(wc, fw, 'मोबाइल (WhatsApp)', ic: Icons.phone_iphone_rounded, kb: TextInputType.phone, h: 38)),
            ]),
            const SizedBox(height: 8),
            if (upi.isNotEmpty && !paid && d['pay'] != 'Cash') ...[
              _btn('✓ पैसा मिल गया', const Color(0xFFECFDF3), const Color(0xFF15803D), () => setState(() => paid = true), h: 34),
              const SizedBox(height: 6),
            ],
            Row(children: [
              Expanded(child: _btn('WhatsApp पर भेजें', _grn, Colors.white, _waPhoto, h: 46, ic: Icons.send_rounded, fs: 14.5)),
              const SizedBox(width: 6),
              _tap(
                  Container(width: 46, height: 46, decoration: BoxDecoration(color: const Color(0xFFF2EEE5), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.more_vert_rounded, size: 24, color: _ink)),
                  () => setState(() => ivMenu = true)),
            ]),
          ]),
        ),
      ]),
    );
  }
}
