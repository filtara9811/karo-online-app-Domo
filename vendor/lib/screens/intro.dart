import 'package:flutter/material.dart';

/// Pehli baar khulne par 4 intro screen (Karo Online Business)
class IntroScreen extends StatefulWidget {
  final VoidCallback onDone;
  const IntroScreen({super.key, required this.onDone});
  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  final _pc = PageController();
  int i = 0;
  static const ink = Color(0xFF1D1A14);
  static const gold = Color(0xFFC8921E);
  static const cream = Color(0xFFF7F1E3);

  static const pages = [
    ['assets/intro1.jpg', 'Chhote vyapari, bada badlav', 'Apni dukaan online laaiye — order, grahak aur kamai, sab ek ऐप me.'],
    ['assets/intro2.jpg', 'Nayi request turant aapke paas', 'Aas-paas ka grahak kuch maange, to ghanti bajegi — ऐप band ho tab bhi.'],
    ['assets/intro3.jpg', 'Ek QR, anek suvidhayein', 'Dukaan ka QR lagaiye: grahak khud scan karke basket counter par bhejega.'],
    ['assets/intro4.jpg', 'POS, stock aur bill — sab safe', 'Bill, udhaar, staff aur stock server par backup. Phone badle to bhi sab wapas.'],
  ];

  void _next() {
    if (i == pages.length - 1) {
      widget.onDone();
    } else {
      _pc.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: cream,
      body: Stack(children: [
        PageView.builder(
          controller: _pc,
          itemCount: pages.length,
          onPageChanged: (v) => setState(() => i = v),
          itemBuilder: (_, k) => Column(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(34)),
                child: SizedBox(width: double.infinity, child: Image.asset(pages[k][0], fit: BoxFit.cover, alignment: Alignment.topCenter)),
              ),
            ),
            const SizedBox(height: 236),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(22, 18, 22, pad.bottom + 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Column(key: ValueKey(i), children: [
                  Text(pages[i][1], textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink, height: 1.2)),
                  const SizedBox(height: 8),
                  Text(pages[i][2], textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: Color(0xFF6D5F43), height: 1.45, fontWeight: FontWeight.w600)),
                ]),
              ),
              const SizedBox(height: 18),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < pages.length; k++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: k == i ? 26 : 8,
                    height: 8,
                    decoration: BoxDecoration(color: k == i ? gold : const Color(0xFFE2D5B8), borderRadius: BorderRadius.circular(8)),
                  ),
              ]),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: const Color(0xFFF7D98C), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                  onPressed: _next,
                  child: Text(i == pages.length - 1 ? 'Shuru karein ➜' : 'Aage ➜', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Powered by Filipra Private Limited', style: TextStyle(fontSize: 11.5, color: Color(0xFFA8987A), fontWeight: FontWeight.w600)),
                if (i < pages.length - 1)
                  TextButton(onPressed: widget.onDone, child: const Text('Skip', style: TextStyle(fontWeight: FontWeight.w800, color: ink))),
              ]),
              const SizedBox(height: 0),
              const Text('', style: TextStyle(fontSize: 11.5, color: Color(0xFFA8987A), fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ]),
    );
  }
}
