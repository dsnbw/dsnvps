# DSNVPS v8.0.0 — Hệ Thống Quản Trị, Bảo Mật Tự Động & Tự Sửa Lỗi VPS Đa Nền Tảng

Bộ công cụ quản trị máy chủ LEMP (**Nginx + PHP-FPM + MariaDB**) dòng lệnh **toàn diện, hiện đại, siêu nhẹ, 100% mã nguồn mở Clear-text Bash**, tích hợp cơ chế **tự sửa lỗi khi cài đặt & khi vận hành 24/7 (Self-Healing Watchdog)**, **tự động gia cố bảo mật cấp doanh nghiệp (Post-Quantum SSH, 8G WAF, Fail2ban, Default SSL SNI Reject)** và tương thích mọi hệ điều hành Linux.

---

## Cài Đặt Nhanh (1 Dòng Lệnh — Tự Động Hóa 100%)

### 1. Cài đặt tự động toàn bộ LEMP Stack + Bảo Mật + Tối Ưu + Watchdog (Fresh VPS)
```bash
curl -sSL https://raw.githubusercontent.com/dsnbw/dsnvps/main/install.sh | sudo bash
```

Cài đặt không chạm (Zero-Touch / Unattended) với tùy chọn tùy biến:
```bash
curl -sSL https://raw.githubusercontent.com/dsnbw/dsnvps/main/install.sh | sudo bash -s -- --auto --php 8.4 --port 34618 --lang vi
```

### 2. Nâng cấp DSNVPS, Gia Cố Bảo Mật & Chạy Tối Ưu Hóa trên VPS đang chạy (giữ nguyên website/DB)
```bash
curl -sSL https://raw.githubusercontent.com/dsnbw/dsnvps/main/install.sh | sudo bash -s -- --upgrade --auto
```

---

## Tương Thích Mọi Hệ Điều Hành & Kiến Trúc Linux

| Nhóm Hệ Điều Hành | Phiên Bản Hỗ Trợ | Trình Gói / Init | Kiến Trúc |
|---|---|---|---|
| **Ubuntu / Debian** (Mint, Pop!_OS, Armbian, Kali, Raspbian) | Ubuntu 18.04–26.04+, Debian 10–13+ | `apt` / `systemd` | `x86_64`, `ARM64`, `armv7l` |
| **RHEL Family** (AlmaLinux, Rocky, Oracle, CentOS, Fedora, Amazon Linux) | EL 7, 8, 9, 10+, Fedora, AL2/AL2023 | `dnf` / `yum` / `systemd` | `x86_64`, `ARM64` |
| **openSUSE / SLES** | Leap 15+, Tumbleweed, SLES | `zypper` / `systemd` | `x86_64`, `ARM64` |
| **Arch Linux** (Manjaro, EndeavourOS) | Rolling Release | `pacman` / `systemd` | `x86_64`, `ARM64` |
| **Alpine Linux** | 3.18+ | `apk` / `OpenRC` | `x86_64`, `ARM64` |

---

## Tính Năng Đột Phá Trên Phiên Bản v8.0.0

### 1. Tự Sửa Lỗi Khi Cài Đặt & Khi Vận Hành 24/7 (Self-Healing Engine)
- **Trong quá trình cài đặt**:
  - Tự sửa lỗi phân giải DNS (bổ sung `1.1.1.1`/`8.8.8.8`), ưu tiên IPv4 (`/etc/gai.conf`), tự đồng bộ đồng hồ hệ thống khi bị lệch gây lỗi SSL.
  - Tự sửa kho phần mềm EOL 404 (`old-releases.ubuntu.com`, `archive.debian.org`, `vault.centos.org`, `archive.mariadb.org`), tự nhập lại khóa GPG AlmaLinux 8 và gỡ khóa `apt`/`dpkg`/`dnf`/`pacman` bị treo.
  - Tự động tạo Swap khẩn cấp khi VPS RAM < 1 GB, tự dọn xung đột cổng 80/443 (Apache/httpd/OLS/Caddy), tự cấu hình SELinux Permissive không ép reboot.
  - Tự nhận diện phiên bản Nginx để xuất cú pháp `http2`/`http3`/`ssl_reject_handshake` tương thích 100%, không bao giờ gãy Nginx trên OS cũ hay mới.
- **Trong quá trình hoạt động (`dsnvps-watchdog` chạy ngầm mỗi 2 phút)**:
  - Giám sát liên tục **Nginx, PHP-FPM, MariaDB, Redis/Valkey, Fail2ban, Cron** với cơ chế giới hạn vòng lặp chống crash-loop.
  - **Tự cứu Nginx khi lỗi cú pháp**: Chạy `nginx -t`, tự chuẩn hóa directive không tương thích, tự khôi phục từ bản `.bak` gần nhất hoặc cách ly file vhost lỗi vào `/etc/dsnvps/.quarantine/` để cứu toàn bộ website khác!
  - **Tự cứu MariaDB**: Tự tạo thư mục socket/tmp, rollback `jemalloc` nếu xung đột, dọn `tc.log` lỗi và tự chạy `mysqlcheck --auto-repair`.
  - **Tự giải phóng ổ cứng khi đầy ≥ 90%**: Tự vacuum `journald`, xả log phình to > 50MB, dọn cache tạm để tránh sập Database.
  - **Khám sức khỏe & Tự sửa 1 lệnh**: `dsnvps doctor` và `dsnvps heal` kèm cảnh báo Telegram tức thì.

### 2. Tự Động Gia Cố Bảo Mật Cấp Doanh Nghiệp (`dsnvps harden`)
- **SSH Hardening & Kháng Lượng Tử (Post-Quantum KEX)**: Tự động phát hiện và ưu tiên `mlkem768x25519-sha256` / `sntrup761x25519-sha512` trên OpenSSH hỗ trợ; khóa đăng nhập mật khẩu rỗng, giới hạn `MaxAuthTries`, `LoginGraceTime`, idle timeout; kiểm tra `sshd -t` và tự rollback nếu xung đột (tuyệt đối không khóa nhầm cổng SSH).
- **8G Enterprise WAF + HTTP Security Headers + AI Bot Blocker**: Tường lửa Nginx 8G chặn SQLi, XSS, LFI, RCE, webshell, file nhạy cảm (`.env`, `.git`, `.bak`), chặn bot AI & scraper (`GPTBot`, `ClaudeBot`, `Bytespider`, `DeepSeekBot`...).
- **Default SSL SNI Reject (`00-default-ssl-reject.conf`)**: Chặn hoàn toàn việc quét IP lộ chứng chỉ SSL/tên miền trên cổng 443.
- **Fail2ban Auto-Hardening**: Tự nhận diện Firewall backend (`nftables`/`ufw`/`firewalld`/`iptables`) và cổng SSH thực tế; khóa IP lũy tiến (1h → 2h → 24h) cho `sshd`, `nginx-http-auth`, `nginx-botsearch` và bộ lọc riêng `dsnvps-wp-login` bảo vệ `wp-login.php` & `xmlrpc.php`.
- **PHP Hardening**: Mặc định tắt `expose_php`, `allow_url_include`, bật `session.cookie_httponly`, kèm công tắc 1 chạm chặn 18 hàm PHP nguy hiểm (`dsnvps php-harden on/off`).
- **Kernel Security & Safe Default-Drop Firewall**: Bật SYN Cookies, Anti-Spoofing (`rp_filter`), tắt ICMP Redirect, khóa root MariaDB từ xa và tự động mở đúng cổng SSH/HTTP/HTTPS/Admin.

### 3. Tối Ưu Hóa Hiệu Năng Thế Hệ Mới (2026+ Turbo Suite)
- **Kernel & Network Tuning**: `bbr3`/`bbr2`/`bbr` + `fq` qdisc, `tcp_fastopen=3`, `tcp_notsent_lowat=16384`, buffer QUIC/HTTP3, tối ưu `nf_conntrack`, `nofile=524288`.
- **ZRAM Swap (`zstd`)**: Nén trực tiếp trên RAM (`prio=100`), giảm hao mòn SSD/NVMe và chống OOM.
- **MariaDB `jemalloc` + RAM Auto-Tune**: Tự tính `innodb_buffer_pool_size` theo RAM, hỗ trợ `libjemalloc` có auto-rollback.
- **OOM Score Protection**: Bảo vệ `sshd`, `mariadb`, `nginx`, `redis/valkey` khỏi Kernel OOM Killer.
- **PHP 8+ OPcache + Tracing JIT** & **Nginx Dual Compression (Brotli + Gzip)** & **FastCGI Page Cache + Preload Sitemap**.
- **Trang Index Mặc Định Sạch Sẽ**: Tự động tạo trang **"Website đang xây dựng"** hiện đại, loại bỏ hoàn toàn thông tin cũ.

---

## Hệ Thống Menu Quản Trị (5 Nhóm – 43 Chức Năng) & Lệnh CLI Nhanh

```bash
dsnvps                      # Mở Menu tương tác chính
dsnvps doctor               # Khám sức khỏe & kiểm tra bảo mật toàn hệ thống
dsnvps heal                 # Tự động sửa lỗi dịch vụ, Nginx, DB, Disk, DNS
dsnvps harden               # Tự động gia cố bảo mật 1-Click (SSH PQC, Fail2ban, 8G WAF)
dsnvps watchdog [on|off|status]  # Bật/Tắt/Xem Watchdog tự phục hồi 24/7
dsnvps repo-heal            # Tự sửa kho phần mềm EOL (Ubuntu/Debian/CentOS/MariaDB)
dsnvps sysinfo              # Xem chi tiết phần cứng, ảo hóa, mạng IPv4/IPv6
dsnvps status               # Xem nhanh thông số server & trạng thái tối ưu
dsnvps top                  # Giám sát tài nguyên Real-time (WTOP)
dsnvps optimize             # Chạy 1-Click tối ưu toàn diện
dsnvps php-harden [on|off]  # Bật/Tắt chặn 18 hàm PHP nguy hiểm
dsnvps clean-ram            # Xả bộ nhớ đệm RAM Linux
dsnvps restart              # Khởi động lại Nginx, PHP-FPM, MariaDB (đa HĐH)
dsnvps list                 # Liệt kê danh sách website trên server
dsnvps ssl-check            # Kiểm tra hạn chứng chỉ SSL tất cả domain
dsnvps scan-malware [dom]   # Quét mã độc WordPress bằng YARA Engine
dsnvps preload [dom]        # Preload cache từ sitemap XML
dsnvps wp-health [dom]      # Khám sức khỏe WordPress & kiểm tra Autoload DB
dsnvps wp-clean [dom]       # Dọn rác Database WordPress & Optimize Table
dsnvps fix-perm             # Sửa lỗi phân quyền Chown/Chmod
dsnvps help                 # Hiển thị toàn bộ hướng dẫn CLI
```
