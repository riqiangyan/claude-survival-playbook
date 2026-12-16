# 01 · VPS 双协议节点搭建与安全加固

我们要在同一台独享 Ubuntu 24.04 VPS 上搭**两条共用同一颗 IPv4 的通道**：
* **443/tcp（3X-UI + VLESS-TCP-Reality）**：普通宽带、手机 4G/5G 流量主力；配出**一条通用订阅链接**，Clash Verge 和 Shadowrocket 都能直接用。
* **443/udp（官方 Hysteria 2）**：专门治高校校园网/公司网“封 TCP 只放行 UDP”；因为 TCP 443 和 UDP 443 协议号不同，俩服务可以同时占着 443 端口互不打架。

两条通道都在服务端**强锁纯 IPv4 出口**，保证 VPS 这头绝不往外漏 IPv6。

---

## 一、装之前先做 3 件打底的事

### 1. 先查已有端口，别把原来的服务弄挂
```bash
ss -tulnp
```
如果你的 VPS 上原本就跑着别的服务（比如现成的 `sing-box`、网站，或者非 22 的 SSH 端口），把这些端口号记下来，后面开防火墙全部放行。

### 2. 1 GB 内存先开 1 GB Swap
```bash
if [ ! -f /swapfile ]; then
  fallocate -l 1G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
```

### 3. 刷内核参数（开 BBR + 16 MB UDP 缓冲）
高延迟校园网跑 Hysteria 2，把 UDP 缓冲区拉到 16 MB 稳很多。直接参考 [`templates/99-sysctl-bbr-udp.conf`](../templates/99-sysctl-bbr-udp.conf) 写入并生效：

```bash
cat <<'EOF' > /etc/sysctl.d/99-security-bbr.conf
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144
vm.swappiness = 10
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.rp_filter = 1
EOF
sysctl --system
```

---

## 二、装 3X-UI + VLESS-TCP-Reality（纯 IPv4 + 通用单订阅）

### 1. 安装并把默认端口/路径/密码全换掉
```bash
bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh)
```
千万别用默认的 `2053`、`2096` 和 `admin/admin`，全网扫描器每天都在扫默认端口。全部随机改掉：
* 面板端口：随机高位端口 `<PANEL_PORT>`
* 面板路径：16 位以上随机字符串 `/<RANDOM_PANEL_PATH>/`
* 面板用户名和密码：随机高强度
* 订阅服务端口与路径：同样随机 `<SUB_PORT>` 和 `/<RANDOM_SUB_PATH>/`，顺手开订阅限速（如 `60 req/min`）

### 2. 入站、出站和订阅里的几个关键参数（实测避坑）

* **入站（`VLESS + TCP + Reality`）**：
  * 端口：`443`（TCP）
  * Flow：`xtls-rprx-vision`
  * Security：`reality`
  * Dest / SNI：推荐 `addons.mozilla.org:443`（**避坑**：新版 Xray 填 `www.apple.com` 或 `www.microsoft.com` 会直接报风险 SNI 警告，换成干净的海外 TLS 1.3 站点零告警）
  * Fingerprint：`chrome`，打开后量子支持 `support-x25519mlkem768: true`

* **出站锁死纯 IPv4（Xray 配置 → Outbounds → `direct`）**：
  新版 Xray 已经废弃顶级 `domainStrategy`，要写在 `streamSettings.sockopt` 里才没告警：
  ```json
  {
    "tag": "direct",
    "protocol": "freedom",
    "settings": {},
    "streamSettings": {
      "sockopt": {
        "domainStrategy": "UseIPv4"
      }
    }
  }
  ```

* **一条订阅链接同时喂给 Clash Verge 和 Shadowrocket**：
  在 3X-UI 订阅设置里：
  1. **`subDomain` 一定要留空 `""`**（新版填裸 IP 会直接报 `HTTP 400 Direct IP access is not allowed`）；
  2. 只填 `publicIpv4Override: <YOUR_VPS_IP>`，把 `publicIpv6Detect` 关成 `false`；
  3. 打开 `subClashAutoDetect = true`（匹配 UA 正则 `(?i)(clash|mihomo|verge|stash|meta|flclash)`）——这样 Clash Verge 拉它自动吐 YAML，小火箭拉同一条链接自动吐 VLESS 节点。

---

## 三、校园网连不上？抓包验证 + 补装 Hysteria 2（UDP 443）

### 1. 怎么一眼确认是不是「校园网只封 TCP、不封 UDP」？
典型现象是：**手机开 4G/5G 秒连上面的 VLESS-Reality，一连校园 Wi-Fi 就死活超时**。

关掉本地其他代理后，在 VPS 上抓 443 端口的包看一眼就明白了：
```bash
tcpdump -ni any 'port 443'
```
如果 TCP 测试时 VPS 明明收到了 `SYN` 也回了 `SYN,ACK`，但本地一直等不到回包，同时 UDP 测试双向畅通无丢包——那就是典型的教育网/运营商拦截 TCP 回程，直接上 Hysteria 2（UDP 443）秒解决。

### 2. 部署官方 Hysteria 2（低权用户沙箱跑，更安全）

> 下载别走 GitHub REST API（机房 IP 很容易碰上 403 限流），直接走固定直链。

```bash
# 1. 下载官方最新版
curl -fLo /usr/local/bin/hysteria \
  https://github.com/apernet/hysteria/releases/latest/download/hysteria-linux-amd64
chmod 755 /usr/local/bin/hysteria

# 2. 建一个无登录权限的专用系统用户
useradd --system --no-create-home --shell /usr/sbin/nologin hysteria || true
mkdir -p /etc/hysteria

# 3. 签一张自签名 ECDSA 证书（CN 跟伪装站一致）
openssl ecparam -genkey -name prime256v1 -out /etc/hysteria/server.key
openssl req -x509 -new -key /etc/hysteria/server.key \
  -out /etc/hysteria/server.crt -days 3650 -subj "/CN=www.bing.com"

# 4. 生成强密码（记下来填到服务端和客户端）
openssl rand -base64 21 | tr -d '/+='
```

把本仓库两个模板拷过去改掉 `<YOUR_HYSTERIA2_PASSWORD>`：
* [`templates/hysteria2-server.yaml`](../templates/hysteria2-server.yaml) → `/etc/hysteria/config.yaml`（里面写死了 `direct.mode: 4` 纯 IPv4、Bing 反代伪装、私网段 ACL 拒绝）
* [`templates/hysteria-server.service`](../templates/hysteria-server.service) → `/etc/systemd/system/hysteria-server.service`（独立 `hysteria` 用户 + systemd 沙箱）

收紧权限并启动：
```bash
chown -R root:hysteria /etc/hysteria
chmod 750 /etc/hysteria
chmod 640 /etc/hysteria/config.yaml /etc/hysteria/server.key
chmod 644 /etc/hysteria/server.crt

systemctl daemon-reload
systemctl enable --now hysteria-server
systemctl status hysteria-server --no-pager
```

给小火箭用的分享链接格式：
```text
hysteria2://<YOUR_HYSTERIA2_PASSWORD>@<YOUR_VPS_IP>:443?sni=www.bing.com&insecure=1#US-LA-Hysteria2-UDP
```

---

## 四、VPS 安全加固（顺手做完，省得机器被人爆破当肉鸡）

### 1. UFW 防火墙
> ⚠️ **务必先放行你的真实 `<SSH_PORT>` 和之前 `ss -tulnp` 查到的原有服务端口，再 `ufw enable`！**

```bash
apt update && apt install -y ufw fail2ban unattended-upgrades

ufw default deny incoming
ufw default allow outgoing
ufw allow <SSH_PORT>/tcp comment 'SSH'
ufw allow 443/tcp comment 'VLESS-TCP-Reality'
ufw allow 443/udp comment 'Hysteria2-UDP'
ufw allow <PANEL_PORT>/tcp comment '3X-UI-Panel'
ufw allow <SUB_PORT>/tcp comment '3X-UI-Sub'

ufw --force enable
ufw status numbered
```

### 2. Fail2ban 防爆破
```bash
cat <<'EOF' > /etc/fail2ban/jail.d/custom-hardening.local
[DEFAULT]
banaction = ufw
bantime = 1h
findtime = 10m
maxretry = 5
ignoreip = 127.0.0.1/8 ::1 <YOUR_VPS_IP>

[sshd]
enabled = true
port = <SSH_PORT>
backend = systemd
EOF
systemctl enable --now fail2ban
```
*(3X-UI 面板端口也可以同步加一条 Fail2ban 规则防扫面板。)*

### 3. SSH 加固、文件权限和自动安全更新
```bash
cat <<'EOF' > /etc/ssh/sshd_config.d/99-hardening.conf
X11Forwarding no
PermitEmptyPasswords no
MaxAuthTries 4
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
MaxStartups 10:30:60
EOF
sshd -t && systemctl reload ssh

chmod 700 /etc/x-ui
chmod 600 /etc/x-ui/x-ui.db /usr/local/x-ui/bin/config.json 2>/dev/null || true
rm -f /etc/x-ui/install-result.env

DEBIAN_FRONTEND=noninteractive apt upgrade -y
dpkg-reconfigure -f noninteractive unattended-upgrades
```
*(如果升级了新内核，记得 `reboot` 一次让新内核生效。)*

---

## 五、搭完必须真测一遍

1. 在 VPS 上跑一遍 [`scripts/audit-vps.sh`](../scripts/audit-vps.sh)，确认 UFW、Fail2ban、BBR、Swap、两个代理服务和纯 IPv4 出口全绿。
2. 在你实际要用的网络（尤其是校园网直连，关掉其他代理）拿真实客户端连上去验证：
   * `https://api64.ipify.org` → 严格返回 `<YOUR_VPS_IP>`
   * `https://api6.ipify.org` → 超时失败（说明没漏 IPv6）
   * `https://1.1.1.1/cdn-cgi/trace` → `ip=<YOUR_VPS_IP>`、`loc=US`、`colo=LAX`
   * 外部测 `443/tcp` 伪装证书正常，默认 `2053`/`2096` 端口不通。

下一步进入 Windows 本机配置：[`02-windows-setup.md`](02-windows-setup.md)。
