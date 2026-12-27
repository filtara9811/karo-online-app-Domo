# Karo Online Business — Vendor ऐप (Flutter native)

Design ka aadhaar: 1QR prototype ka vendor panel (Lead Bazar, ink + gold theme, Plus Jakarta Sans).
Package: `com.filipra.karoonline.business` · Naam: Karo Online Business
APK: GitHub → Releases → "Karo Online Business 1.0.N" → `karo-business.apk`
Har nayi chat me Claude pehle ye file padhe.

## Chaaran 1 — Neenv + Ghanti ✅ (pehla build)
- ✅ Theme (rang, font, card) — `lib/theme.dart`
- ✅ Login (mobile + OTP, demo OTP 1234) — `screens/login.dart`
- ✅ Lead Bazar home: wallet + Online toggle, Lead settings row, 4 stat, chart, search, filter, lead list, lead popup (Call/WhatsApp/status) — `screens/home.dart`
- ✅ Bottom nav: Khata | Requests (gold, red/green badge) | My Profile
- ✅ Requests inbox: Leads | Orders, timer, Reject / Accept (coin katna) — `screens/requests.dart`
- ✅ Nayi request full-screen + ghanti (FLAG_INSISTENT, alarm sound, lock screen) — `screens/incoming.dart`, `ring.dart`
- ✅ Online = foreground service (specialUse)
- ✅ Ghanti test (10 sec, app band karke) + permissions (notification, full screen, battery, autostart) — `screens/profile.dart`
- ⬜ Phone par test: app band → ghanti (Xiaomi/Oppo/Vivo/Samsung)

## Chaaran 2 — Login + Join + My Leads ✅ (v1.1)
- ✅ Login prototype jaisa (poster, Mobile/WhatsApp, OTP 4 dabbe, success) — demo OTP koi bhi 4 ank
- ✅ Join: guide video, 1→2→✓, Service/Product/Other, category tiles, sub-service picker (toggle + items + rate + apna jodein), shop details, radius, "Service kaise / Aap kaun", registration, photo
- ✅ Shop rent sheet (₹1 trial / ₹100 aaj LIVE, UPI app, demo payment) → success → server par dukaan save
- ✅ Asli leads: customer page (docs/index.html radar) → Supabase ko_lead_create → vendor inbox (ko_inbox)
- ✅ Background service (online) har 7 sec → ghanti + full-screen, app band ho tab bhi
- ✅ Lead Bazar strip (timer, x/5 vendor, budget, Accept · coin), lead card 6 kadam (Accept→Action→Working→Pahunch gaye→Done→Review)
- ✅ v1.2: Chrome jaisi Leads | My Shop tab patti (swipe), Lead settings sheet — Categories mapping (toggle, chips, services/rate badlein, nayi category), Store profile, Service area, Timing, Accept (manual/auto), Lead limit — sab server par, ko_inbox inhi se filter
- ✅ Din patti (₹ + lead + progress) + MONTH calendar, search + All time, filter chips, naye lead card (5 kadam: Accept→Action→Working→Done→Review, status pill), lambi press = pin, + New lead
- ⬜ Coins recharge (Razorpay), chat

## Chaaran 3 — My Shop ✅ (v1.1, data abhi phone me)
- ✅ Shop card 5 slide (shop, QR, stock, invoices, khata), aaj ke orders patti, POS grid (join ke items se), Add product
- ✅ Bill: grahak, Cash/UPI/Card/Udhaar, invoice 3"/4"/A4 + UPI QR, WhatsApp / Print / PDF
- ✅ Orders sheet (Sab/Online/POS, 7 kadam patti)
- ⬜ Bills/products server par, online orders (digital dukaan se)

## Chaaran 4 — Khata + Profile ⬜
- ⬜ Khata Book
- ⬜ Profile: dukaan jaankari, samay, Shop rent + AutoPay, support

## Chaaran 5 — Launch ⬜
- ✅ Backend: Committee Manager Supabase me ko_ tables + RPC (supabase/karo_v1.sql)
- ⬜ Asli OTP (Fast2SMS) + login token — abhi RPC khule hain (demo), launch se pehle band karna zaroori
- ⬜ Razorpay AutoPay, FCM (extra pakki ghanti)
- ⬜ Play Console nayi listing + AAB

## v1.2 (27 Dec 2026) — Ek hi vendor ऐप ✅
- ✅ Home = **Dukaan Panel** (web vendor panel ditto, `?app=dukaan&biz=1`) — POS, bill, Scan & Go, Orders, Leads, ☁️ backup — `screens/panel.dart`
- ✅ Pehli baar **Setup** screen: notification, full-screen, battery, camera, test ghanti — `screens/setup.dart`
- ✅ Web → ऐप session bridge (`KoBiz` channel: phone + PIN) → background service isi se chalti hai
- ✅ Background ghanti (ऐप band ho tab bhi): online order / call (`ko_shop_orders`), Scan & Go basket + staff join (`ko_sg_inbox`), Lead Bazar (`ko_lead_bazaar_shop`) — `ring.dart shopTick`
- ✅ Notification tap → panel me wahi cheez (`koBizOpen`)
- ✅ File save/share (`KaroFile`), camera (barcode), photo picker
- ✅ Hamesha naya link: releases/download/business-latest/karo-business.apk
- Purane native screens (login/join/home/pos) code me hain, abhi use nahi hote
- ⬜ Floating bubble (display over other apps), FCM push, asli OTP

## v1.3 (27 Dec 2026)
- ✅ Floating 🛒 button (flutter_overlay_window): ऐप peeche jaate hi, gintee = counter basket + naye order; tap → ऐप — `lib/bubble.dart`, `overlayMain`
- ✅ Setup me "Floating button" permission
- ✅ Order status grahak tak: web `ko_order_set` (omQ / sdOrdSet) → grahak `ko_order_track`

## v1.5 (27 Dec 2026) — Floating patti (user ne chuna design)
- Kinare ki halki grey patti, andar "Today" tile (tareekh + aaj ki sale + order, web se `ovToday`)
- Naya order/basket/lead → patti badi + laal gintee + hari patti 6 sec; tap → ek ke neeche ek list
- Accept → ऐप khulta hai aur wahi pakka (`oa:`/`ba:`/`la:` → web koBizOpen); Reject → overlay se hi server
- "📦 Orders ›" bahar nikla button → seedha ऐप
- Alag awaaz: order.wav (cha-ching), lead.wav (ding-dong), basket.wav (ting) — alag notification channel
