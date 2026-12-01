#!/usr/bin/env bash
# 一键部署分享码服务
#
# 用法：
#   export CLOUDFLARE_API_TOKEN=xxxxx
#   export ADMIN_PASSWORD='你的后台密码'
#   export CLIENT_HMAC_SECRET="$(openssl rand -hex 32)"   # 可选但建议
#   bash deploy.sh
set -euo pipefail
cd "$(dirname "$0")"

: "${CLOUDFLARE_API_TOKEN:?请先 export CLOUDFLARE_API_TOKEN}"
: "${ADMIN_PASSWORD:?请先 export ADMIN_PASSWORD（管理后台密码）}"

echo "== 1/5 确认账号 =="
ACC=$(curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  https://api.cloudflare.com/client/v4/accounts | \
  python3 -c "import json,sys;d=json.load(sys.stdin);print(d['result'][0]['id'] if d.get('result') else '')")
[ -n "$ACC" ] || { echo "拿不到 Account ID，检查 token 权限（需要 Account 读取权限）"; exit 1; }
echo "Account: $ACC"
export CLOUDFLARE_ACCOUNT_ID="$ACC"

echo "== 2/5 创建 KV（已存在则复用）=="
KV_ID=$(wrangler kv namespace list 2>/dev/null | python3 -c "
import json,sys
try: arr=json.load(sys.stdin)
except: arr=[]
for n in arr:
    if n.get('title','').startswith('piecework-share-SHARES') or n.get('title')=='SHARES':
        print(n['id']); break
" || true)
if [ -z "$KV_ID" ]; then
  OUT=$(wrangler kv namespace create SHARES 2>&1 | tee /dev/stderr)
  KV_ID=$(echo "$OUT" | grep -oE '"id"\s*=\s*"[a-f0-9]{32}"' | grep -oE '[a-f0-9]{32}' | head -1)
  if [ -z "$KV_ID" ]; then
    KV_ID=$(echo "$OUT" | grep -oE '[a-f0-9]{32}' | head -1)
  fi
fi
[ -n "$KV_ID" ] || { echo "创建 KV 失败"; exit 1; }
echo "KV: $KV_ID"

echo "== 3/5 写入 wrangler.toml =="
python3 - "$KV_ID" <<'PY'
import re,sys
kid=sys.argv[1]
p='wrangler.toml'
s=open(p).read()
s=re.sub(r'id\s*=\s*"[^"]*"', 'id = "%s"' % kid, s, count=1)
open(p,'w').write(s)
print('  -> id =', kid)
PY

echo "== 4/5 设置密钥 =="
printf '%s' "$ADMIN_PASSWORD" | wrangler secret put ADMIN_PASSWORD
printf '%s' "$(openssl rand -hex 32)" | wrangler secret put ADMIN_SESSION_SECRET
if [ -n "${CLIENT_HMAC_SECRET:-}" ]; then
  printf '%s' "$CLIENT_HMAC_SECRET" | wrangler secret put CLIENT_HMAC_SECRET
  echo "CLIENT_HMAC_SECRET=$CLIENT_HMAC_SECRET" > .client_secret
  echo "  （客户端密钥已存到 .client_secret，稍后要写进 App）"
fi

echo "== 5/5 部署 =="
wrangler deploy
echo
echo "==== 完成 ===="
echo "接口地址：见上面输出里的 https://piecework-share.<子域>.workers.dev"
echo "后台地址：<同上>/admin"
