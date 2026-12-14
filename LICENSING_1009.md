# Licensing — RNA-seq Pipeline

**Audience:** whoever ships and renews customer installations.
**Model:** offline, Ed25519-signed license files. No license server, no phone
home, nothing for customer IT to whitelist.

Only **expiry** is enforced. The payload is extensible, so feature tiers or
quotas can be added later without a new key pair or a new file format.

Same design as the siRNA Off-Target platform, same token shape, same commands —
only the product field and the paths differ.

---

## 1. How it works

```
vendor (you)                          customer install
────────────                          ────────────────
private key  ──signs──▶  license.lic  ──verified by──▶  public key in the image
(never ships)            (one line)                     (backend/license_pubkey.txt)
```

A license key is a single line:

```
NXG1.<base64url(payload)>.<base64url(ed25519 signature)>
```

The payload says who the license is for and when it expires. The signature is
what makes it unforgeable: the backend can check a key but cannot mint one, so a
customer cannot edit their own expiry date — any change breaks the signature and
the key is rejected outright.

| File | Role |
|---|---|
| `licensing_private/license_signing_key.json` | **Private key. Never commit, never ship.** Git-ignore it. |
| `backend/license_pubkey.txt` | Public key, baked into the image at build time. |
| `tools/issue_license.py` | Vendor CLI — keygen, issue, inspect. Not in the image. |
| `backend/licensing.py` | Verification + the HTTP gate. |
| `backend/test_licensing.py` | 51 checks over the valid/grace/expired/tampered paths. |

> **Back up the private key offline.** Losing it means every future license needs
> a new key pair and every customer a rebuilt image. Leaking it means anyone can
> mint licenses.

The payload carries `"product": "rnaseq"`, and the backend rejects a key issued
for anything else — so one key pair can serve both platforms without an siRNA
license accidentally unlocking this one.

---

## 2. Adding it to the repo (once)

```powershell
cd C:\WebUI\RnaSeq_WebApp_v082026

# 1. three files in
copy licensing.py       backend\
copy test_licensing.py  backend\
mkdir tools -Force; copy issue_license.py tools\

# 2. one line in requirements.txt
Add-Content .\requirements.txt "cryptography>=42.0"

# 3. two lines in backend\app.py — after `app = FastAPI(...)`:
#        import licensing
#        licensing.install(app)

# 4. paste license_panel.html into frontend\index.html, before </body>

# 5. your key pair (writes backend\license_pubkey.txt)
python tools\issue_license.py keygen
```

Then add `licensing_private/` to `.gitignore`, and confirm `tools/` is not
copied into the image by the Dockerfile.

`licensing.install(app)` is the whole backend integration — it mounts the gate,
`/api/license`, `/api/license/activate` and `/api/version`. There is no
decorator to remember on the next feature.

---

## 3. Issuing a license

```powershell
python tools\issue_license.py issue `
    --licensee "Acme Pharma, Inc." `
    --contact  "jane@acme.com" `
    --days     365 `
    --out      licenses\acme.lic
```

Useful flags: `--expires 2027-09-01` (instead of `--days`), `--grace 14` (days
the platform keeps running after expiry, warning loudly), `--perpetual`, `--id`,
`--notes`.

Check anything before it goes out — or when a customer reports a problem:

```powershell
python tools\issue_license.py inspect licenses\acme.lic
```

A **renewal is just a new license** for the same customer: issue it with a later
expiry and have them replace the file. Nothing else changes. Every issue is
appended to `licensing_private\issued_licenses.tsv`.

---

## 4. Installing a license (customer side)

Either:

* **Drop the file** — copy the `.lic` to
  `C:\WebUI\RnaSeq_Local\license\license.lic`. Picked up within 60 seconds; no
  restart needed. `/data` is already bind-mounted, so there is no compose change
  — Docker creates the folder on first start.
* **Paste the key** — open the platform; the licensing panel takes the key string
  and writes the file itself. The key is verified *before* it is saved, so a bad
  paste can never overwrite a working license.

For a fleet deployment the key can also be baked into `docker-compose.yml` as
`LICENSE_KEY=NXG1...`, which takes precedence over the file.

---

## 5. What enforcement does

`licensing.install(app)` adds one HTTP middleware. Every `/api/*` route returns
**402** unless the license is valid, with these kept open so the UI can explain
itself instead of showing a wall of failed requests:

`/api/license` · `/api/license/activate` · `/api/version` · `/api/health`

Gating centrally rather than per-route means **any endpoint added later is
protected by default** — the failure mode is "locked", never "accidentally
free".

| State | Runs? | What the user sees |
|---|---|---|
| `valid` | yes | nothing, until 30 days out — then a countdown banner |
| `grace` | yes | red banner: expired, N grace days left |
| `expired` | no | full-screen licensing panel |
| `missing` / `invalid` / `not_yet_valid` | no | full-screen licensing panel |
| `clock_rollback` | no | "correct the system clock and restart" |
| `unconfigured` | no | build shipped without a usable public key |

Clock rollback: the latest timestamp ever seen is stored beside the license, and
a jump backwards past it (beyond a 2-day tolerance for NTP corrections) locks the
app. This stops the casual "set the date back a year" bypass. Nothing offline
stops a determined attacker with root on the host — that is a property of offline
licensing, not of this implementation.

One consequence worth knowing before the first renewal lapses: because the gate
covers all of `/api/*`, an expired customer cannot browse or download their own
results either, only the licensing panel. That is the siRNA platform's behaviour.
If you would rather keep their data reachable, add `/api/projects` to
`OPEN_PREFIXES` in `licensing.py` — one line, and runs stay blocked.

---

## 6. Deploying the change

```powershell
docker compose build --no-cache rnaseq
docker compose up -d rnaseq

curl.exe http://localhost:8900/api/version   # expect backend_build 2026-10-09-licensing
curl.exe http://localhost:8900/api/license   # expect state: valid | missing
```

**Development:** `LICENSE_ENFORCE=0` disables the gate entirely, and the status
message says so, so it cannot ship unnoticed. Never set it in a customer image.

---

## 7. Environment reference

| Variable | Meaning |
|---|---|
| `LICENSE_FILE` | Path to the `.lic` file (default `/data/license/license.lic`) |
| `LICENSE_KEY` | License token inline; wins over the file |
| `LICENSE_PUBLIC_KEY` | Override the shipped public key — key rotation without a rebuild |
| `LICENSE_PUBKEY_FILE` | Where the baked-in public key lives (default `backend/license_pubkey.txt`) |
| `LICENSE_STATE_DIR` | Where the clock high-water mark lives (default: the license folder) |
| `LICENSE_ENFORCE` | `0` disables enforcement — development only |

---

## 8. Tests

```powershell
python backend\test_licensing.py
```

51 checks, no pytest, throwaway key pair and temp directories — nothing touches
`/data` or your real keys. Covers signatures (genuine, garbage, foreign key pair,
hand-edited expiry, wrong product), the six states, file-versus-env precedence,
the 60-second cache, clock rollback and NTP tolerance, the dev switch, and the
HTTP gate end to end including that a bad paste cannot overwrite a working
license. Run it once inside the built image before shipping.
