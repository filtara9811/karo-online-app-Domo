import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../ring.dart';
import '../bubble.dart';
import '../theme.dart';
import 'staff_login.dart';

/// Zaroori permissions — ek tap me sab ("Sab Allow karein"), ya ek-ek karke.
/// Notification ke bina ghanti nahi bajti, isliye uske bina ye screen agli baar phir aati hai.
class SetupScreen extends StatefulWidget {
  final VoidCallback onDone;
  final bool again;
  const SetupScreen({super.key, required this.onDone, this.again = false});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with WidgetsBindingObserver {
  final Map<String, bool> ok = {'n': false, 'f': false, 'b': false, 'c': false, 'o': false};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Bubble.hide();
      _check();
    } else if (s == AppLifecycleState.paused) {
      Bubble.show();
    }
  }

  Future<void> _check() async {
    final n = await Ring.i.notifOk();
    final b = await Ring.i.batteryOk();
    final c = await Permission.camera.isGranted;
    final o = await Bubble.ok();
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      ok['n'] = n;
      ok['b'] = b;
      ok['c'] = c;
      ok['o'] = o;
      ok['f'] = p.getBool('fsAsked') ?? false;
    });
  }

  Future<bool> _ask(String k) async {
    bool r = false;
    switch (k) {
      case 'n':
        r = await Ring.i.askNotifications();
        break;
      case 'f':
        await Ring.i.askFullScreen();
        await (await SharedPreferences.getInstance()).setBool('fsAsked', true);
        r = true;
        break;
      case 'b':
        r = await Ring.i.askBattery();
        break;
      case 'c':
        r = (await Permission.camera.request()).isGranted;
        break;
      case 'o':
        r = await Bubble.ask();
        break;
    }
    if (mounted) setState(() => ok[k] = r || ok[k]!);
    return r;
  }

  /// Ek ke baad ek sab permission
  Future<void> _all() async {
    if (busy) return;
    setState(() => busy = true);
    for (final k in ['n', 'f', 'b', 'c', 'o']) {
      if (ok[k] == true) continue;
      await _ask(k);
      await Future.delayed(const Duration(milliseconds: 400));
    }
    await _check();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _done() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('setupDone', ok['n'] == true);
    await p.setBool('online', true);
    await Ring.i.setOnline(true); // background service turant — "Karo Business ONLINE" notification
    widget.onDone();
  }

  Widget _row(String k, IconData ic, String t, String sub) {
    final on = ok[k] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? K.green.withValues(alpha: .4) : K.line)),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: on ? K.green.withValues(alpha: .12) : K.iv, borderRadius: BorderRadius.circular(14)),
          child: Icon(on ? Icons.check_rounded : ic, color: on ? K.green : K.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(sub, style: const TextStyle(color: K.muted, fontSize: 12.5)),
          ]),
        ),
        const SizedBox(width: 8),
        on
            ? const Text('✓ Chalu', style: TextStyle(color: K.green, fontWeight: FontWeight.w800))
            : OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: K.ink, padding: const EdgeInsets.symmetric(horizontal: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () => _ask(k),
                child: const Text('Allow', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ok.values.every((v) => v);
    final must = ok['n'] == true;
    return Scaffold(
      backgroundColor: K.iv,
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 30), children: [
          Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.asset('assets/logo.png', width: 52, height: 52)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.again ? 'Ghanti aur floating button' : 'Karo Business', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text(widget.again ? 'Settings aur test' : 'Bas 1 minute — ek baar ki setting', style: const TextStyle(color: K.muted)),
              ]),
            ),
            if (widget.again) IconButton(onPressed: widget.onDone, icon: const Icon(Icons.close_rounded)),
          ]),
          if (!widget.again) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StaffLoginScreen())),
              icon: const Icon(Icons.badge_outlined),
              label: const Text('मैं स्टाफ हूँ — लॉगिन करें', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: K.ink, borderRadius: BorderRadius.circular(18)),
            child: const Text(
              '🔔 Order, Scan & Go basket ya nayi lead aate hi ghanti bajegi — ऐप band ho, phone lock ho tab bhi. Upar "Karo Business ONLINE" ki pakki notification rahegi.',
              style: TextStyle(color: Color(0xFFF2E6C8), height: 1.4, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
          if (!all)
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: K.green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: busy ? null : _all,
                icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.verified_user_rounded),
                label: const Text('Sab Allow karein (1 tap)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              ),
            ),
          const SizedBox(height: 12),
          _row('n', Icons.notifications_active_outlined, 'Notification', 'Order / basket / lead ki suchna — zaroori'),
          _row('f', Icons.fullscreen_rounded, 'Poori screen alert', 'Lock screen par bhi request dikhe'),
          _row('b', Icons.battery_charging_full_rounded, 'Battery: koi rok nahi', 'Phone ऐप ko band na kare — ghanti chalti rahe'),
          _row('c', Icons.qr_code_scanner_rounded, 'Camera', 'Barcode scan, product photo, bill'),
          _row('o', Icons.bubble_chart_rounded, 'Floating button', 'Doosre ऐप par bhi 🛒 button — basket / order ki gintee'),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF0DDB0))),
            child: const Text(
              'Xiaomi / Redmi / Oppo / Vivo / Realme: Settings › Apps › Karo Business › "Autostart" ON, Battery me "No restrictions", aur "Display pop-up windows while running in background" ON karein.',
              style: TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF7A5B1E)),
            ),
          ),
          const SizedBox(height: 12),
          const Text('  TEST KAREIN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: K.muted, letterSpacing: .8)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () async {
                  await Ring.i.testRingAfter(8);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('8 second me test ghanti — ऐप band ya phone lock karke dekhein')));
                },
                icon: const Icon(Icons.music_note_rounded),
                label: const Text('Ghanti', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () async {
                  await Bubble.test();
                  await _check();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      duration: Duration(seconds: 5), content: Text('Ab Home button dabayein — kinare par 🛒 button (gintee 3) dikhega, 6 sec me ghanti bhi bajegi')));
                },
                icon: const Icon(Icons.bubble_chart_rounded),
                label: const Text('Floating button', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          SizedBox(
            height: 54,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: must ? K.ink : K.muted, foregroundColor: const Color(0xFFF7D98C), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: _done,
              child: Text(widget.again ? 'Ho gaya' : (must ? 'Shuru karein ➜' : 'Baad me (ghanti band rahegi)'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
    );
  }
}
