# Unbar for iOS

**[English](#english) | [فارسی](#فارسی)**

<a id="english"></a>

**Unbar™** is a DNS-tunnel VPN client for iOS, based on
[**Soar**](https://github.com/getlantern/soar), by **Break The Barriers**.
It shares the same Go core as the Android app
([viahamed/unbar](https://github.com/viahamed/unbar)): `core/` and the
vendored Soar fork in `third_party/soar/` and the vendored
Psiphon DTLS fork in `third_party/psiphon-dtls/` are byte-identical copies,
guarded by the SHA-256 manifest in `tools/core-manifest.sha256`
(`python3 tools/sync_core.py --check`).

## Status

- Current version: **1.1.2** (build 139), synced with the Android 1.1.2
  release (shared core with Soar v0.2.7).
- Requires iOS 14.0 or later. Includes a home-screen widget and a
  Live Activity (iOS 16.1+), Persian/English UI, and custom main/accent
  colours (implemented in code; not yet verified on a real device).
- Not on the App Store or TestFlight, and there is no published iOS
  release; build from source with Xcode.
- The iOS app has **not yet been verified on a real device** — so far
  it is checked by the Linux-side verifier and unsigned simulator
  builds only.

### What's new in 1.1.2

- **Soar core v0.2.7:** the shared Go core now uses Soar v0.2.7
  (upstream, 2026-12-31). Its changes are on the server side; the
  wire format is unchanged, so 1.1.2 works with existing servers,
  and servers updated to unbar-server 1.0.16 serve it better under
  load. The core is byte-identical to Android 1.1.2.

### What's new in 1.1.1 (included in 1.1.2)

- **VoiceOver:** stat cards read out their value with spoken units
  ("1.2 kilobytes per second", "412 milliseconds"), connection
  quality is read as a word and bar count, the scan steps are named,
  switches say their setting and On/Off in the app language, selected
  chips, tabs and the chosen server read as selected, server cards
  offer Test, Share, Edit and Delete as VoiceOver actions, warning
  icons are labelled, and every connection status change is
  announced.
- **High contrast theme** (iOS 17 or later): a light theme with pure
  black text, black outlines around cards, the logo blue for actions
  and no custom colours. Choose it under Theme in Settings.
- **Logo in the top bar** of Servers and Settings, like Home.
- **Psiphon's default exit is called "Fastest"** (was "Auto
  (fastest)").
- **Exact logo colours:** the dark theme now uses the logo orange
  #F7853A too (was the lighter #F7954A); blue stays #1A5BAA light /
  #6E9FDB dark.
- **Guide updated** (English and Persian): the built-in resolver list
  is described as Iranian and public resolvers, the Theme topic
  covers High contrast and VoiceOver, and the menu topic mentions the
  top-bar logo.

### What's new in 1.1.0

- **Psiphon inside Unbar (off by default):** when you turn it on,
  traffic reaches Psiphon inside the Unbar tunnel and exits from
  another country. Fastest is the default, or you pick the
  exit country. The switch and country also sit in the Home
  connection card and can be hidden with Show on Home in Settings
  (on by default). Psiphon carries TCP traffic only. Until Psiphon
  connects, traffic is held and does not go out without it. Your
  operator still sees only DNS queries to your server's zone; your
  Unbar server sees a connection to Psiphon, not your destinations,
  and Psiphon sees the destinations of that traffic. When it is off,
  Unbar works exactly as before.
- **More built-in resolvers:** the built-in list has 2,635 resolvers,
  ranked together by loss and speed. A manual scan checks all 2,635
  resolvers, and at most 96 healthy resolvers are kept in the pool.
- **A fuller Network test:** it also checks for forged DNS answers
  and direct internet access (TCP/443).
- **Faster connect:** connecting is faster.
- **Tidier subscriptions, safer logs:** the Subscription card
  collapses, and copying or sharing logs scrubs credentials and
  subscription links.

## Build / ساخت

```sh
# From the repo root, on macOS with Xcode and Go installed:
cd core && gomobile bind -target ios -o ../ios/UnbarCore.xcframework .
cd ../ios
xcodebuild -project Unbar.xcodeproj -scheme Unbar \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

That produces an **unsigned simulator build only** — it verifies that
the core and Swift compile, but it cannot be installed on a phone. A
signed device build / TestFlight upload needs Apple credentials (an
Apple Developer account with an App Store Connect API key, a
distribution certificate and provisioning profiles for the app, the
packet tunnel extension and the widget).

CI (`.github/workflows/build.yml`) is **manual only**
(`workflow_dispatch`): pushes and pull requests never trigger a
build. A manual run verifies the project structure, checks the core
manifest and generated-project drift, vets and tests the Go core,
then does the same unsigned simulator build.

## More

- [`ios/README.md`](ios/README.md) — app structure and details.
- [`PRIVACY.md`](PRIVACY.md) — privacy note.
- [`THIRD_PARTY.md`](THIRD_PARTY.md) — third-party components.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md).
- Other Unbar repositories: [Android](https://github.com/viahamed/unbar),
  [Windows](https://github.com/viahamed/unbar-windows),
  [Linux dashboard](https://github.com/viahamed/Unbar-dashboard),
  [server setup](https://github.com/viahamed/unbar-server).
- Website: [unbar.cc](https://unbar.cc) · Telegram: [@Unbarapp](https://t.me/Unbarapp).

## License

[GPL-3.0](LICENSE). "Unbar" and "Break The Barriers" names and logos are
trademarks of Break The Barriers. Vendored components keep their own
licenses — see [`THIRD_PARTY.md`](THIRD_PARTY.md).

Maintainer: **viahamed** ([github.com/viahamed](https://github.com/viahamed)).

---

<a id="فارسی"></a>

<div dir="rtl" lang="fa">

# آنبار برای iOS

**آنبار™** کلاینت VPN تونل DNS برای iOS است، بر پایهٔ
[**Soar**](https://github.com/getlantern/soar)، از **Break The Barriers**.
هستهٔ Go آن با نسخهٔ اندروید
([viahamed/unbar](https://github.com/viahamed/unbar)) مشترک است:
`core/` و نسخهٔ vendored فورک Soar در `third_party/soar/` و فورک DTLS سایفون در
`third_party/psiphon-dtls/` کپی‌های
بایت‌به‌بایت یکسان‌اند و مانیفست SHA-256 در
`tools/core-manifest.sha256` از همگام‌ماندن آن‌ها محافظت می‌کند
(`python3 tools/sync_core.py --check`).

## وضعیت

- نسخهٔ فعلی: **1.1.2** (بیلد 139)، هماهنگ با انتشار اندروید 1.1.2
  (هستهٔ مشترک با Soar v0.2.7).
- به iOS 14.0 یا جدیدتر نیاز دارد. ویجت صفحهٔ اصلی و Live Activity
  (در iOS 16.1 به بعد)، رابط فارسی/انگلیسی و رنگ‌های سفارشی
  اصلی/تأکیدی دارد (در کد پیاده‌سازی شده؛ هنوز روی دستگاه واقعی
  بررسی نشده است).
- در App Store یا TestFlight نیست و نسخهٔ منتشرشده‌ای برای iOS وجود ندارد؛
  از سورس با Xcode ساخته می‌شود.
- نسخهٔ iOS **هنوز روی دستگاه واقعی بررسی نشده است** — تا اینجا فقط
  با بررسی‌کنندهٔ سمت لینوکس و بیلدهای بدون امضای سیمولاتور چک شده است.

### تازه‌های 1.1.2

- **هستهٔ Soar v0.2.7:** هستهٔ Go مشترک حالا از Soar v0.2.7 (نسخهٔ
  بالادستی، ۱۰ دی ۱۴۰۵ / 2026-12-31) استفاده می‌کند. تغییراتش سمت سرور
  است و قالب ارتباط عوض نشده، پس 1.1.2 با سرورهای فعلی کار می‌کند و
  سرورهایی که به unbar-server 1.0.16 به‌روز شده‌اند زیر بار بهتر جواب
  می‌دهند. هسته بایت‌به‌بایت با اندروید 1.1.2 یکی است.

### تازه‌های 1.1.1 (در 1.1.2 هم هست)

- **VoiceOver:** کارت‌های آمار مقدارشان را با واحد خوانا می‌خوانند
  («۱٫۲ کیلوبایت در ثانیه»، «۴۱۲ میلی‌ثانیه»)، کیفیت اتصال با یک کلمه و
  تعداد نوارها خوانده می‌شود، مراحل اسکن نام دارند، سوییچ‌ها نام تنظیم و
  روشن/خاموش را به زبان برنامه می‌گویند، تراشه‌ها و زبانه‌ها و سرورِ
  انتخاب‌شده «انتخاب‌شده» خوانده می‌شوند، کارت سرور آزمایش، اشتراک‌گذاری،
  ویرایش و حذف را به‌صورت اکشن VoiceOver دارد، آیکون هشدار برچسب دارد و
  هر تغییر وضعیت اتصال اعلام می‌شود.
- **پوستهٔ کنتراست بالا** (iOS 17 به بعد): پوسته‌ای روشن با متن کاملاً
  مشکی، دورخط مشکی دور کارت‌ها، آبی لوگو برای دکمه‌ها و بدون رنگ سفارشی.
  از بخش «پوسته» در تنظیمات انتخابش کنید.
- **لوگو در نوار بالای** سرورها و تنظیمات، مثل صفحهٔ خانه.
- **خروجی پیش‌فرض سایفون «سریع‌ترین» نام گرفت** (قبلاً «خودکار
  (سریع‌ترین)»).
- **رنگ‌های دقیق لوگو:** پوستهٔ تیره هم حالا نارنجی لوگو #F7853A را دارد
  (قبلاً #F7954A روشن‌تر)؛ آبی همان #1A5BAA در روشن و #6E9FDB در تیره است.
- **راهنمای به‌روز** (فارسی و انگلیسی): فهرست ریزالورهای داخلی «ایرانی و
  پابلیک» توصیف شده، موضوع «پوسته» کنتراست بالا و VoiceOver را توضیح
  می‌دهد و موضوع منو به لوگوی نوار بالا اشاره می‌کند.

### تازه‌های 1.1.0

- **سایفون داخل آنبار (پیش‌فرض خاموش):** وقتی آن را روشن می‌کنید،
  ترافیک از داخل تونل آنبار به سایفون می‌رسد و از کشور دیگری بیرون
  می‌رود. «سریع‌ترین» پیش‌فرض است یا کشور خروجی را خودتان
  انتخاب می‌کنید. سوییچ و کشور در کارت اتصال صفحهٔ خانه هم هستند و با
  «نمایش در صفحهٔ اصلی» در تنظیمات (پیش‌فرض روشن) پنهان می‌شوند.
  سایفون فقط ترافیک TCP را عبور می‌دهد. تا سایفون وصل نشود ترافیک نگه
  داشته می‌شود و بدون آن بیرون نمی‌رود. اپراتور همچنان فقط کوئری‌های
  DNS به zone سرور شما را می‌بیند؛ سرور آنبار اتصال به سایفون را
  می‌بیند، نه مقصدهای شما را، و سایفون مقصدهای ترافیک را می‌بیند.
  وقتی خاموش است، آنبار دقیقاً مثل قبل کار می‌کند.
- **ریزالورهای داخلی بیشتر:** فهرست داخلی ۲٬۶۳۵ ریزالور دارد و همه با
  هم بر اساس اتلاف و سرعت رتبه‌بندی می‌شوند. اسکن دستی همهٔ ۲٬۶۳۵
  ریزالور را بررسی می‌کند و حداکثر ۹۶ ریزالور سالم در استخر ذخیره
  می‌شود.
- **تست شبکه کامل‌تر:** پاسخ‌های DNS جعلی و دسترسی مستقیم به اینترنت
  (TCP/443) را هم بررسی می‌کند.
- **اتصال سریع‌تر:** اتصال سریع‌تر برقرار می‌شود.
- **اشتراک و لاگ امن‌تر:** کارت «اشتراک» تاشو شد و در کپی و
  اشتراک‌گذاری لاگ، اعتبارها و لینک‌های اشتراک پاک می‌شوند.

## ساخت

دستورهای ساخت در بخش [Build / ساخت](#build--ساخت) بالا آمده‌اند. خروجی فقط یک
بیلد سیمولاتور بدون امضاست: نشان می‌دهد هسته و کد Swift کامپایل می‌شوند، اما
روی گوشی نصب نمی‌شود. بیلد امضاشده برای دستگاه یا TestFlight به حساب Apple
Developer، گواهی توزیع و پروفایل‌های provisioning نیاز دارد.

CI فقط دستی (`workflow_dispatch`) اجرا می‌شود؛ push و پول‌ریکوئست بیلدی راه
نمی‌اندازند.

## لایسنس

[GPL-3.0](LICENSE). نام‌ها و لوگوی «آنبار» و «Break The Barriers» علامت تجاری‌اند.
اجزای vendored لایسنس خودشان را دارند — [`THIRD_PARTY.md`](THIRD_PARTY.md).

نگه‌دارنده: **viahamed** ([github.com/viahamed](https://github.com/viahamed)).

</div>
