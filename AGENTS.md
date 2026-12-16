# AGENTS.md — 给 AI Agent 的执行说明

> 如果用户把本仓库交给你，让你帮忙搭节点、查泄露、清旧号或配 Windows 环境，按这份说明来干活就行。
> **分工边界**：你负责 **VPS 和 Windows 电脑** 这块能靠命令行/脚本搞定的事；**iPhone 端需要用户拿手机手动点**，不需要你强行操作，到那一步把 [`IPHONE_GUIDE.md`](IPHONE_GUIDE.md) 指给用户，等用户点完发你 Safari `browserleaks` 截图你帮着验收就行。

---

## 一、动手前的几条底线（千万别踩）

1. **别把用户机器上原本好好的服务搞挂**：
   * 登 VPS 配 3X-UI、Hysteria 2 或开 UFW 之前，**先跑 `ss -tulnp` 看清楚原来有什么在监听**（用户可能已经有跑着的 `sing-box`、网站或者非 22 的 SSH 端口）。UFW 里务必把原有 SSH 端口和既有服务端口全部放行，千万别把自己和用户锁在门外。
   * 在 Windows 上别乱停 `clash_verge_service`（Clash Verge Service）。
2. **清浏览器旧号数据时，绝不能误伤其他网站**：
   * **严禁直接删用户的 Chrome / Edge 整个 Profile 文件夹**，别碰人家的 Google、GitHub、OpenAI、书签和密码。
   * 改浏览器 `Cookies`、`Preferences` 或 LevelDB 之前，**先确认 `chrome.exe` 和 `msedge.exe` 都已经彻底关掉**，开着改要么锁文件失败，要么关浏览器时被覆写回原样。
   * 写 Chrome/Edge 的 `Preferences` JSON 时，**必须用无 BOM 的纯 UTF-8（比如 Python `encoding="utf-8"`）**，千万别用 PowerShell 5.1 的 `Set-Content -Encoding UTF8`，它会偷偷塞 UTF-8 BOM 把 JSON 写坏。
3. **别在用户硬盘上留明文密码脚本**：
   * 自动化连 SSH 如果临时写过 `SSH_ASKPASS` 脚本或测试文件，活干完立刻删掉。
4. **动敏感项前先问一句用户**：
   * 删除旧 Claude 本地目录（会退登）、重启 VPS、重启 Windows、改电脑名字/系统语言/注册表服务启动类型之前，先说清楚后果，用户点头再执行。
5. **说话实在点，别夸海口**：
   * 明确告诉用户我们解决的是技术层面的泄露和脏 IP，不能保证“100% 永不封号”。

---

## 二、接活后的标准顺序：先问现状 → 再只读体检 → 最后分步动手

先问清楚用户现在在哪一步：
* **场景 1**：刚买了 VPS，要从头搭节点（看 [`docs/00-before-you-start.md`](docs/00-before-you-start.md) + [`docs/01-vps-setup.md`](docs/01-vps-setup.md)）
* **场景 2**：节点搭好了但校园网/公司网连不上、手机流量却能连（直接抓包验证是否只封 TCP，补装 Hysteria 2 UDP，见 [`docs/01-vps-setup.md`](docs/01-vps-setup.md) 第 3 节）
* **场景 3**：已有节点，想排查 Windows 本机有没有泄露，或者之前被封过号要清干净再登新号（看 [`docs/02-windows-setup.md`](docs/02-windows-setup.md)）
* **场景 4**：想配 iPhone 或充值（直接指路 [`IPHONE_GUIDE.md`](IPHONE_GUIDE.md)，由用户手动点）
* **场景 5**：中途遇到奇怪报错（先翻 [`docs/03-pitfalls.md`](docs/03-pitfalls.md)）

**能跑体检先跑体检，拿真实数据说话，别靠猜**：
* Windows 本机：`powershell -ExecutionPolicy Bypass -File scripts/audit-windows.ps1`
* Ubuntu VPS：`bash scripts/audit-vps.sh`

---

## 三、每个阶段做到什么程度才算合格？

### 阶段 1：VPS 搭双协议节点 + 安全加固
1. **先看环境**：查 `ss -tulnp` 记下已有端口；1GB 小内存机器先开 1GB Swap；刷上 `templates/99-sysctl-bbr-udp.conf`（开 BBR + 16MB UDP 缓冲）。
2. **装 3X-UI + VLESS-TCP-Reality (443/tcp)**：
   * 面板端口、Web 路径、账号密码、订阅端口与路径**全部随机化**，绝不留默认 `2053`/`2096` 和 `admin/admin`。
   * Reality 的 SNI 避开 `www.apple.com`、`www.microsoft.com`（新版 Xray 会告警），改用 `addons.mozilla.org:443` 之类干净的 TLS 1.3 站。
   * Xray `direct` 出站用新版写法 `"streamSettings": { "sockopt": { "domainStrategy": "UseIPv4" } }` 锁死纯 IPv4。
   * 3X-UI 订阅里 **`subDomain` 留空**（填裸 IP 会报 HTTP 400），只配 `publicIpv4Override` 和 `publicIpv6Detect: false`，打开 `subClashAutoDetect=true`，实现一条链接同时给 Clash Verge 和 Shadowrocket 用。
3. **补装官方 Hysteria 2 (443/udp)**（与 TCP 443 共存，专门治校园网封 TCP）：
   * 直接走 `https://github.com/apernet/hysteria/releases/latest/download/hysteria-linux-amd64` 下载，避开 GitHub API 限流。
   * 用独立无登录权限用户 `hysteria` + `templates/hysteria-server.service` 沙箱跑；配置照抄 `templates/hysteria2-server.yaml`（强制 `direct.mode: 4` 纯 IPv4、开反向代理伪装、私网 ACL 拦截）。
4. **安全收尾**：
   * 配 UFW（默认拒入站，放行 SSH + 既有端口 + 443/tcp + 443/udp + 随机面板/订阅端口）；
   * 配 Fail2ban（同时盯住 SSH 和 3X-UI 面板，`banaction = ufw`）；
   * SSH 加固、收紧 `/etc/x-ui/x-ui.db` 等文件权限为 `600`、删掉安装残留明文文件、开 `unattended-upgrades`。
   * 把真实凭据整理进用户本地私密文本文件（别放进 git 仓库）。
5. **验收标准（必须真连上去测！）**：
   * [ ] 拿真实客户端在用户当前网络（特别是校园网直连）跑通：`api64.ipify.org` == 用户 VPS IPv4、`api6.ipify.org` 超时不通、Cloudflare Trace 显示目标国家且 `ip` 匹配、`api.anthropic.com` 能正常握手。
   * [ ] 外部测 `443/tcp` 返回真实伪装站证书；默认 `2053`/`2096` 端口不通、默认密码进不去。

---

### 阶段 2：Windows 本机防泄露 + 清旧号 + 浏览器加固
1. **先跑 `scripts/audit-windows.ps1`**，把红/黄项列给用户看。
2. **配 Clash Verge**：
   * 用 `templates/clash-verge-dual-profile.yaml` 帮用户生成本地配置（填真实参数，注意别提交到任何仓库）。
   * 提醒用户打开：**Service Mode** + **TUN 模式** + **TUN 里的 `Strict Route`（治 Windows 并行 DNS 泄露的关键）** + **开机自启**；删掉不用的旧机场配置。
   * 取消勾选物理网卡（如 `WLAN`）的 TCP/IPv6。
3. **改系统隐私和环境**：
   * 提醒用户关掉 **Windows 定位服务**（`Settings → Privacy & security → Location → Location services = Off`），防笔记本靠校园 Wi-Fi 暴露真实位置。
   * 提醒对齐时区（配个北京时间副时钟方便看时间）、地区和纯英文计算机名。如果用户接受英文界面就切 `en-US`（第 2 语言留中文打字）；不愿意改主力机语言就走 `docs/02-windows-setup.md` 里的 Hyper-V 虚拟机分支。
4. **清旧被封号痕迹（先问用户是否曾在本机登过被封号，确认后再清）**：
   * 确认 Claude、Chrome、Edge 全退干净。
   * 清完桌面端所有路径——**重点别漏新版 MSIX 的 `%LOCALAPPDATA%\Claude-Data\claude_pzs8sxrjxfjjc\`**！
   * 跑 `scripts/clean-browser-claude.py --dry-run` 给用户看，再正式清 Chrome/Edge 里所有 Profile 的 Claude Cookie / IndexedDB / 存储桶 / DIPS / 站点权限。
   * 如果 `Local Storage\leveldb` 里还有旧号键，在临时目录装 `classic-level` 跑 `scripts/clean-browser-localstorage.mjs` 精准删键并压缩，完事把临时目录删掉。
   * 顺手查一眼 VS Code `state.vscdb`、Windows 凭据管理器（`cmdkey /list`）和环境变量里有没有旧 `ANTHROPIC_*`。
5. **免插件锁浏览器 WebRTC**：
   * 确认 Chrome/Edge 关着，跑 `scripts/harden-browser-webrtc.py`（给全部 Profile 写入 `disable_non_proxied_udp`）。
6. **客户端与 Cowork 沙箱检查**：
   * 提醒用户登进主界面后关掉「开机自启」和「保持在系统托盘运行 (`menuBarEnabled=false`)」，千万别绑 `+86` 短信验证。
   * 如果用户问任务管理器里的 `cowork-svc.exe`：说明它空载 `0 TCP / 0 UDP` 不联网，且跑 Cowork 时走 `vsock` + `ipv6=off` + 宿主机 `7890`/TUN 双重兜底；想取消它开机自启又保留 Cowork，提供改注册表 `Start = 3` 的命令即可。
7. **验收标准**：
   * [ ] 重启电脑后重跑 `scripts/audit-windows.ps1`，核心项全部 `[PASS]`（出口 IPv4 对得上、无 IPv6、`claude.ai` 与 `api.anthropic.com` 都是 `198.18.x.x` Fake-IP、系统定位 `Deny`、主机名无中文、Chrome/Edge 全部 `disable_non_proxied_udp` 且 Claude Cookie/IDB 为 `0`）。

---

### 阶段 3：iPhone 手机端（交给人手动操作）
* 直接把 [`IPHONE_GUIDE.md`](IPHONE_GUIDE.md) 发给用户自己拿着手机照着点。
* 用户点完后，让用户在 Safari 打开 `https://browserleaks.com/ip` 和 `https://browserleaks.com/dns` 发截图给你，你帮忙确认 IPv4 对得上、IPv6 是 `n/a`、DNS 里没有国内运营商就行。

---

## 四、卡壳时直接翻 `docs/03-pitfalls.md`

如果遇到 3X-UI 报 403/400、Xray 报 SNI 警告、GitHub 下载限流、开了 TUN 还是漏国内 AAAA DNS、清了 `Roaming\Claude` 还是记住旧号、`services.msc` 改 `CoworkVMService` 灰显、PowerShell 写 JSON 搞坏 Chrome 配置等问题，[`docs/03-pitfalls.md`](docs/03-pitfalls.md) 里都有现成解法。
