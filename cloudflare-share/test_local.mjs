// 本地跑一遍 Worker 逻辑（假 KV），验证创建/查询/删除/后台
import worker from './src/worker.js';

class FakeKV {
  constructor(){ this.m = new Map(); }
  async get(k){ const v=this.m.get(k); return v===undefined?null:v.v; }
  async put(k,v,opts){ this.m.set(k,{v,exp:opts?.expirationTtl?Date.now()+opts.expirationTtl*1000:null}); }
  async delete(k){ this.m.delete(k); }
  async list({prefix='',cursor,limit=100}={}){
    const all=[...this.m.entries()].filter(([k])=>k.startsWith(prefix)).map(([k])=>k);
    all.sort();
    const start = cursor?parseInt(Buffer.from(cursor,'base64').toString(),10):0;
    const slice = all.slice(start, start+limit);
    const next = start+limit < all.length ? Buffer.from(String(start+limit)).toString('base64') : null;
    return { keys: slice.map(name=>({name})), cursor: next, list_complete: !next };
  }
}

const env = {
  SHARES: new FakeKV(),
  ALLOWED_HOSTS: 'taimg.y4cc.cc',
  DEFAULT_TTL_DAYS: '30',
  MAX_PARTS: '60',
  MAX_PART_BYTES: '20971520',
  MAX_TOTAL_BYTES: '2147483648',
  ADMIN_PASSWORD: 'test-pass-123',
};

const base = 'https://share.test';
const call = (path, init) => worker.fetch(new Request(base+path, init), env, {});

function ok(name, cond, extra='') {
  console.log((cond?'PASS':'FAIL')+'  '+name+(cond?'':'  '+extra));
  if(!cond) process.exitCode = 1;
}

// 1) 健康
let r = await call('/v1/health');
ok('health', r.status===200 && (await r.json()).ok);

// 2) 创建
r = await call('/v1/share', {
  method:'POST', headers:{'Content-Type':'application/json','CF-Connecting-IP':'1.1.1.1'},
  body: JSON.stringify({v:1,size:300,parts:[
    {url:'https://taimg.y4cc.cc/file/a.bin',size:200,sha256:'aa'},
    {url:'https://taimg.y4cc.cc/file/b.bin',size:100,sha256:'bb'},
  ], note:'11月'}),
});
const created = await r.json();
ok('create', r.status===200 && created.ok && created.partCount===2, JSON.stringify(created));
const code = created.code;
console.log('     分享码:', code, '大小:', created.size);

// 3) 查询
r = await call('/v1/share/'+code.replace(/-/g,''));
const got = await r.json();
ok('get', r.status===200 && got.ok && got.parts.length===2 && got.note==='11月', JSON.stringify(got));

// 4) 非法域名被拒
r = await call('/v1/share', {method:'POST', headers:{'Content-Type':'application/json','CF-Connecting-IP':'1.1.1.2'},
  body: JSON.stringify({v:1,parts:[{url:'https://evil.com/x.bin',size:10}]})});
ok('reject foreign host', r.status===400 && (await r.json()).error==='bad_part_url');

// 5) 大小不一致被拒
r = await call('/v1/share', {method:'POST', headers:{'Content-Type':'application/json','CF-Connecting-IP':'1.1.1.3'},
  body: JSON.stringify({v:1,size:999,parts:[{url:'https://taimg.y4cc.cc/file/a.bin',size:10}]})});
ok('reject size mismatch', r.status===400);

// 6) 不存在的码
r = await call('/v1/share/AAAAAAAABBBBBBBB');
ok('404 for unknown', r.status===404);

// 7) 删除需要 token
r = await call('/v1/share/'+code.replace(/-/g,''), {method:'DELETE', headers:{'X-Delete-Token':'wrong'}});
ok('delete needs token', r.status===403);
r = await call('/v1/share/'+code.replace(/-/g,''), {method:'DELETE', headers:{'X-Delete-Token':created.deleteToken}});
ok('delete with token', r.status===200);
r = await call('/v1/share/'+code.replace(/-/g,''));
ok('gone after delete', r.status===404);

// 8) 后台：未登录跳登录页
r = await call('/admin');
const html1 = await r.text();
ok('admin login page', r.status===200 && html1.includes('管理密码'));

// 9) 后台登录
r = await call('/admin/login', {method:'POST', body: new URLSearchParams({password:'test-pass-123'}),
  headers:{'Content-Type':'application/x-www-form-urlencoded','CF-Connecting-IP':'9.9.9.9'}});
const setCookie = r.headers.get('Set-Cookie')||'';
const cookie = setCookie.split(';')[0];
ok('admin login', r.status===303 && cookie.startsWith('pw_admin='), setCookie);

// 10) 后台列表需要 cookie
r = await call('/admin/api/shares');
ok('api rejects without cookie', r.status===401);
r = await call('/admin/api/shares', {headers:{'Cookie':cookie}});
const list = await r.json();
ok('api list with cookie', r.status===200 && list.ok && Array.isArray(list.rows));

// 11) stats
r = await call('/admin/api/stats', {headers:{'Cookie':cookie}});
const st = await r.json();
ok('stats', r.status===200 && st.ok && typeof st.total==='number');

// 12) 错误密码
r = await call('/admin/login', {method:'POST', body:new URLSearchParams({password:'bad'}),
  headers:{'Content-Type':'application/x-www-form-urlencoded','CF-Connecting-IP':'9.9.9.8'}});
ok('bad password rejected', r.status===401);
