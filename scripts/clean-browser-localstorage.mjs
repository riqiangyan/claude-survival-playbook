#!/usr/bin/env node
/**
 * Claude Survival Playbook - 精准清理 Chrome / Edge LevelDB 中的 Claude/Anthropic 键
 *
 * 作用：
 *   仅按 Origin 精准删除 Local Storage\leveldb、Session Storage、Service Worker\Database
 *   中属于 claude.ai / claude.com / anthropic.com / claudeusercontent.com 的键并执行
 *   LevelDB Compaction 物理擦除，100% 完整保留其他网站的所有 LocalStorage 数据！
 *
 * 使用方法（先彻底关闭 Chrome 与 Edge）：
 *   1. 在临时目录安装 classic-level：
 *      mkdir %TEMP%\ldb-clean && cd /d %TEMP%\ldb-clean && npm init -y && npm install classic-level
 *   2. 预览（不修改）：
 *      node <path-to>\clean-browser-localstorage.mjs --dry-run
 *   3. 执行清理：
 *      node <path-to>\clean-browser-localstorage.mjs
 */

import fs from 'fs';
import path from 'path';
import { execSync } from 'child_process';
import { createRequire } from 'module';

const require = createRequire(path.join(process.cwd(), 'package.json'));
let ClassicLevel;
try {
  ({ ClassicLevel } = require('classic-level'));
} catch {
  console.error('[ERROR] 未在当前工作目录找到 classic-level 依赖。');
  console.error('        请先在临时目录执行: npm init -y && npm install classic-level --no-audit --no-fund');
  process.exit(1);
}

const DRY_RUN = process.argv.includes('--dry-run');
const DOMAINS = ['claude.ai', 'claude.com', 'anthropic.com', 'claudeusercontent.com'];

function browsersRunning() {
  if (process.platform !== 'win32') return [];
  const out = execSync('tasklist /FO CSV /NH', { encoding: 'utf8' }).toLowerCase();
  return ['chrome.exe', 'msedge.exe'].filter((p) => out.includes(`"${p}"`));
}

function keyMatchesOrigin(keyStr) {
  const low = keyStr.toLowerCase();
  return DOMAINS.some(
    (d) =>
      low.includes(`://${d}`) ||
      low.includes(`.${d}`) ||
      low.startsWith(`_https://${d}`) ||
      low.startsWith(`meta:https://${d}`) ||
      low.startsWith(`metaaccess:https://${d}`)
  );
}

async function cleanLocalStorage(dbPath, label) {
  if (!fs.existsSync(dbPath)) return;
  const db = new ClassicLevel(dbPath, {
    keyEncoding: 'buffer',
    valueEncoding: 'buffer',
    createIfMissing: false,
  });
  await db.open();
  let total = 0;
  const toDelete = [];
  for await (const [k] of db.iterator()) {
    total++;
    if (keyMatchesOrigin(k.toString('latin1'))) toDelete.push(k);
  }
  if (!DRY_RUN && toDelete.length > 0) {
    await db.batch(toDelete.map((key) => ({ type: 'del', key })));
    await db.compactRange(Buffer.from([]), Buffer.from([0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]));
  }
  await db.close();
  const tag = DRY_RUN ? 'DRY-RUN' : 'CLEANED';
  console.log(`[${tag}] ${label} [LocalStorage]: total=${total}, matched=${toDelete.length}, preserved=${total - toDelete.length}`);
}

async function cleanSessionStorage(dbPath, label) {
  if (!fs.existsSync(dbPath)) return;
  const db = new ClassicLevel(dbPath, {
    keyEncoding: 'buffer',
    valueEncoding: 'buffer',
    createIfMissing: false,
  });
  try {
    await db.open();
  } catch (e) {
    console.log(`[SKIP] ${label} [SessionStorage]: ${e.message}`);
    return;
  }
  let total = 0;
  const badMapIds = new Set();
  const entries = [];
  for await (const [k, v] of db.iterator()) {
    total++;
    const ks = k.toString('latin1');
    const vs = v.toString('latin1');
    entries.push([k, ks]);
    if (ks.startsWith('namespace-') && DOMAINS.some((d) => ks.toLowerCase().includes(d))) {
      if (vs) badMapIds.add(vs);
    }
  }
  const toDelete = [];
  for (const [k, ks] of entries) {
    if (ks.startsWith('namespace-') && DOMAINS.some((d) => ks.toLowerCase().includes(d))) {
      toDelete.push(k);
    } else if (ks.startsWith('map-')) {
      const parts = ks.split('-');
      if (parts.length >= 2 && badMapIds.has(parts[1])) toDelete.push(k);
    }
  }
  if (!DRY_RUN && toDelete.length > 0) {
    await db.batch(toDelete.map((key) => ({ type: 'del', key })));
    await db.compactRange(Buffer.from([]), Buffer.from([0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]));
  }
  await db.close();
  const tag = DRY_RUN ? 'DRY-RUN' : 'CLEANED';
  console.log(`[${tag}] ${label} [SessionStorage]: total=${total}, matched=${toDelete.length}, preserved=${total - toDelete.length}`);
}

async function cleanServiceWorkerDb(dbPath, label) {
  if (!fs.existsSync(dbPath)) return;
  const db = new ClassicLevel(dbPath, {
    keyEncoding: 'buffer',
    valueEncoding: 'buffer',
    createIfMissing: false,
  });
  try {
    await db.open();
  } catch (e) {
    console.log(`[SKIP] ${label} [ServiceWorkerDB]: ${e.message}`);
    return;
  }
  let total = 0;
  const toDelete = [];
  for await (const [k, v] of db.iterator()) {
    total++;
    const ks = k.toString('latin1').toLowerCase();
    const vs = v.toString('latin1').toLowerCase();
    if (
      DOMAINS.some(
        (d) =>
          ks.includes(d) ||
          (ks.startsWith('reg:') && vs.includes(d)) ||
          (ks.startsWith('unique_origin:') && ks.includes(d))
      )
    ) {
      toDelete.push(k);
    }
  }
  if (!DRY_RUN && toDelete.length > 0) {
    await db.batch(toDelete.map((key) => ({ type: 'del', key })));
    await db.compactRange(Buffer.from([]), Buffer.from([0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]));
  }
  await db.close();
  const tag = DRY_RUN ? 'DRY-RUN' : 'CLEANED';
  console.log(`[${tag}] ${label} [ServiceWorkerDB]: total=${total}, matched=${toDelete.length}, preserved=${total - toDelete.length}`);
}

(async () => {
  if (!DRY_RUN) {
    const running = browsersRunning();
    if (running.length > 0) {
      console.error(`[ERROR] 检测到浏览器正在运行：${running.join(', ')}，请彻底关闭后再执行。`);
      process.exit(1);
    }
  }
  const localAppData = process.env.LOCALAPPDATA || '';
  const browsers = [
    ['Chrome', path.join(localAppData, 'Google', 'Chrome', 'User Data')],
    ['Edge', path.join(localAppData, 'Microsoft', 'Edge', 'User Data')],
  ];
  for (const [bname, bdir] of browsers) {
    if (!fs.existsSync(bdir)) continue;
    for (const prof of fs.readdirSync(bdir).sort()) {
      if (prof !== 'Default' && !prof.startsWith('Profile ')) continue;
      const pdir = path.join(bdir, prof);
      if (!fs.statSync(pdir).isDirectory()) continue;
      const label = `${bname} [${prof}]`;
      await cleanLocalStorage(path.join(pdir, 'Local Storage', 'leveldb'), label);
      await cleanSessionStorage(path.join(pdir, 'Session Storage'), label);
      await cleanServiceWorkerDb(path.join(pdir, 'Service Worker', 'Database'), label);
    }
  }
})();
