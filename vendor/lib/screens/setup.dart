import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../ring.dart';
import '../bubble.dart';
import '../theme.dart';

/// Pehli baar: zaroori permissions ek-ek karke (taaki app band ho tab bhi ghanti baje)
class SetupScreen extends StatefulWidget {
  final VoidCallback onDone;
  const SetupScreen({super.key, required this.onDone});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with WidgetsBindingObserver {
  final Map<String, bool> ok = {'n': false, 'f': false, 'b': false, 'c': false, 'o': false};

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
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final n = await Ring.i.notifOk();
    final b = await Ring.i.batteryOk();
    final c = await Permission.camera.isGranted;
    final o = await Bubble.ok();
    if (!mounted) return;
    setState(() {
      ok['o'] = o;
      ok['n'] = n;
      ok['b'] = b;
      ok['c'] = c;
    });
  }

  Future<void> _ask(String k) async {
    bool r = false;
    switch (k) {
      case 'n':
        r = await Ring.i.askNotifications();
        break;
      case 'f':
        r = await Ring.i.askFullScreen();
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
    if (!mounted) return;
    setState(() => ok[k] = r || ok[k]!);
    _check();
  }

  Future<void> _done() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('setupDone', true);
    await p.setBool('online', true);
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
            : FilledButton(
                style: FilledButton.styleFrom(backgroundColor: K.ink, foregroundColor: const Color(0xFFF7D98C), padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () => _ask(k),
                child: const Text('Allow', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ok['n'] == true && ok['b'] == true;
    return Scaffold(
      backgroundColor: K.iv,
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 30), children: [
          Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.asset('assets/logo.png', width: 48, height: 48)),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Karo Business', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text('Bas 1 minute — ek baar ki setting', style: TextStyle(color: K.muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: K.ink, borderRadius: BorderRadius.circular(18)),
            child: const Text(
              '🔔 Grahak ka order, Scan & Go basket ya nayi lead aate hi ghanti bajegi — app band ho, phone lock ho tab bhi. Iske liye ye permissions chahiye:',
              style: TextStyle(color: Color(0xFFF2E6C8), height: 1.4, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 14),
          _row('n', Icons.notifications_active_outlined, 'Notification', 'Order / basket / lead ki suchna'),
          _row('f', Icons.fullscreen_rounded, 'Poori screen alert', 'Lock screen par bhi request dikhe'),
          _row('b', Icons.battery_charging_full_rounded, 'Battery: koi rok nahi', 'Phone app ko band na kare — ghanti chalti rahe'),
          _row('c', Icons.qr_code_scanner_rounded, 'Camera', 'Barcode scan, product photo, bill'),
          _row('o', Icons.bubble_chart_rounded, 'Floating button', 'Doosre ऐप par bhi 🛒 button — basket / order ki gintee'),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF0DDB0))),
            child: const Text(
              'Xiaomi / Oppo / Vivo / Realme: Settings › Apps › Karo Business › "Autostart" ON karein, aur Battery me "No restrictions" chunein.',
              style: TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF7A5B1E)),
            ),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () async {
              await Ring.i.testRingAfter(8);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('8 second me test ghanti — app band karke dekhein')));
            },
            icon: const Icon(Icons.music_note_rounded),
            label: const Text('Test ghanti bajayein'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: all ? K.green : K.ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: _done,
              child: Text(all ? 'Shuru karein ➜' : 'Baad me — abhi shuru karein', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
    );
  }
}
