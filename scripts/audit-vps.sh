#!/usr/bin/env bash
# Claude Survival Playbook - VPS 端一键只读安全与双协议体检脚本
# 用法（在 Ubuntu VPS 上运行）：bash audit-vps.sh

set -u

echo "================================================================"
echo "  Claude Survival Playbook - VPS 安全与双协议只读体检"
echo "================================================================"

echo ""
echo "[1/6] 系统版本、内存与 Swap"
uname -sr
free -h

echo ""
echo "[2/6] 内核拥塞控制 (BBR) 与 UDP 缓冲区"
echo "  tcp_congestion_control = $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo N/A)"
echo "  default_qdisc          = $(sysctl -n net.core.default_qdisc 2>/dev/null || echo N/A)"
echo "  rmem_max / wmem_max    = $(sysctl -n net.core.rmem_max 2>/dev/null || echo N/A) / $(sysctl -n net.core.wmem_max 2>/dev/null || echo N/A)"

echo ""
echo "[3/6] 核心服务运行状态"
for svc in x-ui hysteria-server fail2ban ufw unattended-upgrades; do
  if systemctl list-unit-files "${svc}.service" >/dev/null 2>&1; then
    st=$(systemctl is-active "${svc}" 2>/dev/null || true)
    en=$(systemctl is-enabled "${svc}" 2>/dev/null || true)
    printf "  %-22s active=%-10s enabled=%s\n" "${svc}" "${st}" "${en}"
  else
    printf "  %-22s 未安装\n" "${svc}"
  fi
done

echo ""
echo "[4/6] 监听端口一览 (检查是否存在默认 2053/2096 暴露)"
ss -tulnp | grep -E 'LISTEN|UNCONN' | head -n 30

echo ""
echo "[5/6] UFW 防火墙与 Fail2ban 状态"
ufw status numbered 2>/dev/null || echo "  UFW 未安装或需 root 权限查看"
echo "--- Fail2ban ---"
fail2ban-client status 2>/dev/null || echo "  Fail2ban 未运行或需 root 权限查看"

echo ""
echo "[6/6] VPS 公网 IPv4 出口与 Anthropic 连通性测试"
echo "  IPv4 (api4.ipify.org): $(curl -4s --max-time 8 https://api4.ipify.org || echo FAILED)"
echo "  Cloudflare Trace:"
curl -4s --max-time 8 https://1.1.1.1/cdn-cgi/trace | grep -E '^(ip|loc|colo|warp)=' | sed 's/^/    /'
echo -n "  Anthropic API (IPv4):  HTTP "
curl -4s --max-time 8 -o /dev/null -w "%{http_code}\n" https://api.anthropic.com/v1/messages || echo "FAILED"

echo ""
echo "检查敏感文件权限 (推荐 600 / 640)："
ls -ld /etc/x-ui /etc/x-ui/x-ui.db /etc/hysteria /etc/hysteria/config.yaml /etc/hysteria/server.key 2>/dev/null || true
echo "================================================================"
