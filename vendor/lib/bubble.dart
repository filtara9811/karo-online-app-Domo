import 'dart:async';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ring.dart';

/// Floating button: dukaandaar WhatsApp / YouTube par ho tab bhi screen par chhota 🛒 bubble.
/// Gintee = counter par intezaar wali basket + naye online order. Tap → Karo Business khule.
const kAppId = 'com.filipra.karoonline.business';
const kActivity = 'com.filipra.karoonline.karo_business.MainActivity';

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

  /// App peeche gaya → bubble dikhao (agar dukaan online aur permission hai)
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
      await FlutterOverlayWindow.showOverlay(
        height: 210,
        width: 210,
        alignment: OverlayAlignment.centerRight,
        enableDrag: true,
        positionGravity: PositionGravity.auto,
        flag: OverlayFlag.defaultFlag,
        overlayTitle: 'Karo Business',
        overlayContent: 'Dukaan online — floating button',
      );
    } catch (_) {}
  }

  /// Test: bina login bhi bubble (gintee 3) + 6 sec me test ghanti
  static Future<void> test() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('openCount', 3);
      await p.setBool('bubbleTest', true);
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
        await p.setInt('openCount', 0);
      }
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }
}

class BubbleApp extends StatelessWidget {
  const BubbleApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(debugShowCheckedModeBanner: false, home: _BubbleView());
}

class _BubbleView extends StatefulWidget {
  const _BubbleView();
  @override
  State<_BubbleView> createState() => _BubbleViewState();
}

class _BubbleViewState extends State<_BubbleView> with SingleTickerProviderStateMixin {
  int n = 0;
  Timer? t;
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _read();
    t = Timer.periodic(const Duration(seconds: 3), (_) => _read());
  }

  Future<void> _read() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final v = p.getInt('openCount') ?? 0;
      if (mounted && v != n) setState(() => n = v);
    } catch (_) {}
  }

  @override
  void dispose() {
    t?.cancel();
    pulse.dispose();
    super.dispose();
  }

  Future<void> _open() async {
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

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Center(
        child: GestureDetector(
          onTap: _open,
          child: AnimatedBuilder(
            animation: pulse,
            builder: (_, child) => Transform.scale(scale: n > 0 ? 1 + pulse.value * .08 : 1, child: child),
            child: SizedBox(
              width: 74,
              height: 74,
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: 64,
                  height: 64,
                  margin: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF14110C),
                    border: Border.all(color: const Color(0xFFF3C56B), width: 2.5),
                    boxShadow: const [BoxShadow(color: Color(0x88F59E0B), blurRadius: 14), BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 4))],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset('assets/bubble.png', fit: BoxFit.cover),
                ),
                if (n > 0)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 26),
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white, width: 2)),
                      alignment: Alignment.center,
                      child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13, decoration: TextDecoration.none)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
