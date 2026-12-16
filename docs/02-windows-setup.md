# 02 · Windows 本机防泄露、清旧号痕迹与 Cowork 沙箱设置

按这份改完以后，你直接在主力 Windows 10/11 上跑 Claude Desktop、Claude Code 和 Cowork 沙箱就行，不用天天开虚拟机。如果你实在不想改主力机的系统语言和时区，文末也附了 **Hyper-V 虚拟机共享宿主机 TUN** 的做法。

---

## 一、先打好 Clash Verge 底座

### 1. 导入同 IP 双协议配置
拿 [`templates/clash-verge-dual-profile.yaml`](../templates/clash-verge-dual-profile.yaml) 填上你自己的 VPS IP、密码和 Reality 参数，导入 Clash Verge。

* 模板里只放行了局域网私网段，其余外网全部 `MATCH,PROXY`，而且**故意去掉了代理组里的 `DIRECT` 选项**，防止哪天手滑切直连。
* 校园网环境选 **`US-LA-Hysteria2-UDP`**；普通 Wi-Fi/热点两个随便选，反正出口是同一颗 IP。
* 把列表里以前剩下的旧共享机场订阅删干净，免得误切。

### 2. 必开的几个开关
进 Clash Verge **Settings（设置）**：
* **Service Mode（服务模式）**：安装并保持运行（`Automatic`）。
* **TUN Mode（虚拟网卡模式）**：开。
* **TUN → `Strict Route`（严格路由）**：**这个一定不能漏！** Windows 有个叫 SMHNR 的毛病——就算开了 TUN，它还是会偷偷同时去问校园网物理网卡的 DNS，导致 `claude.ai` 冒出国内被污染的 `AAAA` 解析。打开 `Strict Route` 以后，实测瞬间只剩纯净的 `198.18.x.x` Fake-IP。
* **开机自启 + 静默启动**：开。实测重启开机时，在 Wi-Fi 还没连上之前 Clash TUN 就已经抢先接管并直接拒连（Fail-Closed），不会趁开机瞬间偷跑。
* **System Proxy（系统代理）**：关（有 TUN 就够了，开着系统代理反而容易和校园网网页认证打架）。推荐在 Windows 用户环境变量里配好本地端口（给 CLI 工具和 Cowork 沙箱用，Clash 意外闪退时还能多一层 Fail-Closed 保护）：
  ```powershell
  [Environment]::SetEnvironmentVariable("HTTP_PROXY", "http://127.0.0.1:7890", "User")
  [Environment]::SetEnvironmentVariable("HTTPS_PROXY", "http://127.0.0.1:7890", "User")
  [Environment]::SetEnvironmentVariable("NO_PROXY", "localhost,127.0.0.1,::1", "User")
  ```

---

## 二、Windows 系统里要堵上的 5 个口子

### 1. 物理网卡关掉 IPv6
* 按 `Win + R` 输入 `ncpa.cpl` → 右键你上网的物理网卡（如 `WLAN` / `Ethernet`）→ **Properties** → 取消勾选 **`Internet Protocol Version 6 (TCP/IPv6)`** → **OK**。
* 或者管理员 PowerShell 一行搞定：
  ```powershell
  Disable-NetAdapterBinding -Name "WLAN" -ComponentID ms_tcpip6
  ```
* 只关物理网卡 IPv6 不影响日常上网和校园网认证。

### 2. 关掉 Windows 定位服务（特别容易漏！）
笔记本连着校园 Wi-Fi 时，只要 Windows 定位服务开着，系统就会靠周围 Wi-Fi 路由器的 MAC 地址把你精准定位到国内某城市，直接绕过代理。
* 路径：**`Settings` → `Privacy & security` → `Location`**（中文：`设置` → `隐私和安全性` → `位置`）→ 把最顶部的 **`Location services`（定位服务）** 总开关直接关掉（`Off`）。

### 3. 时区改成节点所在地，顺手加个北京时间副时钟
* 路径：**`Settings` → `Time & language` → `Date & time`** → 关掉自动设时区，手动选 VPS 所在时区（比如洛杉矶选 `(UTC-08:00) Pacific Time (US & Canada)`）。
* 怕看时间不习惯？同一页往下滑点 **`Additional clocks`（附加时钟）** → 勾上 `Show this clock` → 选 `(UTC+08:00) Beijing...` 命名 `Beijing`。以后鼠标移到或点一下右下角时间，美西时间和北京时间一起看，一点不耽误事。

### 4. 对齐地区和语言（想保留中文打字完全没问题）
如果你看英文系统无压力，直接全套对齐最省心：
* 路径：**`Settings` → `Time & language` → `Language & region`**
  * **`Country or region`（国家或地区）**：`United States`（`GeoId = 244`）
  * **`Preferred languages`（首选语言）**：装好 `English (United States)` 并**拖到第 1 位**；`简体中文` 留在第 2 位，中文输入法照常打字
  * **`Windows display language`（显示语言）** 和 **`Regional format`（区域格式）**：都切到 `English (United States)`
* 注销重新登录就生效了，Claude 客户端再打开会自动切到 `en-US`。
* **Windows 11 家庭中文版（单语言版）提示**：国内大部分品牌笔记本出厂预装的是「家庭中文版」，微软锁定了单语言限制，无法直接切换为英文显示语言。如果你想在主力机切换英文系统，可以在电商平台（如淘宝）购买 **Windows 11 专业版激活码**，在 `设置 → 系统 → 激活 → 更改产品密钥` 中输入即可无损升级到专业版（不丢数据）并解锁英文语言包；如果不想升级专业版，可以直接看文末的虚拟机方案。
* **别去动**「非 Unicode 程序的语言 (`SystemLocale`)」，留着 `zh-CN` 不然国内老软件容易乱码。

### 5. 电脑名字去掉中文
很多笔记本出厂名字叫 `张三的LAPTOP`，Electron 应用和账号里的「本地设备」列表会直接读主机名。
* 路径：**`Settings` → `System` → `About`** → 点 **`Rename this PC`**，改成纯英文比如 `MY-LAPTOP`，重启生效。

---

## 三、如果这台电脑以前登过「被封的旧号」，务必彻底清干净

以前封过的号留在本地的设备指纹（`ant-did`）、MSIX 缓存、还有默认浏览器里的旧 Cookie/LocalStorage，很容易把新号一块带沟里。清理前先**把 Claude、Chrome、Edge 全部彻底退出**。

### 1. 清 Claude 桌面端和 CLI 的全部本地目录
> **注意这个大坑**：新版 MSIX 版 Claude 客户端的数据已经不在 `%APPDATA%\Claude` 了，而是搬到了 **`%LOCALAPPDATA%\Claude-Data\claude_pzs8sxrjxfjjc\`**！只清 Roaming 等于白清。

确认不需要保留里面的旧配置后，把下面几个目录全清掉：
```powershell
$paths = @(
  "$env:APPDATA\Claude",
  "$env:LOCALAPPDATA\Claude",
  "$env:LOCALAPPDATA\Claude-Data",
  "$env:LOCALAPPDATA\Claude-3p",
  "$env:LOCALAPPDATA\Claude Nest-3p",
  "$env:LOCALAPPDATA\claude-cli-nodejs",
  "$env:USERPROFILE\.claude",
  "$env:USERPROFILE\.claude.json",
  "$env:USERPROFILE\.claude.json.backup"
)
foreach ($p in $paths) {
  if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}
Get-ChildItem "$env:TEMP" -Filter "*claude*" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
```
*(如果装过 VS Code 的 Claude Code 插件，顺便留意下没有旧号凭据；再跑一遍 `cmdkey /list` 确认 Windows 凭据管理器里也没有旧 Anthropic 凭据。)*

### 2. 精准清掉 Chrome / Edge 里的旧 Claude 数据（绝不动其他网站！）
桌面客户端或 Claude Code 以后走浏览器重新登录时，会直接拉起你的默认浏览器。万一 Chrome 里某个旧 Profile 还躺着被封号的 Cookie 或 LocalStorage，一登录就串味了。

直接用仓库里的脚本清，**只删 `claude.ai` / `claude.com` / `anthropic.com`，Google、GitHub、OpenAI、书签密码全都不碰**：

```powershell
# 先预览会删哪些东西
python .\scripts\clean-browser-claude.py --dry-run
# 确认没问题再动手
python .\scripts\clean-browser-claude.py
```

*(另外顺手打开 `chrome://password-manager/passwords` 检查一下，如果之前保存过被封旧号的自动填充密码，一并删掉免得以后点错。)*

如果浏览器 `Local Storage\leveldb` 里还留着旧号键，可以用 Node 精准剔除（在临时目录装 `classic-level`，清完把临时目录一删，不留垃圾）：
```powershell
mkdir "$env:TEMP\ldb-clean" -Force | Out-Null
cd "$env:TEMP\ldb-clean"; npm init -y; npm install classic-level --no-audit --no-fund
node "<仓库路径>\scripts\clean-browser-localstorage.mjs" --dry-run
node "<仓库路径>\scripts\clean-browser-localstorage.mjs"
```

---

## 四、免插件给 Chrome / Edge 锁死 WebRTC

不用装第三方扩展，也不会让 Chrome 弹出「由您的组织管理」的横幅。关掉 Chrome 和 Edge 后直接跑脚本：

```powershell
python .\scripts\harden-browser-webrtc.py --dry-run
python .\scripts\harden-browser-webrtc.py
```

实测修改后，Chrome 发 STUN 探测直接返回 **`cands: []`（0 条候选地址）**，访问 `browserleaks.com/webrtc` 完全 `No Leak`。以后要是碰到某些纯 P2P 网页通话连不上，跑一句 `python .\scripts\harden-browser-webrtc.py --revert` 就能一键还原。

---

## 五、Claude 客户端设置 & Cowork 沙箱的真实情况

### 1. 客户端里必改的 2 个开关
* 刚装完停在欢迎页时，点 `文件 → 设置` 或 `Ctrl + ,` 没反应是正常的，先登录进聊天主界面就能打开设置。
* 进 **Desktop（桌面应用）** 设置：
  * **`Launch at login`（开机时运行）**：❌ 关（任务管理器 → Startup apps 里也禁用 `Claude`）。
  * **`Keep Claude in system tray`（在系统托盘中保持运行 / `menuBarEnabled`）**：❌ **关掉！** 关了以后点右上角 `×` 就能彻底关进程，不用提心吊胆怕它缩在托盘里、你关梯子时偷偷联网。
  * **`Keep computer awake`（保持计算机唤醒）**：✅ 建议开着，跑长任务不断线。
* Windows 设置里的 `Apps → Installed apps → Claude → Advanced options`：如果你习惯把窗口最小化挂着跑很长的代码任务，`Let this app run in background` 留着 **`Power optimized (recommended)`** 就好，别改成 `Never`，省得系统把长任务挂起。
* 账户设置里**绝对不要绑国内 `+86` 手机号开短信验证**；顺手看一眼登录历史，确认清一色都是你的 VPS 所在城市。

### 2. 关掉 Claude 后任务管理器里的 `cowork-svc.exe` 是啥？Cowork 沙箱会漏 IP 吗？
很多人关掉 Claude 窗口，发现任务管理器里还躺着一个占 6 MB 内存的 `cowork-svc.exe`（服务名 `CoworkVMService`），其实不用慌：
* **平时不联网**：实测它空载时 **`TCP = 0`、`UDP = 0`**，不会偷偷发请求。
* **为什么 `services.msc` 里改不动它的启动类型？** 它是微软 MSIX 打包服务（`WIN32_PACKAGED_PROCESS`），服务管理器里下拉框默认锁灰。如果你不想让它开机自启、但又想保留 Cowork 按需能用，右键 **Start → `Terminal (Admin)`** 跑这一行把它改成「手动触发 (`3`)」，重启后生效：
  ```powershell
  Stop-Service -Name CoworkVMService -Force; Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\CoworkVMService' -Name Start -Value 3
  ```
  *(如果确定永远不用 Cowork 沙箱，把 `3` 改成 `4` 就是彻底禁用，不影响正常聊天和本地 Claude Code。)*
* **跑 Cowork 沙箱任务会不会漏 IPv6 或绕过代理？**
  翻过 `C:\ProgramData\Claude\Logs\cowork-service.log` 的底层日志确认过：Cowork 沙箱**根本不挂外部虚拟网卡**，所有流量都经内部 `vsock:1024` 进宿主机进程 `cowork-svc.exe` 自带的纯 IPv4 虚拟网络（日志里明确写了 **`ipv6=off`**），而且上了双保险：
  1. `cowork-svc.exe` 会自动把宿主机环境变量 `127.0.0.1:7890` 映射成 `172.16.10.254:7890` 塞给沙箱；
  2. 就算沙箱里跑不认环境变量的底层命令，包最终还是宿主机 `cowork-svc.exe` 发出去的，照样被 **Clash Verge TUN + Strict Route** 兜死。
  * *小提示*：清过旧目录后第一次开 Cowork 会下载几百 MB 的新 Linux 沙箱镜像（`claudevm.bundle`），等一两分钟就好，期间别关 Clash。

---

## 六、不想改主力机语言和时区？用 Hyper-V 虚拟机分支

如果你因为工作软件原因不想把主力 Windows 改成英文或美西时区，可以在本机开一台英文版 Windows 10/11 的虚拟机（专业版直接用自带 Hyper-V；家庭中文版可用免费版 VMware Workstation 或 VirtualBox），**而且虚拟机里面完全不用装 Clash**：
1. 宿主机正常开着 **Clash Verge TUN + Strict Route**，并关掉宿主机物理网卡 IPv6；
2. Hyper-V 虚拟机走默认 `Default Switch`（NAT），流量出宿主机时会自动被宿主机 TUN 接管；
3. 虚拟机里面只需做 3 件事：取消勾选虚拟网卡的 IPv6、系统对齐美西时区和英文美国地区、在浏览器打开 `browserleaks.com/ip`、`/webrtc`、`/dns` 和 `whoer.net` 确认全绿 0 泄露。

---

## 七、全部改完后跑一遍只读体检

改完重启一次电脑，跑仓库自带的一键体检脚本（只查不改）：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\audit-windows.ps1 -ExpectedExitIP "<YOUR_VPS_IP>"
```

看到出口 IPv4、零 IPv6、Fake-IP DNS、系统定位关闭、纯英文主机名、浏览器 0 残留与 WebRTC 锁死全部 `[PASS]`，电脑端就彻底毕业了！手机端请直接看独立手册：[`IPHONE_GUIDE.md`](../IPHONE_GUIDE.md)。
