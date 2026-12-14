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
| `backend/test_licensing.py` | 62 checks over the valid/grace/expired/tampered/misbuilt paths. |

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

# 2. two lines in backend\app.py — after `app = FastAPI(...)`:
#        import licensing
#        licensing.install(app)

# 3. paste license_panel.html into frontend\index.html, before the closing body tag

# 4. your key pair (writes backend\license_pubkey.txt)
python tools\issue_license.py keygen
```

### The dependency — read this one carefully

The backend needs `cryptography`. **This repo's Dockerfile does not install from
`requirements.txt`** — it has explicit `pip3 install` blocks. Adding the package
to `requirements.txt` changes nothing in the image. Add it to the FastAPI block
instead:

```dockerfile
# ── FastAPI backend ──
RUN pip3 install --no-cache-dir \
    fastapi==0.104.1 \
    uvicorn==0.24.0 \
    python-multipart==0.0.6 \
    pydantic==2.5.2 \
    "cryptography>=42.0"
```

Every line in a `RUN` block ends with `\` except the last. Omitting the one on
`pydantic==2.5.2` produces `dockerfile parse error ... unknown instruction:
"cryptography>=42.0"` — Docker ended the instruction early and read the next line
as a keyword.

Keep `requirements.txt` in sync too if you use it for local development, but the
Dockerfile line is the one that matters. Editing it invalidates only that layer
and the three `COPY` lines after it — STAR, Salmon, FastQC, MultiQC and RSeQC
stay cached, so the rebuild is quick.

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

### Two folders, and only one of them is read

| Folder | What it is | Read by the running app? |
|---|---|---|
| `C:\WebUI\RnaSeq_WebApp_v082026\licenses\` | **vendor output.** Where `issue_license.py --out` writes. Part of the source repo. | **No — never.** |
| `C:\WebUI\RnaSeq_Local\license\` | **the install.** Bind-mounted to `/data` in `docker-compose.yml`. | Yes — this is the only one. |

The repo folder is not mounted into the container at all, and `app.py` and
`index.html` are baked into the image at build time, so dropping a renewed `.lic`
into `licenses\` changes nothing and produces no error. The symptom is the
expiry countdown simply not moving.

### Then, either

* **Drop the file** — copy the `.lic` to
  `C:\WebUI\RnaSeq_Local\license\license.lic`. Picked up within 60 seconds; no
  restart needed. `/data` is already bind-mounted, so there is no compose change
  — Docker creates the folder on first start.
* **Paste the key** — open the platform; the licensing panel takes the key string
  and writes the file itself, to the right path, so this route cannot miss the
  folder. The key is verified *before* it is saved, so a bad paste can never
  overwrite a working license.

For a fleet deployment the key can also be baked into `docker-compose.yml` as
`LICENSE_KEY=NXG1...`, which takes precedence over the file. If a renewal does
not take effect after the file is in the right place, check for a stale
`LICENSE_KEY` there — it wins silently.

### Renewal checklist

```powershell
# 1. confirm the new key says what you think it says
python tools\issue_license.py inspect C:\WebUI\licensing\licenses\acme.lic

# 2. install it where the container actually looks
copy C:\WebUI\licensing\licenses\acme.lic C:\WebUI\RnaSeq_Local\license\license.lic

# 3. wait out the 60-second cache, then confirm from the API, not the page
curl.exe http://localhost:8900/api/license
```

Step 3 matters: the banner in the browser is rendered from a response the page
fetched when it loaded, so a stale countdown often just means the tab has not
been reloaded.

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
| `unconfigured` | no | the build itself is wrong — see below |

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

## 6. When the build itself is wrong

State `unconfigured` means the image cannot verify any key, so no license will
help. `/api/license` names which of three it is, in `reason`:

| `reason` | Cause | Fix |
|---|---|---|
| `no_crypto` | `cryptography` missing from the image | add it to the Dockerfile's FastAPI pip block (§2), rebuild |
| `no_pubkey` | `backend/license_pubkey.txt` absent or empty in the image | run `keygen`, confirm the file is in `backend\` **before** building, rebuild |
| `bad_pubkey` | the key file is not a readable Ed25519 key | re-run `keygen`, rebuild |

`/api/license` also reports `crypto_ok`, `pubkey_present` and `pubkey_path`, so a
customer's bad build can be diagnosed from the browser without a shell.

Two commands that answer almost every "it still asks for a license":

```powershell
curl.exe http://localhost:8900/api/version    # 404 here = licensing.install(app) is not in the running image
docker compose exec rnaseq sh -c "python3 -m pip show cryptography; wc -c /app/backend/license_pubkey.txt"
```

Note the container has `python3` and `python3 -m pip`, but no `python` or `pip`
on PATH.

---

## 7. Deploying the change

```powershell
docker compose build rnaseq
docker compose up -d rnaseq

curl.exe http://localhost:8900/api/version   # expect backend_build 2026-10-09-licensing
curl.exe http://localhost:8900/api/license   # expect crypto_ok:true, pubkey_present:true, state: missing
```

`docker compose up -d` alone reuses the old image — a change to `app.py`,
`licensing.py` or the Dockerfile needs `build` first.

**Development:** `LICENSE_ENFORCE=0` disables the gate entirely, and the status
message says so, so it cannot ship unnoticed. Never set it in a customer image.

---

## 8. Environment reference

| Variable | Meaning |
|---|---|
| `LICENSE_FILE` | Path to the `.lic` file (default `/data/license/license.lic`) |
| `LICENSE_KEY` | License token inline; wins over the file |
| `LICENSE_PUBLIC_KEY` | Override the shipped public key — key rotation without a rebuild |
| `LICENSE_PUBKEY_FILE` | Where the baked-in public key lives (default `backend/license_pubkey.txt`) |
| `LICENSE_STATE_DIR` | Where the clock high-water mark lives (default: the license folder) |
| `LICENSE_ENFORCE` | `0` disables enforcement — development only |

---

## 9. Tests

```powershell
python backend\test_licensing.py
```

62 checks, no pytest, throwaway key pair and temp directories — nothing touches
`/data` or your real keys. Covers signatures (genuine, garbage, foreign key pair,
hand-edited expiry, wrong product), the six states, the three build problems in
§6, a BOM-corrupted key file, file-versus-env precedence, the 60-second cache,
clock rollback and NTP tolerance, the dev switch, and the HTTP gate end to end
including that a bad paste cannot overwrite a working license. Run it once inside
the built image before shipping.

---

## 10. Packaging the repo for a customer

This product is shipped as the repo; the customer runs `docker compose build`
themselves. So the Dockerfile's `COPY` lines do **not** protect you — they only
decide what enters the image, not what enters the zip. Three things must never
be in the folder you hand over:

| Must not ship | Why |
|---|---|
| `licensing_private\` | the signing key — whoever has it can mint licenses for every customer |
| `licenses\*.lic` | one customer's zip would contain another customer's license |
| `tools\issue_license.py` | the minting CLI |

`licensing_private\issued_licenses.tsv` is in the first of those: it lists every
licensee and contact you have ever issued to. Handing that to a customer is a
client-list disclosure, not just a key leak.

**Keep them outside the repo** so they cannot be zipped by accident:

```powershell
# one-time: move the vendor material up a level
mkdir C:\WebUI\licensing -Force
move .\licensing_private\* C:\WebUI\licensing\
move .\licenses          C:\WebUI\licensing\

# issue from there
python tools\issue_license.py issue `
    --key    C:\WebUI\licensing\license_signing_key.json `
    --ledger C:\WebUI\licensing\issued_licenses.tsv `
    --licensee "Acme Pharma, Inc." --days 365 `
    --out    C:\WebUI\licensing\licenses\acme.lic
```

Moving `licenses\` out of the repo has a second benefit beyond the leak: there is
then no folder named `licenses\` inside the repo to drop a renewal into by
mistake (§4).

**Build the shippable copy, never zip the working folder directly:**

```powershell
$src   = "C:\WebUI\RnaSeq_WebApp_v082026"
$stage = "C:\WebUI\_ship\RnaSeq_WebApp"
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
robocopy $src $stage /E /XD licensing_private tools licenses .git /XF *.lic | Out-Null
Compress-Archive -Path $stage -DestinationPath "C:\WebUI\_ship\RnaSeq_WebApp.zip" -Force

# this must print nothing
Get-ChildItem $stage -Recurse -Include *.lic,*signing_key*,issue_license.py
```

`backend\license_pubkey.txt` **does** ship, and should — it can only verify.

### What shipping source means for enforcement

The customer has `backend\licensing.py` and `backend\app.py` as readable text
before they build. Deleting the two `licensing.install(app)` lines and rebuilding
takes a couple of minutes. No offline scheme survives that; shipping a built
image would at least make it an awkward `docker exec` rather than an obvious edit
in a folder they already have open.

So in this distribution model the licensing is an auditable record of what each
customer was entitled to, and an automatic end-of-term stop for honest ones — not
a control. Price and contract accordingly, and reserve the effort for the renewal
conversation rather than the enforcement.
