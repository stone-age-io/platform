# The live trial on Synadia Cloud

One run of the platform against a real Synadia account, with one device and one
edge site, all on this PC. Every step was rehearsed on
2026-12-26 against a stand-in (Synadia's API in front of a real nats-server), so
a step that fails here is a real difference. **Stop there and note the message.**

It creates **one** account in your Synadia plan, and step 9 deletes it.

## Before you start

- `C:\Users\Brian\stone-age-trial` holds `stone-age.exe` and `agent.exe`, built
  from the uncommitted code, and `gateway\config.yaml`.
- You need the system ID, a personal access token and one free account slot, as
  for the spike.
- Ports 8090, 4222, 8222 and 10063 must be free.
- Leave the token, the passwords and the `.creds` files out of anything you paste.

Use three PowerShell 7 windows (`pwsh`): **A** the platform, **B** the gateway, **C** the
device. Start each one with:

```powershell
cd C:\Users\Brian\stone-age-trial
```

## 0. The automatic check first (about a minute)

This is pb-nats alone: users, permissions, bucket sizes, a browser login, an edge
site, revoke, suspend and delete. It makes one account and deletes it. In window A:

```powershell
$env:SYNADIA_SYSTEM_ID = Read-Host "System ID"
```

```powershell
$env:SYNADIA_API_TOKEN = Read-Host "Token" -MaskInput
```

```powershell
go -C C:\Users\Brian\Documents\pb-nats test -count=1 -v -run TestSynadiaLive .
```

The last lines should say `PASS`. If you stop it with Ctrl+C, delete the
`pb-nats-smoke-...` account in the Synadia console.

## 1. Start the platform (window A)

The platform reads **other names** than step 0. Without them `init` sets up your
own NATS servers and says nothing about it. In the same window as step 0:

```powershell
$env:STONE_AGE_NATS_SYNADIA_SYSTEM_ID = $env:SYNADIA_SYSTEM_ID
```

```powershell
$env:STONE_AGE_NATS_SYNADIA_API_TOKEN = $env:SYNADIA_API_TOKEN
```

This must print `True`. In a new window, do the two `Read-Host` lines of step 0 first:

```powershell
[bool]($env:STONE_AGE_NATS_SYNADIA_SYSTEM_ID -and $env:STONE_AGE_NATS_SYNADIA_API_TOKEN)
```

The blank operator organization saves an account in your plan:

```powershell
.\stone-age.exe init --email admin@example.com --operator-org=
```

It asks for a password. The warnings about encryption keys and about no operator
organization are expected here.

```powershell
.\stone-age.exe serve
```

- [ ] Before the password, `init` says "NATS is hosted by Synadia Cloud". If it
      does not, press Ctrl+C: the settings are missing.
- [ ] `init` ends with "Initialized", and says `nats export` is skipped.
- [ ] In window C, `nats_reachable` and `nats_synadia_api` are `ok`:

```powershell
(irm http://127.0.0.1:8090/api/ready).checks | ft name, state, detail
```

## 2. Make the organization

1. Open <http://127.0.0.1:8090> and sign in with that email and password.
2. **Organizations > New Organization**. Name it `Trial` (the gateway's config
   expects that name), then **Save**.
3. Reload the page. Switch to **Trial** at the top of the sidebar.

- [ ] Synadia's console shows one new account, `Trial`.

## 3. Make the roles and the console's identity

1. **NATS > Roles > New Role**, twice:

   | Name | Publishing: Allow | Subscribing: Allow |
   |---|---|---|
   | `full` | `>` | `>` |
   | `device` | `demo.>` | leave empty |

2. **NATS > Users > New User**: username `console`, email `console@trial.local`,
   any password, role `full`.
3. Your name at the bottom left > **Settings**. Under **Context: Trial**, set
   **Operational Identity** to `console`, then **Connect**.

- [ ] It says CONNECTED, and the server is `wss://connect.ngs.global`.

This is the first real browser to connect. The spike used a Go client.

## 4. One directly connected device

1. **Things > New Thing**: name `Trial sensor`, code `SENSOR-1`, NATS role
   `device`, then **Provision Thing**. This password is not needed.
2. Open the Thing and click **.creds** on its NATS card. Then, in window C:

```powershell
Move-Item $HOME\Downloads\SENSOR-1.creds .\SENSOR-1.creds
```

```powershell
nats -s tls://connect.ngs.global --creds .\SENSOR-1.creds pub demo.temp 21
```

```powershell
nats -s tls://connect.ngs.global --creds .\SENSOR-1.creds pub other.temp 21
```

- [ ] The first is published.
- [ ] The second fails with "Permissions Violation".

## 5. The gateway and its twin buckets

1. **Things > New Thing**: name `Trial gateway`, code `GW-1`, NATS role `full`,
   then **Provision Thing**. **Copy the password.** It is shown once.
2. Open the Thing. Under **Live State**, click **Initialize Bucket**.

- [ ] Two messages: `twin` and `twin_desired` are initialized.

## 6. The edge site (window B)

```powershell
$env:AGENT_PLATFORM_PASSWORD = Read-Host "Gateway password" -MaskInput
```

```powershell
.\agent.exe -config gateway\config.yaml -leaf-config
```

```powershell
.\agent.exe -config gateway\config.yaml
```

- [ ] The second command prints `Hub: tls://connect.ngs.global:7422`.
- [ ] After about a minute, `hub_uplink` and `sync` are `ok` in window C:

```powershell
(irm http://127.0.0.1:10063/ready).checks | ft name, state, detail
```

Send a value each way:

1. In the console, under the gateway's **Live State**: **+ Add**, key `setpoint`,
   value `21`, **Save**. It shows "awaiting device".
2. In window C, read it from the site's own server:

```powershell
nats -s nats://127.0.0.1:4222 --creds .\gateway\device.creds kv get twin_desired thing.GW-1.setpoint --raw
```

3. Answer as the device would:

```powershell
nats -s nats://127.0.0.1:4222 --creds .\gateway\device.creds kv put twin thing.GW-1.setpoint 21
```

- [ ] The site returns `21`.
- [ ] "awaiting device" goes away in the console without a reload.

## 7. Revoke the device

1. On `Trial sensor`, click **Revoke** on the NATS card. Wait 10 seconds.
2. Try the old file:

```powershell
nats -s tls://connect.ngs.global --creds .\SENSOR-1.creds pub demo.temp 22
```

3. Click **.creds** for the new file, then:

```powershell
Move-Item -Force $HOME\Downloads\SENSOR-1.creds .\SENSOR-1.creds
```

```powershell
nats -s tls://connect.ngs.global --creds .\SENSOR-1.creds pub demo.temp 23
```

- [ ] The old file fails with "Authorization Violation".
- [ ] The new file works.

## 8. Suspend the organization, then restore it

1. **Organizations > Trial > Edit**, turn **Active** off, **Save**. Wait 10 seconds.
2. Run the last `pub` command again, then the gateway's `ready` command.

- [ ] The device is refused.
- [ ] The console disconnects.
- [ ] `hub_uplink` is `warn`.

3. Turn **Active** on again and **Save**. Wait about a minute, then repeat both.

- [ ] The same device file works again.
- [ ] `hub_uplink` and `sync` are `ok`, without touching the gateway.

## 9. Clean up

1. Stop window B with Ctrl+C. Leave the platform running.
2. Open <http://127.0.0.1:8090/_/> and sign in with the same email and password.
3. In `nats_users`, delete `console`, `SENSOR-1` and `GW-1`. Leave `sys`.
4. In `nats_accounts`, delete `Trial`. This also deletes its streams at Synadia.

- [ ] The account is gone from Synadia's console. If it is not, delete it there.

5. Stop window A with Ctrl+C, and revoke the token if you made it for this trial.
6. Delete `C:\Users\Brian\stone-age-trial`. It holds keys in plain text.

## What to send back

For each box that failed: the step, the message, and the last lines of that
window. Also anything that was slow, such as how long a revocation took.
