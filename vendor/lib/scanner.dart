import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// फ़ोन का अपना बारकोड स्कैनर (Google ML Kit — बिना इंटरनेट)।
/// तीन काम: बिक्री (बिल में), वापसी (स्टॉक में +), सप्लायर को (स्टॉक से −)।
/// बिल का वापसी-QR (KOB|...) स्कैन हो तो पूरा बिल खोलने के लिए लौटता है।
class ScanScreen extends StatefulWidget {
  final String mode; // sale / in / out
  const ScanScreen({super.key, this.mode = 'sale'});
  @override
  State<ScanScreen> createState() => _ScanState();
}

class _Hit {
  final String key, name, size, code;
  final double price;
  final int stock;
  double q = 1;
  _Hit(this.key, this.name, this.size, this.code, this.price, this.stock);
}

class _ScanState extends State<ScanScreen> {
  static const _ink = Color(0xFF1D1A14), _gold = Color(0xFFF5D58A), _grn = Color(0xFF16A34A), _red = Color(0xFFDC2626);
  final ctl = MobileScannerController(detectionSpeed: DetectionSpeed.normal, detectionTimeoutMs: 300);
  late String mode = widget.mode;
  List items = [];
  final List<_Hit> got = [];
  String last = '';
  int lastAt = 0;
  String flash = '';
  bool flashOk = true;
  String unk = '';
  bool torch = false;
  String why = '';
  final sup = TextEditingController();

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, height: 1.25);

  @override
  void initState() {
    super.initState();
    _load();
    _whyDef();
  }

  void _whyDef() => why = mode == 'in' ? 'ग्राहक ने लौटाया' : (mode == 'out' ? 'सप्लायर को वापस' : '');

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString('ovCat') ?? '{}') as Map;
      setState(() => items = (j['items'] as List?) ?? []);
    } catch (_) {}
  }

  @override
  void dispose() {
    ctl.dispose();
    sup.dispose();
    super.dispose();
  }

  _Hit? _find(String c) {
    for (final it in items) {
      final m = it as Map;
      for (final s in (m['sz'] as List? ?? [])) {
        final z = s as Map;
        if ('${z['c']}' == c) {
          final pr = ((z['p'] as num?) ?? 0) > 0 ? (z['p'] as num).toDouble() : ((m['p'] as num?) ?? 0).toDouble();
          return _Hit('${m['n']} · ${z['l']}', '${m['n']}', '${z['l']}', c, pr, ((z['s'] as num?) ?? 0).toInt());
        }
      }
      if ((m['c'] as List? ?? []).map((e) => '$e').contains(c)) {
        return _Hit('${m['n']}', '${m['n']}', '', c, ((m['p'] as num?) ?? 0).toDouble(), ((m['st'] as num?) ?? 0).toInt());
      }
    }
    return null;
  }

  void _say(String t, bool ok) {
    setState(() {
      flash = t;
      flashOk = ok;
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && flash == t) setState(() => flash = '');
    });
  }

  void _onDetect(BarcodeCapture cap) {
    for (final b in cap.barcodes) {
      final c = (b.rawValue ?? '').trim();
      if (c.isEmpty) continue;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (c == last && now - lastAt < 1800) return; // एक चीज़ गलती से दो बार न जुड़े
      last = c;
      lastAt = now;
      _hit(c);
      return;
    }
  }

  void _hit(String c) {
    if (c.startsWith('KOB|')) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.click);
      Navigator.of(context).pop({'bill': c});
      return;
    }
    final h = _find(c.replaceAll(RegExp(r'\s'), ''));
    if (h == null) {
      HapticFeedback.vibrate();
      setState(() => unk = c);
      return;
    }
    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);
    final old = got.where((x) => x.key == h.key).toList();
    final short = h.name.split(' – ').first;
    if (old.isNotEmpty) {
      final o = old.first;
      if (mode != 'in' && o.q + 1 > o.stock) {
        _say('$short${h.size.isNotEmpty ? ' (${h.size})' : ''} — स्टॉक में सिर्फ़ ${o.stock}', false);
        return;
      }
      setState(() {
        o.q += 1;
        got.remove(o);
        got.insert(0, o);
        unk = '';
      });
    } else {
      if (mode != 'in' && h.stock <= 0) {
        _say('$short${h.size.isNotEmpty ? ' (${h.size})' : ''} — स्टॉक ख़त्म', false);
        return;
      }
      setState(() {
        got.insert(0, h);
        unk = '';
      });
    }
    _say('✓ $short${h.size.isNotEmpty ? ' · ${h.size}' : ''} जुड़ गया', true);
  }

  String _r(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';

  void _done() {
    if (got.isEmpty) return;
    if (mode == 'sale') {
      final codes = <String>[];
      for (final h in got.reversed) {
        for (var i = 0; i < h.q; i++) {
          codes.add(h.code);
        }
      }
      Navigator.of(context).pop({'mode': 'sale', 'codes': codes});
      return;
    }
    if (mode == 'out' && why == 'सप्लायर को वापस' && sup.text.trim().isEmpty) {
      _say('सप्लायर का नाम लिखें', false);
      return;
    }
    Navigator.of(context).pop({
      'mode': mode,
      'items': got.map((h) => {'n': h.key, 'q': h.q, 'pr': h.price}).toList(),
      'why': why,
      'sup': sup.text.trim(),
    });
  }

  Widget _seg() {
    const o = [
      ['sale', 'बिक्री'],
      ['in', 'वापसी (इन)'],
      ['out', 'सप्लायर को (आउट)'],
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        for (final x in o)
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() {
                mode = x[0];
                _whyDef();
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: mode == x[0] ? _gold : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                child: Text(x[1], textAlign: TextAlign.center, style: _ts(12, FontWeight.w800, mode == x[0] ? _ink : Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _pill(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(20)),
          child: Text(t, style: _ts(13, FontWeight.w800, Colors.white)),
        ),
      );

  Widget _chip(String t) => GestureDetector(
        onTap: () => setState(() => why = t),
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: why == t ? _ink : const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(9)),
          child: Text(t, style: _ts(11, FontWeight.w800, why == t ? Colors.white : const Color(0xFF6B5B3E))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    final tot = got.fold<double>(0, (t, h) => t + h.q * h.price);
    final pcs = got.fold<double>(0, (t, h) => t + h.q);
    final btn = mode == 'sale'
        ? '✓ हो गया — बिल पर जाएँ (${_r(tot)})'
        : (mode == 'in' ? '✓ स्टॉक में जोड़ें (${pcs.round()} पीस)' : '✓ स्टॉक से निकालें (${pcs.round()} पीस)');
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: MobileScanner(
            controller: ctl,
            onDetect: _onDetect,
            errorBuilder: (c, e) => Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Text('कैमरा नहीं खुला।\nफ़ोन की सेटिंग में Karo Business को कैमरा की अनुमति दें।', textAlign: TextAlign.center, style: _ts(14, FontWeight.w700, Colors.white)),
              ),
            ),
          ),
        ),
        // स्कैन का डिब्बा
        Positioned(
          left: 46,
          right: 46,
          top: pad.top + 150,
          height: 150,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: _gold, width: 3), borderRadius: BorderRadius.circular(18)),
              child: Center(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 10), color: Colors.redAccent)),
            ),
          ),
        ),
        Positioned(
          top: pad.top + 12,
          left: 14,
          right: 14,
          child: Column(children: [
            Row(children: [
              _pill('✕ बंद', () => Navigator.of(context).pop()),
              const Spacer(),
              _pill(torch ? '🔦 टॉर्च बंद' : '🔦 टॉर्च', () async {
                try {
                  await ctl.toggleTorch();
                  setState(() => torch = !torch);
                } catch (_) {
                  _say('इस फ़ोन में टॉर्च नहीं चली', false);
                }
              }),
            ]),
            const SizedBox(height: 12),
            _seg(),
          ]),
        ),
        if (flash.isNotEmpty)
          Positioned(
            top: pad.top + 316,
            left: 40,
            right: 40,
            child: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: flashOk ? _grn : _red, borderRadius: BorderRadius.circular(12)),
              child: Text(flash, textAlign: TextAlign.center, style: _ts(13, FontWeight.w800, Colors.white)),
            ),
          ),
        Positioned(left: 0, right: 0, bottom: 0, child: _sheet(btn, pad.bottom)),
      ]),
    );
  }

  Widget _sheet(String btn, double bot) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .46),
      padding: EdgeInsets.fromLTRB(14, 12, 14, 12 + bot),
      decoration: const BoxDecoration(color: Color(0xFFFBF7EE), borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (unk.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFECACA))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('बारकोड नहीं मिला', style: _ts(13, FontWeight.w800, _red)),
              Text('“$unk” किसी सामान में नहीं है।', style: _ts(11.5, FontWeight.w600, const Color(0xFF555555))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop({'newbar': unk}),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(10)),
                      child: Text('+ सामान से जोड़ें', style: _ts(12, FontWeight.w800, _gold)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => setState(() => unk = ''),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
                    decoration: BoxDecoration(color: const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(10)),
                    child: Text('छोड़ें', style: _ts(12, FontWeight.w800, _ink)),
                  ),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 8),
        ],
        Text(
            got.isEmpty
                ? (mode == 'sale'
                    ? 'बारकोड डिब्बे में लाएँ — सामान अपने आप जुड़ेगा'
                    : (mode == 'in' ? 'वापस आया सामान स्कैन करें — स्टॉक में जुड़ेगा\nबिल का वापसी-QR स्कैन करें तो पूरा बिल खुलेगा' : 'जो सामान बाहर जा रहा है उसे स्कैन करें'))
                : 'स्कैन हुआ — ${got.length} सामान',
            style: _ts(13.5, FontWeight.w800, _ink)),
        if (got.isNotEmpty)
          Flexible(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(top: 4), children: [
              for (final h in got)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEADFCA)))),
                  child: Row(children: [
                    Expanded(
                      child: Text('${h.name.split(' – ').first}${h.size.isNotEmpty ? ' · ${h.size}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12.5, FontWeight.w700, _ink)),
                    ),
                    GestureDetector(
                      onTap: () => setState(() {
                        h.q -= 1;
                        if (h.q <= 0) got.remove(h);
                      }),
                      child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.remove_rounded, size: 18)),
                    ),
                    Text('${h.q.round()}', style: _ts(13, FontWeight.w800, _ink)),
                    GestureDetector(
                      onTap: () {
                        if (mode != 'in' && h.q + 1 > h.stock) return _say('स्टॉक में सिर्फ़ ${h.stock}', false);
                        setState(() => h.q += 1);
                      },
                      child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.add_rounded, size: 18)),
                    ),
                    SizedBox(width: 64, child: Text(_r(h.q * h.price), textAlign: TextAlign.right, style: _ts(12, FontWeight.w700, const Color(0xFF6B5B3E)))),
                  ]),
                ),
            ]),
          ),
        if (mode != 'sale') ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final w in mode == 'in' ? ['ग्राहक ने लौटाया', 'नया माल आया', 'गिनती ठीक की'] : ['सप्लायर को वापस', 'ख़राब / टूटा', 'दूसरी दुकान भेजा', 'गिनती ठीक की']) _chip(w),
            ]),
          ),
          if (mode == 'out' && why == 'सप्लायर को वापस') ...[
            const SizedBox(height: 6),
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE6DAC2))),
              child: TextField(controller: sup, style: _ts(13, FontWeight.w600, _ink), decoration: const InputDecoration(border: InputBorder.none, hintText: 'सप्लायर का नाम', isDense: true)),
            ),
          ],
        ],
        const SizedBox(height: 10),
        GestureDetector(
          onTap: _done,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: got.isEmpty ? const Color(0xFFBDB5A6) : (mode == 'out' ? const Color(0xFFB45309) : _grn), borderRadius: BorderRadius.circular(14)),
            child: Text(btn, style: _ts(14.5, FontWeight.w800, Colors.white)),
          ),
        ),
      ]),
    );
  }
}
