<#
.SYNOPSIS
    Claude Survival Playbook - Windows 本机全栈防泄露一键只读体检脚本
.DESCRIPTION
    纯只读检查，绝不修改任何系统设置、文件或浏览器数据。
    兼容 Windows PowerShell 5.1 与 PowerShell 7+。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\audit-windows.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\audit-windows.ps1 -ExpectedExitIP "203.0.113.10"
#>
param(
    [string]$ExpectedExitIP = ""
)

$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$script:PassCount = 0
$script:WarnCount = 0
$script:FailCount = 0

function Write-Check {
    param(
        [ValidateSet("PASS", "WARN", "FAIL", "INFO")]
        [string]$Status,
        [string]$Label,
        [string]$Detail
    )
    switch ($Status) {
        "PASS" { $script:PassCount++; $color = "Green" }
        "WARN" { $script:WarnCount++; $color = "Yellow" }
        "FAIL" { $script:FailCount++; $color = "Red" }
        "INFO" { $color = "Cyan" }
    }
    Write-Host ("[{0}] " -f $Status) -ForegroundColor $color -NoNewline
    Write-Host ("{0}: " -f $Label) -NoNewline
    Write-Host $Detail
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host "  Claude Survival Playbook - Windows 全栈防泄露只读体检 (Read-Only)" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

# -----------------------------------------------------------------
# 1. 公网 IPv4 / IPv6 与 Cloudflare 边缘检查
# -----------------------------------------------------------------
Write-Host "`n[1/6] 网络出口、IPv6 防泄露与 Cloudflare 边缘核对" -ForegroundColor White

$ip64 = $null
try {
    $ip64 = (Invoke-RestMethod -Uri "https://api64.ipify.org" -TimeoutSec 10).ToString().Trim()
    if ($ExpectedExitIP -and ($ip64 -ne $ExpectedExitIP)) {
        Write-Check "FAIL" "公网出口 IP (api64)" "$ip64（预期为 $ExpectedExitIP，出口不符！）"
    } elseif ($ip64 -match ":") {
        Write-Check "FAIL" "公网出口 IP (api64)" "$ip64（检测到 IPv6 出口泄露！）"
    } else {
        Write-Check "PASS" "公网纯 IPv4 出口" $ip64
    }
} catch {
    Write-Check "FAIL" "公网出口 IP (api64)" "请求失败（请检查代理连接是否通畅）"
}

try {
    $ip6 = (Invoke-RestMethod -Uri "https://api6.ipify.org" -TimeoutSec 4).ToString().Trim()
    Write-Check "FAIL" "IPv6 泄露检测 (api6)" "检测到可连通的 IPv6 出口：$ip6"
} catch {
    Write-Check "PASS" "IPv6 泄露检测 (api6)" "无法连通 IPv6（零 IPv6 泄露）"
}

try {
    $trace = (Invoke-WebRequest -Uri "https://1.1.1.1/cdn-cgi/trace" -UseBasicParsing -TimeoutSec 10).Content
    $cfMap = @{}
    foreach ($line in ($trace -split "`n")) {
        if ($line -match "^(ip|loc|colo|tls|warp)=(.+)$") { $cfMap[$matches[1]] = $matches[2].Trim() }
    }
    $cfSummary = "ip=$($cfMap['ip']) | loc=$($cfMap['loc']) | colo=$($cfMap['colo']) | tls=$($cfMap['tls'])"
    if ($cfMap['loc'] -in @("CN", "HK", "MO", "RU", "BY", "KP", "IR")) {
        Write-Check "FAIL" "Cloudflare 边缘回显" "$cfSummary（位于非支持地区！）"
    } else {
        Write-Check "PASS" "Cloudflare 边缘回显" $cfSummary
    }
} catch {
    Write-Check "WARN" "Cloudflare 边缘回显" "请求 1.1.1.1/cdn-cgi/trace 超时"
}

# 物理网卡 IPv6 绑定检查
$upPhysical = Get-NetAdapter | Where-Object {
    $_.Status -eq "Up" -and $_.Name -notmatch "Meta|Wintun|vEthernet|Loopback"
}
foreach ($nic in $upPhysical) {
    $v6 = (Get-NetAdapterBinding -Name $nic.Name -ComponentID ms_tcpip6).Enabled
    if ($v6) {
        Write-Check "FAIL" "物理网卡 [$($nic.Name)] IPv6" "已启用（强烈建议取消勾选 TCP/IPv6 防裸奔泄露）"
    } else {
        Write-Check "PASS" "物理网卡 [$($nic.Name)] IPv6" "已禁用 (False)"
    }
}

$v6Default = Get-NetRoute -AddressFamily IPv6 -DestinationPrefix "::/0"
if ($v6Default) {
    Write-Check "WARN" "IPv6 默认路由 (::/0)" ("存在默认路由：" + (($v6Default | ForEach-Object { $_.InterfaceAlias }) -join ", "))
} else {
    Write-Check "PASS" "IPv6 默认路由 (::/0)" "无（干净）"
}

# -----------------------------------------------------------------
# 2. Windows SMHNR DNS 防泄露检查（Fake-IP 验证）
# -----------------------------------------------------------------
Write-Host "`n[2/6] DNS 防泄露检查（验证 Clash TUN + Strict Route Fake-IP）" -ForegroundColor White

foreach ($dom in @("claude.ai", "api.anthropic.com")) {
    $res = Resolve-DnsName $dom -NoHostsFile -DnsOnly -QuickTimeout | Where-Object { $_.IPAddress }
    $addrs = $res | ForEach-Object { "$($_.Type):$($_.IPAddress)" }
    $hasAAAA = $res | Where-Object { $_.Type -eq "AAAA" }
    $allFake = ($res.Count -gt 0) -and (($res | Where-Object { $_.IPAddress -notmatch "^198\.18\." }).Count -eq 0)
    if ($allFake -and -not $hasAAAA) {
        Write-Check "PASS" "DNS [$dom]" (($addrs -join ", ") + "（纯净 Fake-IP，无 SMHNR 泄露）")
    } elseif ($hasAAAA) {
        Write-Check "FAIL" "DNS [$dom]" (($addrs -join ", ") + "（检测到 AAAA 泄露/污染！请在 Clash Verge 开启 TUN Strict Route）")
    } elseif ($res.Count -gt 0) {
        Write-Check "WARN" "DNS [$dom]" (($addrs -join ", ") + "（非 Fake-IP，请确认是否已启用 Clash TUN Fake-IP 模式）")
    } else {
        Write-Check "WARN" "DNS [$dom]" "未解析到记录"
    }
}

$cvSvc = Get-Service "clash_verge_service"
if ($cvSvc -and $cvSvc.Status -eq "Running") {
    Write-Check "PASS" "Clash Verge Service" "Running ($($cvSvc.StartType))"
} else {
    Write-Check "INFO" "Clash Verge Service" "未检测到运行中的 clash_verge_service（如使用其他客户端请忽略）"
}

# -----------------------------------------------------------------
# 3. 系统定位、主机名、时区与语言环境检查
# -----------------------------------------------------------------
Write-Host "`n[3/6] 系统定位、主机名、时区与语言对齐检查" -ForegroundColor White

$hklmLoc = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location").Value
$hkcuLoc = (Get-ItemProperty "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location\NonPackaged").Value
if ($hklmLoc -eq "Deny") {
    Write-Check "PASS" "Windows 系统定位服务" "系统级总开关已关闭 (HKLM=Deny，彻底阻断 Wi-Fi BSSID 定位)"
} elseif ($hkcuLoc -eq "Deny") {
    Write-Check "WARN" "Windows 系统定位服务" "桌面应用已禁 (NonPackaged=Deny)，建议在 Settings -> Privacy & security -> Location 关闭总开关"
} else {
    Write-Check "FAIL" "Windows 系统定位服务" "处于开启状态 (HKLM=$hklmLoc, NonPackaged=$hkcuLoc)！笔记本连 Wi-Fi 易暴露国内真实城市"
}

$pcName = $env:COMPUTERNAME
if ($pcName -match "[\u4e00-\u9fff]") {
    Write-Check "WARN" "计算机名 (Hostname)" "$pcName（包含中文字符，建议改为纯英文如 MY-LAPTOP）"
} else {
    Write-Check "PASS" "计算机名 (Hostname)" "$pcName（纯英文/ASCII）"
}

$tz = Get-TimeZone
$loc = Get-WinHomeLocation
$ui = Get-UICulture
$cult = Get-Culture
if ($tz.Id -match "China Standard Time") {
    Write-Check "WARN" "系统时区" "$($tz.Id) (UTC+08:00)（若主力本机直跑 Claude，建议对齐 VPS 所在时区并加配北京时间副时钟）"
} else {
    Write-Check "PASS" "系统时区" "$($tz.Id) ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))"
}

if ($loc.GeoId -eq 45) {
    Write-Check "WARN" "国家或地区 (GeoId)" "$($loc.GeoId) ($($loc.HomeLocation))（建议与 VPS 地区对齐，如 United States = 244）"
} else {
    Write-Check "PASS" "国家或地区 (GeoId)" "$($loc.GeoId) ($($loc.HomeLocation))"
}
Write-Check "INFO" "UI 语言 / 区域格式" "UILanguage=$($ui.Name) | Format=$($cult.Name)"

# -----------------------------------------------------------------
# 4. 代理环境变量与凭据/残留检查
# -----------------------------------------------------------------
Write-Host "`n[4/6] 代理环境变量、端口与旧 API Key 检查" -ForegroundColor White

$hp = [Environment]::GetEnvironmentVariable("HTTPS_PROXY", "User")
if ($hp) {
    Write-Check "INFO" "用户级 HTTPS_PROXY" $hp
} else {
    Write-Check "INFO" "用户级 HTTPS_PROXY" "未设置（TUN 模式仍会兜底，设置 http://127.0.0.1:7890 可额外利好 CLI 与 Cowork）"
}

$anthEnv = Get-ChildItem Env: | Where-Object { $_.Name -match "^(ANTHROPIC|CLAUDE)_" }
if ($anthEnv) {
    Write-Check "WARN" "ANTHROPIC/CLAUDE 环境变量" ("检测到：" + (($anthEnv | ForEach-Object { $_.Name }) -join ", ") + "（确认是否为当前有效配置）")
} else {
    Write-Check "PASS" "ANTHROPIC/CLAUDE 环境变量" "无多余旧 Key/BaseURL 残留"
}

# -----------------------------------------------------------------
# 5. Chrome / Edge 浏览器 WebRTC 策略与 Claude 站点残留检查
# -----------------------------------------------------------------
Write-Host "`n[5/6] 默认浏览器 (Chrome / Edge) WebRTC 策略与 Claude 站点残留检查" -ForegroundColor White

$browsers = @{
    "Chrome" = Join-Path $env:LOCALAPPDATA "Google\Chrome\User Data"
    "Edge"   = Join-Path $env:LOCALAPPDATA "Microsoft\Edge\User Data"
}
$hasPython = [bool](Get-Command python -ErrorAction SilentlyContinue)

foreach ($bname in $browsers.Keys) {
    $bdir = $browsers[$bname]
    if (-not (Test-Path $bdir)) { continue }
    $profs = Get-ChildItem $bdir -Directory | Where-Object { $_.Name -eq "Default" -or $_.Name -like "Profile *" } | Sort-Object Name
    foreach ($p in $profs) {
        $prefPath = Join-Path $p.FullName "Preferences"
        $webrtcVal = "未配置(默认)"
        if (Test-Path $prefPath) {
            try {
                $json = Get-Content $prefPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($json.webrtc -and $json.webrtc.ip_handling_policy) {
                    $webrtcVal = $json.webrtc.ip_handling_policy
                }
            } catch {
                $webrtcVal = "读取失败(检查是否存在UTF-8 BOM)"
            }
        }
        $idbDir = Join-Path $p.FullName "IndexedDB"
        $idbCnt = 0
        if (Test-Path $idbDir) {
            $idbCnt = (Get-ChildItem $idbDir | Where-Object { $_.Name -match "claude|anthropic" } | Measure-Object).Count
        }
        $ckInfo = if ($hasPython) { "未找到Cookies文件" } else { "未装Python跳过SQLite" }
        $ckFile = Join-Path $p.FullName "Network\Cookies"
        if ($hasPython -and (Test-Path $ckFile)) {
            $pyCode = @'
import sqlite3, shutil, tempfile, os, sys
t = os.path.join(tempfile.gettempdir(), "ck_aud.db")
try:
    shutil.copy2(sys.argv[1], t)
except PermissionError:
    print("LOCKED")
    sys.exit(0)
c = sqlite3.connect(t)
n = c.execute("SELECT COUNT(*) FROM cookies WHERE host_key LIKE ? OR host_key LIKE ?", ("%claude%", "%anthropic%")).fetchone()[0]
c.close()
os.remove(t)
print(n)
'@
            $pyRes = (($pyCode | python - $ckFile 2>$null) -join "").Trim()
            if ($pyRes -eq "LOCKED") { $ckInfo = "浏览器运行中跳过(请关闭后复检)" }
            elseif ($pyRes -match "^\d+$") { $ckInfo = $pyRes }
        }
        $label = "$bname [$($p.Name)]"
        if ($webrtcVal -eq "disable_non_proxied_udp" -and $idbCnt -eq 0 -and ($ckInfo -eq "0" -or $ckInfo -like "*跳过*" -or $ckInfo -eq "未找到Cookies文件")) {
            Write-Check "PASS" $label "webrtc=$webrtcVal | claude_cookies=$ckInfo | claude_idb=$idbCnt"
        } elseif ($webrtcVal -ne "disable_non_proxied_udp") {
            Write-Check "WARN" $label "webrtc=$webrtcVal（可运行 scripts/harden-browser-webrtc.py 加固） | claude_cookies=$ckInfo | claude_idb=$idbCnt"
        } else {
            Write-Check "INFO" $label "webrtc=$webrtcVal | claude_cookies=$ckInfo | claude_idb=$idbCnt（若含旧被封号请运行 clean-browser-claude.py）"
        }
    }
}

# -----------------------------------------------------------------
# 6. Claude Desktop 与 CoworkVMService 状态检查
# -----------------------------------------------------------------
Write-Host "`n[6/6] Claude Desktop 客户端与 Cowork 沙箱服务检查" -ForegroundColor White

$legacyDir = Join-Path $env:APPDATA "Claude"
if (Test-Path $legacyDir) {
    Write-Check "WARN" "旧版路径 (%APPDATA%\Claude)" "存在（如曾登过旧被封号，请核实并清理）"
} else {
    Write-Check "PASS" "旧版路径 (%APPDATA%\Claude)" "不存在（无旧路径残留）"
}

$msixCfg = Get-ChildItem (Join-Path $env:LOCALAPPDATA "Claude-Data") -Filter "config.json" -Recurse | Select-Object -First 1
if ($msixCfg) {
    try {
        $cd = Get-Content $msixCfg.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        $deskCfgPath = Join-Path $msixCfg.DirectoryName "claude_desktop_config.json"
        $tray = "未知"
        if (Test-Path $deskCfgPath) {
            $d2 = Get-Content $deskCfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $d2.preferences.menuBarEnabled) { $tray = $d2.preferences.menuBarEnabled }
        }
        Write-Check "INFO" "Claude Desktop (MSIX)" "locale=$($cd.locale) | menuBarEnabled(托盘常驻)=$tray"
        if ($tray -eq $true) {
            Write-Check "WARN" "托盘常驻开关" "当前开启：建议在客户端设置关闭「Keep Claude in system tray」，避免关窗后后台联网"
        }
    } catch {}
} else {
    Write-Check "INFO" "Claude Desktop (MSIX)" "未检测到已登录的 Claude-Data 配置"
}

$cw = Get-CimInstance Win32_Service -Filter "Name='CoworkVMService'"
if ($cw) {
    $cwReg = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\CoworkVMService").Start
    Write-Check "INFO" "CoworkVMService" "State=$($cw.State) | StartMode=$($cw.StartMode) | RegistryStart=$cwReg（2=自动, 3=手动触发, 4=禁用）"
}

# -----------------------------------------------------------------
# 汇总
# -----------------------------------------------------------------
Write-Host "`n=================================================================" -ForegroundColor Cyan
Write-Host ("  体检完成：PASS={0}  |  WARN={1}  |  FAIL={2}" -f $script:PassCount, $script:WarnCount, $script:FailCount) -ForegroundColor White
Write-Host "=================================================================" -ForegroundColor Cyan
if ($script:FailCount -gt 0) {
    Write-Host "存在 FAIL 高风险项，请对照 docs/02-windows-setup.md 逐项修复后再登录 Claude。" -ForegroundColor Red
    exit 1
} else {
    Write-Host "核心防泄露项未检出红灯！请结合 WARN 项按需完成最后加固。" -ForegroundColor Green
    exit 0
}
