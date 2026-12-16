#!/usr/bin/env python3
"""
Claude Survival Playbook - Chrome / Edge 全 Profile 免插件 WebRTC 防泄露脚本

功能：
  直接以无 BOM 纯 UTF-8 原子写入 Chrome 与 Edge 全部 Profile 的 Preferences，
  将 webrtc.ip_handling_policy 设为 "disable_non_proxied_udp"（经实测 0 候选地址、
  无需第三方扩展、不弹「由您的组织管理」提示、重启持久生效）。

用法：
  先彻底关闭 Chrome 与 Edge，然后运行：
    python scripts/harden-browser-webrtc.py --dry-run   # 预览
    python scripts/harden-browser-webrtc.py             # 应用加固
    python scripts/harden-browser-webrtc.py --revert    # 恢复默认（删除该字段）
"""

import argparse
import json
import os
import subprocess
import sys

VALID_POLICIES = (
    "disable_non_proxied_udp",
    "default_public_interface_only",
    "default_public_and_private_interfaces",
    "default",
)


def browsers_running() -> list[str]:
    if os.name != "nt":
        return []
    out = subprocess.run(
        ["tasklist", "/FO", "CSV", "/NH"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout.lower()
    found = []
    for proc in ("chrome.exe", "msedge.exe"):
        if f'"{proc}"' in out:
            found.append(proc)
    return found


def iter_browser_profiles():
    local_app_data = os.environ.get("LOCALAPPDATA", "")
    roots = [
        ("Chrome", os.path.join(local_app_data, "Google", "Chrome", "User Data")),
        ("Edge", os.path.join(local_app_data, "Microsoft", "Edge", "User Data")),
    ]
    for bname, bdir in roots:
        if not os.path.isdir(bdir):
            continue
        for prof in sorted(os.listdir(bdir)):
            if prof != "Default" and not prof.startswith("Profile "):
                continue
            pref = os.path.join(bdir, prof, "Preferences")
            if os.path.isfile(pref):
                yield bname, prof, pref


def main() -> int:
    parser = argparse.ArgumentParser(description="Harden Chrome/Edge WebRTC IP handling policy.")
    parser.add_argument("--dry-run", action="store_true", help="仅预览变更，不写入文件")
    parser.add_argument(
        "--policy",
        default="disable_non_proxied_udp",
        choices=VALID_POLICIES,
        help="WebRTC 策略（默认 disable_non_proxied_udp）",
    )
    parser.add_argument("--revert", action="store_true", help="移除 webrtc.ip_handling_policy 恢复浏览器默认行为")
    args = parser.parse_args()

    if not args.dry_run:
        running = browsers_running()
        if running:
            print(f"[ERROR] 检测到浏览器正在运行：{', '.join(running)}。")
            print("        请先彻底退出所有 Chrome / Edge 窗口（包括托盘后台进程）后再运行本脚本。")
            return 1

    count = 0
    for bname, prof, pref in iter_browser_profiles():
        count += 1
        with open(pref, "r", encoding="utf-8-sig") as f:
            data = json.load(f)

        current = None
        if isinstance(data.get("webrtc"), dict):
            current = data["webrtc"].get("ip_handling_policy")

        if args.revert:
            target_desc = "<REMOVED/DEFAULT>"
            if args.dry_run:
                print(f"[DRY-RUN] {bname} [{prof}]: {current} -> {target_desc}")
                continue
            if isinstance(data.get("webrtc"), dict):
                data["webrtc"].pop("ip_handling_policy", None)
                if not data["webrtc"]:
                    data.pop("webrtc", None)
        else:
            target_desc = args.policy
            if args.dry_run:
                print(f"[DRY-RUN] {bname} [{prof}]: {current} -> {target_desc}")
                continue
            if not isinstance(data.get("webrtc"), dict):
                data["webrtc"] = {}
            data["webrtc"]["ip_handling_policy"] = args.policy

        tmp = pref + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        os.replace(tmp, pref)

        # 写后立即回读验证（确保无 BOM 且 JSON 有效）
        with open(pref, "r", encoding="utf-8") as f:
            verified = json.load(f).get("webrtc", {}).get("ip_handling_policy")
        print(f"[OK] {bname} [{prof}]: {current} -> {verified}")

    if count == 0:
        print("[INFO] 未找到 Chrome 或 Edge Profile。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
