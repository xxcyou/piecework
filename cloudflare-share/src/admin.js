/**
 * 管理页面（单密码登录，无数据库账号体系）
 *
 * 安全：
 *  - 密码以 SHA-256 与 env.ADMIN_PASSWORD_SHA256 比较（常量时间）
 *    也支持直接配 env.ADMIN_PASSWORD（明文，二者取其一，hash 优先）
 *  - 会话是无状态签名 Cookie：值 = "<过期时间>.<HMAC(secret, exp)>"
 *    HttpOnly + Secure + SameSite=Strict，密钥来自 ADMIN_SESSION_SECRET
 *  - 登录失败限流（每 IP 10 次/10 分钟）
 *  - 所有接口都要求有效会话
 *  - 只能看/删，不能改内容；不显示 deleteToken
 */

const COOKIE = 'pw_admin';
const SESSION_SEC = 8 * 3600;

export async function handleAdmin(request, env, url) {
  const path = url.pathname;

  if (path === '/admin/login' && request.method === 'POST') {
    return login(request, env);
  }
  if (path === '/admin/logout' && request.method === 'POST') {
    return new Response(null, {
      status: 303,
      headers: { Location: '/admin', 'Set-Cookie': `${COOKIE}=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Strict` },
    });
  }
  if (path === '/admin/api/shares') {
    if (!(await authed(request, env))) return jsonResp({ ok: false, error: 'unauthorized' }, 401);
    return listShares(env, url);
  }
  if (path === '/admin/api/revoke' && request.method === 'POST') {
    if (!(await authed(request, env))) return jsonResp({ ok: false, error: 'unauthorized' }, 401);
    return revoke(request, env);
  }
  if (path === '/admin/api/stats') {
    if (!(await authed(request, env))) return jsonResp({ ok: false, error: 'unauthorized' }, 401);
    return stats(env);
  }
  if (path === '/admin' && request.method === 'GET') {
    if (!(await authed(request, env))) return html(loginPage());
    return html(dashPage());
  }
  return html(notFoundPage(), 404);
}

// ───────────────────────── 登录 ─────────────────────────

async function login(request, env) {
  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  const rlKey = `rl:admin:${ip}:${Math.floor(Date.now() / 600000)}`;
  const cur = parseInt((await env.SHARES.get(rlKey)) || '0', 10);
  if (cur >= 10) return html(msgPage('尝试太多次，请 10 分钟后再试'), 429);
  await env.SHARES.put(rlKey, String(cur + 1), { expirationTtl: 605 });

  const form = await request.formData();
  const pw = String(form.get('password') || '');
  if (!(await checkPassword(pw, env))) {
    return html(msgPage('密码不对'), 401);
  }
  const exp = Date.now() + SESSION_SEC * 1000;
  const sig = await sign(env, String(exp));
  const cookie = `${COOKIE}=${exp}.${sig}; Path=/; Max-Age=${SESSION_SEC}; HttpOnly; Secure; SameSite=Strict`;
  return new Response(null, { status: 303, headers: { Location: '/admin', 'Set-Cookie': cookie } });
}

async function checkPassword(pw, env) {
  const hashEnv = (env.ADMIN_PASSWORD_SHA256 || '').toLowerCase();
  const plain = env.ADMIN_PASSWORD || '';
  if (!hashEnv && !plain) return false; // 没配置 = 禁用后台
  const h = await sha256Hex(pw);
  if (hashEnv) return timingSafeEqual(h, hashEnv);
  return timingSafeEqual(h, await sha256Hex(plain));
}

async function authed(request, env) {
  const cookie = pickCookie(request.headers.get('Cookie') || '', COOKIE);
  if (!cookie) return false;
  const i = cookie.lastIndexOf('.');
  if (i <= 0) return false;
  const exp = cookie.slice(0, i);
  const sig = cookie.slice(i + 1);
  const t = parseInt(exp, 10);
  if (!t || Date.now() > t) return false;
  const expect = await sign(env, exp);
  return timingSafeEqual(sig, expect);
}

async function sign(env, text) {
  const secret = env.ADMIN_SESSION_SECRET
    || env.ADMIN_PASSWORD_SHA256
    || env.ADMIN_PASSWORD
    || '';
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode('pw-admin|' + secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const s = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text));
  return [...new Uint8Array(s)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

// ───────────────────────── 数据接口 ─────────────────────────

async function listShares(env, url) {
  const cursor = url.searchParams.get('cursor') || undefined;
  const limit = Math.min(parseInt(url.searchParams.get('limit') || '30', 10) || 30, 100);
  const page = await env.SHARES.list({ prefix: 's:', cursor, limit });
  const rows = [];
  for (const k of page.keys) {
    const raw = await env.SHARES.get(k.name);
    if (!raw) continue;
    let r;
    try { r = JSON.parse(raw); } catch { continue; }
    rows.push({
      code: pretty(k.name.slice(2)),
      size: r.size,
      partCount: r.partCount,
      note: r.note || '',
      createdAt: r.createdAt,
      expiresAt: r.expiresAt,
      expired: r.expiresAt ? Date.now() > r.expiresAt : false,
    });
  }
  rows.sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
  return jsonResp({
    ok: true,
    rows,
    cursor: page.cursor || null,
    list_complete: !!page.list_complete,
  });
}

async function revoke(request, env) {
  let body;
  try { body = await request.json(); } catch { return jsonResp({ ok: false, error: 'bad_json' }, 400); }
  const code = norm(body.code || '');
  if (code.length !== 16) return jsonResp({ ok: false, error: 'bad_code' }, 400);
  const key = `s:${code}`;
  const exists = await env.SHARES.get(key);
  if (!exists) return jsonResp({ ok: false, error: 'not_found' }, 404);
  await env.SHARES.delete(key);
  return jsonResp({ ok: true });
}

async function stats(env) {
  let total = 0, bytes = 0, cursor = undefined, expired = 0;
  for (let i = 0; i < 20; i++) {
    const page = await env.SHARES.list({ prefix: 's:', cursor, limit: 200 });
    for (const k of page.keys) {
      total++;
      const raw = await env.SHARES.get(k.name);
      if (!raw) continue;
      try {
        const r = JSON.parse(raw);
        bytes += r.size || 0;
        if (r.expiresAt && Date.now() > r.expiresAt) expired++;
      } catch {}
    }
    if (page.list_complete) break;
    cursor = page.cursor;
  }
  return jsonResp({ ok: true, total, bytes, expired });
}

// ───────────────────────── HTML ─────────────────────────

const style = `
*{box-sizing:border-box}
body{margin:0;font:14px/1.6 -apple-system,"PingFang SC","Microsoft YaHei",sans-serif;background:#0f1115;color:#e8ecf3}
.wrap{max-width:980px;margin:0 auto;padding:28px 18px 60px}
h1{font-size:19px;margin:0 0 4px;font-weight:800}
.sub{color:#8b93a1;font-size:12px;margin-bottom:20px}
.card{background:#171a21;border:1px solid #262b36;border-radius:14px;padding:16px}
table{width:100%;border-collapse:collapse;font-size:12.5px}
th,td{text-align:left;padding:9px 8px;border-bottom:1px solid #232833}
th{color:#8b93a1;font-weight:600;font-size:11px}
tr:last-child td{border-bottom:none}
code{font-family:ui-monospace,Menlo,monospace;font-size:12px;letter-spacing:.5px}
.badge{display:inline-block;padding:1px 7px;border-radius:20px;font-size:10px;background:#1d2740;color:#7aa6ff}
.badge.warn{background:#2a1d1d;color:#ff9b9b}
.btn{background:#2f6bff;color:#fff;border:none;border-radius:9px;padding:7px 13px;font-size:12px;cursor:pointer}
.btn.ghost{background:transparent;border:1px solid #2b3140;color:#c8d1e0}
.btn.danger{background:#3a1f22;color:#ff9b9b;border:1px solid #4a2529}
input[type=password]{width:100%;padding:11px 12px;border-radius:10px;border:1px solid #2b3140;background:#0f1115;color:#e8ecf3;font-size:14px}
.row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
.stat{display:flex;gap:14px;margin-bottom:16px;flex-wrap:wrap}
.stat div{background:#171a21;border:1px solid #262b36;border-radius:12px;padding:10px 14px;min-width:120px}
.stat b{display:block;font-size:18px}
.stat span{color:#8b93a1;font-size:11px}
.muted{color:#8b93a1;font-size:11.5px}
.empty{color:#8b93a1;text-align:center;padding:28px 0;font-size:12.5px}
`;

function html(body, status = 200) {
  return new Response(`<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>分享码管理</title><style>${style}</style></head><body><div class="wrap">${body}</div></body></html>`, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

function loginPage() {
  return `<h1>分享码管理</h1><div class="sub">Piecework 备份分享码服务</div>
  <div class="card" style="max-width:380px">
    <form method="POST" action="/admin/login">
      <label class="muted">管理密码</label>
      <div style="height:8px"></div>
      <input type="password" name="password" autofocus autocomplete="current-password">
      <div style="height:14px"></div>
      <button class="btn" style="width:100%;padding:11px">登录</button>
    </form>
  </div>`;
}

function dashPage() {
  return `<div class="row" style="justify-content:space-between">
    <div><h1>分享码管理</h1><div class="sub">共 <span id="total">–</span> 条 · 已过期 <span id="expired">–</span> 条 · 占用 <span id="bytes">–</span></div></div>
    <form method="POST" action="/admin/logout"><button class="btn ghost">退出</button></form>
  </div>
  <div class="stat">
    <div><b id="s1">–</b><span>分享码总数</span></div>
    <div><b id="s2">–</b><span>存储占用</span></div>
    <div><b id="s3">–</b><span>已过期未清</span></div>
  </div>
  <div class="card">
    <div class="row" style="justify-content:space-between;margin-bottom:10px">
      <b style="font-size:13px">分享码列表</b>
      <button class="btn ghost" onclick="load(true)">刷新</button>
    </div>
    <div id="list"><div class="empty">加载中…</div></div>
    <div class="row" style="justify-content:center;margin-top:12px">
      <button class="btn ghost" id="more" style="display:none" onclick="load(false)">加载更多</button>
    </div>
  </div>
  <script>
  let cursor=null;
  const fmtB=b=>b>1048576?(b/1048576).toFixed(2)+' MB':(b/1024).toFixed(0)+' KB';
  const fmtT=t=>t?new Date(t).toLocaleString('zh-CN',{hour12:false}):'–';
  async function api(u,o){const r=await fetch(u,o);if(r.status===401){location='/admin';throw 0}return r.json()}
  async function stats(){
    const s=await api('/admin/api/stats');
    if(!s.ok)return;
    s1.textContent=s.total; s2.textContent=fmtB(s.bytes); s3.textContent=s.expired;
    total.textContent=s.total; expired.textContent=s.expired; bytes.textContent=fmtB(s.bytes);
  }
  async function load(reset){
    if(reset){cursor=null;document.getElementById('list').innerHTML='<div class="empty">加载中…</div>'}
    const q=new URLSearchParams({limit:'30'}); if(cursor)q.set('cursor',cursor);
    const d=await api('/admin/api/shares?'+q);
    if(!d.ok)return;
    cursor=d.cursor;
    const box=document.getElementById('list');
    if(reset && (!d.rows||!d.rows.length)){
      box.innerHTML='<div class="empty">还没有分享码</div>';return;
    }
    if(reset)box.innerHTML='';
    if(!d.rows.length)box.innerHTML='<div class="empty">没有更多了</div>';
    const tb=document.createElement('table');
    tb.innerHTML='<thead><tr><th>分享码</th><th>大小</th><th>分片</th><th>备注</th><th>创建</th><th>状态</th><th></th></tr></thead>';
    const body=document.createElement('tbody');
    d.rows.forEach(r=>{
      const tr=document.createElement('tr');
      const st=r.expired?'<span class="badge warn">已过期</span>':'<span class="badge">有效至 '+fmtT(r.expiresAt)+'</span>';
      tr.innerHTML='<td><code>'+r.code+'</code></td><td>'+fmtB(r.size||0)+'</td><td>'+(r.partCount||0)+'</td><td>'+(r.note||'')+'</td><td>'+fmtT(r.createdAt)+'</td><td>'+st+'</td>';
      const td=document.createElement('td');
      const b=document.createElement('button');b.className='btn danger';b.textContent='删除';
      b.onclick=async()=>{if(!confirm('删除 '+r.code+' ？删除后该分享码立即失效'))return;
        await api('/admin/api/revoke',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code:r.code})});
        load(true);stats();};
      td.appendChild(b);tr.appendChild(td);body.appendChild(tr);
    });
    tb.appendChild(body);
    box.appendChild(tb);
    const more=document.getElementById('more');
    more.style.display = cursor ? 'inline-block':'none';
  }
  load(true);stats();
  </script>`;
}

function msgPage(t){return `<h1>提示</h1><div class="card" style="max-width:380px">${t}<div style="height:14px"></div><a class="btn ghost" href="/admin">返回</a></div>`}
function notFoundPage(){return '<h1>404</h1><div class="card">没有这个页面</div>'}

// ───────────────────────── 工具 ─────────────────────────

export function pretty(code){return code.replace(/(.{4})(?=.)/g,'$1-')}
export function norm(code){return String(code||'').toUpperCase().replace(/[^0-9A-Z]/g,'')}

async function sha256Hex(t){
  const d=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(t));
  return [...new Uint8Array(d)].map(x=>x.toString(16).padStart(2,'0')).join('');
}
function timingSafeEqual(a,b){
  a=String(a);b=String(b);if(a.length!==b.length)return false;
  let d=0;for(let i=0;i<a.length;i++)d|=a.charCodeAt(i)^b.charCodeAt(i);
  return d===0;
}
function pickCookie(header,name){
  for(const part of header.split(';')){
    const i=part.indexOf('=');if(i<0)continue;
    if(part.slice(0,i).trim()===name)return part.slice(i+1).trim();
  }
  return '';
}
function jsonResp(o,s=200){
  return new Response(JSON.stringify(o),{status:s,headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'}});
}
