# 2fa-tool (Blood)

[English](README.md) | **中文**

用 [Blood](https://github.com/anomalyco/blood) 编写的通用 TOTP（RFC 6238 / `otpauth`）管理工具，兼容 Google Authenticator、Microsoft Authenticator、Aegis、1Password、Bitwarden、Ente Auth 等任意标准 TOTP 应用。
提供命令行 + HTTP API，密钥库使用访问 key 加密保存，首次启动自动生成安全 key。

## 功能

- 纯本地离线解码二维码图片导入（PNG/JPEG/GIF/WebP/BMP/TIFF/QOI/PPM/TGA），不调用任何第三方扫码软件或在线服务
- 同时支持直接导入二维码文本：标准 `otpauth://totp/...`（所有 TOTP 应用通用）；额外兼容 Google Authenticator 的导出格式 `otpauth-migration://offline?data=...`（可一次导入多个账号，HOTP 账号会跳过）；也支持 stdin 或直接导入 Base32 secret
- 命令行查询/校验/删除账号，设置/更换访问 key。所有 CLI 命令都会以隐藏输入方式提示输入访问 key 并验证（不接受 `--key`、环境变量或位置参数传 key）；`set-key` 会提示输入当前 key 和新 key，并用新 key 重新加密密钥库
- HTTP API 同样需要 key 认证：`Authorization: Bearer <key>` 或 `X-API-Key: <key>`
- 密钥库使用 **Argon2id (19 MiB, t=2, p=1) + AES-256-GCM** 加密，随机 salt/nonce，原子写入且权限为 `0600`
- 访问 key **绝不落盘**，数据目录里只保存加密后的 `store.json`（Argon2id + AES-256-GCM）。`serve` 首次启动且没有密钥库时自动生成 256-bit 随机 key，并在日志中打印一次并提醒立即记录；key 无法找回，请务必保存到密码管理器。本地 CLI 首次使用空数据目录时会提示设置并确认新 key，同时提醒记录
- Docker 多阶段构建，运行时镜像只包含编译好的二进制；默认非 root（UID 10001）运行

> 说明：二维码图片在本进程内解码（内置纯 Blood QR 解码器，支持旋转、反色、透明背景、JPEG 压缩及 Reed-Solomon 纠错），密钥不会离开本机。

## 快速开始（Docker）

```sh
# 本地构建
docker build -t 2fa-tool:dev .

# 启动（首次启动且数据卷为空时会生成 key，只在日志中打印一次，请立即记录）
docker run -d --name 2fa \
  -p 8080:8080 \
  -v 2fa_data:/data \
  2fa-tool:dev

# 查看自动生成的 key（只在首次启动时打印，不会写入磁盘）
docker logs 2fa

# 直接从二维码图片导入（推荐：全程离线，不经过第三方扫码工具）
# 注意：必须加 -it 给 CLI 一个 TTY，才能以隐藏输入方式提示输入访问 key。
docker cp qr.png 2fa:/tmp/qr.png
docker exec -it 2fa /usr/local/bin/2fa-tool import --image /tmp/qr.png
docker exec 2fa rm /tmp/qr.png

# 也可以导入二维码文本内容（stdin 同样支持）
docker exec -it 2fa /usr/local/bin/2fa-tool import \
  'otpauth://totp/GitHub:alice%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA1&digits=6&period=30'

# 查看当前验证码（在隐藏的 Access key 提示处输入之前记录的 key）
docker exec -it 2fa /usr/local/bin/2fa-tool list
docker exec -it 2fa /usr/local/bin/2fa-tool code 'GitHub:alice@example.com'
```

如果使用宿主机目录挂载而不是 named volume，请确保 UID 10001 可写（目录里只保存加密的 `store.json`；如果从旧版本升级，记录好 key 后删除旧的明文 `key` 文件）：

```sh
mkdir -p ./data && sudo chown -R 10001:10001 ./data
docker run -d --name 2fa -p 8080:8080 -v "$PWD/data:/data" 2fa-tool:dev
```

### 发布到 Docker Hub

```sh
docker login
docker buildx build --platform linux/amd64,linux/arm64 \
  -t <your-dockerhub-user>/2fa-tool:latest --push .
```

（`Dockerfile` 内的 Blood 工具链会根据构建架构自动选择 linux-x86_64 / linux-arm64 版本。）

### GitHub Releases 自动发布

推送匹配 `v*` 的 tag 会触发 `.github/workflows/release.yml`，自动检查/测试并构建以下平台产物：

- `linux-x86_64`
- `linux-arm64`
- `macos-arm64`
- `macos-x64`
- `windows-x86_64`

工作流会把 `.tar.gz` / `.zip` 压缩包和 `SHA256SUMS.txt` 发布到 GitHub Release，同时构建并推送多架构 Docker 镜像（`linux/amd64` + `linux/arm64`）到 GitHub Container Registry：

```sh
docker pull ghcr.io/silvernoo/2fa-tool:latest
# 或指定版本：ghcr.io/silvernoo/2fa-tool:v0.1.3 / 0.1.3
```

也可以在 **Actions → Release → Run workflow** 中手动输入 tag（例如 `v0.1.0`）触发。

```sh
git tag v0.1.0
git push origin v0.1.0
```

## 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `TOTP_DATA_DIR` | 本地 `./data`，容器内 `/data` | 数据目录，只存放加密后的 `store.json` |
| `TOTP_HOST` / `--host` | `0.0.0.0` | HTTP 监听地址，支持 IPv4/`localhost` |
| `TOTP_PORT` / `--port` | `8080` | HTTP 监听端口 |

服务端启动时不读取也不保存 key。每个 HTTP 请求都必须携带 key（`Authorization: Bearer <key>` 或 `X-API-Key`），服务端用该 key 尝试解密密钥库，解密失败返回 `401`。key 不会以任何形式写入磁盘。

CLI 操作始终以隐藏输入方式提示输入访问 key，并尝试解密密钥库来验证。key 不会落盘，也不支持 `--key`、`TOTP_KEY` 或位置参数传 key；需要交互式终端（Docker 中请使用 `docker exec -it`）。如果丢失 key，密钥库将无法解密。

## 命令行用法

```sh
2fa-tool [--data-dir DIR] <command> [args]
```

### 导入账号

```sh
# 直接从二维码图片导入（PNG/JPEG/GIF/WebP/BMP/TIFF/QOI/PPM/TGA，本地解码）
2fa-tool import --image qr.png

# 也可以把图片路径直接作为位置参数（自动识别为文件）
2fa-tool import qr.png

# 位置参数传入 otpauth URI 文本
2fa-tool import 'otpauth://totp/Example:me?secret=JBSWY3DPEHPK3PXP&issuer=Example'

# 指定本地账号名（覆盖 URI 中的 label）
2fa-tool import --name github 'otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub'

# 从 stdin 读取二维码文本内容
cat qr-payload.txt | 2fa-tool import - --name work

# 兼容 Google Authenticator 导出的迁移二维码内容（支持多账号）
2fa-tool import 'otpauth-migration://offline?data=...'

# 迁移包里只有一个账号时可 --name 覆盖名称
2fa-tool import --name custom 'otpauth-migration://offline?data=...'

# 直接导入 Base32 secret（默认 SHA1 / 6 位 / 30 秒）
2fa-tool import --name raw --secret 'jbsw y3dp ehpk 3pxp'

# 可选参数：--issuer --algorithm SHA1|SHA256|SHA512 --digits 6 --period 30
2fa-tool import --name custom --secret JBSWY3DPEHPK3PXP --issuer Example --algorithm SHA256 --digits 8 --period 30

# 同名覆盖
2fa-tool import --force --name github 'otpauth://totp/...'
```

### 查看 / 校验 / 删除

```sh
2fa-tool list                # name \t code \t remaining
2fa-tool list --json         # 机器可读 JSON
2fa-tool code github         # 只输出当前验证码
2fa-tool code github --json  # 包含 remaining/period 等信息
2fa-tool verify github 123456   # 有效退出码 0，无效退出码 1
2fa-tool remove github
```

### 设置 / 更换访问 key

```sh
# 依次隐藏提示：Current access key -> New access key -> Confirm new access key
2fa-tool set-key
```

## HTTP API

启动：

```sh
2fa-tool serve --host 0.0.0.0 --port 8080
```

所有 `/api/*` 接口都需要 key：

- `Authorization: Bearer <key>`
- 或 `X-API-Key: <key>`

`GET /health` 为公开存活检查（不返回任何账号信息）。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/health` | `{"status":"ok"}` |
| GET | `/api/accounts` | 列出所有账号及当前验证码 |
| GET | `/api/accounts/{name}` | 获取指定账号当前验证码 |
| POST | `/api/accounts` | 导入账号（JSON body，见下） |
| POST | `/api/import-image` | 上传二维码图片原始字节导入（`Content-Type: image/png` 等，`?force=1` 可覆盖同名账号） |
| DELETE | `/api/accounts/{name}` | 删除账号 |
| POST | `/api/verify` | 校验验证码 `{"name":"...","code":"123456"}` |

`body.uri` 同样支持 `otpauth-migration://offline?data=...`（多账号时响应里的 `accounts` 包含全部结果，`account` 为第一个账号）。

导入请求体：

```json
{
  "name": "github",
  "uri": "otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub",
  "force": false
}
```

或者使用裸 secret：

```json
{
  "name": "raw",
  "secret": "JBSWY3DPEHPK3PXP",
  "issuer": "Example",
  "algorithm": "SHA1",
  "digits": 6,
  "period": 30,
  "force": false
}
```

示例：

```sh
KEY='<your-access-key>'

curl -H "Authorization: Bearer $KEY" http://127.0.0.1:8080/api/accounts

curl -X POST http://127.0.0.1:8080/api/accounts \
  -H "X-API-Key: $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"name":"github","uri":"otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub"}'

curl -H "X-API-Key: $KEY" http://127.0.0.1:8080/api/accounts/github

curl -X POST http://127.0.0.1:8080/api/verify \
  -H "X-API-Key: $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"name":"github","code":"123456"}'

curl -X DELETE -H "X-API-Key: $KEY" http://127.0.0.1:8080/api/accounts/github

# 直接上传二维码图片（本地解码）
curl -X POST http://127.0.0.1:8080/api/import-image \
  -H "X-API-Key: $KEY" \
  -H 'Content-Type: image/png' \
  --data-binary @qr.png
```

## 本地构建（不使用 Docker）

需要 Blood `0.0.29`（含 `std-store`）与 Clang 16+：

```sh
cd app
blood check
blood test
blood build app.main -o ../2fa-tool
```

项目结构：

- `app/qr.blood`：纯 Blood 离线二维码图片解码器（图片解码用 `image` 包，QR 网格识别、Reed-Solomon 纠错、数据段解析均本地实现）
- `app/totp.blood`：标准 otpauth URI / 迁移 URI 解析、Base32、TOTP 计算与校验
- `app/store.blood`：Argon2id + AES-256-GCM 加密存储、key 生成与读写
- `app/api.blood`：需要 key 认证的 HTTP App 层
- `app/main.blood`：CLI 解析与 `serve` 入口
