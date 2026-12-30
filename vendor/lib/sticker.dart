import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// बारकोड स्टिकर छापना — हर साइज़ का अपना बारकोड, नाम, साइज़ और दाम के साथ।
class StickerScreen extends StatefulWidget {
  const StickerScreen({super.key});
  @override
  State<StickerScreen> createState() => _StkState();
}

class _Row {
  final String name, size, code;
  final double price;
  final int stock;
  int q = 0;
  _Row(this.name, this.size, this.code, this.price, this.stock);
}

class _StkState extends State<StickerScreen> {
  static const _ink = Color(0xFF1D1A14), _gold = Color(0xFFF5D58A), _grn = Color(0xFF16A34A), _mut = Color(0xFF8A7A5A), _bg = Color(0xFFF7F2E8);
  final List<_Row> rows = [];
  String shop = '', q = '';
  int fmt = 0; // 0 = 50×25 रोल, 1 = 38×25 रोल, 2 = A4 शीट (3×8)
  bool showPrice = true, showShop = true, busy = false;

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, height: 1.25);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString('ovCat') ?? '{}') as Map;
      shop = '${(j['si'] as Map?)?['nm'] ?? j['shop'] ?? ''}';
      for (final it in (j['items'] as List? ?? [])) {
        final m = it as Map;
        final sz = (m['sz'] as List? ?? []);
        final base = ((m['p'] as num?) ?? 0).toDouble();
        if (sz.isNotEmpty) {
          for (final s in sz) {
            final z = s as Map;
            final pr = ((z['p'] as num?) ?? 0) > 0 ? (z['p'] as num).toDouble() : base;
            rows.add(_Row('${m['n']}', '${z['l']}', '${z['c']}', pr, ((z['s'] as num?) ?? 0).toInt()));
          }
        } else {
          final cs = (m['c'] as List? ?? []);
          if (cs.isEmpty) continue;
          rows.add(_Row('${m['n']}', '', '${cs.first}', base, ((m['st'] as num?) ?? 0).toInt()));
        }
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  String _r(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';

  int get _total => rows.fold(0, (t, r) => t + r.q);

  pw.Widget _label(pw.Font f, _Row r, double w, double h) {
    final ean = RegExp(r'^\d{13}$').hasMatch(r.code);
    final nm = r.name.split(' – ').first;
    return pw.Container(
      width: w,
      height: h,
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        if (showShop && shop.isNotEmpty) pw.Text(shop, maxLines: 1, style: pw.TextStyle(font: f, fontSize: 5.5)),
        pw.Text(nm, maxLines: 1, style: pw.TextStyle(font: f, fontSize: 7)),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
          if (r.size.isNotEmpty) pw.Text('Size ${r.size}', style: pw.TextStyle(font: f, fontSize: 7.5)),
          if (r.size.isNotEmpty && showPrice) pw.SizedBox(width: 6),
          if (showPrice) pw.Text(_r(r.price), style: pw.TextStyle(font: f, fontSize: 8.5)),
        ]),
        pw.Expanded(
          child: pw.BarcodeWidget(
            barcode: ean ? pw.Barcode.ean13() : pw.Barcode.code128(),
            data: r.code,
            drawText: true,
            textStyle: pw.TextStyle(font: f, fontSize: 6),
          ),
        ),
      ]),
    );
  }

  Future<void> _print() async {
    final list = <_Row>[];
    for (final r in rows) {
      for (var i = 0; i < r.q; i++) {
        list.add(r);
      }
    }
    if (list.isEmpty) return;
    setState(() => busy = true);
    try {
      final fd = await rootBundle.load('assets/fonts/FreeSansBold.ttf');
      final f = pw.Font.ttf(fd);
      final doc = pw.Document();
      const mm = PdfPageFormat.mm;
      if (fmt == 2) {
        // A4 शीट: 3 कॉलम × 8 लाइन (70×37 मिमी)
        const per = 24;
        for (var s = 0; s < list.length; s += per) {
          final part = list.sublist(s, (s + per).clamp(0, list.length));
          doc.addPage(pw.Page(
            pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 0, marginRight: 0, marginTop: 0, marginBottom: 0),
            build: (_) => pw.Wrap(children: [for (final r in part) pw.Padding(padding: const pw.EdgeInsets.all(2 * mm), child: _label(f, r, 66 * mm, 33 * mm))]),
          ));
        }
      } else {
        final w = (fmt == 0 ? 50 : 38) * mm, h = 25 * mm;
        for (final r in list) {
          doc.addPage(pw.Page(pageFormat: PdfPageFormat(w, h, marginAll: 0), build: (_) => _label(f, r, w, h)));
        }
      }
      await Printing.layoutPdf(name: 'Barcode-stickers', onLayout: (_) async => doc.save());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('स्टिकर नहीं बने — दोबारा कोशिश करें')));
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _chip(String t, bool on, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(color: on ? _ink : const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: _ts(11.5, FontWeight.w800, on ? Colors.white : _mut)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final qq = q.trim().toLowerCase();
    final vis = rows.where((r) => qq.isEmpty || r.name.toLowerCase().contains(qq)).toList();
    final groups = <String, List<_Row>>{};
    for (final r in vis) {
      groups.putIfAbsent(r.name, () => []).add(r);
    }
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg, elevation: 0, foregroundColor: _ink, title: Text('🏷️ बारकोड स्टिकर', style: _ts(17, FontWeight.w800, _ink))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _chip('50×25 मिमी रोल', fmt == 0, () => setState(() => fmt = 0)),
                _chip('38×25 मिमी रोल', fmt == 1, () => setState(() => fmt = 1)),
                _chip('A4 शीट (24)', fmt == 2, () => setState(() => fmt = 2)),
              ]),
            ),
            const SizedBox(height: 6),
            Row(children: [
              _chip(showPrice ? '✓ दाम छापें' : 'दाम छापें', showPrice, () => setState(() => showPrice = !showPrice)),
              _chip(showShop ? '✓ दुकान का नाम' : 'दुकान का नाम', showShop, () => setState(() => showShop = !showShop)),
            ]),
            const SizedBox(height: 8),
            Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE6DAC2))),
              child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(border: InputBorder.none, hintText: 'सामान का नाम…', icon: Icon(Icons.search_rounded))),
            ),
          ]),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Text('सामान की लिस्ट अभी नहीं आई।\nऐप में "मेरी दुकान" एक बार खोलें, फिर दोबारा आएँ।', textAlign: TextAlign.center, style: _ts(13, FontWeight.w600, _mut))))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                  for (final e in groups.entries)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(child: Text(e.key.split(' – ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(13.5, FontWeight.w800, _ink))),
                          GestureDetector(
                            onTap: () => setState(() {
                              for (final r in e.value) {
                                r.q = r.stock > 0 ? r.stock : 1;
                              }
                            }),
                            child: Text('स्टॉक जितने', style: _ts(11.5, FontWeight.w800, _grn)),
                          ),
                        ]),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final r in e.value)
                            Container(
                              padding: const EdgeInsets.fromLTRB(8, 2, 2, 2),
                              decoration: BoxDecoration(color: r.q > 0 ? const Color(0xFFECFDF3) : const Color(0xFFF7F2E8), borderRadius: BorderRadius.circular(10), border: Border.all(color: r.q > 0 ? const Color(0xFF86EFAC) : const Color(0xFFEADFCA))),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Text(r.size.isEmpty ? _r(r.price) : r.size, style: _ts(12, FontWeight.w800, _ink)),
                                GestureDetector(onTap: () => setState(() => r.q = (r.q - 1).clamp(0, 999)), child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove_rounded, size: 16))),
                                Text('${r.q}', style: _ts(12.5, FontWeight.w800, _ink)),
                                GestureDetector(onTap: () => setState(() => r.q += 1), child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add_rounded, size: 16))),
                              ]),
                            ),
                        ]),
                      ]),
                    ),
                ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: GestureDetector(
              onTap: busy ? null : _print,
              child: Container(
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _total == 0 ? const Color(0xFFBDB5A6) : _ink, borderRadius: BorderRadius.circular(14)),
                child: Text(busy ? 'बन रहे हैं…' : '🖨️ $_total स्टिकर छापें / PDF', style: _ts(15, FontWeight.w800, _gold)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
