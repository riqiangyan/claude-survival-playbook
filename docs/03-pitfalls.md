# 03 · 这次实战踩过的 10 个坑 + 日常使用别犯的错

下面这 10 个坑全是搭环境和排查过程中真踩过、真解决过的。自己折腾或者让 AI Agent 跑脚本卡壳时，直接来这里对号入座，省得白绕弯路。

---

## 一、10 个真实踩坑记录

1. **3X-UI 新版 (`v3.12+`) 自动化登录 / 调 API 报 `403 Forbidden`**
   新版加了 CSRF 校验。脚本必须先 `GET` 登录页抠出 HTML 里的 `<meta name="csrf-token">`，后续 `POST` 同时带上 `X-CSRF-Token`、`Origin`、`Referer` 和 Cookie 才能过。

2. **3X-UI 订阅地址报 `HTTP 400 Direct IP access is not allowed`**
   因为在订阅设置的 **`subDomain`** 里填了裸 IP。把 `subDomain` **留空 `""`**，只在 `publicIpv4Override` 填你的 VPS IP、把 `publicIpv6Detect` 关成 `false` 就好了。

3. **Xray 新版 (`v26+`) 报 SNI 风险警告 & `domainStrategy` 弃用警告**
   别拿 `www.apple.com` / `www.microsoft.com` 当 Reality SNI，换成 `addons.mozilla.org:443` 这种干净的 TLS 1.3 站；Xray `direct` 出站别写顶级 `domainStrategy`，改写成 `streamSettings.sockopt.domainStrategy: "UseIPv4"` 就零告警了。

4. **在 VPS 上查 GitHub 最新版本下载 Hysteria 2 触发 `403 API rate limit`**
   机房 IP 经常共享匿名 API 配额。别调 GitHub REST API，直接拉官方固定直链：
   `https://github.com/apernet/hysteria/releases/latest/download/hysteria-linux-amd64`

5. **明明开了 Clash TUN，但 `Resolve-DnsName claude.ai` 还是冒出国内被污染的 IPv6 (`AAAA`) 地址**
   这就是 Windows 的 SMHNR 并发 DNS 解析机制在捣乱。在 Clash Verge 的 TUN 设置里打开 **`Strict Route`（严格路由）**，同时取消物理网卡的 IPv6 勾选，立刻变回干干净净的单条 `198.18.x.x` Fake-IP。

6. **校园网下小火箭填 `1.1.1.1` DoH 断网，或者导入 Hysteria 2 连不上**
   有些高校校园网连 `1.1.1.1:443` 也一块丢包，改用实测通畅的 `https://dns.google/dns-query`（或者干脆首页全局路由切「代理」走远端解析）。导入 Hysteria 2 连不上，多半是底部「配置」里还勾着旧机场的 `.conf`，切回默认 `default.conf` 马上就好。

7. **删了 `%APPDATA%\Claude`，重开客户端竟然还自动登着被封的旧号**
   新版 MSIX Claude 客户端早把用户数据搬到 **`%LOCALAPPDATA%\Claude-Data\claude_pzs8sxrjxfjjc\`** 了！只删 Roaming 删了个寂寞，清旧号务必连同 `Claude-Data`、`Claude-3p`、`.claude*` 和浏览器全 Profile 一起清。

8. **在 `services.msc` 里改 `Claude` (`CoworkVMService`) 启动类型，下拉框全是灰的**
   它是微软 MSIX 打包服务（`WIN32_PACKAGED_PROCESS`），连管理员在 `services.msc` 或用 `sc config` 都没权限改。直接管理员终端改注册表 `HKLM:\SYSTEM\CurrentControlSet\Services\CoworkVMService` 里的 `Start` 值（`3` 手动触发 / `4` 禁用），重启生效。*(Claude 大版本更新后可能会被重置回 `2`，届时重跑一行命令即可。)*

9. **用 PowerShell 改完 Chrome `Preferences`，重开 Chrome 发现配置失效或 JSON 报错**
   Windows PowerShell 5.1 的 `Set-Content -Encoding UTF8` 默认带 **UTF-8 BOM**，Chromium 和 Python 标准 JSON 解析器都不认带 BOM 的文件！改 Chrome/Edge 配置一律用无 BOM 纯 UTF-8（直接跑本仓库 Python 脚本即可），而且改之前浏览器必须彻底退出。

10. **刚装完 Claude 停在欢迎页，点 `文件 → 设置` 或 `Ctrl + ,` 没反应**
    不是软件坏了，未登录前设置菜单默认打不开。先在任务管理器把 `Claude` 开机启动禁掉，登录进主界面后再按 `Ctrl + ,` 关掉「开机时运行」和「托盘常驻」。

---

## 二、平时用千万别犯这 5 个低级错

1. **校园网掉线要重新网页认证、或者要临时关 Clash 之前，先把 Claude 窗口彻底关掉**——这是学生党最容易翻车的地方，等认证完、Clash 恢复正常再开 Claude。
2. **一颗独立 IP 只养 1 个健康主力号**：电脑、虚拟机、iPhone 全用这同一个号 + 同一个 IP，别在同一个 IP 下切来切去登一堆小号。
3. **盯好 VPS 续费和流量**：开了全局 TUN 以后日常杂项流量也会走 VPS，别拿它下几十 GB 国内大文件把流量干光；**到期前提前续费**，保住这颗养熟的干净 IP。
4. **别绑国内 `+86` 手机号，别买二手黑卡/高危共享虚拟卡**：短信验证保持关闭，续费老老实实走美区 Apple 礼品卡内购。
5. **换了新网络环境后花 10 秒抽检一下**：电脑跑一遍 `scripts/audit-windows.ps1`，手机 Safari 看一眼 `browserleaks.com/ip` 和 `/dns`，确认没漏再干活。
