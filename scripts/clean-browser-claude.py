#!/usr/bin/env python3
"""
Claude Survival Playbook - Chrome / Edge 精准清理 Claude/Anthropic 站点数据脚本

特点：
  仅删除匹配 claude / anthropic 域名的：
    1. Network/Cookies（含 top_frame_site_key 分区 Cookie）并 VACUUM 压缩
    2. IndexedDB 目录
    3. WebStorage/QuotaManager 存储桶记录及对应桶目录
    4. DIPS（Bounce Tracking）记录
    5. Network/Reporting and NEL 记录
    6. Preferences 中的站点权限异常项

  100% 保留你的 Google、GitHub、OpenAI、书签、扩展和密码，绝不伤害其他网站！
  如需进一步清除 Local Storage (LevelDB) 中的站点键，请配合运行 clean-browser-localstorage.mjs。

用法：
  先彻底关闭 Chrome 与 Edge，然后运行：
    python scripts/clean-browser-claude.py --dry-run   # 仅预览扫描结果
    python scripts/clean-browser-claude.py             # 执行精准清理
"""

import argparse
import json
import os
import shutil
import sqlite3
import subprocess
import sys

KEYWORDS = ("claude", "anthropic")


def matches(text) -> bool:
    if not text:
        return False
    low = str(text).lower()
    return any(k in low for k in KEYWORDS)


def browsers_running() -> list[str]:
    if os.name != "nt":
        return []
    out = subprocess.run(
        ["tasklist", "/FO", "CSV", "/NH"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout.lower()
    return [p for p in ("chrome.exe", "msedge.exe") if f'"{p}"' in out]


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
            pdir = os.path.join(bdir, prof)
            if os.path.isdir(pdir):
                yield bname, prof, pdir


def process_profile(bname: str, prof: str, pdir: str, dry_run: bool) -> None:
    stats = {"cookies": 0, "idb": 0, "buckets": 0, "dips": 0, "nel": 0, "prefs": 0}

    # 1. Cookies
    for rel in ("Network/Cookies", "Cookies"):
        ck = os.path.join(pdir, rel)
        if not os.path.isfile(ck):
            continue
        con = sqlite3.connect(ck)
        try:
            cols = [r[1] for r in con.execute("PRAGMA table_info(cookies)").fetchall()]
            where = "host_key LIKE '%claude%' OR host_key LIKE '%anthropic%'"
            if "top_frame_site_key" in cols:
                where += " OR top_frame_site_key LIKE '%claude%' OR top_frame_site_key LIKE '%anthropic%'"
            if dry_run:
                stats["cookies"] += con.execute(f"SELECT COUNT(*) FROM cookies WHERE {where}").fetchone()[0]
            else:
                cur = con.execute(f"DELETE FROM cookies WHERE {where}")
                stats["cookies"] += cur.rowcount
                con.commit()
                if cur.rowcount > 0:
                    con.execute("VACUUM")
        finally:
            con.close()

    # 2. IndexedDB
    idb = os.path.join(pdir, "IndexedDB")
    if os.path.isdir(idb):
        for entry in list(os.listdir(idb)):
            if matches(entry):
                stats["idb"] += 1
                if not dry_run:
                    shutil.rmtree(os.path.join(idb, entry), ignore_errors=False)

    # 3. WebStorage/QuotaManager
    for qrel in ("WebStorage/QuotaManager", "QuotaManager"):
        qm = os.path.join(pdir, qrel)
        if not os.path.isfile(qm):
            continue
        con = sqlite3.connect(qm)
        try:
            where = (
                "host LIKE '%claude%' OR host LIKE '%anthropic%' "
                "OR storage_key LIKE '%claude%' OR storage_key LIKE '%anthropic%'"
            )
            rows = con.execute(f"SELECT id FROM buckets WHERE {where}").fetchall()
            stats["buckets"] += len(rows)
            if not dry_run and rows:
                for (bid,) in rows:
                    for bpath in (
                        os.path.join(pdir, "WebStorage", str(bid)),
                        os.path.join(pdir, "Storage", "ext", str(bid)),
                    ):
                        if os.path.exists(bpath):
                            shutil.rmtree(bpath, ignore_errors=False)
                con.execute(f"DELETE FROM buckets WHERE {where}")
                con.commit()
                con.execute("VACUUM")
        except sqlite3.Error:
            pass
        finally:
            con.close()

    # 4. DIPS (Bounce Tracking)
    dips = os.path.join(pdir, "DIPS")
    if os.path.isfile(dips):
        con = sqlite3.connect(dips)
        try:
            where = "site LIKE '%claude%' OR site LIKE '%anthropic%'"
            if dry_run:
                stats["dips"] += con.execute(f"SELECT COUNT(*) FROM bounces WHERE {where}").fetchone()[0]
            else:
                cur = con.execute(f"DELETE FROM bounces WHERE {where}")
                stats["dips"] += cur.rowcount
                con.commit()
                if cur.rowcount > 0:
                    con.execute("VACUUM")
        except sqlite3.Error:
            pass
        finally:
            con.close()

    # 5. Network/Reporting and NEL
    nel = os.path.join(pdir, "Network", "Reporting and NEL")
    if os.path.isfile(nel):
        con = sqlite3.connect(nel)
        try:
            tbls = [r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()]
            changed = False
            for t in tbls:
                cols = [r[1] for r in con.execute(f"PRAGMA table_info({t})").fetchall()]
                for c in cols:
                    if c in ("host", "origin", "endpoint_url", "nik_top_frame_site"):
                        where = f"{c} LIKE '%claude%' OR {c} LIKE '%anthropic%'"
                        if dry_run:
                            stats["nel"] += con.execute(f"SELECT COUNT(*) FROM {t} WHERE {where}").fetchone()[0]
                        else:
                            cur = con.execute(f"DELETE FROM {t} WHERE {where}")
                            if cur.rowcount > 0:
                                stats["nel"] += cur.rowcount
                                changed = True
            if not dry_run and changed:
                con.commit()
                con.execute("VACUUM")
        except sqlite3.Error:
            pass
        finally:
            con.close()

    # 6. Preferences site exceptions
    pref = os.path.join(pdir, "Preferences")
    if os.path.isfile(pref):
        try:
            with open(pref, "r", encoding="utf-8-sig") as f:
                data = json.load(f)
            ex = data.get("profile", {}).get("content_settings", {}).get("exceptions", {})
            changed = False
            if isinstance(ex, dict):
                for entries in ex.values():
                    if isinstance(entries, dict):
                        for k in list(entries.keys()):
                            if matches(k):
                                stats["prefs"] += 1
                                if not dry_run:
                                    del entries[k]
                                    changed = True
            if not dry_run and changed:
                tmp = pref + ".tmp"
                with open(tmp, "w", encoding="utf-8") as f:
                    json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
                os.replace(tmp, pref)
        except Exception as e:
            print(f"  [WARN] {bname} [{prof}] Preferences 读取异常: {e}")

    tag = "DRY-RUN" if dry_run else "CLEANED"
    print(f"[{tag}] {bname} [{prof}] -> {stats}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Surgically clean Claude/Anthropic site data from Chrome & Edge.")
    parser.add_argument("--dry-run", action="store_true", help="仅扫描统计，不执行删除")
    args = parser.parse_args()

    if not args.dry_run:
        running = browsers_running()
        if running:
            print(f"[ERROR] 检测到浏览器正在运行：{', '.join(running)}，请彻底关闭后再运行。")
            return 1

    for bname, prof, pdir in iter_browser_profiles():
        process_profile(bname, prof, pdir, args.dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main())
