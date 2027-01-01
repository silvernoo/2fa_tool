# 2fa-tool (Blood)

**English** | [中文](README.zh-CN.md)

A general-purpose TOTP tool (RFC 6238 / `otpauth`) written in [Blood](https://github.com/anomalyco/blood).
Works with any standard TOTP app: Google Authenticator, Microsoft Authenticator, Aegis, 1Password, Bitwarden, Ente Auth, and others.

It provides a CLI and an HTTP API. Secrets are stored encrypted under an access key, and a secure key is generated automatically on first start.

## Features

- Fully offline QR image decoding (PNG/JPEG/GIF/WebP/BMP/TIFF/QOI/PPM/TGA) — no third-party scanner app or online service is used
- Also imports QR payload text directly:
  - standard `otpauth://totp/...` (universal across TOTP apps)
  - optional compatibility with Google Authenticator's export format `otpauth-migration://offline?data=...` (supports multiple accounts at once; HOTP accounts are skipped)
  - stdin input and raw Base32 secrets are supported as well
- CLI for listing/verifying/deleting accounts and setting/rotating the access key. Every CLI command prompts for the access key with hidden input (never via `--key`, environment variable, or positional argument); `set-key` prompts for the current and new key and re-encrypts the store
- The HTTP API requires the same key via `Authorization: Bearer <key>` or `X-API-Key: <key>`
- The secret store is encrypted with **Argon2id (19 MiB, t=2, p=1) + AES-256-GCM**, random salt/nonce, atomic writes, file mode `0600`
- The access key is **never stored on disk**. The data directory contains only the encrypted `store.json` (Argon2id + AES-256-GCM). On `serve` first start with no store, a 256-bit random key is generated and printed once to the log with a reminder to record it; record that key safely because it cannot be recovered. On a fresh local CLI data directory, the CLI prompts you to set (and confirm) a new access key and warns you to record it
- Multi-stage Docker build; the runtime image contains only the compiled binary and runs as a non-root user (UID 10001) by default

> Note: QR images are decoded inside the process (built-in pure-Blood QR decoder supporting rotation, inverted colors, transparent backgrounds, JPEG compression, and Reed-Solomon error correction). Secrets never leave the machine.

## Quick Start (Docker)

```sh
# Build locally
docker build -t 2fa-tool:dev .

# Start (on first start with an empty volume, a key is generated and printed ONCE to the log - record it)
docker run -d --name 2fa \
  -p 8080:8080 \
  -v 2fa_data:/data \
  2fa-tool:dev

# View the generated access key (shown only on first start; it is NOT stored on disk)
docker logs 2fa

# Import directly from a QR image (recommended: fully offline, no third-party scanner)
# Note: -it gives the CLI a TTY so it can prompt for the access key with hidden input.
docker cp qr.png 2fa:/tmp/qr.png
docker exec -it 2fa /usr/local/bin/2fa-tool import --image /tmp/qr.png
docker exec 2fa rm /tmp/qr.png

# Or import QR payload text (stdin is supported too)
docker exec -it 2fa /usr/local/bin/2fa-tool import \
  'otpauth://totp/GitHub:alice%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA1&digits=6&period=30'

# Show current codes (type the recorded key at the hidden Access key prompt)
docker exec -it 2fa /usr/local/bin/2fa-tool list
docker exec -it 2fa /usr/local/bin/2fa-tool code 'GitHub:alice@example.com'
```

If you mount a host directory instead of a named volume, make sure UID 10001 can write to it (only `store.json` is stored there; if upgrading from an old version, delete the old plaintext `key` file after recording the key):

```sh
mkdir -p ./data && sudo chown -R 10001:10001 ./data
docker run -d --name 2fa -p 8080:8080 -v "$PWD/data:/data" 2fa-tool:dev
```

### Publish to Docker Hub

```sh
docker login
docker buildx build --platform linux/amd64,linux/arm64 \
  -t <your-dockerhub-user>/2fa-tool:latest --push .
```

(The Dockerfile chooses the Blood toolchain for `linux-x86_64` or `linux-arm64` based on the build architecture.)

### GitHub Releases

Pushing a tag matching `v*` triggers `.github/workflows/release.yml`, which runs checks/tests and builds release artifacts for:

- `linux-x86_64`
- `linux-arm64`
- `macos-arm64`
- `macos-x64`
- `windows-x86_64`

The workflow publishes `.tar.gz`/`.zip` archives plus `SHA256SUMS.txt` to the GitHub Release. It also builds and pushes a multi-architecture Docker image (`linux/amd64` + `linux/arm64`) to GitHub Container Registry:

```sh
docker pull ghcr.io/silvernoo/2fa-tool:latest
# or pin a release: ghcr.io/silvernoo/2fa-tool:v0.1.3 / 0.1.3
```

You can also run it manually from **Actions → Release → Run workflow** with a tag such as `v0.1.0`.

```sh
git tag v0.1.0
git push origin v0.1.0
```

## Environment Variables

| Variable | Default | Description |
|---|---|---|
| `TOTP_DATA_DIR` | `./data` locally, `/data` in the container | Data directory containing only the encrypted `store.json` |
| `TOTP_HOST` / `--host` | `0.0.0.0` | HTTP bind address; supports IPv4 and `localhost` |
| `TOTP_PORT` / `--port` | `8080` | HTTP listen port |

The server never unlocks or stores the key at startup. Each HTTP request must present the key (`Authorization: Bearer <key>` or `X-API-Key`); the server tries to decrypt the store with that key and returns `401` if it is wrong. Nothing key-related is cached on disk.

CLI operations always prompt for the access key as hidden password input and verify it by decrypting the store. Keys are never stored, and are never accepted through `--key`, `TOTP_KEY`, or positional arguments; `docker exec -it` (or an interactive terminal) is required. If you lose the key, the store cannot be decrypted.

## CLI Usage

```sh
2fa-tool [--data-dir DIR] <command> [args]
```

### Import Accounts

```sh
# Import directly from a QR image (PNG/JPEG/GIF/WebP/BMP/TIFF/QOI/PPM/TGA, decoded locally)
2fa-tool import --image qr.png

# Or pass an image path as a positional argument (auto-detected as a file)
2fa-tool import qr.png

# Import otpauth URI text as a positional argument
2fa-tool import 'otpauth://totp/Example:me?secret=JBSWY3DPEHPK3PXP&issuer=Example'

# Override the local account name (replaces the label from the URI)
2fa-tool import --name github 'otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub'

# Read QR payload text from stdin
cat qr-payload.txt | 2fa-tool import - --name work

# Google Authenticator migration export compatibility (multiple accounts supported)
2fa-tool import 'otpauth-migration://offline?data=...'

# Override the name when the migration payload contains exactly one account
2fa-tool import --name custom 'otpauth-migration://offline?data=...'

# Import a raw Base32 secret (defaults: SHA1 / 6 digits / 30s)
2fa-tool import --name raw --secret 'jbsw y3dp ehpk 3pxp'

# Optional flags: --issuer --algorithm SHA1|SHA256|SHA512 --digits 6 --period 30
2fa-tool import --name custom --secret JBSWY3DPEHPK3PXP --issuer Example --algorithm SHA256 --digits 8 --period 30

# Replace an existing account with the same name
2fa-tool import --force --name github 'otpauth://totp/...'
```

### List / Verify / Remove

```sh
2fa-tool list                # name \t code \t remaining
2fa-tool list --json         # machine-readable JSON
2fa-tool code github         # print only the current code
2fa-tool code github --json  # include remaining/period and other fields
2fa-tool verify github 123456   # exit 0 when valid, 1 when invalid
2fa-tool remove github
```

### Set / Rotate the Access Key

```sh
# Prompts (hidden input): Current access key -> New access key -> Confirm new access key
2fa-tool set-key
```

## HTTP API

Start the server:

```sh
2fa-tool serve --host 0.0.0.0 --port 8080
```

Every `/api/*` endpoint requires the key:

- `Authorization: Bearer <key>`
- or `X-API-Key: <key>`

`GET /health` is a public liveness check and returns no account data.

| Method | Path | Description |
|---|---|---|
| GET | `/health` | `{"status":"ok"}` |
| GET | `/api/accounts` | List all accounts with current codes |
| GET | `/api/accounts/{name}` | Get the current code for one account |
| POST | `/api/accounts` | Import accounts (JSON body, see below) |
| POST | `/api/import-image` | Import by uploading raw QR image bytes (`Content-Type: image/png` etc.; `?force=1` replaces existing names) |
| DELETE | `/api/accounts/{name}` | Delete an account |
| POST | `/api/verify` | Verify a code: `{"name":"...","code":"123456"}` |

`body.uri` also supports `otpauth-migration://offline?data=...`. For multi-account payloads, the response's `accounts` array contains all results and `account` is the first one.

Import request body:

```json
{
  "name": "github",
  "uri": "otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub",
  "force": false
}
```

Or use a raw secret:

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

Examples:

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

# Upload a QR image directly (decoded locally)
curl -X POST http://127.0.0.1:8080/api/import-image \
  -H "X-API-Key: $KEY" \
  -H 'Content-Type: image/png' \
  --data-binary @qr.png
```

## Local Build (Without Docker)

Requires Blood `0.0.29` (with `std-store`) and Clang 16+:

```sh
cd app
blood check
blood test
blood build app.main -o ../2fa-tool
```

Project layout:

- `app/qr.blood`: pure-Blood offline QR image decoder (image decoding via the `image` package; QR grid detection, Reed-Solomon correction, and payload parsing are implemented locally)
- `app/totp.blood`: standard otpauth URI / migration URI parsing, Base32, TOTP calculation and verification
- `app/store.blood`: Argon2id + AES-256-GCM encrypted storage, key generation and file I/O
- `app/api.blood`: key-authenticated HTTP app layer
- `app/main.blood`: CLI parsing and `serve` entrypoint
