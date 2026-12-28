# Patch matrix برای Adreno 840

این directory، patch-setهای تجمیعی rebased‌شده روی Mesa commit `6bdce2d3e53f35b3bed209688bffe83c0757b272` را نگه می‌دارد. انتخاب نام variant فقط ترکیب patch-set را مشخص می‌کند.

`manifest.json` مرجع یگانهٔ hash، اندازه و ویژگی‌های مورد انتظار است. `apply_variant.py` پیش از build hash را بررسی می‌کند و patch را با `--fuzz=0` اعمال می‌کند.

| Variant | Patch set |
|---|---|
| `upstream-minimal` | no downstream A8xx patch |
| `gen8-core` | original gen8 stack |
| `gen8-mesh-wave32` | gen8 + WinNative 0001/0002 |
| `gen8-mesh-wave32-hangfixes` | gen8 + WinNative 0001–0004 |
| `gen8-no-vbo` | gen8 + WinNative 0001–0004 + DD shuffle 0006 |
| `gen8-no-shuffle` | gen8 + WinNative 0001–0005 |
| `gen8-full` | gen8 + WinNative 0001–0005 + DD shuffle 0006 |

هر variant در زمان تولید روی یک snapshot پاک اعمال و patch تجمیعی آن با `fuzz=0` مجدداً اعمال شده است. این یک کنترل patch-application است، نه build/test GPU.
