# 备份分享码服务（Cloudflare Worker）

App 把**已加密**的备份切块传到图床，再把链接列表提交到这里换一个**分享码**。
新设备输入分享码 → 拿回链接列表 → 下载合并 → 输入备份密码还原。

> 服务端**不存任何用户数据内容**，只存「分享码 → 链接列表」。
> 备份本身是 AES-256-GCM 加密的，链接泄露也读不出内容。

## 一、部署（5 分钟）

```bash
cd cloudflare-share
npm i -g wrangler
wrangler login

# 1) 建 KV
wrangler kv namespace create SHARES
#    → 输出里 id = "xxxx"，填到 wrangler.toml 的 [[kv_namespaces]] id

# 2) 设一个客户端签名密钥（强烈建议；留空则不校验）
wrangler secret put CLIENT_HMAC_SECRET
#    贴一串随机字符串，例如 openssl rand -hex 32 的结果

# 3) 部署
wrangler deploy
```

部署完你会拿到 `https://piecework-share.<你的子域>.workers.dev`。

**绑定自定义域名（推荐）**：Cloudflare 面板 → Workers & Pages → piecework-share →
Settings → Domains & Routes → Add Custom Domain → `share.y4cc.cc`。

然后把地址填进 App：`lib/core/app_info.dart` 的 `kShareApiBase`。

## 二、管理后台

部署后访问 `https://你的域名/admin`，输入 `ADMIN_PASSWORD` 登录：

- 看所有分享码（分享码 / 大小 / 分片数 / 备注 / 创建时间 / 到期）
- 一键删除某个分享码（立即失效）
- 顶部统计：总数 / 存储占用 / 已过期

安全：单密码登录 + 无状态签名 Cookie（HttpOnly/Secure/SameSite=Strict）+ 登录限流
（每 IP 10 次/10 分钟）；**不能看内容也不能看 deleteToken**，只能看元数据和删除。

> 没配 `ADMIN_PASSWORD` 时后台自动关闭（访问只显示登录页且永远登不进）。

## 三、接口

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/v1/health` | 健康检查 |
| POST | `/v1/share` | 创建分享码（需要 `X-Ts` + `X-Sig`，若配置了密钥） |
| GET | `/v1/share/{code}` | 查分享码 → 链接列表（无需鉴权，码即凭证） |
| DELETE | `/v1/share/{code}` | 删除（需要创建时返回的 `X-Delete-Token`） |

### POST /v1/share

```
X-Ts: 1700000000
X-Sig: hex(HMAC_SHA256(secret, "<X-Ts>\n<请求体原文>"))
Content-Type: application/json
```

```json
{
  "v": 1,
  "size": 31457280,
  "expiresDays": 30,
  "note": "可选备注",
  "parts": [
    { "url": "https://taimg.y4cc.cc/file/xxx.bin", "size": 15728640, "sha256": "…" },
    { "url": "https://taimg.y4cc.cc/file/yyy.bin", "size": 15728640, "sha256": "…" }
  ]
}
```

返回：

```json
{ "ok": true, "code": "AB12-CD34-EF56-GH78", "deleteToken": "…",
  "size": 31457280, "partCount": 2, "expiresAt": 1730000000000 }
```

### GET /v1/share/{code}

返回 `{ok, v, size, partCount, parts:[{n,url,size,sha256}], note, createdAt, expiresAt}`。
不存在 → 404，过期 → 410。

## 四、安全设计

| 风险 | 措施 |
|---|---|
| 分享码被猜 | 16 位 Crockford Base32（80 bit 随机），无列表接口 |
| 接口被乱刷 | 每 IP 创建 10 次/小时；读取也可加限流 |
| 被当跳板放别的文件 | 链接**域名白名单**（默认只允许 `taimg.y4cc.cc`） |
| 传超大文件 | 分片 ≤20MB、总大小 ≤2GB、最多 60 片 |
| 分享码永久有效 | 默认 30 天自动过期（最长 180 天） |
| 抓包重放创建请求 | `X-Ts` 5 分钟窗口 + HMAC 签名 |
| 误删/恶意删 | 删除需要 create 返回的 deleteToken（服务端只存其 SHA-256） |
| 响应被缓存 | 全部 `Cache-Control: no-store` |
| KV 泄露 | 存的是密文链接列表 + deleteToken 哈希，没有明文数据 |

## 五、免费额度

KV 免费版：读 10 万次/天、写 1000 次/天、存储 1GB。
一般个人使用完全够；如果分享量大，把 `DEFAULT_TTL_DAYS` 调小即可。
