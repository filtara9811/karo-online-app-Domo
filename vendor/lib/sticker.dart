import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// बारकोड स्टिकर — 3 कदम: सामान चुनें (फ़ोटो के साथ) → क्या छपे (टिक) → प्रीव्यू → छापें / PDF
class StickerScreen extends StatefulWidget {
  const StickerScreen({super.key});
  @override
  State<StickerScreen> createState() => _StkState();
}

class _Row {
  final String size, code;
  final double price;
  final int stock;
  int q = 0;
  _Row(this.size, this.code, this.price, this.stock);
}

class _Prod {
  final String name, color, sku;
  final double price, mrp;
  final Uint8List? img;
  final List<_Row> rows;
  _Prod(this.name, this.color, this.sku, this.price, this.mrp, this.img, this.rows);
  int get stock => rows.fold(0, (t, r) => t + r.stock);
  int get q => rows.fold(0, (t, r) => t + r.q);
}

class _StkState extends State<StickerScreen> {
  static const _ink = Color(0xFF1D1A14), _gold = Color(0xFFF5D58A), _grn = Color(0xFF16A34A), _mut = Color(0xFF8A7A5A), _bg = Color(0xFFF7F2E8), _line = Color(0xFFEADFCA);
  final List<_Prod> prods = [];
  String shop = '', q = '';
  int step = 0; // 0 सामान, 1 जानकारी, 2 प्रीव्यू
  int fmt = 2; // 0 = 50×25 रोल, 1 = 38×25 रोल, 2 = A4 शीट (3×8)
  bool loaded = false;
  final Map<String, bool> f = {'shop': true, 'name': true, 'size': true, 'price': true, 'mrp': false, 'color': false, 'bar': true, 'num': true, 'photo': false, 'sku': false};
  static const _fl = [
    ['shop', 'दुकान का नाम'],
    ['name', 'सामान का नाम'],
    ['size', 'साइज़'],
    ['price', 'दाम'],
    ['mrp', 'MRP (कटा हुआ)'],
    ['color', 'रंग'],
    ['bar', 'बारकोड'],
    ['num', 'बारकोड नंबर'],
    ['photo', 'सामान की फ़ोटो'],
    ['sku', 'SKU / कोड'],
  ];
  pw.Font? font;

  TextStyle _ts(double s, FontWeight w, Color c) => TextStyle(fontSize: s, fontWeight: w, color: c, height: 1.25);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = jsonDecode(p.getString('stkFields') ?? '{}') as Map;
      saved.forEach((k, v) => f['$k'] = v == true);
      fmt = p.getInt('stkFmt') ?? 2;
      final j = jsonDecode(p.getString('ovCat') ?? '{}') as Map;
      shop = '${(j['si'] as Map?)?['nm'] ?? j['shop'] ?? ''}';
      for (final it in (j['items'] as List? ?? [])) {
        final m = it as Map;
        final base = ((m['p'] as num?) ?? 0).toDouble();
        Uint8List? im;
        final s = '${m['im'] ?? ''}';
        if (s.startsWith('data:')) {
          try {
            im = base64Decode(s.split(',').last);
          } catch (_) {}
        }
        final rows = <_Row>[];
        for (final z0 in (m['sz'] as List? ?? [])) {
          final z = z0 as Map;
          final pr = ((z['p'] as num?) ?? 0) > 0 ? (z['p'] as num).toDouble() : base;
          rows.add(_Row('${z['l']}', '${z['c']}', pr, ((z['s'] as num?) ?? 0).toInt()));
        }
        if (rows.isEmpty) {
          final cs = (m['c'] as List? ?? []);
          if (cs.isEmpty) continue;
          rows.add(_Row('', '${cs.first}', base, ((m['st'] as num?) ?? 0).toInt()));
        }
        prods.add(_Prod('${m['n']}', '${m['col'] ?? ''}', '${m['sku'] ?? ''}', base, ((m['mrp'] as num?) ?? 0).toDouble(), im, rows));
      }
    } catch (_) {}
    if (mounted) setState(() => loaded = true);
  }

  Future<void> _savePref() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('stkFields', jsonEncode(f));
    await p.setInt('stkFmt', fmt);
  }

  String _r(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},')}';
  int get _total => prods.fold(0, (t, p) => t + p.q);
  int get _pages => fmt == 2 ? (_total / 24).ceil() : _total;
  String _short(String n) => n.split(' – ').first;

  // ---------- PDF ----------
  pw.Widget _label(_Prod p, _Row r, double w, double h) {
    final fnt = font!;
    final ean = RegExp(r'^\d{13}$').hasMatch(r.code);
    pw.TextStyle st(double s) => pw.TextStyle(font: fnt, fontSize: s);
    final txt = <pw.Widget>[
      if (f['shop']! && shop.isNotEmpty) pw.Text(shop, maxLines: 1, style: st(5.6)),
      if (f['name']!) pw.Text(_short(p.name), maxLines: 1, style: st(7)),
      if (f['color']! && p.color.isNotEmpty) pw.Text(p.color, maxLines: 1, style: st(6)),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
        if (f['size']! && r.size.isNotEmpty) pw.Text('Size ${r.size}', style: st(7.5)),
        if (f['size']! && r.size.isNotEmpty && f['price']!) pw.SizedBox(width: 5),
        if (f['price']!) pw.Text(_r(r.price), style: st(8.5)),
        if (f['mrp']! && p.mrp > r.price) ...[
          pw.SizedBox(width: 4),
          pw.Text(_r(p.mrp), style: pw.TextStyle(font: fnt, fontSize: 6.5, decoration: pw.TextDecoration.lineThrough, color: PdfColors.grey700)),
        ],
      ]),
      if (f['sku']! && p.sku.isNotEmpty) pw.Text(p.sku, style: st(5.5)),
    ];
    final body = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
      ...txt,
      if (f['bar']!)
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1),
            child: pw.BarcodeWidget(barcode: ean ? pw.Barcode.ean13() : pw.Barcode.code128(), data: r.code, drawText: f['num']!, textStyle: st(5.5)),
          ),
        )
      else if (f['num']!)
        pw.Text(r.code, style: st(6)),
    ]);
    return pw.Container(
      width: w,
      height: h,
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: f['photo']! && p.img != null
          ? pw.Row(children: [
              pw.Container(width: h * .62, height: h - 4, child: pw.Image(pw.MemoryImage(p.img!), fit: pw.BoxFit.cover)),
              pw.SizedBox(width: 3),
              pw.Expanded(child: body),
            ])
          : body,
    );
  }

  Future<Uint8List> _build(PdfPageFormat _) async {
    font ??= pw.Font.ttf(await rootBundle.load('assets/fonts/FreeSansBold.ttf'));
    final list = <List<dynamic>>[];
    for (final p in prods) {
      for (final r in p.rows) {
        for (var i = 0; i < r.q; i++) {
          list.add([p, r]);
        }
      }
    }
    final doc = pw.Document();
    const mm = PdfPageFormat.mm;
    if (fmt == 2) {
      // A4: 3 कॉलम × 8 लाइन (70×37 मिमी खाने)
      const per = 24;
      for (var s = 0; s < list.length; s += per) {
        final part = list.sublist(s, (s + per).clamp(0, list.length));
        doc.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 0, marginRight: 0, marginTop: 0, marginBottom: 0),
          build: (_) => pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 0.5 * mm),
            child: pw.Wrap(children: [
              for (final x in part)
                pw.Container(
                  width: 70 * mm,
                  height: 37 * mm,
                  padding: const pw.EdgeInsets.all(2 * mm),
                  decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300, width: .3)),
                  child: _label(x[0] as _Prod, x[1] as _Row, 66 * mm, 33 * mm),
                ),
            ]),
          ),
        ));
      }
    } else {
      final w = (fmt == 0 ? 50 : 38) * mm, h = 25 * mm;
      for (final x in list) {
        doc.addPage(pw.Page(pageFormat: PdfPageFormat(w, h, marginAll: 0), build: (_) => _label(x[0] as _Prod, x[1] as _Row, w, h)));
      }
    }
    return doc.save();
  }

  // ---------- UI ----------
  Widget _chip(String t, bool on, VoidCallback fn) => GestureDetector(
        onTap: fn,
        child: Container(
          margin: const EdgeInsets.only(right: 6, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(color: on ? _ink : const Color(0xFFEFE7D6), borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: _ts(12, FontWeight.w800, on ? Colors.white : _mut)),
        ),
      );

  Widget _btn(String t, VoidCallback? fn, {Color bg = _ink, Color fg = _gold}) => GestureDetector(
        onTap: fn,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: fn == null ? const Color(0xFFBDB5A6) : bg, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: _ts(15, FontWeight.w800, fg)),
        ),
      );

  Widget _img(_Prod p, double w, double h) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: w,
          height: h,
          color: const Color(0xFFF1EADC),
          alignment: Alignment.center,
          child: p.img != null ? Image.memory(p.img!, width: w, height: h, fit: BoxFit.cover, alignment: Alignment.topCenter) : Text(_short(p.name).substring(0, 1), style: _ts(20, FontWeight.w800, _mut)),
        ),
      );

  Widget _step0() {
    final qq = q.trim().toLowerCase();
    final vis = prods.where((p) => qq.isEmpty || p.name.toLowerCase().contains(qq)).toList();
    final chosen = prods.where((p) => p.q > 0).length;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE6DAC2))),
          child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(border: InputBorder.none, hintText: 'सामान का नाम…', icon: Icon(Icons.search_rounded))),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Row(children: [
          Text('सामान ($chosen चुने · $_total स्टिकर)', style: _ts(12, FontWeight.w800, _mut)),
          const Spacer(),
          if (_total > 0)
            GestureDetector(
              onTap: () => setState(() {
                for (final p in prods) {
                  for (final r in p.rows) {
                    r.q = 0;
                  }
                }
              }),
              child: Text('सब हटाएँ', style: _ts(12, FontWeight.w800, const Color(0xFFB42318))),
            ),
        ]),
      ),
      Expanded(
        child: !loaded
            ? const Center(child: CircularProgressIndicator())
            : prods.isEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Text('सामान की लिस्ट अभी नहीं आई।\nऐप में "मेरी दुकान" एक बार खोलें, फिर दोबारा आएँ।', textAlign: TextAlign.center, style: _ts(13, FontWeight.w600, _mut))))
                : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                    for (final p in vis)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.q > 0 ? const Color(0xFF86EFAC) : Colors.white)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _img(p, 58, 72),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(_short(p.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(13.5, FontWeight.w800, _ink)),
                              Row(children: [
                                Text('${_r(p.price)} · स्टॉक ${p.stock}', style: _ts(11, FontWeight.w600, _mut)),
                                const Spacer(),
                                GestureDetector(
                                  onTap: () => setState(() {
                                    for (final r in p.rows) {
                                      r.q = r.stock > 0 ? r.stock : 0;
                                    }
                                  }),
                                  child: Text('स्टॉक जितने', style: _ts(11.5, FontWeight.w800, _grn)),
                                ),
                              ]),
                              const SizedBox(height: 5),
                              Wrap(spacing: 5, runSpacing: 5, children: [
                                for (final r in p.rows)
                                  Container(
                                    padding: const EdgeInsets.only(left: 7),
                                    decoration: BoxDecoration(color: r.q > 0 ? const Color(0xFFECFDF3) : _bg, borderRadius: BorderRadius.circular(9), border: Border.all(color: r.q > 0 ? const Color(0xFF86EFAC) : _line)),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      Text(r.size.isEmpty ? 'गिनती' : r.size, style: _ts(11.5, FontWeight.w800, _ink)),
                                      GestureDetector(onTap: () => setState(() => r.q = (r.q - 1).clamp(0, 999)), child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.remove_rounded, size: 15))),
                                      Text('${r.q}', style: _ts(12, FontWeight.w800, _ink)),
                                      GestureDetector(onTap: () => setState(() => r.q += 1), child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.add_rounded, size: 15))),
                                    ]),
                                  ),
                              ]),
                            ]),
                          ),
                        ]),
                      ),
                  ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [Text('कुल स्टिकर', style: _ts(13, FontWeight.w800, _ink)), const Spacer(), Text('$_total', style: _ts(15, FontWeight.w900, _ink))]),
            ),
            _btn('आगे — स्टिकर कैसा छपे →', _total == 0 ? null : () => setState(() => step = 1)),
          ]),
        ),
      ),
    ]);
  }

  /// एक स्टिकर का नमूना (स्क्रीन पर)
  Widget _sample() {
    _Prod? p;
    _Row? r;
    for (final x in prods) {
      for (final y in x.rows) {
        if (y.q > 0 && r == null) {
          p = x;
          r = y;
        }
      }
    }
    if (p == null || r == null) return const SizedBox();
    final t = <Widget>[
      if (f['shop']! && shop.isNotEmpty) Text(shop, maxLines: 1, style: _ts(11, FontWeight.w800, Colors.black)),
      if (f['name']!) Text(_short(p.name), maxLines: 1, style: _ts(11.5, FontWeight.w600, Colors.black)),
      if (f['color']! && p.color.isNotEmpty) Text(p.color, style: _ts(10, FontWeight.w600, Colors.black54)),
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (f['size']! && r.size.isNotEmpty) Text('साइज़ ${r.size}  ', style: _ts(12, FontWeight.w800, Colors.black)),
        if (f['price']!) Text(_r(r.price), style: _ts(13, FontWeight.w900, Colors.black)),
        if (f['mrp']! && p.mrp > r.price) Text('  ${_r(p.mrp)}', style: _ts(10, FontWeight.w600, Colors.black45).copyWith(decoration: TextDecoration.lineThrough)),
      ]),
      if (f['sku']! && p.sku.isNotEmpty) Text(p.sku, style: _ts(9.5, FontWeight.w600, Colors.black54)),
      if (f['bar']!)
        Container(
          height: 34,
          margin: const EdgeInsets.only(top: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < 46; i++) Container(width: i % 3 == 0 ? 2.4 : 1.2, margin: const EdgeInsets.only(right: 1.2), color: Colors.black)]),
        ),
      if (f['num']!) Text(r.code, style: _ts(10, FontWeight.w600, Colors.black)),
    ];
    return Container(
      width: 230,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFCCCCCC))),
      child: Row(children: [
        if (f['photo']!) ...[_img(p, 46, 60), const SizedBox(width: 8)],
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: t)),
      ]),
    );
  }

  Widget _step1() {
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), children: [
          Text('स्टिकर का साइज़', style: _ts(12, FontWeight.w800, _mut)),
          const SizedBox(height: 6),
          Wrap(children: [
            _chip('50×25 मिमी रोल', fmt == 0, () => setState(() => fmt = 0)),
            _chip('38×25 मिमी रोल', fmt == 1, () => setState(() => fmt = 1)),
            _chip('A4 शीट (24 / पेज)', fmt == 2, () => setState(() => fmt = 2)),
          ]),
          const SizedBox(height: 8),
          Text('स्टिकर पर क्या छपे?', style: _ts(12, FontWeight.w800, _mut)),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 4.2,
            children: [
              for (final x in _fl)
                GestureDetector(
                  onTap: () => setState(() => f[x[0]] = !f[x[0]]!),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    decoration: BoxDecoration(color: f[x[0]]! ? const Color(0xFFECFDF3) : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: f[x[0]]! ? _grn : _line, width: 1.3)),
                    child: Row(children: [
                      Icon(f[x[0]]! ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 18, color: f[x[0]]! ? _grn : _mut),
                      const SizedBox(width: 6),
                      Expanded(child: Text(x[1], maxLines: 1, overflow: TextOverflow.ellipsis, style: _ts(12, FontWeight.w800, _ink))),
                    ]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text('नमूना', style: _ts(12, FontWeight.w800, _mut)),
          const SizedBox(height: 6),
          Center(child: _sample()),
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: _btn('👁️ पूरा प्रीव्यू देखें ($_total स्टिकर · $_pages पेज)', () {
            _savePref();
            setState(() => step = 2);
          }),
        ),
      ),
    ]);
  }

  Widget _step2() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Text(fmt == 2 ? '$_total स्टिकर · $_pages पेज (हर पेज पर 24)${_total % 24 != 0 ? ' · आख़िरी पेज पर ${24 - _total % 24} खाने खाली' : ''}' : '$_total स्टिकर · रोल प्रिंटर के लिए', style: _ts(12, FontWeight.w700, _mut)),
      ),
      Expanded(
        child: PdfPreview(
          build: _build,
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
          allowPrinting: true,
          allowSharing: true,
          pdfFileName: 'barcode-stickers.pdf',
          previewPageMargin: const EdgeInsets.all(8),
          scrollViewDecoration: const BoxDecoration(color: _bg),
          loadingWidget: Text('स्टिकर बन रहे हैं…', style: _ts(13, FontWeight.w700, _mut)),
          actionBarTheme: const PdfActionBarTheme(backgroundColor: _ink, iconColor: _gold),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Text('नीचे 🖨️ से छापें, या शेयर बटन से PDF भेजें / सेव करें', textAlign: TextAlign.center, style: _ts(11.5, FontWeight.w700, _mut)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['🏷️ बारकोड स्टिकर', 'स्टिकर की जानकारी', 'प्रीव्यू'];
    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did && step > 0) setState(() => step -= 1);
      },
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          elevation: 0,
          foregroundColor: _ink,
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => step > 0 ? setState(() => step -= 1) : Navigator.of(context).pop()),
          title: Text(titles[step], style: _ts(17, FontWeight.w800, _ink)),
        ),
        body: step == 0 ? _step0() : (step == 1 ? _step1() : _step2()),
      ),
    );
  }
}
