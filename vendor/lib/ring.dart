import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bubble.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'api.dart';

/// Ghanti (ring) system
/// - Online rehne par background service har 7 second server se nayi lead dekhta hai
///   (app band ho, phone lock ho tab bhi) → full-screen alert + lagataar ghanti
/// - App khuli ho to UI khud full-screen request dikhati hai
const kRingChannel = 'karo_ring_v1';
const kOnlineChannel = 'karo_online_v1';
const kOnlineNotifId = 7;

/// Alag-alag awaaz: 'o' online order (cha-ching), 'l' quick service lead (ding-dong), 'b' Scan & Go basket (ting)
const kRingOrder = 'karo_ring_order_v1', kRingLead = 'karo_ring_lead_v1', kRingBasket = 'karo_ring_basket_v1';
String _chOf(String k) => k == 'o' ? kRingOrder : (k == 'b' ? kRingBasket : (k == 'l' ? kRingLead : kRingChannel));
String _sndOf(String k) => k == 'o' ? 'order' : (k == 'b' ? 'basket' : (k == 'l' ? 'lead' : 'ring'));

AndroidNotificationDetails ringAndroid([String k = '']) => AndroidNotificationDetails(
      _chOf(k),
      k == 'o' ? 'Naya online order' : (k == 'b' ? 'Scan & Go basket' : (k == 'l' ? 'Quick service lead' : 'Nayi request (ghanti)')),
      importance: Importance.max,
      priority: Priority.max,
      fullScreenIntent: true,
      category: AndroidNotificationCategory.call,
      visibility: NotificationVisibility.public,
      sound: RawResourceAndroidNotificationSound(_sndOf(k)),
      audioAttributesUsage: AudioAttributesUsage.alarm,
      playSound: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 800, 400, 800, 400, 800]),
      additionalFlags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT — jab tak dekhein nahi, bajti rahe
      ongoing: true,
      autoCancel: true,
      timeoutAfter: 60000,
      color: const Color(0xFFEE6A0D),
      actions: const [
        AndroidNotificationAction('acc', 'Dekhein', showsUserInterface: true, cancelNotification: true),
        AndroidNotificationAction('rej', 'Baad me', showsUserInterface: false, cancelNotification: true),
      ],
    );

/// Floating patti ke ⋮ menu se "Awaaz band" → bina awaaz (sirf vibrate ya bilkul chup)
const kQuiet = 'karo_quiet_v1', kSilent = 'karo_silent_v1';
AndroidNotificationDetails quietAndroid(bool vib) => AndroidNotificationDetails(
      vib ? kQuiet : kSilent,
      vib ? 'Nayi request (sirf vibrate)' : 'Nayi request (chup)',
      importance: Importance.high,
      priority: Priority.high,
      playSound: false,
      enableVibration: vib,
      autoCancel: true,
      timeoutAfter: 60000,
      color: const Color(0xFFEE6A0D),
    );
NotificationDetails ringFor(SharedPreferences p, String k) {
  if (p.getBool('ovMute') ?? false) return NotificationDetails(android: quietAndroid(p.getBool('ovVib') ?? true));
  return NotificationDetails(android: ringAndroid(k));
}

Future<void> createChannels(FlutterLocalNotificationsPlugin fln) async {
  final a = fln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await a?.createNotificationChannel(const AndroidNotificationChannel(kQuiet, 'Nayi request (sirf vibrate)', importance: Importance.high, playSound: false, enableVibration: true));
  await a?.createNotificationChannel(const AndroidNotificationChannel(kSilent, 'Nayi request (chup)', importance: Importance.high, playSound: false, enableVibration: false));
  await a?.createNotificationChannel(const AndroidNotificationChannel(
    kRingChannel,
    'Nayi request (ghanti)',
    description: 'Customer ki nayi request aane par ghanti bajegi',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('ring'),
    enableVibration: true,
    audioAttributesUsage: AudioAttributesUsage.alarm,
  ));
  for (final c in [
    [kRingOrder, 'Naya online order', 'Dukaan se online order — cha-ching awaaz', 'order'],
    [kRingLead, 'Quick service lead', 'Quick service ki nayi lead — ding-dong awaaz', 'lead'],
    [kRingBasket, 'Scan & Go basket', 'Counter par grahak ki basket — ting awaaz', 'basket'],
  ]) {
    await a?.createNotificationChannel(AndroidNotificationChannel(c[0], c[1],
        description: c[2], importance: Importance.max, playSound: true, sound: RawResourceAndroidNotificationSound(c[3]), enableVibration: true, audioAttributesUsage: AudioAttributesUsage.alarm));
  }
  await a?.createNotificationChannel(const AndroidNotificationChannel(
    'ko_visit',
    'Dukaan par visit',
    description: 'Koi grahak aapki dukaan ka link / QR khole to batayein',
    importance: Importance.high,
  ));
  await a?.createNotificationChannel(const AndroidNotificationChannel(
    kOnlineChannel,
    'Online status',
    description: 'Aap online hain — requests aati rahengi',
    importance: Importance.low,
    playSound: false,
  ));
}

/// ---------------- Background service (alag isolate) ----------------
@pragma('vm:entry-point')
Future<void> bgMain(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  final fln = FlutterLocalNotificationsPlugin();
  await fln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  await createChannels(fln);
  if (service is AndroidServiceInstance) {
    service.setAsForegroundService();
  }
  service.on('stop').listen((_) => service.stopSelf());

  bool first = true;
  int vt = 0;
  int st = 1;

  /// Dukaan (phone + PIN) se: online order, Scan & Go basket, staff join, nayi lead → ghanti
  Future<void> shopTick(SharedPreferences p) async {
    final ph = p.getString('shopPhone') ?? '';
    final pin = p.getString('shopPin') ?? '';
    if (ph.isEmpty || pin.isEmpty) return;
    final primed = p.getBool('shopPrimed') ?? false;
    final auth = {'p_phone': ph, 'p_pin': pin, 'p_code': null};
    Set<String> seen(String k) => (p.getStringList(k) ?? []).toSet();
    Future<void> keep(String k, Set<String> v) => p.setStringList(k, v.toList().reversed.take(300).toList());
    int open = 0;
    Future<void> ring(int id, String title, String body, String payload) => fln.show(id, title, body, ringFor(p, payload.split(':').first), payload: payload);
    final ov = <Map<String, dynamic>>[]; // floating patti ke liye: jo abhi tak dekhe/accept nahi hue
    final prog = <Map<String, dynamic>>[]; // chal rahe order (progress)
    try {
      // 1) online order + call request
      final so = seen('seenO');
      final orders = await Api.rpc('ko_shop_orders', auth) as List;
      for (final o in orders) {
        final id = '${o['id']}';
        final ost = '${o['ost'] ?? ''}'.toLowerCase();
        if (o['kind'] == 'order' && ost.isNotEmpty && ost != 'new' && !ost.contains('mana') && !RegExp(r'deliver|review|mil gaya').hasMatch(ost)) {
          final stp = ost.contains('pick') || ost.contains('way') || ost.contains('ready') || ost.contains('deliv') ? 3 : (ost.contains('pack') ? 2 : 1);
          final nd = '${o['need'] ?? ''}'.split(' · ');
          prog.add({'id': id, 't': '${o['name'] ?? 'Grahak'}', 'a': nd.length > 2 ? nd[2] : '', 'st': stp, 'l': '${o['ost']}'.replaceAll('✓ ', '')});
        }
        if (o['kind'] == 'order' && (o['ost'] == null || o['ost'] == 'new')) {
          final nd = '${o['need'] ?? ''}'.split(' · ');
          ov.add({'k': 'o', 'id': id, 't': '${o['name'] ?? 'Grahak'}', 's': nd.length > 1 ? nd[1] : '${o['svc'] ?? ''}', 'a': nd.length > 2 ? nd[2] : '', 'x': '${o['area'] ?? ''}${nd.length > 3 ? ' · ${nd[3]}' : ''}'});
        }
        if (so.add(id) && primed) {
          final need = '${o['need'] ?? ''}'.split(' · ');
          final isCall = o['kind'] == 'call';
          await ring(300000 + (o['id'] as num).toInt(), isCall ? '📞 ${o['name'] ?? 'Grahak'} call chahte hain' : '🛍️ Naya online order · ${o['name'] ?? 'Grahak'}',
              isCall ? '${o['phone'] ?? ''} · dukaan ke page se' : (need.length > 2 ? '${need[1]} · ${need[2]}' : '${o['svc'] ?? ''}'), 'o:$id');
        }
      }
      await keep('seenO', so);
      // 2) Scan & Go basket + staff join
      final sb = seen('seenB');
      final ss = seen('seenS');
      final ib = await Api.rpc('ko_sg_inbox', auth) as Map;
      for (final b in (ib['baskets'] as List? ?? [])) {
        if (b['status'] == 'sent' || b['status'] == 'seen') {
          open++;
          ov.add({'k': 'b', 'id': '${b['id']}', 't': '#${b['token']} ${b['name'] ?? 'Grahak'} ki basket', 's': '${(b['items'] as List? ?? []).length} tarah ka saaman · counter par', 'a': '₹${b['total']}', 'x': b['staff'] != null ? '👤 ${b['staff']} ne bheji' : 'Grahak counter par intezaar me'});
        }
        final id = '${b['id']}';
        if (b['status'] == 'sent' && sb.add(id) && primed) {
          await ring(400000 + (b['id'] as num).toInt(), '🛒 #${b['token']} ${b['name'] ?? 'Grahak'} ki basket counter par',
              '${(b['items'] as List? ?? []).length} tarah ka saaman · ₹${b['total']}${b['staff'] != null ? ' · 👤 ${b['staff']}' : ''}', 'b:$id');
        }
      }
      for (final s in (ib['staff'] as List? ?? [])) {
        final id = '${s['id']}';
        if (s['status'] == 'wait' && ss.add(id) && primed) {
          await fln.show(500000 + (s['id'] as num).toInt(), '👤 ${s['name']} staff ke roop me judna chahte hain', 'Tap karke Allow / Mana karein',
              const NotificationDetails(android: AndroidNotificationDetails('ko_visit', 'Dukaan par visit', importance: Importance.high, priority: Priority.high)), payload: 's:$id');
        }
      }
      await keep('seenB', sb);
      await keep('seenS', ss);
      // 3) Lead Bazar ki nayi lead (har teesri baar)
      if (st % 6 == 0 || !primed) {
        final sl = seen('seenL');
        final lb = await Api.rpc('ko_lead_bazaar_shop', {'p_phone': ph, 'p_pin': pin}) as Map;
        final lv = <Map<String, dynamic>>[];
        for (final l in (lb['leads'] as List? ?? [])) {
          final id = '${l['id']}';
          lv.add({'k': 'l', 'id': id, 't': 'Nayi lead: ${l['svc']}', 's': '${l['need'] ?? ''}', 'a': '${l['need_now'] ?? l['pool']} coin', 'x': '${l['area'] ?? ''}'});
          if (sl.add(id) && primed) {
            await ring(600000 + (l['id'] as num).toInt(), '⚡ Nayi lead: ${l['svc']}', '${l['area'] ?? ''} · ${l['need_now'] ?? l['pool']} coin', 'l:$id');
          }
        }
        await keep('seenL', sl);
        await p.setString('ovLeads', jsonEncode(lv.take(10).toList()));
      }
      try {
        ov.addAll((jsonDecode(p.getString('ovLeads') ?? '[]') as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)));
      } catch (_) {}
      await p.setString('ovItems', jsonEncode(ov.take(20).toList()));
      await p.setString('ovProg', jsonEncode(prog.take(10).toList()));
      final newOrd = orders.where((o) => o['kind'] == 'order' && (o['ost'] == null || o['ost'] == 'new')).length;
      await p.setInt('openCount', open + newOrd);
      if (!primed) await p.setBool('shopPrimed', true);
      if (service is AndroidServiceInstance) {
        service.setForegroundNotificationInfo(
          title: 'Karo Business — dukaan ONLINE hai',
          content: open > 0 ? '$open basket counter par intezaar me' : 'Order, basket ya lead aate hi ghanti bajegi',
        );
      }
    } catch (e) {
      if ('$e'.contains('PIN')) await p.remove('shopPin'); // PIN badla → baar-baar galat koshish na ho
    }
  }
  Future<void> tick() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      // Raat 9 baje: aaj ka hisaab (din me ek baar)
      try {
        final now = DateTime.now();
        final day = '${now.year}-${now.month}-${now.day}';
        if (now.hour >= 21 && now.hour < 23 && p.getString('sumDay') != day && (p.getBool('sum9') ?? true)) {
          await p.setString('sumDay', day);
          Map td = {};
          try {
            td = ((jsonDecode(p.getString('ovCx') ?? '{}') as Map)['td'] as Map?) ?? {};
          } catch (_) {}
          String rs(dynamic v) {
            final n = ((v as num?) ?? 0).round();
            return '₹${n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';
          }
          double ps = 0;
          int pn = 0;
          for (final x in (p.getStringList('ovQ') ?? []).where((x) => x.startsWith('qb|'))) {
            try {
              final j = jsonDecode(x.substring(3)) as Map;
              if (((j['dd'] as num?) ?? 0) > 0) continue;
              ps += ((j['g'] as num?) ?? 0).toDouble();
              pn++;
            } catch (_) {}
          }
          final low = <String>[];
          try {
            for (final it in ((jsonDecode(p.getString('ovCat') ?? '{}') as Map)['items'] as List? ?? [])) {
              final st = ((it as Map)['st'] as num?) ?? 0;
              if (st <= 3) low.add('${it['n']}'.split(' – ').first);
            }
          } catch (_) {}
          final s = ((td['s'] as num?) ?? 0) + ps;
          final n = ((td['n'] as num?) ?? 0) + pn;
          final body = 'Bikri ${rs(s)} · $n bill\n💵 Cash ${rs(td['cash'])} · 📲 Online ${rs(td['upi'])} · 📒 Udhaar ${rs(td['ud'])}\nMunafa ${rs(td['pr'])}'
              '${low.isNotEmpty ? '\n⚠️ Kam stock: ${low.take(4).join(', ')}${low.length > 4 ? ' +${low.length - 4}' : ''}' : ''}';
          await fln.show(
            9921,
            '📊 Aaj ka hisaab — ${rs(s)}',
            body,
            NotificationDetails(
                android: AndroidNotificationDetails('ko_sum', 'Raat ka hisaab', importance: Importance.high, priority: Priority.high, styleInformation: BigTextStyleInformation(body))),
            payload: 'sum:',
          );
        }
      } catch (_) {}
      if (!(p.getBool('online') ?? true)) return;
      // Patti ka chaukidaar: ऐप band ho aur patti Android ne hata di ho to wapas lagao (~har 30 sec)
      if (st % 4 == 0 && !(p.getBool('appFg') ?? false)) {
        try {
          await Bubble.show();
        } catch (_) {}
      }
      if (++st % 2 == 0) await shopTick(p);
      final vid = p.getString('vendorId') ?? '';
      if (vid.isEmpty) return;
      final seen = (p.getStringList('seenLeads') ?? []).toSet();
      final list = await Api.rpc('ko_inbox', {'p_vendor': vid}) as List;
      final fresh = <Map>[];
      for (final x in list) {
        final id = '${x['id']}';
        if (!seen.contains(id)) {
          seen.add(id);
          fresh.add(x as Map);
        }
      }
      if (fresh.isNotEmpty) {
        await p.setStringList('seenLeads', seen.toList().reversed.take(300).toList());
        if (!first) {
          for (final x in fresh) {
            await fln.show(
              (x['id'] as num).toInt(),
              '🔔 Nayi request: ${x['service']}',
              '${x['name']} · ${x['area'] ?? ''} · ${x['coins']} coin',
              ringFor(p, ''),
              payload: '${x['id']}',
            );
          }
          service.invoke('lead', {'id': fresh.first['id']});
        }
      }
      // koi grahak dukaan ka link / QR khole → "visit" suchna
      if (++vt % 4 == 1) {
        try {
          final last = p.getInt('lastVisit') ?? -1;
          final vs = await Api.rpc('ko_visits_new', {'p_vendor': vid, 'p_after': last < 0 ? 0 : last}) as List;
          int mx = last;
          for (final v in vs) {
            final id = (v['id'] as num).toInt();
            if (id > mx) mx = id;
            if (last >= 0) {
              await fln.show(
                200000 + id,
                v['src'] == 'watch' ? '▶ ${v['name']} ne aapki video dekhi' : ((v['n'] ?? 1) as num) > 1 ? '🔁 ${v['name']} phir aaye · ${v['n']}vi baar' : '👀 ${v['name']} ne aapki dukaan dekhi',
                '${(v['phone'] ?? '').toString().isNotEmpty ? '📞 ${v['phone']} · ' : ''}${(v['area'] ?? '').toString().isNotEmpty ? '📍 ${v['area']} · ' : ''}${v['src'] == 'qr' ? 'QR scan se aaye' : v['src'] == 'watch' ? 'Video dekhi' : 'Link se aaye'}',
                const NotificationDetails(android: AndroidNotificationDetails('ko_visit', 'Dukaan par visit', importance: Importance.high, priority: Priority.high)),
              );
            }
          }
          if (mx != last) await p.setInt('lastVisit', mx < 0 ? 0 : mx);
        } catch (_) {}
      }
      first = false;
      if (service is AndroidServiceInstance) {
        service.setForegroundNotificationInfo(
          title: 'Karo Online — aap ONLINE hain',
          content: list.isEmpty ? 'Nayi request aate hi ghanti bajegi' : '${list.length} request khuli hain — tap karke dekhein',
        );
      }
    } catch (_) {}
  }

  await tick();
  Timer.periodic(const Duration(seconds: 4), (_) => tick());
}

class Ring {
  Ring._();
  static final Ring i = Ring._();

  final fln = FlutterLocalNotificationsPlugin();

  /// Notification se app khule to yahan lead id aati hai
  final ValueNotifier<int?> opened = ValueNotifier<int?>(null);

  /// Dukaan panel ke liye: 'o:12' order, 'b:5' basket, 's:3' staff, 'l:9' lead
  final ValueNotifier<String?> openedJs = ValueNotifier<String?>(null);

  AndroidFlutterLocalNotificationsPlugin? get _a =>
      fln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    } catch (_) {}
    await fln.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) => _handle(r.payload, r.actionId),
    );
    await createChannels(fln);
    final d = await fln.getNotificationAppLaunchDetails();
    if (d != null && d.didNotificationLaunchApp) {
      _handle(d.notificationResponse?.payload, d.notificationResponse?.actionId);
    }
    await FlutterBackgroundService().configure(
      androidConfiguration: AndroidConfiguration(
        onStart: bgMain,
        autoStart: false,
        autoStartOnBoot: true,
        isForegroundMode: true,
        notificationChannelId: kOnlineChannel,
        initialNotificationTitle: 'Karo Online — aap ONLINE hain',
        initialNotificationContent: 'Nayi request aate hi ghanti bajegi',
        foregroundServiceNotificationId: kOnlineNotifId,
        foregroundServiceTypes: [AndroidForegroundType.specialUse],
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );
    FlutterBackgroundService().on('lead').listen((e) {
      final id = (e?['id'] as num?)?.toInt();
      if (id != null) leadFromBg.add(id);
    });
  }

  final StreamController<int> leadFromBg = StreamController<int>.broadcast();

  void _handle(String? payload, String? action) {
    if (payload != null && payload.contains(':') && action != 'rej') {
      openedJs.value = payload;
      return;
    }
    final id = int.tryParse(payload ?? '');
    if (id == null || action == 'rej') return;
    opened.value = id;
  }

  Future<void> stop(int leadId) => fln.cancel(leadId);

  /// Online = background service chalu
  Future<void> setOnline(bool on) async {
    final s = FlutterBackgroundService();
    try {
      if (on) {
        if (!await s.isRunning()) await s.startService();
      } else {
        s.invoke('stop');
      }
    } catch (e) {
      debugPrint('bg service: $e');
    }
  }

  /// Test: X second baad ek nakli ghanti (app band karke check karein)
  Future<bool> testRingAfter(int seconds) async {
    final when = tz.TZDateTime.now(tz.local).add(Duration(seconds: seconds));
    Future<void> go(AndroidScheduleMode m) => fln.zonedSchedule(
          999999,
          '🔔 Test: Nayi request',
          'Ghanti theek se baj rahi hai — ye sirf test hai',
          when,
          NotificationDetails(android: ringAndroid()),
          androidScheduleMode: m,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        );
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
      return true;
    } on PlatformException {
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
      return false;
    }
  }

  // ---------- Permissions ----------
  Future<bool> askNotifications() async => (await _a?.requestNotificationsPermission()) ?? true;
  Future<bool> askFullScreen() async => (await _a?.requestFullScreenIntentPermission()) ?? true;
  Future<bool> askExactAlarm() async => (await _a?.requestExactAlarmsPermission()) ?? true;
  Future<bool> askBattery() async => (await Permission.ignoreBatteryOptimizations.request()).isGranted;
  Future<bool> notifOk() async => (await _a?.areNotificationsEnabled()) ?? true;
  Future<bool> batteryOk() async => Permission.ignoreBatteryOptimizations.isGranted;
  Future<void> openSettings() => openAppSettings();
}
