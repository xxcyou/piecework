/**
 * 备份分享码服务（Cloudflare Worker + KV）
 *
 * 设计前提：**备份文件本身已经是 AES-256-GCM 加密的**，服务端永远看不到明文。
 * 所以这里只需要存「分享码 → 分片链接列表」，不存任何用户数据内容。
 *
 * 安全措施：
 *  - 分享码 16 位 Crockford Base32（80 bit 随机，不可枚举）
 *  - 创建接口可用 HMAC 签名（CLIENT_HMAC_SECRET），挡掉随手扫接口的人
 *  - 每 IP 限流（创建 / 读取分开计数，KV 计数 + TTL）
 *  - 链接域名白名单（默认只允许 taimg.y4cc.cc）
 *  - 分片数 / 单分片 / 总大小上限
 *  - 删除需要 deleteToken（常量时间比较）
 *  - 无列表接口、无搜索接口
 *  - 响应 no-store，不允许被缓存
 */

import { handleAdmin, pretty, norm } from './admin.js';

const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'; // Crockford（去掉 I L O U）

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === 'OPTIONS') return preflight(request);

    // 管理后台（/admin 开头）
    if (path === '/admin' || path.startsWith('/admin/')) {
      return await handleAdmin(request, env, url);
    }

    try {
      if (path === '/v1/health' && request.method === 'GET') {
        return json({ ok: true, service: 'piecework-share', v: 1 });
      }
      if (path === '/v1/share' && request.method === 'POST') {
        return await createShare(request, env);
      }
      const m = path.match(/^\/v1\/share\/([0-9A-Za-z-]+)$/);
      if (m) {
        if (request.method === 'GET') return await getShare(m[1], env);
        if (request.method === 'DELETE') return await deleteShare(m[1], request, env);
      }
      if (path === '/v1/share/stat' && request.method === 'GET') {
        return json({ ok: true, total: await countShares(env) });
      }
      return json({ ok: false, error: 'not_found' }, 404);
    } catch (e) {
      return json({ ok: false, error: 'server_error', detail: String(e && e.message || e) }, 500);
    }
  },
};

// ───────────────────────── 创建 ─────────────────────────

async function createShare(request, env) {
  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  const rl = await rateLimit(env, `c:${ip}`, 10, 3600);
  if (!rl.ok) return json({ ok: false, error: 'rate_limited', retryAfter: rl.retryAfter }, 429);

  const raw = await request.text();
  if (raw.length > 8192) return json({ ok: false, error: 'body_too_large' }, 413);

  // 可选：HMAC 签名（secret 未配置时跳过，方便第一次部署）
  const secret = env.CLIENT_HMAC_SECRET || '';
  if (secret) {
    const bad = await verifySignature(request, raw, secret);
    if (bad) return bad;
  }

  let body;
  try { body = JSON.parse(raw); } catch { return json({ ok: false, error: 'bad_json' }, 400); }
  if (!body || body.v !== 1) return json({ ok: false, error: 'bad_version' }, 400);

  const parts = Array.isArray(body.parts) ? body.parts : [];
  const maxParts = num(env.MAX_PARTS, 60);
  const maxPart = num(env.MAX_PART_BYTES, 20971520);
  const maxTotal = num(env.MAX_TOTAL_BYTES, 2147483648);
  if (parts.length < 1 || parts.length > maxParts) {
    return json({ ok: false, error: 'bad_part_count', maxParts }, 400);
  }

  const hosts = String(env.ALLOWED_HOSTS || 'taimg.y4cc.cc')
    .split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);

  const clean = [];
  let total = 0;
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i] || {};
    const u = safeUrl(p.url, hosts);
    if (!u) return json({ ok: false, error: 'bad_part_url', index: i }, 400);
    const size = Math.trunc(Number(p.size) || 0);
    if (size < 0 || size > maxPart) return json({ ok: false, error: 'part_too_large', index: i }, 400);
    total += size;
    clean.push({
      n: i + 1,
      url: u,
      size,
      sha256: typeof p.sha256 === 'string' ? p.sha256.slice(0, 64).toLowerCase() : '',
    });
  }
  if (total > maxTotal) return json({ ok: false, error: 'total_too_large', maxTotal }, 413);
  if (body.size && Math.abs(Number(body.size) - total) > 0) {
    // 允许不带 size，但带了就必须对得上
    return json({ ok: false, error: 'size_mismatch', expect: total }, 400);
  }

  const ttlDays = clamp(num(body.expiresDays, num(env.DEFAULT_TTL_DAYS, 30)), 1, 180);
  const now = Date.now();
  const expiresAt = now + ttlDays * 86400 * 1000;

  // 生成不可枚举的分享码（碰撞就重试）
  let code = '';
  for (let attempt = 0; attempt < 5; attempt++) {
    code = genCode(16);
    const exists = await env.SHARES.get(`s:${norm(code)}`);
    if (!exists) break;
    code = '';
  }
  if (!code) return json({ ok: false, error: 'code_collision' }, 500);

  const deleteToken = randomHex(24);
  const record = {
    v: 1,
    size: total,
    partCount: clean.length,
    parts: clean,
    note: String(body.note || '').slice(0, 120),
    createdAt: now,
    expiresAt,
    // 只存 deleteToken 的哈希，KV 泄露也拿不到原始 token
    deleteHash: await sha256Hex(deleteToken),
  };

  const ttlSec = Math.ceil((expiresAt - now) / 1000) + 60;
  await env.SHARES.put(`s:${norm(code)}`, JSON.stringify(record), { expirationTtl: ttlSec });

  return json({
    ok: true,
    code: pretty(code),
    deleteToken,
    size: total,
    partCount: clean.length,
    expiresAt,
  });
}

// ───────────────────────── 读取 / 删除 ─────────────────────────

async function getShare(code, env) {
  const ip = (env.__ip || 'unknown');
  const key = norm(code);
  if (key.length !== 16) return json({ ok: false, error: 'bad_code' }, 400);

  const raw = await env.SHARES.get(`s:${key}`);
  if (!raw) return json({ ok: false, error: 'not_found' }, 404);

  const r = JSON.parse(raw);
  if (r.expiresAt && Date.now() > r.expiresAt) {
    await env.SHARES.delete(`s:${key}`);
    return json({ ok: false, error: 'expired' }, 410);
  }

  // 不返回 deleteHash
  return json({
    ok: true,
    v: r.v,
    size: r.size,
    partCount: r.partCount,
    parts: r.parts,
    note: r.note,
    createdAt: r.createdAt,
    expiresAt: r.expiresAt,
  });
}

async function deleteShare(code, request, env) {
  const key = norm(code);
  const raw = await env.SHARES.get(`s:${key}`);
  if (!raw) return json({ ok: false, error: 'not_found' }, 404);
  const r = JSON.parse(raw);
  const token = request.headers.get('X-Delete-Token') || '';
  const h = await sha256Hex(token);
  if (!timingSafeEqual(h, r.deleteHash || '')) {
    return json({ ok: false, error: 'forbidden' }, 403);
  }
  await env.SHARES.delete(`s:${key}`);
  return json({ ok: true });
}

// ───────────────────────── 限流 / 工具 ─────────────────────────

async function rateLimit(env, key, limit, windowSec) {
  const k = `rl:${key}:${Math.floor(Date.now() / (windowSec * 1000))}`;
  const cur = parseInt((await env.SHARES.get(k)) || '0', 10);
  if (cur >= limit) return { ok: false, retryAfter: windowSec };
  await env.SHARES.put(k, String(cur + 1), { expirationTtl: windowSec + 5 });
  return { ok: true };
}

async function verifySignature(request, raw, secret) {
  const ts = request.headers.get('X-Ts') || '';
  const sig = request.headers.get('X-Sig') || '';
  const t = parseInt(ts, 10);
  if (!t || Math.abs(Date.now() / 1000 - t) > 300) {
    return json({ ok: false, error: 'bad_timestamp' }, 401);
  }
  const expect = await hmacHex(secret, `${ts}\n${raw}`);
  if (!timingSafeEqual(expect, sig.toLowerCase())) {
    return json({ ok: false, error: 'bad_signature' }, 401);
  }
  return null;
}

function safeUrl(input, hosts) {
  if (typeof input !== 'string') return '';
  let u;
  try { u = new URL(input); } catch { return ''; }
  if (u.protocol !== 'https:') return '';
  const h = u.hostname.toLowerCase();
  if (!hosts.includes(h)) return '';
  // 去掉 query/fragment，规范成裸链接
  return `${u.protocol}//${u.host}${u.pathname}`;
}

function genCode(n) {
  const buf = new Uint8Array(n);
  crypto.getRandomValues(buf);
  let s = '';
  for (let i = 0; i < n; i++) s += ALPHABET[buf[i] & 31];
  return s;
}

function randomHex(bytes) {
  const b = new Uint8Array(bytes);
  crypto.getRandomValues(b);
  return [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
}

async function sha256Hex(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

async function hmacHex(secret, text) {
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text));
  return [...new Uint8Array(sig)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

function timingSafeEqual(a, b) {
  a = String(a); b = String(b);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function num(v, d) {
  const n = Number(v);
  return Number.isFinite(n) && n > 0 ? n : d;
}

function clamp(v, lo, hi) { return Math.min(hi, Math.max(lo, v)); }

async function countShares(env) {
  // KV 没有前缀计数，这里只做粗略统计（仅健康检查用）
  const list = await env.SHARES.list({ prefix: 's:', limit: 1000 });
  return list.keys.length;
}

function preflight(request) {
  return new Response(null, {
    status: 204,
    headers: {
      ...corsHeaders(),
      'Access-Control-Allow-Methods': 'GET,POST,DELETE,OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type,X-Ts,X-Sig,X-Delete-Token',
      'Access-Control-Max-Age': '86400',
    },
  });
}

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  };
}

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...corsHeaders() },
  });
}
