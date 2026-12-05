# Ubuntu 24.04 — WireGuard Full Tunnel with SSH Bypass

نصب WireGuard روی Ubuntu 24.04 به‌صورتی که تمام ترافیک IPv4 و IPv6 از تونل عبور کند، اما ترافیک SSH روی پورت تعیین‌شده (پیش‌فرض 22) از مسیر عادی شبکه خارج شود. این استثنا هم برای بسته‌های خروجی با **مبدأ پورت SSH** و هم برای بسته‌های خروجی با **مقصد پورت SSH** اعمال می‌شود.

## امکانات
- نصب WireGuard و iptables روی Ubuntu 24.04
- Full tunnel با \`AllowedIPs = 0.0.0.0/0, ::/0\`
- SSH bypass با \`FwMark\` و policy routing خود \`wg-quick\`
- پشتیبانی از پورت SSH سفارشی
- تولید خودکار کلید خصوصی/عمومی جدید روی سرور
- عدم قرار دادن PrivateKey در مخزن یا چاپ آن
- پشتیبان‌گیری از پیکربندی قبلی
- فعال‌سازی هنگام بوت
- اسکریپت بررسی وضعیت و حذف تنظیمات

## هشدار امنیتی
کلید خصوصی‌ای که قبلاً در چت یا جای عمومی فرستاده شده را افشاشده فرض کنید و در سمت سرور WireGuard نیز تعویض/لغو کنید. این نصب‌کننده یک جفت‌کلید تازه می‌سازد. باید **کلید عمومی تازه‌ای که نصب‌کننده نمایش می‌دهد** را در سمت سرور به‌عنوان Peer ثبت کنید. تا قبل از ثبت آن، handshake برقرار نمی‌شود. کلید خصوصی فقط در \`/etc/wireguard/wg0.conf\` با مجوز root-only ذخیره می‌شود.

## نصب سریع
\`\`\`bash
curl -fsSL https://raw.githubusercontent.com/archerhabibi/ubuntu-wireguard-full-tunnel/main/install.sh | sudo bash
\`\`\`

نصب‌کننده این مقادیر را می‌پرسد:
| گزینه | پیش‌فرض |
|---|---|
| پورت SSH برای bypass | \`22\` |
| آدرس کلاینت | \`10.0.0.2/32\` |
| کلید عمومی سرور (Peer) | مقدار نمونه تنظیمات اولیه |
| Endpoint | \`185.215.228.68:11399\` |
| MTU | \`1350\` |

این مقادیر را فقط در صورتی نگه دارید که ارائه‌دهنده VPN همین مقادیر را برای شما تعیین کرده باشد. پس از نمایش کلید عمومی کلاینت، آن را در سمت سرور ثبت کنید و سپس Enter بزنید.

## منطق SSH bypass
در Interface مقدار \`FwMark = 51820\` تنظیم می‌شود. \`wg-quick\` برای default route مبتنی بر \`AllowedIPs\`، policy routing مناسب را ایجاد می‌کند. قوانین mangle در زنجیره OUTPUT، بسته‌های TCP دارای پورت SSH در مبدأ یا مقصد را با mark برابر 51820 علامت می‌زنند؛ بنابراین این بسته‌ها از route اصلی استفاده می‌کنند و باقی ترافیک از WireGuard عبور می‌کند. قوانین IPv4 و IPv6 هر دو اضافه می‌شوند.

## تست بعد از نصب
**جلسه SSH فعلی را نبندید.** در پنجره دیگری اتصال SSH جدیدی باز کنید. سپس:
\`\`\`bash
sudo wg show
ip rule show
ip -6 rule show
curl -4 https://icanhazip.com
curl -6 https://icanhazip.com
\`\`\`
IP عمومی باید IP خروجی VPN باشد. IPv6 فقط در صورتی کار می‌کند که سرور VPN برای IPv6 پیکربندی شده باشد.

## دستورات مدیریت
\`\`\`bash
sudo systemctl status wg-quick@wg0
sudo wg show
sudo systemctl stop wg-quick@wg0
sudo systemctl start wg-quick@wg0
sudo systemctl restart wg-quick@wg0
sudo systemctl enable wg-quick@wg0
sudo systemctl disable wg-quick@wg0
\`\`\`

## بررسی وضعیت
\`\`\`bash
sudo /usr/local/sbin/wg0-status
\`\`\`

## حذف تنظیمات
\`\`\`bash
curl -fsSL https://raw.githubusercontent.com/archerhabibi/ubuntu-wireguard-full-tunnel/main/uninstall.sh | sudo bash
\`\`\`
اسکریپت سرویس را متوقف و غیرفعال می‌کند و \`wg0.conf\` را حذف می‌کند؛ فایل‌های پشتیبان و بسته‌ها باقی می‌مانند. حذف اختیاری بسته‌ها:
\`\`\`bash
sudo apt-get purge wireguard wireguard-tools
\`\`\`

## عیب‌یابی
- **Handshake ندارید:** کلید عمومی جدید را در سمت سرور ثبت کنید؛ Endpoint، پورت UDP و فایروال سرور را بررسی کنید.
- **SSH قطع شده:** از کنسول اضطراری ارائه‌دهنده استفاده کنید. پیش از بستن نشست فعلی، اتصال دوم را آزمایش کنید.
- **IP خروجی تغییر نکرده:** \`sudo wg show\`، handshake، \`AllowedIPs\` و policy routing را بررسی کنید.
- **IPv6 کار نمی‌کند:** پشتیبانی IPv6 در سرور VPN و ارائه‌دهنده را بررسی کنید.
- **پورت SSH متفاوت است:** هنگام نصب پورت واقعی sshd را وارد کنید.

این ابزار تنظیمات سمت کلاینت را انجام می‌دهد؛ ثبت کلید عمومی تازه در سرور/پنل ارائه‌دهنده باید جداگانه انجام شود.
