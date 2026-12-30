# Karing and zapret: detailed guide

Based on a real project (Karing 1.2.29.3212 with sing-box; Windows 11 Pro 25H2). Versions, paths, ports, and task names may differ on other PCs — discover everything dynamically. If Karing is not installed, skip sections 1–4; if zapret is not installed, skip section 5.

## 1. Karing internals

Typical config directory: `%APPDATA%\Karing\karing` (case-insensitive; lowercase also occurs). Also check `%LOCALAPPDATA%\Karing\karing`, `%ProgramData%\Karing\karing`.

Files:

| File | Purpose |
|---|---|
| `karing_setting.json` | UI/core settings: `tun`, `proxy`, `auto_connect_after_launch`, `auto_connect_at_boot`, DNS, etc. |
| `service.json` | service parameters: `control_port` (usually 3057), `secret`, `base_dir`, `core_path`, `log_path`, `auto_connect_at_boot` |
| `karing_routing_group.json` | custom routing groups: `items[].groupid == "custom"` → `groups[]` |
| `karing_subscribe_use.json` | group destinations: `diversion_group[]` |
| `service_core.json` | **generated** sing-box config: `inbounds`, `outbounds`, `route.rules`, `route.final` |
| `service_core.log` | core log (DNS/connection errors) |

Key `karing_setting.json` fields (project example):

```json
{
  "tun": {
    "enable": false,
    "stack": "mixed",
    "ipv4_address": "10.20.0.1",
    "mtu": 1420,
    "auto_route": true,
    "strict_route": true,
    "hijack_dns": true,
    "allow_bypass": false
  },
  "proxy": {
    "host": "127.0.0.1",
    "mixed_port": 3067,
    "mixed_direct_port": 3065,
    "mixed_forword_port": 3066,
    "control_port": 3057,
    "auto_set_system_proxy": true,
    "bypass_system_proxy": true,
    "disconnect_when_quit": true
  },
  "auto_connect_after_launch": true
}
```

In TUN mode: `tun.enable=true`, `service_core.json` has a `tun` inbound (`tun_in`, 10.20.0.1/30, `auto_route`, `strict_route`, `hijack_dns`), default route goes via TUN, DNS is the TUN DNS (e.g. 10.20.0.2). Rules with `outbound=direct_out` still traverse TUN — so stopping Karing drops game sockets.

In system-proxy mode: `tun.enable=false`, no TUN adapter, DNS via router/DHCP, default route via the physical NIC, system proxy `127.0.0.1:<mixed_port>` (`ProxyEnable=1`), and `service_core.json` has only mixed inbounds (`mixed_in_direct`, `mixed_in_proxy`, `mixed_in_rule`).

### Karing API

`service.json` contains `secret` and `control_port`:

```powershell
$secret = (Get-Content "$env:APPDATA\karing\karing\service.json" -Raw -Encoding UTF8 | ConvertFrom-Json).secret
$h = @{ Authorization = 'Bearer ' + $secret }
Invoke-RestMethod -Uri 'http://127.0.0.1:3057/configs' -Headers $h
Invoke-RestMethod -Uri 'http://127.0.0.1:3057/connections' -Headers $h
Invoke-RestMethod -Uri 'http://127.0.0.1:3057/rules' -Headers $h
```

`/connections` returns `connections[]` with `metadata.processPath`, `metadata.host`, `chains[]`, `rule`. Check `chains=direct_out` for the target apps. PowerShell 5.1 may show Cyrillic as mojibake; compare `chains` and the ASCII rule prefix (e.g. `Steam DIRECT`).

## 2. Backup and rollback

Before any change:

1. Stop Karing — otherwise it may overwrite configs.
2. Copy to `_pc_audit\backup_YYYYMMDD\karing_HHmmss\`: `karing_setting.json`, `service.json`, `service_core.json`, `karing_routing_group.json`, `karing_subscribe_use.json`, `karing_subscribe.json`, `remote_config.json`, `notice.json`, `service_core.log`, `app.log`.
3. `reg export "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" proxy_internet_settings.reg`.
4. Save `state_before.txt`: Karing processes, adapters, default routes, DNS, system proxy, scheduled task.

Bundled: `scripts/karing_common.ps1` (`Backup-Karing`), `scripts/karing_backup.ps1`.

Rollback:
- stop Karing (`taskkill /F /IM karing.exe /T`, `karingService.exe`);
- restore files from backup;
- delete `service_core.json` (Karing regenerates it on start);
- start Karing via the `Karing Autorun` task or `karing.exe --launch_startup`;
- verify: `tun.enable`, `service_core.json` (TUN presence/absence), adapters, routes, DNS, system proxy.

## 3. Switch TUN → system proxy

Script: `scripts/karing_switch_proxy.ps1` (elevated PowerShell; backs up, patches `karing_setting.json`, restarts Karing, verifies, rolls back on failure). If already in system-proxy mode, it only verifies.

- **Running-app guard:** the script refuses to switch while a game/launcher/anti-cheat is running (Steam, Battle.net, Epic, Riot, HoYoPlay, Vanguard/EAC/BattlEye, game library paths, etc.; extend with `-GuardProcesses "name.exe"`). Close them first. `-AllowRunningApps` bypasses only if the user explicitly accepts dropped connections.
- **One restart with DIRECT rules:** use `-NoStart` (stop, patch, leave Karing stopped) and then `karing_add_direct.ps1 ... -Apply -Restart` (starts and verifies once). Without rules, run the switch normally.
- **Log filtering:** the script reads only `service_core.log` bytes appended after script start; old errors from previous sessions are not shown. Output reports `new_lines` and `error_like` counts.
- **No direct rule:** if already proxy mode, it only verifies and does not restart Karing.

Manual order:

1. Ensure games/launchers are closed. Never switch network while a game is running.
2. Stop Karing:
   ```powershell
   Get-Process karing,karingService -ErrorAction SilentlyContinue
   cmd.exe /c 'taskkill /F /IM karing.exe /T >nul 2>&1'
   cmd.exe /c 'taskkill /F /IM karingService.exe /T >nul 2>&1'
   ```
   Wait until processes and the TUN adapter disappear.
3. Set `tun.enable=false` in `karing_setting.json` (preserve other fields; `proxy.auto_set_system_proxy` must be `true`). Prefer a textual replace inside the `"tun"` block (first `"enable": true` → `false`) to avoid reformatting; write UTF-8 without BOM; validate with `ConvertFrom-Json`.
4. Start Karing:
   - task: `Get-ScheduledTask | Where-Object { $_.TaskName -match 'Karing' }` → `Start-ScheduledTask -TaskName '<name>' -TaskPath '<path>'`;
   - or `Start-Process 'C:\Program Files\Karing\karing.exe' -ArgumentList '--launch_startup'` **without `-Wait`**.
5. Wait up to 60 s: `karing`/`karingService` processes alive, mixed port (`proxy.mixed_port`, usually 3067) listening, `service_core.json` fresh (mtime after start).
6. Verify:
   ```powershell
   $j = Get-Content "$env:APPDATA\karing\karing\karing_setting.json" -Raw -Encoding UTF8 | ConvertFrom-Json
   $j.tun.enable; $j.proxy.auto_set_system_proxy; $j.proxy.mixed_port
   $c = Get-Content "$env:APPDATA\karing\karing\service_core.json" -Raw -Encoding UTF8
   $c -match '"type"\s*:\s*"tun"'; $c -match 'tun_in'
   Get-NetAdapter | Select-Object Name,InterfaceDescription,Status,ifIndex
   Get-NetRoute -DestinationPrefix '0.0.0.0/0'
   Get-DnsClientServerAddress -AddressFamily IPv4
   Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select-Object ProxyEnable,ProxyServer
   Get-NetTCPConnection -State Listen | Where-Object { $_.LocalPort -in 3067,3065,3066,3057 }
   curl.exe -s -o NUL -w '%{http_code}' -x http://127.0.0.1:3067 --max-time 20 https://www.gstatic.com/generate_204
   curl.exe -s -o NUL -w '%{http_code}' --noproxy '*' --max-time 20 https://www.gstatic.com/generate_204
   ```
   Expected: `tun.enable=False`, no TUN adapter, default route via physical NIC, DNS router, `ProxyEnable=1`, `ProxyServer=127.0.0.1:3067`, HTTP 204 via proxy and direct, no `"type":"tun"`/`tun_in` in `service_core.json`.
7. If it fails: stop Karing, restore `karing_setting.json`, delete `service_core.json`, start Karing, verify the previous working mode.

### Switching pitfalls

- **`taskkill` + `$ErrorActionPreference='Stop'`:** native stderr "process not found" becomes an exception and leaves Karing stopped. Guard with `Get-Process` and use `cmd.exe /c '... >nul 2>&1'`.
- **`Start-Process -Verb RunAs -Wait` hang:** the launcher waits for the whole process tree including Karing. Start elevated scripts without `-Wait` and monitor the log/port, or use the scheduled task to start Karing.
- **Editing while Karing runs:** changes to `karing_routing_group.json`/`karing_subscribe_use.json` may be overwritten on exit; always stop first.
- **`service_core.json`:** check mtime freshness; a stale file produces false positives.

## 4. DIRECT rules

Editor: `scripts/karing_add_direct.ps1`. Default is dry-run. `-Apply` writes (Karing must be stopped); `-Apply -Restart` stops Karing (if running), writes, starts and verifies; a backup is made before writing. `-Apps Auto` (default) adds only groups for detected apps; override with `-Apps Steam,BattleNet,HoYo,YouTube,Loopback` or `-Apps All`.`-Processes` and `-Domains` accept comma/semicolon-separated strings (also when invoked via `powershell -File`). `-Apply` refuses to run while games/launchers/anti-cheats are active unless the user explicitly accepts `-AllowRunningApps`; do not bypass while a game is running.

**Anti-cheat game example (Riot/VALORANT):** change only Karing routing, never game/anti-cheat files, and only with the game closed:
```powershell
# dry run
karing_add_direct.ps1 -Apps None -AppName "Valorant" `
  -Processes "VALORANT.exe,VALORANT-Win64-Shipping.exe,RiotClientServices.exe,RiotClientUx.exe,RiotClientUxRender.exe,Riot Client.exe" `
  -Domains "riotgames.com,riotcdn.net,playvalorant.com,leagueoflegends.com"
# apply: Karing stops, rules are written, Karing starts and verifies
karing_add_direct.ps1 -Apps None -AppName "Valorant" `
  -Processes "VALORANT.exe,VALORANT-Win64-Shipping.exe,RiotClientServices.exe,RiotClientUx.exe,RiotClientUxRender.exe,Riot Client.exe" `
  -Domains "riotgames.com,riotcdn.net,playvalorant.com,leagueoflegends.com" -Apply -Restart
```
If Karing is already stopped from `karing_switch_proxy.ps1 -NoStart`, run the second command with `-Apply -Restart`: it will start Karing once and verify.

### `karing_routing_group.json` structure

```json
{
  "items": [
    {
      "groupid": "custom",
      "urlOrPath": "",
      "remark": "Custom",
      "editAble": false,
      "groups": [
        {
          "groupid": "custom",
          "name": "Steam DIRECT",
          "type": "",
          "or": true,
          "domain_suffix": ["steampowered.com", "..."],
          "process_name": ["steam.exe", "..."]
        }
      ]
    }
  ]
}
```

Group order = rule order in `service_core.json`. DIRECT groups must be **before** proxy groups (Google/WhatsApp/OpenAI/GFW/final). In the project: Discord → Local loopback → WoW/Battle.net → HoYoverse → YouTube → Steam → Google/WhatsApp/OpenAI/GFW → RU → ru geosite/geoip → ip_is_private → final.

### `karing_subscribe_use.json` structure

```json
{
  "diversion_group": [
    {
      "diversion_groupid": "custom",
      "diversion_name": "Steam DIRECT",
      "server_groupid": "direct",
      "server_name": "direct_out",
      "dns_servers": []
    }
  ]
}
```

`server_name` is the direct outbound tag from `service_core.json` (in the project `direct_out`; the script finds it by `outbounds[].type == "direct"`). Other groups may use `currentSelected` — that means "selected VPN/group"; for DIRECT use `direct/direct_out`.

### Group definitions (project-verified; added only for detected/requested apps)

1. **Local loopback**: `domain_suffix: ["localhost"]`; `ip_cidr: ["127.0.0.0/8"]`.
2. **WoW / Battle.net DIRECT**:
   - domains: `battle.net`, `battlenet.com.cn`, `blizzard.com`, `blizzardgames.cn`, `blizzard.net`, `blzstatic.net`, `hstatic.net`, `bnetcdn.com`;
   - processes: `Wow.exe`, `WowClassic.exe`, `WowVoiceProxy.exe`, `Battle.net.exe`, `Battle.net Launcher.exe`, `BlizzardBrowser.exe`, `BlizzardError.exe`, `Agent.exe`.
3. **HoYoverse DIRECT**:
   - domains: `hoyoverse.com`, `hoyolab.com`, `mihoyo.com`, `miyoushe.com`, `yuanshen.com`, `genshin.com`, `hk4e.com`, `hkrpg.com`, `nap.com`;
   - processes: `GenshinImpact.exe`, `YuanShen.exe`, `StarRail.exe`, `ZenlessZoneZero.exe`, `useless_sys_global.exe`, `HoYoPlay.exe`, `HYP.exe`, `HYPHelper.exe`, `HYUpdater.exe`.
4. **YouTube via zapret DIRECT**: `youtube.com`, `youtu.be`, `youtube-nocookie.com`, `youtubekids.com`, `youtube.googleapis.com`, `youtubei.googleapis.com`, `youtubeembeddedplayer.googleapis.com`, `youtube-ui.l.google.com`, `wide-youtube.l.google.com`, `yt-video-upload.l.google.com`, `ytimg.com`, `ytimg.l.google.com`, `yt3.ggpht.com`, `yt4.ggpht.com`, `yt3.googleusercontent.com`, `googlevideo.com`, `jnn-pa.googleapis.com`, `play.google.com`, `fonts.googleapis.com`, `www.gstatic.com`, `google.ru`.
5. **Steam DIRECT**:
   - domains: `steampowered.com`, `steamcommunity.com`, `steamstatic.com`, `steamcontent.com`, `steamusercontent.com`, `steamgames.com`, `steam-chat.com`, `steamserver.net`, `steamcdn-a.akamaihd.net`, `steamstore-a.akamaihd.net`, `steamvideo-a.akamaihd.net`, `steamuserimages-a.akamaihd.net`, `steamcommunity-a.akamaihd.net`, `valvesoftware.com`, `valve.net`, `s.team`;
   - processes: `steam.exe`, `steamwebhelper.exe`, `steamservice.exe`, `steamerrorreporter.exe`, `steamerrorreporter64.exe`, `gameoverlayui.exe`, `streaming_client.exe`.

### Adding another app (generic, no hardcoded game list)

The built-in groups above are **optional presets**. For any other game/app (Valorant, Apex, Dota, a single-player game, a custom launcher, etc.) use the generic parameters:

```powershell
# dry run first
karing_add_direct.ps1 -Apps None -AppName "Valorant" `
  -Processes "VALORANT-Win64-Shipping.exe,RiotClientServices.exe" `
  -Domains "riotgames.com,valorant.com"
# apply and restart Karing
karing_add_direct.ps1 -Apps None -AppName "Valorant" `
  -Processes "VALORANT-Win64-Shipping.exe,RiotClientServices.exe" `
  -Domains "riotgames.com,valorant.com" -Apply -Restart
```

This creates a group `<AppName> DIRECT` with `domain_suffix`/`process_name` and adds the matching `diversion_group` entry to `direct/direct_out`. Process names are usually the most reliable match; derive domains from the app's `/connections` hosts, config, or user input. You can also edit `karing_routing_group.json` manually with the same structure and add a `diversion_group` entry before proxy rules, then restart Karing and verify. `-Apps Auto` only adds presets detected on the PC; `-Apps All` or an explicit list forces built-ins. Never assume the user has Steam/Battle.net/any specific launcher.

### Verify rules

```powershell
$c = Get-Content "$env:APPDATA\karing\karing\service_core.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$c.route.rules | Where-Object { $_.outbound -eq 'direct_out' } | Select-Object _name,outbound
$c.inbounds | Select-Object type,tag
$s = (Get-Content "$env:APPDATA\karing\karing\service.json" -Raw -Encoding UTF8 | ConvertFrom-Json).secret
$h = @{ Authorization = 'Bearer ' + $s }
(Invoke-RestMethod http://127.0.0.1:3057/connections -Headers $h).connections |
  Where-Object { $_.metadata.processPath -match '(?i)steam|battle|wow' } |
  Select-Object @{n='proc';e={$_.metadata.processPath}},@{n='host';e={$_.metadata.host}},@{n='chains';e={$_.chains -join '>'}},rule
```

Expected:
- `Steam DIRECT[...]` with `outbound=direct_out`; `WoW / Battle.net DIRECT[...]` with `direct_out`;
- `/connections`: `steam.exe -> ...steamserver.net/api.steampowered.com | chains=direct_out | rule=Steam DIRECT...`; `Battle.net.exe -> ...blizzard.com | chains=direct_out | rule=WoW / Battle.net DIRECT...`;
- `Wow.exe` usually absent from `/connections` — it ignores the system proxy and goes direct;
- `curl -x http://127.0.0.1:3067 https://api.steampowered.com/ISteamWebAPIUtil/GetServerInfo/v1/` → 200.

If no target apps are installed, `-Apps Auto` adds only loopback (or nothing if the user disables it); state that no direct-rule work is needed.

## 5. zapret (only if installed)

Typical folder: `C:\Zapret2\zapret-discord-youtube-*`. Service `zapret`, process `winws2.exe`, WinDivert driver. In the project the service was Running and did not listen on ports.

**Bundled scripts:**
- `scripts/audit_zapret.ps1 -OutDir _pc_audit` — read-only: service registry ImagePath (length >3000 warning, sections, `--wf-raw-filter`, `--wf-tcp/udp-out`, GameFilter/port 12), WinDivert/winws, `lists\ipset-exclude-user.txt` and `lists\list-exclude-user.txt`, Karing TUN subnet and active VPN endpoint coverage (from `service_core.json` `route.final` → outbound server), installed Battle.net/HoYo domain exclusions, CAPI2 513/SCM/Application errors. It searches the folder root for `lists` (falls back to candidates) and exits with `zapret: not found` when absent.
- `scripts/zapret_apply.ps1` — dry-run by default; `-Apply` requires elevation, makes `backup_YYYYMMDD\zapret_HHmmss` (service.reg + list copies + imagepath_before.txt), guards against running games/launchers/anti-cheats (`-AllowRunningApps` only with user consent), appends missing `-AddExcludeIps`/`-AddExcludeDomains` entries, optionally replaces the ImagePath (`-SetImagePath`), restarts the service with `-Restart`, verifies service state, winws process CommandLine, WinDivert and curl, and rolls back on failure.
- For structural ImagePath changes (shorten, add/change `--wf-raw-filter`, remove GameFilter/port 12) the agent prepares and validates the exact string, tests dry-run, then uses `-SetImagePath`/`-Restart` or edits with a backup; never change several variables at once.

Check/configure after backing up configs and `sc qc zapret` / service registry:

1. Service `ImagePath` must not exceed the Windows command-line limit (~4096 chars for CreateProcess; project shortened 4044 → 3213).
2. `--wf-raw-filter="(ifIdx == 6 or ifIdx == 7)"` — WinDivert handles only physical Ethernet/Wi-Fi adapters (take ifIndex from `Get-NetAdapter`), not TUN (Karing TUN was ifIndex 8) and not loopback.
3. `lists\ipset-exclude-user.txt`: add `127.0.0.0/8`, `127.0.0.1/32`, Karing TUN subnet (`10.20.0.0/30`), and the Karing VPN endpoint IP (e.g. `213.171.27.36/32`, take current from config/logs).
4. `lists\list-exclude-user.txt`: add Battle.net/Blizzard/HoYoverse domains when those games are installed, so direct game traffic bypasses DPI evasion.
5. Remove placeholder `GameFilter TCP/UDP` port 12 rules (and `,12` in `--wf-tcp-out/--wf-udp-out`) if present — they looked like a typo and are not needed.
6. Keep Discord/YouTube rules; restart the service, verify `Get-Service zapret`, `Get-Process winws2`, `sc qc zapret`, and System/Application errors.
7. In system-proxy mode Karing serves proxied apps and zapret handles direct traffic. Exclude the Karing VPN endpoint IP from zapret to avoid loops. Do not disable zapret during a game.

To test Karing+zapret conflict, use a one-variable test: temporarily stop zapret for one game session (with consent), compare LatencyMon/1% low, restore it.

**Order:** run `audit_zapret.ps1` (read-only) before any fix; archive WER/Report.wer evidence (`audit_minidumps.ps1`) before any cleanup; apply list/ImagePath changes only after Stage 2 approval, one variable at a time, with backup and verification. If Karing/zapret is not installed, skip section 5 entirely.

## 6. Game and launcher behavior

- Games that ignore the Windows system proxy go direct in system-proxy mode; they only depend on Karing in TUN mode.
- Launchers that use the system proxy need a DIRECT rule; verify in `/connections` that `chains=direct_out`.
- Steam uses the system proxy. In the project, without a rule it went through `final` (VPN); with `Steam DIRECT` it went `direct_out` (verified for `steamconnecttest.com`, `api.steampowered.com`, `cmp1-fra2.steamserver.net`).
- Battle.net Launcher may use the system proxy (log: `Proxies detected ... 127.0.0.1:3067`), so it needs the DIRECT rule; when Karing is fully off, the dead system proxy can block it — system-proxy bypass for its domains was not tested in the reference project (`UNVERIFIED`).
- WoW (`Wow.exe`) does not use the system proxy; in the project it was absent from `/connections` and went direct in system-proxy mode.
- HoYoverse and YouTube rules are optional helpers, added only when the apps/zapret are detected.

## 7. Reading Karing logs

- `lookup failed for test.strelkavpn.com: NXDOMAIN` — normal subscription check; not an error.
- `dial tcp <VPN_IP>:443: operation was canceled` / `connectex: target machine actively refused it` — VPN endpoint/node problem; in the project it coincided with TUN-mode disconnects.
- `dns: router.go ... exchange failed ... context deadline exceeded` — DNS timeout storm, often caused by VPN endpoint/network.
- Game log `Closing TCP socket due to error 10054` coinciding with Karing restart — confirms TUN dependency.
- A rule may be shown as `<name>[Custom]` with `=> route(direct_out)`; compare by the name prefix.
- If a rule does not appear after restart: verify the config file is valid JSON, Karing was stopped while editing, and `service_core.json` is fresh.
