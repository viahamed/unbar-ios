# Unbar for iOS

**[English](#english) | [فارسی](#فارسی)**

<a id="english"></a>

**Unbar™** is a DNS-tunnel VPN client for iOS, based on
[**Soar**](https://github.com/getlantern/soar), by **Break The Barriers**.
It shares the same Go core as the Android app
([viahamed/unbar](https://github.com/viahamed/unbar)): `core/` and the
vendored Soar fork in `third_party/soar/` are byte-identical copies,
guarded by the SHA-256 manifest in `tools/core-manifest.sha256`
(`python3 tools/sync_core.py --check`).

## Status

- Current version: **1.0.9** (build 134), synced with the Android 1.0.9
  release.
- Requires iOS 14.0 or later. Includes a home-screen widget and a
  Live Activity (iOS 16.1+), Persian/English UI, and custom main/accent
  colours (implemented in code; not yet verified on a real device).
- Not on the App Store or TestFlight, and there is no published iOS
  release; build from source with Xcode.
- The iOS app has **not yet been verified on a real device** — so far
  it is checked by the Linux-side verifier and unsigned simulator
  builds only.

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
`core/` و نسخهٔ vendored فورک Soar در `third_party/soar/` کپی‌های
بایت‌به‌بایت یکسان‌اند و مانیفست SHA-256 در
`tools/core-manifest.sha256` از همگام‌ماندن آن‌ها محافظت می‌کند
(`python3 tools/sync_core.py --check`).

## وضعیت

- نسخهٔ فعلی: **1.0.9** (بیلد 134)، هماهنگ با انتشار اندروید 1.0.9.
- به iOS 14.0 یا جدیدتر نیاز دارد. ویجت صفحهٔ اصلی و Live Activity
  (در iOS 16.1 به بعد)، رابط فارسی/انگلیسی و رنگ‌های سفارشی
  اصلی/تأکیدی دارد (در کد پیاده‌سازی شده؛ هنوز روی دستگاه واقعی
  بررسی نشده است).
- در App Store یا TestFlight نیست و نسخهٔ منتشرشده‌ای برای iOS وجود ندارد؛
  از سورس با Xcode ساخته می‌شود.
- نسخهٔ iOS **هنوز روی دستگاه واقعی بررسی نشده است** — تا اینجا فقط
  با بررسی‌کنندهٔ سمت لینوکس و بیلدهای بدون امضای سیمولاتور چک شده است.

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
