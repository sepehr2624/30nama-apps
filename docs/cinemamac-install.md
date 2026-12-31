<div dir="rtl" align="right">

# نصب CinemaMac روی مک

نسخهٔ ۲.۰.۷، ساخت ۱۶، برای <span dir="ltr">macOS 14</span> و بالاتر است. از منوی اپل  گزینهٔ <span dir="ltr">About This Mac</span> را انتخاب کنید. اگر مقابل «تراشه» (Chip) نامی مثل M1 یا M5 می‌بینید، فایل اول را بگیرید. اگر مقابل «پردازنده» (Processor) نام Intel را می‌بینید، فایل دوم را بگیرید.

| نوع مک | دریافت فایل نصب | حجم |
| ---: | ---: | ---: |
| تراشهٔ اپل، سری M | **[دانلود برای Apple Silicon](https://github.com/sepehr2624/30nama-apps/releases/download/cinemamac-v2.0.7-build16/CinemaMac-2.0.7-build16-AppleSilicon.dmg)** | ۲۰٫۷ مگابایت |
| پردازندهٔ اینتل | **[دانلود برای Intel](https://github.com/sepehr2624/30nama-apps/releases/download/cinemamac-v2.0.7-build16/CinemaMac-2.0.7-build16-Intel.dmg)** | ۲۱٫۸ مگابایت |

این نسخه امضای محلی دارد. امضای Developer ID و تأیید اپل (Notarization) ندارد و ممکن است macOS اجرای آن را مسدود کند. برای نصب، تنظیمات امنیتی سیستم را تغییر ندهید.

## بررسی فایل دریافتی

اگر فایل در پوشهٔ Downloads است، دستور مربوط به همان مدل را در Terminal اجرا کنید. رشتهٔ اول خروجی باید با مقدار SHA-256 زیر همان دستور یکسان باشد. اگر تفاوت داشت، فایل را باز نکنید.

### مک با تراشهٔ Apple Silicon

<div dir="ltr" align="left">

```sh
shasum -a 256 ~/Downloads/CinemaMac-2.0.7-build16-AppleSilicon.dmg
```

```text
a2cfe69b280dbaf0a68c2ce44c193b3fb0589d39d64f3f1f1390eb68b0d7733b
```

</div>

### مک با پردازندهٔ Intel

<div dir="ltr" align="left">

```sh
shasum -a 256 ~/Downloads/CinemaMac-2.0.7-build16-Intel.dmg
```

```text
9b4818c37557398a1840f790b007a64c097eef024012cea9eee14be6a8f960cd
```

</div>

این مقایسه یکسان بودن فایل با خروجی منتشرشده را نشان می‌دهد. هویت سازنده را تأیید نمی‌کند.

## نصب و پخش محلی

1. فایل DMG را باز کنید و آیکون CinemaMac را روی پوشهٔ Applications بکشید.
2. از پوشهٔ Applications برنامه را باز کنید. در حالت مهمان می‌توانید ویدیوی شخصی خودتان را پخش کنید.
3. با میان‌بر <kbd dir="ltr">⌘O</kbd> ویدیو را انتخاب کنید. برای دو زیرنویس هم‌زمان، فایل‌های فارسی و انگلیسی را هم انتخاب کنید. قلم، اندازه و تأخیر هر زبان جداگانه تنظیم می‌شوند.

نسخهٔ مستقل تنظیمات، کلیدها یا صف دانلود نسخهٔ اصلی را خودکار منتقل نمی‌کند. برای به‌روزرسانی، [انتشارهای CinemaMac](https://github.com/sepehr2624/30nama-apps/releases) را ببینید. به‌روزرسانی درون‌برنامه‌ای این نسخه غیرفعال است.

## دامنهٔ آزمایش

هر ۲۱۷ آزمون هسته در ساخت اولیه موفق بود. پس از جداسازی، در هر دو فایل نصب، معماری برنامه و ۲۸ کتابخانه، امضای محلی و محتوای کپی‌شده از DMG بررسی شد. نسخهٔ Apple Silicon روی مک مجهز به M5 اجرا شد. اجرای واقعی روی Intel، ورود با حساب، قطع فیزیکی دیسک مقصد و کمبود واقعی فضای دیسک هنوز بررسی نشده‌اند.

[کد مبنای ساخت](https://github.com/sepehr2624/30nama-apps/commit/23e4a519d59ed135101e3df5153337ffd14ce05d) · [تغییرات](../CHANGELOG.md) · [مدیریت منابع و دانلود](mac-performance.md) · [مجوزها](../THIRD-PARTY-NOTICES.md)

</div>
