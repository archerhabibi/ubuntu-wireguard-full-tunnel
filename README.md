# Ubuntu 24.04 — WireGuard Full Tunnel with SSH Bypass

نصب WireGuard روی Ubuntu 24.04 با یک روش ساده: **کل کانفیگ کامل WireGuard را یک‌جا Paste کنید** و نصب‌کننده بقیه کارها را انجام می‌دهد.

تمام ترافیک IPv4 و IPv6 از تونل عبور می‌کند؛ ترافیک TCP مربوط به SSH روی پورتی که مشخص می‌کنید، هم در مسیر رفت و هم در مسیر برگشت، از مسیر عادی شبکه خارج می‌شود.

## نصب یک‌خطی

روی سرور Ubuntu 24.04 اجرا کنید:

```bash
curl -fsSL https://raw.githubusercontent.com/archerhabibi/ubuntu-wireguard-full-tunnel/main/install.sh -o install-wg.sh && sudo bash install-wg.sh
```

سپس:

1. ویرایشگر `nano` باز می‌شود. کل کانفیگ WireGuard خود را از `[Interface]` تا انتهای بخش `[Peer]` Paste کنید.
2. با `Ctrl+O` و سپس `Enter` ذخیره کنید و با `Ctrl+X` خارج شوید.
3. پورت SSH را وارد کنید؛ مقدار پیش‌فرض `22` است.
4. تأیید کنید تا نصب و راه‌اندازی انجام شود.

کانفیگ هنگام Paste داخل `nano` دیده می‌شود (فایل موقت در حافظه ساخته و بلافاصله پاک می‌شود)، پس دور از چشم دیگران Paste کنید. نمونه ورودی:

```ini
[Interface]
PrivateKey = YOUR_PRIVATE_KEY
Address = 10.0.0.2/32
MTU = 1350

[Peer]
PublicKey = YOUR_SERVER_PUBLIC_KEY
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = YOUR_SERVER_IP:11399
```

به‌جای مقادیر نمونه، کانفیگ واقعی خود را Paste کنید. نصب‌کننده مقادیر `PrivateKey`، `Address`، `MTU`، `DNS` اختیاری، `PublicKey`، `AllowedIPs`، `Endpoint` و `PersistentKeepalive` اختیاری را می‌خواند و فایل `/etc/wireguard/wg0.conf` را می‌سازد.

## چه کارهایی خودکار انجام می‌شود؟

- تشخیص Ubuntu 24.04 و نصب WireGuard، iptables و curl
- خواندن و اعتبارسنجی فیلدهای اصلی کانفیگ Pasteشده
- حفظ PrivateKey و مشخصات Peer واردشده؛ تولید کلید جدید انجام نمی‌شود
- افزودن `FwMark = 51820` برای policy routing
- افزودن قوانین IPv4 و IPv6 برای bypass ترافیک TCP با پورت SSH به‌عنوان source یا destination
- پشتیبان‌گیری از `/etc/wireguard/wg0.conf` قبلی
- ساخت فایل کانفیگ با دسترسی محدود root (permission 600)
- فعال‌سازی `wg-quick@wg0` و اجرای آن
- نصب دستور بررسی وضعیت در `/usr/local/sbin/wg0-status`

## منطق SSH bypass

در Interface مقدار `FwMark = 51820` تنظیم می‌شود. `wg-quick` با توجه به default route در `AllowedIPs`، policy routing لازم را ایجاد می‌کند. قوانین mangle در زنجیره OUTPUT، بسته‌های TCP دارای پورت SSH در مبدأ یا مقصد را با mark برابر 51820 علامت‌گذاری می‌کنند. در نتیجه ترافیک SSH از route اصلی استفاده می‌کند و سایر ترافیک از WireGuard عبور می‌کند.

برای full tunnel دوگانه، نصب‌کننده بررسی می‌کند که `AllowedIPs` شامل هر دو مقدار `0.0.0.0/0` و `::/0` باشد. پیکربندی IPv6 سمت سرویس‌دهنده VPN نیز باید فعال باشد تا IPv6 واقعاً از تونل عبور کند.

## هشدار امنیتی درباره PrivateKey

PrivateKey را در مخزن GitHub یا پیام عمومی قرار ندهید. اگر کلیدی قبلاً در چت یا جای عمومی منتشر شده، آن را افشاشده فرض کنید و پیش از استفاده مجدد، کلید را در هر دو سمت کلاینت و سرور تعویض کنید. این نصب‌کننده کلید را در GitHub ذخیره یا چاپ نمی‌کند؛ فقط در فایل محلی root-only قرار می‌دهد.

## تست پس از نصب

**جلسه SSH فعلی را نبندید.** در یک ترمینال جداگانه، یک اتصال SSH جدید به سرور باز کنید. سپس دستورها را یکی‌یکی اجرا کنید.

وضعیت WireGuard و handshake:

```bash
sudo wg show
```

قوانین مسیریابی IPv4:

```bash
ip rule show
```

قوانین مسیریابی IPv6:

```bash
ip -6 rule show
```

آدرس خروجی IPv4:

```bash
curl -4 https://icanhazip.com
```

آدرس خروجی IPv6:

```bash
curl -6 https://icanhazip.com
```

آدرس IP عمومی باید همان IP خروجی VPN باشد. مسیر IPv6 فقط در صورتی کار می‌کند که سرویس‌دهنده VPN برای آن مسیر و آدرس معتبر فراهم کرده باشد.

## دستورات مدیریت

وضعیت تونل و IP خروجی:

```bash
sudo /usr/local/sbin/wg0-status
```

وضعیت سرویس:

```bash
sudo systemctl status wg-quick@wg0
```

توقف موقت سرویس:

```bash
sudo systemctl stop wg-quick@wg0
```

شروع سرویس:

```bash
sudo systemctl start wg-quick@wg0
```

راه‌اندازی مجدد سرویس:

```bash
sudo systemctl restart wg-quick@wg0
```

فعال‌سازی هنگام بوت:

```bash
sudo systemctl enable wg-quick@wg0
```

غیرفعال‌سازی هنگام بوت:

```bash
sudo systemctl disable wg-quick@wg0
```

## ویرایش کانفیگ و اجرای دستی

برای تغییر کانفیگ، سه دستور زیر را به همین ترتیب اجرا کنید.

۱. خاموش کردن تونل:

```bash
sudo wg-quick down wg0
```

۲. ویرایش کانفیگ (ذخیره با `Ctrl+O` و `Enter`، خروج با `Ctrl+X`):

```bash
sudo nano /etc/wireguard/wg0.conf
```

۳. روشن کردن تونل:

```bash
sudo wg-quick up wg0
```

**هشدار:** خط `FwMark` و خط‌های `PostUp` و `PostDown` را پاک نکنید؛ بدون آن‌ها با روشن شدن تونل اتصال SSH قطع می‌شود.

تونلی را که با `wg-quick down` خاموش کرده‌اید با `wg-quick up` روشن کنید، و تونلی را که با `systemctl stop` متوقف کرده‌اید با `systemctl start`. دستورهای `wg-quick` وضعیت ثبت‌شده سرویس در systemd را تغییر نمی‌دهند.

## حذف تنظیمات

```bash
curl -fsSL https://raw.githubusercontent.com/archerhabibi/ubuntu-wireguard-full-tunnel/main/uninstall.sh | sudo bash
```

اسکریپت سرویس را متوقف و غیرفعال می‌کند و `wg0.conf` را حذف می‌کند. فایل‌های پشتیبان timestampدار و بسته‌های نرم‌افزاری باقی می‌مانند. حذف اختیاری بسته‌ها:

```bash
sudo apt-get purge wireguard wireguard-tools
```

## محدودیت‌ها و عیب‌یابی

- این نسخه یک Interface با یک بخش Peer را پردازش می‌کند؛ کانفیگ‌های چند Peer یا گزینه‌های سفارشی اضافی باید پیش از نصب ساده‌سازی شوند.
- **Handshake ندارید:** کلیدها، Endpoint، پورت UDP و فایروال سمت سرور را بررسی کنید.
- **SSH قطع شده:** از کنسول اضطراری ارائه‌دهنده استفاده کنید. پیش از بستن نشست فعلی، اتصال دوم را آزمایش کنید.
- **IP خروجی تغییر نکرده:** `sudo wg show`، handshake، `AllowedIPs` و policy routing را بررسی کنید.
- **IPv6 کار نمی‌کند:** پشتیبانی IPv6 در سرور VPN و ارائه‌دهنده را بررسی کنید.
- **پورت SSH متفاوت است:** هنگام نصب پورت واقعی sshd را وارد کنید.

این ابزار تنظیمات سمت کلاینت را انجام می‌دهد؛ تنظیمات سمت سرور یا پنل ارائه‌دهنده VPN را تغییر نمی‌دهد.
