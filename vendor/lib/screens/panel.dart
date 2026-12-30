import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../ring.dart';
import '../api.dart';
import '../bubble.dart';
import 'setup.dart';
import '../scanner.dart';
import '../sticker.dart';

/// Dukaan Panel — wahi poora vendor panel (POS, bill, Scan & Go, Orders, Leads, backup)
/// jo web par hai, ditto UI. Native kaam Flutter karta hai: ghanti, background service,
/// camera permission, file save/share, login session yaad rakhna.
const kPanelUrl = 'https://filtara9811.github.io/karo-online-app-Domo/';

class DukaanPanel extends StatefulWidget {
  const DukaanPanel({super.key});
  static final GlobalKey<DukaanPanelState> gkey = GlobalKey<DukaanPanelState>();
  @override
  State<DukaanPanel> createState() => DukaanPanelState();
}

class DukaanPanelState extends State<DukaanPanel> with WidgetsBindingObserver {
  late final WebViewController _c;
  bool _loading = true;
  bool _offline = false;
  DateTime? _lastBack;
  String? _pendingJs;

  static const _bridge = r'''
(function(){
  if(window.__bizBridge) return; window.__bizBridge=1; window.KO_BIZ=1;
  var ext=function(u){ try{ KaroApp.postMessage(String(u)); }catch(e){} };
  var _o=window.open; window.open=function(u){ var s=String(u||''); if(/[?&#]sg=/.test(s)&&s.indexOf(location.host)>=0){ return _o?_o.apply(window,arguments):null; } if(u) ext(u); return null; };
  document.addEventListener('click',function(e){
    var a=e.target.closest&&e.target.closest('a[href]'); if(!a) return;
    var h=a.getAttribute('href')||'';
    if(/^(https?:|tel:|mailto:|whatsapp:|upi:|intent:|sms:)/i.test(h)&&a.host!==location.host){ e.preventDefault(); ext(a.href); }
  },true);
})();
''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final c = WebViewController(onPermissionRequest: _onPermission)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF6F4EF))
      ..addJavaScriptChannel('KaroApp', onMessageReceived: (m) => _openExternal(m.message))
      ..addJavaScriptChannel('KaroFile', onMessageReceived: (m) => _onFile(m.message))
      ..addJavaScriptChannel('KoBiz', onMessageReceived: (m) => _onBiz(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (p >= 70) _ready();
        },
        onPageFinished: (_) async {
          try {
            await _c.runJavaScript(_bridge);
          } catch (_) {}
          if (mounted) {
            try {
              final sat = MediaQuery.of(context).padding.top;
              await _c.runJavaScript(
                  "document.documentElement.style.setProperty('--sat','${sat.toStringAsFixed(1)}px');document.documentElement.classList.add('in-app');");
            } catch (_) {}
          }
          _ready();
          final js = _pendingJs;
          if (js != null) {
            _pendingJs = null;
            Future.delayed(const Duration(seconds: 4), () => run(js));
          }
        },
        onWebResourceError: (e) {
          // pehli baar bina internet (koi saved copy nahi) — native screen dikhao
          if (e.isForMainFrame == true && mounted) {
            setState(() {
              _offline = true;
              _loading = false;
            });
          }
        },
        onNavigationRequest: (req) {
          final u = req.url;
          if (u.startsWith(kPanelUrl) || u.startsWith('about:') || u.startsWith('data:') || u.startsWith('blob:')) {
            return NavigationDecision.navigate;
          }
          if (req.isMainFrame) {
            _openExternal(u);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ));
    final p = c.platform;
    if (p is AndroidWebViewController) {
      p.setMediaPlaybackRequiresUserGesture(false);
      p.setOnShowFileSelector(_pickFiles);
    }
    _c = c;
    c.loadRequest(Uri.parse('$kPanelUrl?app=dukaan&biz=1&v=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'));
    Ring.i.openedJs.addListener(_fromRing);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fromRing());
    // net dheema ho tab bhi 8 second me loader hat jaye (andar web apna loading dikhata hai)
    Future.delayed(const Duration(seconds: 8), _ready);
    _boot();
  }

  void _ready() {
    if (mounted && _loading) setState(() => _loading = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Ring.i.openedJs.removeListener(_fromRing);
    super.dispose();
  }

  /// Shuru me: notification ki anumati + background service (dukaan online) chalu
  Future<void> _boot() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!await Ring.i.notifOk()) await Ring.i.askNotifications();
      if (p.getBool('online') ?? true) await Ring.i.setOnline(true);
    } catch (_) {}
    _fromPatti();
  }

  /// Floating patti par Accept / "Orders ›" → ऐप me wahi cheez kholo (aur accept pakka karo)
  Future<void> _fromPatti() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      // स्टाफ के बिल सर्वर से — दुकान के हिसाब में जोड़ो
      if (p.getBool('hasStaff') ?? false) {
        try {
          final r = await Api.rpc('ko_staff_bills_pull', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? ''});
          final l = ((r as List?) ?? []).map((b) => 'qb|${jsonEncode(b)}').toList();
          if (l.isNotEmpty) await p.setStringList('ovQ', [...(p.getStringList('ovQ') ?? []), ...l]);
        } catch (_) {}
      }
      // पहली बार स्टाफ बना हो तो सामान तुरंत भेजो
      if (p.getBool('stCatPush') ?? false) {
        try {
          final c = p.getString('ovCat');
          if (c != null) {
            await Api.rpc('ko_staff_cat_push', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? '', 'p_data': jsonDecode(c)});
            await p.remove('stCatPush');
          }
        } catch (_) {}
      }
      final q = p.getStringList('ovQ') ?? [];
      if (q.isNotEmpty) {
        await p.remove('ovQ');
        final js = "window.koBizQ&&koBizQ(${jsonEncode(q)})";
        if (_loading) {
          Future.delayed(const Duration(seconds: 6), () => run(js));
        } else {
          run(js);
        }
      }
      final t = p.getString('ovOpen');
      if (t == null || t.isEmpty) return;
      await p.remove('ovOpen');
      Ring.i.openedJs.value = t; // _fromRing isse JS chalata hai (page load ho raha ho to baad me)
    } catch (_) {}
  }

  /// Ghanti wali notification par tap → panel me wahi cheez khole (order / basket / lead)
  void _fromRing() {
    final k = Ring.i.openedJs.value;
    if (k == null) return;
    Ring.i.openedJs.value = null;
    final parts = k.split(':');
    if (parts.first == 'nscan') {
      _nativeScan(parts.length > 1 && parts[1].isNotEmpty ? parts[1] : 'sale', fromPopup: true);
      return;
    }
    if (parts.first == 'nstk') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StickerScreen()));
      return;
    }
    final js = "window.koBizOpen&&koBizOpen(${jsonEncode(parts.first)},${jsonEncode(parts.length > 1 ? parts[1] : '')})";
    if (_loading) {
      _pendingJs = js;
    } else {
      run(js);
    }
  }

  bool _scanOpen = false;

  Future<void> _runReady(String js) async {
    for (var i = 0; i < 40 && _loading; i++) {
      await Future.delayed(const Duration(milliseconds: 250));
    }
    await run(js);
  }

  /// फ़ोन का अपना स्कैनर खोलें; नतीजा popup या ऐप (web) में भेजें
  Future<void> _nativeScan(String mode, {bool fromPopup = false}) async {
    if (_scanOpen || !mounted) return;
    _scanOpen = true;
    final ok = (await Permission.camera.request()).isGranted;
    if (!ok) {
      _scanOpen = false;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('स्कैन के लिए कैमरा की अनुमति दें')));
      return;
    }
    if (!mounted) return;
    final r = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => ScanScreen(mode: mode)));
    _scanOpen = false;
    final p = await SharedPreferences.getInstance();
    Future<void> back() async {
      await p.setBool('ovBillOn', true);
      try {
        if (await Bubble.ok()) await Bubble.show();
      } catch (_) {}
      SystemNavigator.pop();
    }

    if (r == null) {
      if (fromPopup) await back();
      return;
    }
    if (r['bill'] != null) {
      _runReady("window.koBillRet&&koBillRet(${jsonEncode(r['bill'])})");
      return;
    }
    if (r['newbar'] != null) {
      _runReady("window.koNewBar&&koNewBar(${jsonEncode(r['newbar'])})");
      return;
    }
    if (r['mode'] == 'sale') {
      final codes = (r['codes'] as List).map((e) => '$e').toList();
      if (fromPopup) {
        final l = (p.getStringList('ovScan') ?? []).toList()..addAll(codes);
        await p.setStringList('ovScan', l);
        await back();
      } else {
        _runReady("window.koScanSale&&koScanSale(${jsonEncode(codes)})");
      }
      return;
    }
    _runReady("window.koStockMove&&koStockMove(${jsonEncode(r)})");
  }

  Future<void> run(String js) async {
    try {
      await _c.runJavaScript(js);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      SharedPreferences.getInstance().then((p) => p.setBool('appFg', true));
      Bubble.hide();
      run("window.koMiniChk&&koMiniChk()");
      run("window.sgRefresh&&sgRefresh()");
      _fromPatti();
    } else if (s == AppLifecycleState.paused) {
      SharedPreferences.getInstance().then((p) => p.setBool('appFg', false));
      Bubble.show();
    }
  }

  /// Web se: login session (phone + PIN) → background ghanti isi se chalti hai
  Future<void> _onBiz(String raw) async {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final p = await SharedPreferences.getInstance();
      if (j['t'] == 'sess') {
        final ph = '${j['phone'] ?? ''}';
        final pin = '${j['pin'] ?? ''}';
        final old = p.getString('shopPhone') ?? '';
        if (ph.isEmpty) {
          await p.remove('shopPhone');
          await p.remove('shopPin');
          return;
        }
        await p.setString('shopPhone', ph);
        await p.setString('shopPin', pin);
        await p.setString('shopName', '${j['name'] ?? ''}');
        if (old != ph) await p.setBool('shopPrimed', false);
        if (p.getBool('online') ?? true) await Ring.i.setOnline(true);
      } else if (j['t'] == 'online') {
        final on = j['on'] == true;
        await p.setBool('online', on);
        await Ring.i.setOnline(on);
      } else if (j['t'] == 'bubble') {
        final on = j['on'] == true;
        await p.setBool('bubble', on);
        if (on && !await Bubble.ok()) await Bubble.ask();
      } else if (j['t'] == 'reqs') {
        await p.setString('ovReq', raw);
        await p.setBool('ovMute', j['snd'] == false);
      } else if (j['t'] == 'cx') {
        await p.setString('ovCx', raw);
        final u = '${j['upi'] ?? ''}';
        if (u.contains('@')) await p.setString('ovUpi', u);
        // staff ki roz ki bikri — mahine ka commission isi se
        try {
          final n = DateTime.now();
          final day = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
          final h = Map<String, dynamic>.from(jsonDecode(p.getString('ovStaffHist') ?? '{}') as Map);
          h[day] = (j['td'] as Map?)?['sts'] ?? {};
          final old = n.subtract(const Duration(days: 70));
          h.removeWhere((k, _) => (DateTime.tryParse(k) ?? n).isBefore(old));
          await p.setString('ovStaffHist', jsonEncode(h));
        } catch (_) {}
      } else if (j['t'] == 'upi') {
        final u = '${j['id'] ?? ''}';
        if (u.contains('@')) await p.setString('ovUpi', u);
      } else if (j['t'] == 'cat') {
        await p.setString('ovCat', raw);
        // स्टाफ के फ़ोन के लिए सामान (खरीद दाम सर्वर पर हट जाता है)
        if (p.getBool('hasStaff') ?? false) {
          try {
            await Api.rpc('ko_staff_cat_push', {'p_phone': p.getString('shopPhone') ?? '', 'p_pin': p.getString('shopPin') ?? '', 'p_data': j});
          } catch (_) {}
        }
      } else if (j['t'] == 'nscan') {
        _nativeScan('${j['m'] ?? 'sale'}');
      } else if (j['t'] == 'nstk') {
        if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StickerScreen()));
      } else if (j['t'] == 'scan') {
        final l = (p.getStringList('ovScan') ?? []).toList()..add('${j['c'] ?? ''}');
        await p.setStringList('ovScan', l);
      } else if (j['t'] == 'back') {
        await p.setBool('ovBillOn', true);
        SystemNavigator.pop();
      } else if (j['t'] == 'slots') {
        await p.setString('ovSlots', raw);
      } else if (j['t'] == 'today') {
        await p.setString('ovToday', jsonEncode({'d': j['d'], 's': j['s'], 'n': j['n']}));
      } else if (j['t'] == 'setup') {
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute(builder: (ctx) => SetupScreen(onDone: () => Navigator.of(ctx).pop(), again: true)));
        }
      } else if (j['t'] == 'bubbletest') {
        await Bubble.test();
        _snack('Ab Home button dabayein — floating 🛒 button dikhega, 6 second me ghanti bhi');
      } else if (j['t'] == 'test') {
        await Ring.i.testRingAfter(5);
        _snack('5 second me test ghanti bajegi — app band karke dekhein');
      }
    } catch (_) {}
  }

  /// Web se file (bill / QR / label PDF) → share sheet (WhatsApp, Files, Gallery)
  Future<void> _onFile(String raw) async {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final name = ('${j['name'] ?? 'karo-business.png'}').replaceAll(RegExp(r'[^\w.\-]'), '_');
      final bytes = base64Decode('${j['b64'] ?? ''}');
      final text = '${j['text'] ?? ''}';
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(f.path, mimeType: '${j['mime'] ?? ''}'.isEmpty ? null : '${j['mime']}')],
          text: text.isEmpty ? null : text);
    } catch (_) {
      _snack('File bhej nahi paye — dobara try karein');
    }
  }

  Future<void> _onPermission(WebViewPermissionRequest req) async {
    var ok = true;
    if (req.types.contains(WebViewPermissionResourceType.camera)) {
      ok = (await Permission.camera.request()).isGranted && ok;
    }
    if (req.types.contains(WebViewPermissionResourceType.microphone)) {
      ok = (await Permission.microphone.request()).isGranted && ok;
    }
    if (ok) {
      await req.grant();
    } else {
      await req.deny();
      _snack('Camera ki permission chahiye — Settings › Apps › Karo Business › Permissions');
    }
  }

  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    try {
      final x = await ImagePicker().pickImage(
          source: params.isCaptureEnabled ? ImageSource.camera : ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
      if (x == null) return [];
      return [Uri.file(x.path).toString()];
    } catch (_) {
      return [];
    }
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      _snack('Ye link khul nahi paya');
    }
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          try {
            final r = await _c.runJavaScriptReturningResult('window.karoBack ? window.karoBack() : "none"');
            if ('$r'.contains('closed')) return;
          } catch (_) {}
          if (!mounted) return;
          final now = DateTime.now();
          if (_lastBack != null && now.difference(_lastBack!) < const Duration(seconds: 2)) {
            SystemNavigator.pop();
            return;
          }
          _lastBack = now;
          _snack('Band karne ke liye dobara back dabayein — ghanti chalu rahegi');
        },
        child: Scaffold(
          backgroundColor: const Color(0xFFF6F4EF),
          body: Stack(children: [
            WebViewWidget(controller: _c),
            if (_offline)
              Container(
                color: const Color(0xFFF6F4EF),
                padding: const EdgeInsets.all(28),
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.wifi_off_rounded, size: 52, color: Color(0xFFB7791F)),
                  const SizedBox(height: 12),
                  const Text('Internet nahi hai', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1D1A14))),
                  const SizedBox(height: 6),
                  const Text('Billing bina internet chalti hai — popup me bill banayein. Net aate hi sab jud jayega.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF8A7A5A), height: 1.4)),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: () async {
                        final p = await SharedPreferences.getInstance();
                        await p.setBool('ovBillOn', true);
                        if (!await Bubble.ok()) {
                          await Bubble.ask();
                          return;
                        }
                        await Bubble.show();
                        SystemNavigator.pop();
                      },
                      icon: const Icon(Icons.receipt_long_rounded),
                      label: const Text('Bill banayein (bina internet)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _offline = false;
                        _loading = true;
                      });
                      _c.loadRequest(Uri.parse('$kPanelUrl?app=dukaan&biz=1&v=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'));
                    },
                    child: const Text('⟳ Dobara try karein', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1D1A14))),
                  ),
                ]),
              ),
            if (_loading)
              Container(
                color: const Color(0xFFF6F4EF),
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset('assets/logo.png', width: 84, height: 84)),
                  const SizedBox(height: 16),
                  const Text('Karo Business', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1D1A14))),
                  const SizedBox(height: 6),
                  const Text('Dukaan khul rahi hai…', style: TextStyle(color: Color(0xFF8A7A5A))),
                  const SizedBox(height: 18),
                  const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: Color(0xFFE9B04A))),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
