# گزارش مهندسی بازسازی A840v2

تاریخ: ۲۸ دسامبر ۲۰۲۶

## مواردی که در نسخهٔ قبلی اصلاح شدند

- بازسازی `mesa-source.tar.gz` از دو بخش در workflow جا افتاده بود؛ اکنون پیش از extraction اجباری است و اسکریپت size و SHA-256 را کنترل می‌کند.
- شکست patch اختیاری می‌توانست فقط warning تولید کند و build ادامه یابد؛ در مسیر A840 همهٔ پچ‌ها با `fuzz=0` و در حالت fail-closed اعمال می‌شوند.
- فایل‌های پچ و manifest پیش از build با SHA-256 و اندازه کنترل می‌شوند.
- workflow دیگر برای سورس Mesa Git commit مصنوعی نمی‌سازد.
- pipeline/cache fingerprint بر اساس Mesa commit و patch hash تغییر می‌کند؛ شناسهٔ منبع واقعی در manifest محفوظ است.
- پروفایل A840 اکنون علاوه بر GMEM/CCU/slice/shared memory، مقدار `a8xx_base.supports_double_threadsize=False` را هم الزام می‌کند.
- نسخه‌های قدیمی build و apply-common برای workflowهای غیر A840 نگه داشته شده‌اند.
- خروجی فقط پس از بررسی ELF64/AArch64، strip مجزا، ایجاد meta.json، و آزمون integrity فایل ZIP ساخته می‌شود.
- matrix شامل ترکیب نامعتبری که پچ bindless آن بدون پیش‌نیازهای خود اعمال نمی‌شد، نمی‌شود.

## کنترل‌های محلی انجام‌شده

- ادغام دو ZIP ورودی بدون تعارض فایل.
- بازسازی آرشیو Mesa با اندازهٔ 56,096,363 بایت و SHA-256 برابر با مقدار pin‌شده.
- اعمال پچ‌های هر هفت variant روی snapshot یکسان.
- تولید patch تجمیعی برای هر variant و replay آن با `fuzz=0`.
- کنترل پروفایل دقیق A840 و مقدار `supports_double_threadsize=False`.
- اجرای `apply_variant.py` روی variant کامل؛ hash/feature verification موفق بود.

## کارهایی که هنوز انجام نشده‌اند

- کامپایل واقعی Android NDK r29 روی GitHub Actions.
- Vulkan CTS و آزمون correctness روی گوشی.
- اجرای Ori و benchmark واقعی GameHub روی OnePlus 15.
- مقایسهٔ FPS، frame-time، مصرف حافظه و پایداری حرارتی.

بنابراین این نسخه از نظر source reconstruction، patch reproducibility و کنترل‌های قبل از کامپایل سخت‌گیرانه‌تر شده، اما هنوز driver تست‌شده روی دستگاه نیست. هیچ ادعایی دربارهٔ برتری عملکرد یا رفع قطعی crash وجود ندارد.
