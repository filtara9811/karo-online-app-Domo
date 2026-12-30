import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

const kMiniUrl = 'https://filtara9811.github.io/karo-online-app-Domo/';

/// Popup ke andar wahi ऐप wali screen (chhoti) — same data, bill turant asli.
class MiniWeb extends StatefulWidget {
  final VoidCallback onClose;
  final Future<void> Function() onMin;
  final void Function(bool on) onKb;
  final VoidCallback onOldBill;
  const MiniWeb({super.key, required this.onClose, required this.onMin, required this.onKb, required this.onOldBill});
  @override
  State<MiniWeb> createState() => _MiniWebState();
}

class _MiniWebState extends State<MiniWeb> {
  late final WebViewController _c;
  bool loading = true, failed = false;

  static const _bridge = r'''
(function(){
  if(window.__miniBridge) return; window.__miniBridge=1; window.KO_BIZ=1; window.KO_MINI=1;
  var ext=function(u){ try{ KaroApp.postMessage(String(u)); }catch(e){} };
  var _o=window.open; window.open=function(u){ if(u) ext(u); return null; };
  document.addEventListener('click',function(e){
    var a=e.target.closest&&e.target.closest('a[href]'); if(!a) return;
    var h=a.getAttribute('href')||'';
    if(/^(https?:|tel:|mailto:|whatsapp:|upi:|intent:|sms:)/i.test(h)&&a.host!==location.host){ e.preventDefault(); ext(a.href); }
  },true);
  var kb=function(on){ try{ KoMini.postMessage(JSON.stringify({t:'kb',on:on})); }catch(e){} };
  document.addEventListener('focusin',function(e){ var t=e.target; if(t&&(t.tagName==='INPUT'||t.tagName==='TEXTAREA')&&!/^(checkbox|radio|button|file|date)$/i.test(t.type||'')) kb(true); },true);
  document.addEventListener('focusout',function(e){ setTimeout(function(){ var a=document.activeElement; if(!a||(a.tagName!=='INPUT'&&a.tagName!=='TEXTAREA')) kb(false); },150); },true);
  document.documentElement.classList.add('in-app');
})();
''';

  @override
  void initState() {
    super.initState();
    try {
      FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    } catch (_) {}
    final c = WebViewController(onPermissionRequest: _perm)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFBF7EF))
      ..addJavaScriptChannel('KaroApp', onMessageReceived: (m) => _ext(m.message))
      ..addJavaScriptChannel('KaroFile', onMessageReceived: (m) => _file(m.message))
      ..addJavaScriptChannel('KoBiz', onMessageReceived: (m) => _biz(m.message))
      ..addJavaScriptChannel('KoMini', onMessageReceived: (m) => _mini(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) async {
          try {
            await _c.runJavaScript(_bridge);
          } catch (_) {}
          if (mounted) setState(() => loading = false);
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && mounted) setState(() => failed = true);
        },
        onNavigationRequest: (req) {
          final u = req.url;
          if (u.startsWith(kMiniUrl) || u.startsWith('about:') || u.startsWith('data:') || u.startsWith('blob:')) return NavigationDecision.navigate;
          if (req.isMainFrame) {
            _ext(u);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ));
    final p = c.platform;
    if (p is AndroidWebViewController) p.setMediaPlaybackRequiresUserGesture(false);
    _c = c;
    c.loadRequest(Uri.parse('$kMiniUrl?app=dukaan&biz=1&mini=1&v=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'));
    Future.delayed(const Duration(seconds: 9), () {
      if (mounted && loading) setState(() => loading = false);
    });
  }

  @override
  void dispose() {
    try {
      FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    } catch (_) {}
    widget.onKb(false);
    super.dispose();
  }

  Future<void> _perm(WebViewPermissionRequest req) async {
    var ok = true;
    if (req.types.contains(WebViewPermissionResourceType.camera)) ok = (await Permission.camera.status).isGranted;
    if (req.types.contains(WebViewPermissionResourceType.microphone)) ok = ok && (await Permission.microphone.status).isGranted;
    if (ok) {
      await req.grant();
    } else {
      await req.deny();
    }
  }

  /// WhatsApp / UPI / call — pehle popup chhota, phir bahar ka ऐप
  Future<void> _ext(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await widget.onMin();
    await Future.delayed(const Duration(milliseconds: 200));
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _file(String raw) async {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final name = ('${j['name'] ?? 'bill.png'}').replaceAll(RegExp(r'[^\w.\-]'), '_');
      final bytes = base64Decode('${j['b64'] ?? ''}');
      final text = '${j['text'] ?? ''}';
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      await widget.onMin();
      await Future.delayed(const Duration(milliseconds: 200));
      await Share.shareXFiles([XFile(f.path, mimeType: '${j['mime'] ?? ''}'.isEmpty ? null : '${j['mime']}')], text: text.isEmpty ? null : text);
    } catch (_) {}
  }

  /// web ke chhote sandesh (patti ke liye data) — yahan bhi prefs me rakh lein
  Future<void> _biz(String raw) async {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final p = await SharedPreferences.getInstance();
      if (j['t'] == 'cat') await p.setString('ovCat', raw);
      if (j['t'] == 'cx') await p.setString('ovCx', raw);
      if (j['t'] == 'today') await p.setString('ovToday', jsonEncode({'d': j['d'], 's': j['s'], 'n': j['n']}));
    } catch (_) {}
  }

  void _mini(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['t'] == 'kb') widget.onKb(j['on'] == true);
      if (j['t'] == 'close') widget.onClose();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: Column(children: [
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              GestureDetector(
                onTap: widget.onClose,
                child: const Row(children: [
                  Icon(Icons.arrow_back_rounded, size: 18, color: Color(0xFF1D1A14)),
                  SizedBox(width: 4),
                  Text('Requests', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF1D1A14), decoration: TextDecoration.none)),
                ]),
              ),
              const Spacer(),
              GestureDetector(onTap: widget.onOldBill, child: const Text('Chhota bill', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8A7A5A), decoration: TextDecoration.none))),
              const SizedBox(width: 10),
              _chip('⟳', () {
                setState(() {
                  loading = true;
                  failed = false;
                });
                _c.reload();
              }),
            ]),
          ),
          Expanded(child: ClipRRect(borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)), child: WebViewWidget(controller: _c))),
        ]),
      ),
      if (loading)
        Positioned.fill(
          child: Container(
            color: const Color(0xFFFBF7EF),
            alignment: Alignment.center,
            child: const Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFEE6A0D))),
              SizedBox(height: 10),
              Text('Bill khul raha hai…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF8A7A5A), decoration: TextDecoration.none)),
            ]),
          ),
        ),
      if (failed)
        Positioned.fill(
          child: Container(
            color: const Color(0xFFFBF7EF),
            padding: const EdgeInsets.all(20),
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Internet nahi mila — popup wala chhota bill use karein', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF8A7A5A), decoration: TextDecoration.none)),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: widget.onOldBill,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(12)),
                  child: const Text('🧾 Chhota bill kholein', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }

  Widget _chip(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xCC1D1A14), borderRadius: BorderRadius.circular(15)),
          child: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
        ),
      );
}
