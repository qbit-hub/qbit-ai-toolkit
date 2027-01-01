---
id: getting-started
title: شروع کار
sidebar_label: شروع کار
sidebar_position: 2
---

# شروع کار

Qbit AI Toolkit در حال حاضر به‌صورت یک source repository توسعه داده می‌شود و مالک catalog دارایی‌ها، installerهای قابل استفاده مجدد، قراردادهای validation و منبع مستندات است.

## ساختار repository

```text
qbit-ai-toolkit/
├── catalog.json
├── schemas/
├── installers/
│   └── codex-ai-tooling/
├── agent-assets/
├── prompts/
├── libraries/
├── templates/
├── docs/
├── tests/
└── tools/
```

پوشهٔ `docs/` شامل مستندات مرجع انگلیسی، ترجمه‌های فارسی در `docs/i18n/fa/` و دارایی‌های مستندات در `docs/assets/` است.

## توسعه مستندات

[مخزن پورتال مستندات توسعه‌دهندگان Qbit](https://github.com/qbit-hub/qbit-docs-portal) راهنماهای عمومی Toolkit را می‌سازد. در چک‌اوت پورتال، نسخهٔ منبع Toolkit را روی کامیت مورد بررسی تنظیم کنید و این دستورها را اجرا کنید:

```bash
bun install --frozen-lockfile
bun run build
bun run serve
```

نسخهٔ فارسی در `/ai-toolkit/` و نسخهٔ انگلیسی در `/en/ai-toolkit/` در دسترس است.

## اعتبارسنجی repository

قراردادهای metadata و static با دستور زیر بررسی می‌شوند:

```bash
python tools/validate.py
```

قبول شدن unit test به‌تنهایی کافی نیست؛ catalog، manifest، templateها، version pinها و قواعد hygiene نیز باید با هم سازگار باشند.

## فرایند Documentation-first

برای تغییر رفتار یا معماری:

1. ابتدا قرارداد مطلوب و رفتار compatibility در مستندات تعریف شود.
2. اگر قرارداد ماشین‌خوان تغییر می‌کند، schema یا catalog به‌روزرسانی شود.
3. implementation بدون ساخت source of truth دوم انجام شود.
4. در لایه‌های لازم unit، integration و E2E تست معنادار اضافه شود.
5. documentation، implementation و release metadata با هم validation شوند.

namespaceهای تاریخی installer مانند `.qbit-toolkit/` و markerهای موجود بخشی از قرارداد سازگاری نسخه `1.0` هستند. تغییر نام repository به `qbit-ai-toolkit` به معنی rename خودکار این مسیرها نیست؛ تغییر آن‌ها نیازمند migration صریح است.
