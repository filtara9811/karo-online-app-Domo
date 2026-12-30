import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'catalog.dart';
import 'data.dart';
import 'ring.dart';
import 'theme.dart';
import 'screens/incoming.dart';
import 'screens/panel.dart';
import 'bubble.dart';
import 'screens/setup.dart';
import 'screens/intro.dart';
import 'screens/staff_login.dart';
import 'package:shared_preferences/shared_preferences.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
  await Catalog.load();
  await Store.i.load();
  try {
    await Ring.i.init();
  } catch (e) {
    debugPrint('ring init: $e');
  }
  final p = await SharedPreferences.getInstance();
  KaroBusiness.setupDone = p.getBool('setupDone') ?? false;
  KaroBusiness.introDone = p.getBool('introDone') ?? false;
  KaroBusiness.staffMode = p.getBool('staffMode') ?? false;
  runApp(const KaroBusiness());
}

class KaroBusiness extends StatefulWidget {
  const KaroBusiness({super.key});
  static bool setupDone = false;
  static bool introDone = false;
  static bool staffMode = false;
  @override
  State<KaroBusiness> createState() => _KaroBusinessState();
}

class _KaroBusinessState extends State<KaroBusiness> {
  @override
  void initState() {
    super.initState();
    Ring.i.opened.addListener(_openIncoming);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openIncoming());
  }

  /// Ghanti wali notification par tap → wahi request poori screen par
  Future<void> _openIncoming() async {
    final id = Ring.i.opened.value;
    if (id == null || !Store.i.joined) return;
    Ring.i.opened.value = null;
    await Store.i.refresh();
    final r = Store.i.byId(id);
    if (r == null) return; // pehle hi le li / band ho gayi
    navKey.currentState?.push(MaterialPageRoute(builder: (_) => IncomingScreen(req: r), fullscreenDialog: true));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Karo Online Business',
      debugShowCheckedModeBanner: false,
      navigatorKey: navKey,
      theme: appTheme(),
      // v1.2: poora dukaan panel (web jaisa ditto) + native ghanti. Purane native screens
      // (LoginScreen / JoinScreen / HomeScreen) code me hain, ab panel ke andar wahi sab milta hai.
      home: KaroBusiness.staffMode
          ? const StaffAppHome()
          : !KaroBusiness.introDone
          ? IntroScreen(onDone: () async {
              final p = await SharedPreferences.getInstance();
              await p.setBool('introDone', true);
              KaroBusiness.introDone = true;
              setState(() {});
            })
          : (KaroBusiness.setupDone
              ? DukaanPanel(key: DukaanPanel.gkey)
              : SetupScreen(onDone: () {
                  KaroBusiness.setupDone = true;
                  setState(() {});
                })),
    );
  }
}

/// Floating button ka alag engine (flutter_overlay_window isse chalata hai)
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BubbleApp());
}
