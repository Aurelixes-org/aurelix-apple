# Control 侧需求与实现提示词（供 Aurelix for macOS 对接）

> 本文档可直接作为提示词发送给 `/Users/danielssun/Projects/aurelix`（Control 仓库）的开发者或 AI Agent，用于在 Control 后端及 `@aurelix/contracts` 中补齐 macOS 原生客户端（`link.aurelixes.macos`）所需的认证、设备 HWID、套餐与 Mihomo YAML 订阅能力。

---

## 可直接复制给 Control 仓库的提示词

```markdown
请在 Aurelix Control 仓库（`/Users/danielssun/Projects/aurelix`）中，为原生 macOS 客户端 **Aurelix for macOS**（Bundle ID: `link.aurelixes.macos`，基于官方 Mihomo v1.19.35 内核）设计并实现完整的客户端协议契约与后端 API。

### 一、唯一事实来源（`@aurelix/contracts`）规范要求
`packages/contracts`（Zod v4）是客户端与服务端的唯一事实来源（SSOT）。客户端仓库会通过 `Scripts/sync-contracts.sh` 自动将本包导出的 Zod Schema 转为 JSON Schema（自动收录所有以 `client*`、`desktop*`、`device*`、`auth*`、`oauth*`、`hwid*` 开头的 Schema）。

请完成以下契约新增/调整：
1. **新增 `packages/contracts/src/client-auth.ts`** 并在 `src/index.ts` 全量导出：
   - `deviceMetadataSchema`：`hwid`（64 位小写 hex SHA-256）、`osVersion`、`arch`（`arm64` | `x86_64`）、`appVersion`、`deviceName`
   - `clientAuthTokensSchema`：`accessToken`、`refreshToken`、`expiresAt`（ISO 8601 datetime）、`tokenType`（`'Bearer'`）
   - `clientPasswordLoginRequestSchema`：`email`、`password`、`device: deviceMetadataSchema`
   - `clientOAuthExchangeRequestSchema`：`code`、`codeVerifier`（PKCE S256，43–128 字符）、`redirectUri`（固定白名单 `aurelix://auth/callback`）、`device: deviceMetadataSchema`
   - `clientAppleLoginRequestSchema`（如第一版支持 Sign in with Apple）：`identityToken`、`authorizationCode`（可选）、`device: deviceMetadataSchema`
   - `clientRefreshRequestSchema`：`refreshToken`、`hwid`
   - `clientLogoutRequestSchema`：`refreshToken`（可选）、`hwid`
   - `clientDeviceSchema` & `clientDeviceListSchema`：`id`、`hwid`、`deviceName`、`osVersion`、`arch`、`appVersion`、`lastSeenAt`、`createdAt`、`isCurrent`
   - `clientAccountSummarySchema`：复用现有 `websiteUserIdSchema`、`membershipConnectionCodeSchema`、`subscriptionCredentialsSchema`、`usageSummarySchema`，返回当前登录用户的 `user`（`id`, `email`, `status`）、`subscription`、`memberships` 与 `deviceLimit`
   - `clientErrorResponseSchema`：统一错误结构（`code`、`message`、`details?`），含标准客户端错误码枚举（如 `INVALID_CREDENTIALS`、`INVALID_OAUTH_CODE`、`PKCE_VERIFICATION_FAILED`、`DEVICE_LIMIT_EXCEEDED`、`TOKEN_REUSE_DETECTED`、`CLIENT_UPGRADE_REQUIRED`）
2. **更新 `packages/contracts/src/subscriptions.ts`**：
   - 在 `subscriptionClients` 与 `subscriptionFormats` 中新增 `'aurelix-macos'`（输出标准 Mihomo YAML，与 `clash-verge-rev` 格式兼容）。

### 二、后端需实现的接口清单（`/v1/client/*`）

#### 1. 认证与会话（收敛为统一客户端 Token 体系）
- **`POST /v1/client/auth/login`**（原生邮箱 + 密码直连登录）
  - 复用现有用户表与密码校验逻辑；校验通过后绑定/更新 `hwid` 设备记录（受设备数上限限制），签发 `clientAuthTokensSchema`。
  - 需对登录接口做合理频率限制（不强制前端 Turnstile，避免阻塞原生客户端）。
- **`GET /auth/desktop`**（网页侧 OAuth 桌面授权入口，供 `ASWebAuthenticationSession` 拉起）
  - 接收参数：`state`、`code_challenge`、`code_challenge_method=S256`、`redirect_uri=aurelix://auth/callback`、`provider?`（如 `google` / `github`）。
  - 用户完成网页登录或复用已有网页登录态确认授权后，签发一次性短时 `code` 并 302 跳转至 `aurelix://auth/callback?code=<code>&state=<state>`。
- **`POST /v1/client/auth/oauth/exchange`**（桌面端 OAuth 兑换 Token）
  - 校验 `code` 存在且未过期、校验 `BASE64URL(SHA256(codeVerifier)) === storedCodeChallenge`、校验 `redirectUri === 'aurelix://auth/callback'`；原子消费并销毁 `code`；绑定 `hwid` 并签发 `clientAuthTokensSchema`。
- **`POST /v1/client/auth/apple`**（可选：Sign in with Apple 原生授权）
  - 校验 Apple `identityToken` 签名与 `aud`（`link.aurelixes.macos`），关联或创建用户账号，绑定 `hwid` 并签发 `clientAuthTokensSchema`。
- **`POST /v1/client/auth/refresh`**（Refresh Token Rotation）
  - 校验 `refreshToken` 与 `hwid` 匹配；签发全新的 `accessToken` + `refreshToken` 并作废旧 `refreshToken`。
  - **重放检测**：若收到已使用/已作废的旧 `refreshToken`，立即吊销该设备的整个 Token Family，返回 `401` + `TOKEN_REUSE_DETECTED`。
- **`POST /v1/client/auth/logout`**（需要 `Bearer accessToken` 或 `refreshToken`）
  - 吊销当前设备会话的 Refresh Token Family。

#### 2. 设备管理（HWID）
- **`GET /v1/client/devices`**（需要 `Bearer accessToken`）：返回当前账号下已绑定的客户端设备列表（标记当前请求对应的设备 `isCurrent: true`）。
- **`DELETE /v1/client/devices/:deviceId`**（需要 `Bearer accessToken`）：解绑指定设备并立即吊销该设备的所有 Refresh Token。

#### 3. 账号、套餐与标准 Mihomo YAML 订阅
- **`GET /v1/client/account`**（需要 `Bearer accessToken`）
  - 返回 `clientAccountSummarySchema`（用户信息 + 有效套餐/连接码 + 流量用量汇总 + 设备配额）。
- **`GET /v1/client/subscriptions/:membershipId`**（需要 `Bearer accessToken`，或支持直接复用签名订阅 URL 并带 `?client=aurelix-macos`）
  - 返回 `Content-Type: text/yaml; charset=utf-8` 的标准 Mihomo YAML 配置（兼容 Mihomo `v1.19.35`）。
  - **必须返回以下标准 HTTP 响应头**供 macOS 客户端展示流量进度与控制轮询：
    - `subscription-userinfo: upload=<bytes>; download=<bytes>; total=<bytes>; expire=<unix_timestamp>`
    - `profile-update-interval: <hours>`（如 `12` 或 `24`）
    - `ETag: "<hash>"`（支持 `If-None-Match` 返回 `304 Not Modified` 减少无效热重载）

### 三、安全与版本兼容硬性约束
1. **一次性 OAuth `code`**：至少 256-bit 密码学随机值，TTL 60–120 秒，单次原子消费即销毁（如 Redis `GETDEL`）。
2. **Token 安全**：`accessToken` 短时有效（如 15–30 分钟），`refreshToken` 仅在数据库/存储层保存 SHA-256 哈希，且强绑定 `(user_id, hwid)`。
3. **版本协商**：识别请求头 `X-Client-Version` 与 `X-Contract-Version`；当客户端低于服务端要求的最低安全版本时返回 `426 Upgrade Required`（Body 符合 `clientErrorResponseSchema` 且 `code = 'CLIENT_UPGRADE_REQUIRED'`）。
4. **向后兼容**：`/v1/client/*` 内仅做增量字段变更，不破坏已有字段类型。

### 四、交付与联调验收
1. 完成 `packages/contracts` 变更后运行 `npm run build && npm run typecheck` 确保无类型错误。
2. 补充覆盖以下场景的自动化测试：
   - 邮箱密码登录 + HWID 绑定 + 超出设备上限拒绝；
   - OAuth `code` + PKCE S256 正常兑换、错误 `codeVerifier` 拒绝、`code` 二次重放拒绝；
   - Refresh Token Rotation 正常轮换 + 旧 Token 重放触发整条会话吊销；
   - 订阅接口返回合法 Mihomo YAML、`subscription-userinfo` 与 `ETag` / `304`。
3. 完成后通知客户端仓库执行 `./Scripts/sync-contracts.sh` 同步最新契约。
```
