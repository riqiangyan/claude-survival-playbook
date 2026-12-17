# Claude Survival Playbook

**中国大陆稳定使用 Claude 实战指南：自建纯净节点 · 防泄露防封号 · 减少触发 KYC 验证（支持校园网 UDP 绕过 / Windows 本机免虚拟机 / iPhone 独立设置 / AI Agent 自动执行）**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11%20%7C%20iOS%20%7C%20Ubuntu%2024.04-blue.svg)](#四目录结构)

这是一套面向中国大陆网络环境的 Claude 稳定使用方案，整理自完整的实际搭建与排错记录。内容覆盖从独享 VPS 搭建双协议节点、绕过高校/企业网仅封 TCP 不封 UDP 的限制，到 Windows 主力机防泄露（IPv6、Windows 并行 DNS、系统定位、旧被封号本地与浏览器残留、WebRTC、Cowork 沙箱）以及 iPhone 端配置和美区礼品卡合规续费。

仓库按执行方式拆分为两部分：

1. **VPS 与 Windows 电脑（支持 AI Agent 自动执行）**：配套 [`AGENTS.md`](AGENTS.md)、脱敏配置模板以及可运行的体检与加固脚本，可直接交给 Claude Code、Cursor、Antigravity、Codex 等 AI Agent 工具，按步骤完成诊断、配置与验证。
2. **iPhone 手机端（独立手动指南）**：手机端需在 iOS 与 Shadowrocket 中人工逐项操作，因此单独拆分为 [`IPHONE_GUIDE.md`](IPHONE_GUIDE.md)，避免与电脑端的自动化流程混杂。

---

## 一、快速上手

### 1. VPS + Windows 电脑（交给 AI Agent 执行）
将本仓库克隆到本地（或直接提供仓库链接给你的 AI Agent），发送以下指令即可启动引导式排查与配置：

```text
请先阅读本仓库的 AGENTS.md，并按需参考 docs/ 中的对应文档。
我希望按照这套方案配置稳定的 Claude 使用环境（包括自建独立节点、解决校园网/受限网络连不上、Windows 本机防泄露、清理旧被封号残留等）。
请先向我确认当前所处阶段，再按 AGENTS.md 的流程推进：先运行只读体检脚本确认现状，再分步修改并在每步完成后做实测验证。操作前注意保留我机器上原有的其他服务，清理浏览器数据时严禁影响其他网站的登录状态。
```

### 2. iPhone 手机端（人工对照操作）
请直接查看独立手册：👉 **[`IPHONE_GUIDE.md` — iPhone 防泄露配置与美区礼品卡续费指南](IPHONE_GUIDE.md)**。

---

## 二、常见封号与触发 KYC 的主要诱因

实际排查中，大多数异常风控并非代理协议本身所致，而是源于以下几个容易被忽视的泄露与关联点：

| 风险来源 | 实际原因 | 本方案的处理方式 |
| :--- | :--- | :--- |
| **共享节点 IP 质量差** | 多人共用出口导致 IP 被反欺诈库标记，或节点频繁跨地区切换 | 自建**独享静态 IPv4 VPS**，电脑与手机长期固定同一出口 |
| **原生 IPv6 泄露** | 国内宽带、校园网与 4G/5G 默认分配原生 IPv6，代理仅接管 IPv4 时真实地址会经 IPv6 直连暴露 | 服务端强制纯 IPv4 出站 + 代理客户端禁 IPv6 + Windows 物理网卡关闭 IPv6 |
| **Windows 并行 DNS 泄露（SMHNR）** | 开启 TUN 模式后，Windows 仍可能同时向物理网卡 DNS 发起查询，导致国内 DNS 泄露或污染解析 | Clash Verge 开启 **TUN + `Strict Route` + Fake-IP**，确保目标域名仅解析为 `198.18.x.x` |
| **旧被封号残留与同 IP 多号** | 本地仍留有旧被封号的 `ant-did`、新版 MSIX 数据目录及默认浏览器旧 Cookie/LocalStorage，或同 IP 下混登多个账号 | 彻底清理客户端全路径数据，使用脚本**仅清除浏览器中 Claude/Anthropic 站点数据**（保留其他网站），坚持一号一 IP |
| **系统定位、WebRTC 与后台联网** | 笔记本开启 Windows 定位会通过周边 Wi-Fi 暴露真实位置；浏览器 WebRTC 探测；客户端缩在托盘时在断代理瞬间联网 | 关闭 Windows 定位服务 + 免插件锁定 Chrome/Edge WebRTC + 关闭托盘常驻 + 对齐时区/语言/纯英文主机名 |
| **支付方式与手机号风控** | 共享虚拟信用卡拒付连坐，或绑定国内 `+86` 手机号开启短信验证 | 采用美区 Apple ID + 正规礼品卡 App Store 内购（IAP），不绑定 `+86` 短信验证 |

---

## 三、整体架构

![Claude Survival Playbook 全链路零泄露架构图](assets/architecture.png)

<details>
<summary>展开查看纯文本 Mermaid 架构图（方便 AI Agent 直接解析）</summary>

```mermaid
flowchart LR
    subgraph Client["多端设备（固定同一账号 + 同一独享 IPv4）"]
        PC["Windows 主力机<br/>Clash TUN + Strict Route<br/>禁 IPv6 / 关定位 / 锁 WebRTC<br/>Claude Desktop + Cowork"]
        VM["（可选）Hyper-V 虚拟机<br/>共享宿主机 TUN，免装代理"]
        PHONE["iPhone（手动配置）<br/>Shadowrocket 禁 IPv6<br/>全局路由选代理"]
    end

    subgraph Link["按网络环境切换通道"]
        T["常规 Wi-Fi / 4G / 5G<br/>VLESS + TCP + Reality (443/tcp)"]
        U["仅封 TCP 的校园网 / 企业网<br/>Hysteria 2 (443/udp)"]
    end

    subgraph Server["独享海外 VPS（如美国洛杉矶）"]
        VPS["3X-UI + Hysteria 2<br/>UFW + Fail2ban + BBR<br/>出站强制纯 IPv4"]
    end

    OUT["Cloudflare → Claude.ai / Anthropic API<br/>唯一干净海外 IPv4 · 无 IPv6 / DNS / WebRTC 泄露"]

    PC --> T
    PC --> U
    VM --> PC
    PHONE --> T
    PHONE --> U
    T --> VPS
    U --> VPS
    VPS --> OUT
```

</details>

---

## 四、目录结构

### 1. VPS 与 Windows 部分（面向 AI Agent 自动执行 / 人工参考）

| 路径 | 说明 |
| :--- | :--- |
| **[`AGENTS.md`](AGENTS.md)** | AI Agent 执行规范：任务分阶段流程、安全红线与验收标准 |
| **[`docs/00-before-you-start.md`](docs/00-before-you-start.md)** | 基础网络概念、常见风控误区澄清（如 UDP 是否泄 IP）、VPS 选购与 IP 质量检测 |
| **[`docs/01-vps-setup.md`](docs/01-vps-setup.md)** | 3X-UI（`VLESS-TCP-Reality` 通用单订阅）+ 校园网 TCP 阻断诊断与 `Hysteria 2 (UDP 443)` + VPS 安全加固 |
| **[`docs/02-windows-setup.md`](docs/02-windows-setup.md)** | Windows 本机防泄露配置、旧被封号清理、免插件防 WebRTC、Claude 客户端与 Cowork 沙箱说明、Hyper-V 虚拟机方案 |
| **[`docs/03-pitfalls.md`](docs/03-pitfalls.md)** | 10 个常见实战排错记录与日常使用注意事项 |
| **`templates/`** | 脱敏模板：[Clash 双协议](templates/clash-verge-dual-profile.yaml)、[Hysteria 2 服务端](templates/hysteria2-server.yaml)、[systemd 沙箱](templates/hysteria-server.service)、[BBR + UDP 内核参数](templates/99-sysctl-bbr-udp.conf) |
| **`scripts/`** | 辅助脚本：[Windows 只读体检](scripts/audit-windows.ps1)、[免插件锁定 WebRTC](scripts/harden-browser-webrtc.py)、[精准清理浏览器 Claude 数据](scripts/clean-browser-claude.py)、[精准清理 LevelDB](scripts/clean-browser-localstorage.mjs)、[VPS 只读体检](scripts/audit-vps.sh) |

### 2. iPhone 手机端（独立人工操作手册）

| 路径 | 说明 |
| :--- | :--- |
| **[`IPHONE_GUIDE.md`](IPHONE_GUIDE.md)** | Shadowrocket 双节点配置、防国内 DNS 泄露、iOS 系统防泄露设置、旧号清理与美区 Apple 礼品卡内购流程 |

---

## 五、本机快速自检（已有节点用户）

在 Windows PowerShell 中直接运行只读体检脚本（不会修改任何系统或浏览器设置）：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\audit-windows.ps1
```

如需为 Chrome / Edge 全部 Profile 免插件锁定 WebRTC（请先彻底关闭浏览器）：

```powershell
python .\scripts\harden-browser-webrtc.py --dry-run
python .\scripts\harden-browser-webrtc.py
```

---

## 六、说明与免责声明

1. **客观边界**：任何技术方案都无法承诺“100% 永不封号”或“绝不触发验证”，账号状态同样受平台地区政策、支付方式与使用行为影响。本仓库的目标是系统性地消除可控的网络泄露、脏 IP、旧号残留与环境异常，尽可能降低风控触发概率。
2. **合规使用**：本仓库所有文档、配置模板与脚本仅用于网络隐私防泄露、受限网络诊断及个人合法合规服务器运维，请遵守当地法律法规与相关平台的服务条款。
3. **隐私保护**：请勿将个人真实的 VPS IP、端口、密码、UUID 或订阅链接提交至任何公开代码仓库（仓库中的 `.gitignore` 已默认忽略常见凭据文件）。
