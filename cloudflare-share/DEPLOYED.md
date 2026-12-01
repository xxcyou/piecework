# 已部署信息

| 项 | 值 |
|---|---|
| 服务地址（App 用） | `https://share.980334400.xyz` |
| workers.dev | `https://piecework-share.xxcyou-feb.workers.dev`（已启用） |
| Worker 名 | `piecework-share` |
| 账号 | Xxcyou@vip.qq.com's Account |
| KV 命名空间 | `SHARES` = `4921ace8290646ffbd1fa034c27e2c6d` |
| 自定义域 | `share.980334400.xyz`（DNS CNAME → workers.dev，proxied） |
| 管理后台 | `https://share.980334400.xyz/admin` |
| 图床白名单 | `taimg.y4cc.cc` |

## 已写入的密钥（Cloudflare Secret，不在仓库里）

- `ADMIN_PASSWORD` —— 管理后台登录密码（本人保管）
- `ADMIN_SESSION_SECRET` —— 后台 Cookie 签名
- `CLIENT_HMAC_SECRET` —— 创建分享码的签名密钥，与 App 里
  `lib/core/app_info.dart` 的 `kShareApiHmacSecret` 一致

## 已验证（真实环境）

- `GET /v1/health` → `{"ok":true,...}`
- 上传 2 个分片 → `POST /v1/share` → 分享码 `3Q5T-MBFH-BMBM-2PMP`
- `GET /v1/share/{code}` → 2 个分片、备注正确
- 下载合并后 SHA-256 与原始一致
- 无签名请求 → `401`
- `DELETE`（带 token）→ `200`，再查 → `404`

## 改密码 / 换域名

```bash
export CLOUDFLARE_API_TOKEN=...
cd cloudflare-share
printf '新密码' | wrangler secret put ADMIN_PASSWORD
wrangler deploy
```

换域名：改 `wrangler.toml` 的 `routes` + 在 DNS 里加 CNAME（proxied），
再把 App 的 `kShareApiBase` 改掉重新打包。
