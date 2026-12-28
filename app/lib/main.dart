import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:smart_auth/smart_auth.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'splash.dart';
import 'patti.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Karo Online — Customer app
/// LIVE: ऐप khulte hi GitHub Pages se taaza version load hota hai — GitHub par
/// docs/ me badlav push hote hi ऐप me dikh jaata hai (APK dobara install nahi karni).
/// Net na ho to ऐप ke andar rakha offline copy (assets/web/index.html) chalta hai.
const kLiveUrl = 'https://filtara9811.github.io/karo-online-app-Domo/';

/// ऐप-के-अंदर update: GitHub Release (latest) me rakhi version.json + APK
const kRel = 'https://github.com/filtara9811/karo-online-app-Domo/releases/latest/download';
/// Floating patti (doosre ऐप ke upar) — flutter_overlay_window isi naam ka entry dhoondhta hai
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PattiApp());
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  runApp(const KaroApp());
}

class KaroApp extends StatelessWidget {
  const KaroApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Karo Online',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFFF47B20)),
      home: const WebHome(),
    );
  }
}

class WebHome extends StatefulWidget {
  const WebHome({super.key});

  @override
  State<WebHome> createState() => _WebHomeState();
}

class _WebHomeState extends State<WebHome> with WidgetsBindingObserver {
  late final WebViewController _c;
  bool _loading = true;
  bool _splashDone = false; // intro animation khatam?
  bool _offline = false;
  DateTime? _lastBack;
  DateTime _pausedAt = DateTime.now();

  // update
  int? _newBuild;
  String _newName = '';
  String _newNotes = '';
  bool _updHidden = false;
  bool _updMini = false; // X dabane par chhota bubble
  Offset? _bub; // bubble ki jagah
  bool _updOpenNotes = false;
  int? _prog; // null = download shuru nahi hua
  String _updMsg = '';

  // Prototype ke andar ye script daalte hain: window.open, WhatsApp, call, mail
  // jaise links ko phone ke apps me kholne ke liye.
  static const _bridge = r'''
(function(){
  if(window.__karoBridge) return; window.__karoBridge=1;
  var ext=function(u){ try{ KaroApp.postMessage(String(u)); }catch(e){} };
  window.open=function(u){ if(u) ext(u); return null; };
  document.addEventListener('click',function(e){
    var a=e.target.closest&&e.target.closest('a[href]'); if(!a) return;
    var h=a.getAttribute('href')||'';
    if(/^(https?:|tel:|mailto:|whatsapp:|upi:|intent:|sms:)/i.test(h)){ e.preventDefault(); ext(a.href); }
  },true);
})();
''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((p) => p.setBool('kpFg', true));
    Future.delayed(const Duration(seconds: 3), _checkUpdate);
    _voiceCh.setMethodCallHandler((c) async {
      try { await _c.runJavaScript('window.koVoiceCb&&koVoiceCb(${jsonEncode(c.method)},${jsonEncode('${c.arguments ?? ''}')})'); } catch (_) {}
      return null;
    });
    final c = WebViewController(onPermissionRequest: _onPermission)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF3ECDD))
      ..addJavaScriptChannel('KaroApp', onMessageReceived: (m) => _openExternal(m.message))
      ..addJavaScriptChannel('KaroFile', onMessageReceived: (m) => _onFile(m.message))
      ..addJavaScriptChannel('KoAuth', onMessageReceived: (m) => _onAuth(m.message))
      ..addJavaScriptChannel('KoVoice', onMessageReceived: (m) => _onVoice(m.message))
      ..addJavaScriptChannel('KoPatti', onMessageReceived: (m) => _onPatti(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) async {
          await _c.runJavaScript(_bridge);
          if (mounted) {
            final sat = MediaQuery.of(context).padding.top;
            await _c.runJavaScript("document.documentElement.style.setProperty('--sat','${sat.toStringAsFixed(1)}px');document.documentElement.classList.add('in-app');");
          }
          if (mounted) setState(() => _loading = false);
          Future.delayed(const Duration(seconds: 3), _fromPatti);
          Future.delayed(const Duration(seconds: 4), _permToWeb);
        },
        onWebResourceError: (err) {
          // live page na mile (net nahi / Pages band) to offline copy
          if ((err.isForMainFrame ?? false) && !_offline) {
            _offline = true;
            _c.loadFlutterAsset('assets/web/index.html');
          }
        },
        onHttpError: (err) {
          final code = err.response?.statusCode ?? 0;
          final url = err.request?.uri.toString() ?? '';
          if (code >= 400 && url.startsWith(kLiveUrl) && url.split('?').first == kLiveUrl && !_offline) {
            _offline = true;
            _c.loadFlutterAsset('assets/web/index.html');
          }
        },
        onNavigationRequest: (req) {
          final u = req.url;
          if (u.startsWith(kLiveUrl)) return NavigationDecision.navigate;
          if (u.startsWith('file:') || u.startsWith('about:') || u.startsWith('data:') || u.startsWith('blob:')) {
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
      // video bina tap ke chale (login, support, referral videos)
      p.setMediaPlaybackRequiresUserGesture(false);
      // photo upload (KYC, product photo) ke liye gallery / camera
      p.setOnShowFileSelector(_pickFiles);
    }
    _c = c;
    // tez khulne ke liye cache wala page; naya version aate hi page ke andar
    // "Update" button aata hai (version.json) — ek tap me taaza screens
    _startLoad(c);
  }

  // dukaan ka link (karoonline://shop/N?ref=..) → seedha wahi dukaan, poori screen
  static const _link = MethodChannel('ko/link');
  String? _shopUrl(String? s) {
    if (s == null) return null;
    final u = Uri.tryParse(s);
    if (u == null) return null;
    String? n;
    if (u.scheme == 'karoonline' && u.pathSegments.isNotEmpty) n = u.pathSegments.first;
    if (n == null && u.queryParameters['dk'] != null) n = u.queryParameters['dk'];
    final m = RegExp(r'/s/(\d+)\.html').firstMatch(u.path);
    if (m != null) n = m.group(1);
    if (n == null) return null;
    // naam wala link: karoonline://shop/riya-ladies-boutique  ya  ?dk=riya-ladies-boutique
    if (int.tryParse(n) == null) return '$kLiveUrl?dk=${Uri.encodeComponent(n)}';
    final ref = u.queryParameters['ref'];
    return '$kLiveUrl?shop=$n${ref != null ? '&ref=${Uri.encodeComponent(ref)}' : ''}';
  }

  Future<void> _startLoad(WebViewController c) async {
    String? first;
    try {
      first = _shopUrl(await _link.invokeMethod<String>('initial'));
    } catch (_) {}
    c.loadRequest(Uri.parse(first ?? kLiveUrl));
    _link.setMethodCallHandler((call) async {
      if (call.method == 'link') {
        final u = _shopUrl(call.arguments as String?);
        if (u != null) _c.loadRequest(Uri.parse(u));
      }
      return null;
    });
  }

  // QR scanner (camera) aur voice search (mic) ke liye phone se permission maang kar WebView ko dena
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ---- floating patti: web se data, ऐप band par dikhe, khulte hi chhupe ----
  bool _pAskShown = false;
  Future<void> _onPatti(String raw) async {
    try {
      final j = jsonDecode(raw);
      if (j is Map && j['t'] == 'test') {
        final p = await SharedPreferences.getInstance();
        await p.setBool('kpOn', true);
        if (!await Patti.ok()) {
          await Patti.ask();
        } else {
          await Patti.show(force: true);
          await Patti.guard(true);
          Future.delayed(const Duration(seconds: 6), Patti.hide);
        }
        Future.delayed(const Duration(seconds: 2), _permToWeb);
        return;
      }
      if (j is Map && j['t'] == 'batt') {
        try {
          await const AndroidIntent(action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS').launch();
        } catch (_) {}
        return;
      }
      if (j is Map && j['t'] == 'off') {
        final p = await SharedPreferences.getInstance();
        await p.setBool('kpOn', j['on'] == true);
        await Patti.guard(j['on'] == true);
        return;
      }
      if (j is Map && j['t'] == 'perm') {
        final p = await SharedPreferences.getInstance();
        await p.setBool('kpOn', true);
        if (!await Patti.ok()) await Patti.ask();
        Future.delayed(const Duration(seconds: 2), _permToWeb);
        return;
      }
    } catch (_) {}
    await Patti.save(raw);
    if (_pAskShown) return;
    _pAskShown = true;
    try {
      final p = await SharedPreferences.getInstance();
      if ((p.getBool('kpAsked') ?? false) || await Patti.ok()) return;
      await Future.delayed(const Duration(seconds: 25));
      if (!mounted) return;
      await _askPatti();
    } catch (_) {}
  }

  /// Patti ki anumati (doosre ऐप ke upar dikhna) — saaf samjhakar maango
  Future<void> _askPatti() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('kpAsked', true);
      await p.setInt('kpAskedAt', DateTime.now().millisecondsSinceEpoch);
      if (!mounted) return;
      final yes = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: const Color(0xFFFDFAF3),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('📺 Karo Live patti', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('Order kahan hai, OTP, aaj ke offer aur roz ka spin — phone ke kinare ek chhoti patti me, doosra ऐप chalate hue bhi. Kabhi bhi band kar sakte hain.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF6D5F43))),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
              child: const Text('Agli screen par "Karo Online" chunein aur "Doosre ऐप ke upar dikhayein / Display over other apps" ko ON karein, phir wapas aayein.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.4, fontWeight: FontWeight.w700, color: Color(0xFF9A3412))),
            ),
            const SizedBox(height: 14),
            SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEE6A0D)), onPressed: () => Navigator.pop(c, true), child: const Text('Haan, chalu karein', style: TextStyle(fontWeight: FontWeight.w800)))),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abhi nahi')),
          ]),
        ),
      );
      if (yes == true) {
        await p.setBool('kpOn', true);
        await Patti.ask();
      }
      _permToWeb();
    } catch (_) {}
  }

  Future<void> _permToWeb() async {
    try {
      final ok = await Patti.ok();
      final e = await Patti.err();
      final p = await SharedPreferences.getInstance();
      if (ok && (p.getBool('kpOn') ?? true)) Patti.guard(true);
      await _c.runJavaScript('window.koPattiPerm&&koPattiPerm(${ok ? 'true' : 'false'},${jsonEncode(e)})');
    } catch (_) {}
  }

  Future<void> _fromPatti() async {
    final t = await Patti.takeOpen();
    if (t == null || t.isEmpty) return;
    final i = t.indexOf(':');
    final k = i < 0 ? t : t.substring(0, i), id = i < 0 ? '' : t.substring(i + 1);
    try {
      await _c.runJavaScript('window.koPattiOpen&&koPattiOpen(${jsonEncode(k)},${jsonEncode(id)})');
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      SharedPreferences.getInstance().then((p) => p.setBool('kpFg', false));
      Patti.show();
    }
    if (st == AppLifecycleState.resumed) {
      SharedPreferences.getInstance().then((p) => p.setBool('kpFg', true));
      Patti.hide();
      Future.delayed(const Duration(milliseconds: 900), _fromPatti);
      Future.delayed(const Duration(milliseconds: 1500), () async {
        _permToWeb();
        try {
          final p = await SharedPreferences.getInstance();
          final at = p.getInt('kpAskedAt') ?? 0;
          if (!await Patti.ok() && (p.getBool('kpOn') ?? true) && DateTime.now().millisecondsSinceEpoch - at > 2 * 86400000) _askPatti();
        } catch (_) {}
      });
      _checkUpdate();
      // 10 minute se zyada band rahi to screens ka taaza version
      if (DateTime.now().difference(_pausedAt).inMinutes >= 10 && !_offline) {
        _c.loadRequest(Uri.parse('$kLiveUrl?v=${DateTime.now().millisecondsSinceEpoch}'),
            headers: const {'Cache-Control': 'no-cache'});
      }
    }
  }

  bool _auto = true; // naya APK aate hi apne-aap download
  Future<File> _autoFile() async => File('${(await getApplicationSupportDirectory()).path}/auto_update');
  Future<void> _loadAuto() async {
    try {
      final f = await _autoFile();
      if (await f.exists()) _auto = (await f.readAsString()).trim() != '0';
    } catch (_) {}
  }
  Future<void> _setAuto(bool v) async {
    setState(() => _auto = v);
    try {
      await (await _autoFile()).writeAsString(v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> _checkUpdate() async {
    if (_prog != null) return;
    await _loadAuto();
    try {
      final info = await PackageInfo.fromPlatform();
      final cur = int.tryParse(info.buildNumber) ?? 0;
      final r = await http
          .get(Uri.parse('$kRel/version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final nb = (j['build'] as num?)?.toInt() ?? 0;
      if (nb > cur && mounted) {
        setState(() {
          _newBuild = nb;
          _newName = '${j['name'] ?? ''}';
          _newNotes = '${j['notes'] ?? ''}';
          if (_auto) _updMini = true; // chupchap bubble me download
        });
        if (_auto) _startUpdate();
      }
    } catch (_) {}
  }

  int _got = 0;
  Future<void> _startUpdate() async {
    if (_prog != null) return;
    setState(() {
      _prog = 0;
      _updMsg = 'Download ho raha hai…';
    });
    final client = http.Client();
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/karo-online-$_newBuild.apk');
      final resp = await client.send(http.Request('GET',
          Uri.parse('$kRel/karo-online.apk?t=${DateTime.now().millisecondsSinceEpoch}')));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final total = resp.contentLength ?? 0;
      final sink = f.openWrite();
      var got = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total <= 0 && mounted && got - _got > 400000) setState(() => _got = got);
        if (total > 0 && mounted) {
          final p = (got * 100 ~/ total).clamp(0, 100).toInt();
          if (p != _prog) setState(() => _prog = p);
        }
      }
      await sink.close();
      if (!mounted) return;
      setState(() {
        _prog = 100;
        _updMsg = 'Install screen par "Update" dabayein';
      });
      final r = await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
      if (!mounted) return;
      if (r.type != ResultType.done) {
        setState(() {
          _prog = null;
          _updMsg = r.type == ResultType.permissionDenied
              ? 'Settings me "Install unknown apps" ki anumati dein, phir dobara Update dabayein'
              : 'Install nahi khula — dobara Update dabayein';
        });
      } else {
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) setState(() => _prog = null);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _prog = null;
          _updMsg = 'Update nahi ho paya — net check karke dobara try karein';
        });
      }
    } finally {
      client.close();
    }
  }

  // X ke baad: chhota sa bubble — tap = seedha update
  Widget _updateBubble() {
    final sz = MediaQuery.of(context).size;
    final pos = _bub ?? Offset(sz.width - 64, sz.height * .3);
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      child: GestureDetector(
        onTap: () => setState(() => _updMini = false), // khol kar dekhein kya badla
        onLongPress: () => setState(() => _updMini = false),
        // ungli se uthakar kahin bhi rakhein — chhodne par kinare se chipak jata hai
        onPanUpdate: (d) => setState(() => _bub = Offset(
            (pos.dx + d.delta.dx).clamp(6.0, sz.width - 56),
            (pos.dy + d.delta.dy).clamp(40.0, sz.height - 110))),
        onPanEnd: (_) => setState(() => _bub = Offset(pos.dx + 25 < sz.width / 2 ? 10 : sz.width - 60, pos.dy)),
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: _prog != null ? const Color(0xFF17130F) : const Color(0xFFF47B20),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            if (_prog != null) ...[
              SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                      value: (_prog ?? 0) > 0 ? _prog! / 100 : null,
                      strokeWidth: 3.5,
                      color: const Color(0xFFF47B20),
                      backgroundColor: Colors.white12)),
              Text('${_prog ?? 0}%', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
            ] else
              const Icon(Icons.system_update_rounded, color: Colors.white, size: 22),
            Positioned(
                right: -2,
                top: -2,
                child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                        color: const Color(0xFFEF4444), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)))),
          ]),
        ),
      ),
    );
  }

  double? _cardY;
  Widget _updateCard() {
    final busy = _prog != null;
    final sz = MediaQuery.of(context).size;
    final y = _cardY ?? sz.height - 150 - MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 12,
      right: 12,
      top: y,
      child: GestureDetector(
       onLongPress: () => setState(() => _updMini = true),
       // ungli se upar-neeche khiskayein
       onVerticalDragUpdate: (d) => setState(() => _cardY = (y + d.delta.dy).clamp(40.0, sz.height - 140)),
       child: Material(
        elevation: 12,
        borderRadius: BorderRadius.circular(22),
        color: const Color(0xFF17130F),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(children: [
            busy
                ? SizedBox(
                    width: 38,
                    height: 38,
                    child: Stack(alignment: Alignment.center, children: [
                      CircularProgressIndicator(
                          value: (_prog ?? 0) > 0 ? (_prog! / 100) : null,
                          strokeWidth: 3.5,
                          color: const Color(0xFFF47B20),
                          backgroundColor: Colors.white12),
                      Text('${_prog ?? 0}%',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                    ]))
                : Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: const Color(0xFFF47B20), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 22)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(busy ? 'Update ho raha hai · $_newName' : 'Naya update aaya hai · $_newName',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 2),
                if (_updMsg.isNotEmpty)
                  Text(busy && (_prog ?? 0) == 0 && _got > 0 ? '${(_got / 1048576).toStringAsFixed(1)} MB aa gaya…' : _updMsg,
                      style: const TextStyle(color: Color(0xFFE9D8AE), fontSize: 11.5)),
                if (_updMsg.isEmpty || busy)
                  GestureDetector(
                    onTap: () => setState(() => _updOpenNotes = !_updOpenNotes),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final n in (_newNotes.isNotEmpty ? _newNotes : 'Naye features aur sudhaar')
                          .split('\n')
                          .where((x) => x.trim().isNotEmpty)
                          .take(_updOpenNotes ? 12 : 2))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('• ${n.trim()}',
                              maxLines: _updOpenNotes ? 3 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFFE9D8AE), fontSize: 11.5)),
                        ),
                      if (!_updOpenNotes && _newNotes.split('\n').where((x) => x.trim().isNotEmpty).length > 2)
                        const Text('aur dekhein ▾', style: TextStyle(color: Color(0xFFF5A35C), fontSize: 11, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () => _setAuto(!_auto),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_auto ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
                        color: _auto ? const Color(0xFF34D399) : Colors.white38, size: 26),
                    const SizedBox(width: 4),
                    Text(_auto ? 'Auto-update ON' : 'Auto-update OFF',
                        style: TextStyle(color: _auto ? const Color(0xFF34D399) : Colors.white54, fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ]),
            ),
            if (!busy) ...[
              FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF47B20),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: _startUpdate,
                  child: const Text('Update', style: TextStyle(fontWeight: FontWeight.w800))),
            ],
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _updMini = true),
                icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20)),
          ]),
        ),
       ),
      ),
    );
  }

  /// Bolkar khojna: Android ka apna speech recognizer (WebView me web wala nahi chalta)
  static const _voiceCh = MethodChannel('ko/voice');
  Future<void> _onVoice(String m) async {
    try {
      if (m.startsWith('start')) {
        final st = await Permission.microphone.request();
        if (!st.isGranted) { await _c.runJavaScript("window.koVoiceCb&&koVoiceCb('error','perm')"); return; }
        final lang = m.contains(':') ? m.split(':')[1] : 'hi-IN';
        await _voiceCh.invokeMethod('start', {'lang': lang});
      } else if (m == 'stop') {
        await _voiceCh.invokeMethod('stop');
      } else if (m.startsWith('say:')) {
        await _voiceCh.invokeMethod('say', {'text': m.substring(4)});
      }
    } catch (_) {
      try { await _c.runJavaScript("window.koVoiceCb&&koVoiceCb('error','x')"); } catch (_) {}
    }
  }

  /// Login: SIM wala number, OTP apne-aap, Gmail chunna
  Future<void> _onAuth(String m) async {
    try {
      if (m == 'phone') {
        final r = await SmartAuth.instance.requestPhoneNumberHint();
        if (r.hasData) _authCb('phone', r.requireData);
      } else if (m == 'otp') {
        final r = await SmartAuth.instance.getSmsWithUserConsentApi();
        final code = r.hasData ? r.requireData.code : null;
        if (code != null) _authCb('otp', code);
      } else if (m == 'gmail') {
        final e = await const MethodChannel('ko/accounts').invokeMethod<String>('pick');
        if (e != null && e.isNotEmpty) _authCb('gmail', e);
      }
    } catch (_) {}
  }

  void _authCb(String k, String v) =>
      _c.runJavaScript('window.koAuthCb&&koAuthCb(${jsonEncode(k)},${jsonEncode(v)})');

  /// Web se file (bill photo / PDF / card): share = WhatsApp wagairah, save = gallery me
  Future<void> _onFile(String raw) async {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final name = ('${j['name'] ?? 'karo-online.png'}').replaceAll(RegExp(r'[^\w.\-]'), '_');
      final bytes = base64Decode('${j['b64'] ?? ''}');
      final text = '${j['text'] ?? ''}';
      final act = '${j['act'] ?? 'share'}';
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      if (act == 'save' && (name.endsWith('.png') || name.endsWith('.jpg'))) {
        try {
          if (!await Gal.hasAccess()) await Gal.requestAccess();
          await Gal.putImage(f.path, album: 'Karo Online');
          _snack('✓ Photo gallery me save ho gayi (Karo Online album)');
          return;
        } catch (_) {
          // gallery nahi mili to share sheet se save karne do
        }
      }
      await Share.shareXFiles([XFile(f.path, mimeType: '${j['mime'] ?? ''}'.isEmpty ? null : '${j['mime']}')],
          text: text.isEmpty ? null : text);
    } catch (_) {
      _snack('File bhej nahi paye — dobara try karein');
    }
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Camera / mic ki permission chahiye — Settings › Apps › Karo Online › Permissions')));
      }
    }
  }

  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    final picker = ImagePicker();
    try {
      final cam = params.isCaptureEnabled;
      final x = await picker.pickImage(
          source: cam ? ImageSource.camera : ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ye link khul nahi paya')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // pehle web ki khuli sheet / popup band karo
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Band karne ke liye dobara back dabayein'), duration: Duration(seconds: 2)),
        );
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF3ECDD),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Stack(children: [
            WebViewWidget(controller: _c),
            if (_newBuild != null && !_updHidden && _splashDone) (_updMini ? _updateBubble() : _updateCard()),
            if (!_splashDone)
              Positioned.fill(
                child: KoSplash(ready: !_loading, onDone: () => setState(() => _splashDone = true)),
              ),
          ]),
        ),
      ),
    );
  }
}
