<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/chimera-logo-on-dark.svg">
  <img alt="Camoy" src="docs/assets/chimera-logo.svg" width="560">
</picture>

### The zero-trust firewall for AI agents, with traps built in. Free to use.

Camoy sits between your AI agents and the tools they use. Safe calls go straight through, risky ones wait for<br>
one-click approval, and hostile agents are quietly moved into a decoy full of tracked fake secrets.

**Version 2.10.0** · Free under the [Camoy Community Licence](LICENSE) · Made by [XSignOn](https://xsignon.com)

<a href="https://youtube.com/shorts/WX2X2orQp8g"><img src="docs/assets/video-thumbnail.jpg" alt="Watch the Camoy video" width="720"></a>

</div>

---

## What you get, free

| | Community (free) | Pro | Enterprise |
|---|---|---|---|
| Allow / hold / decoy decisions for every tool call | ✅ | ✅ | ✅ |
| Decoys with tracked fake secrets, signed evidence | ✅ | ✅ | ✅ |
| Alerts to Slack, Teams, Discord, phone, Splunk, Sentinel, Elastic and more | ✅ | ✅ | ✅ |
| One-click approval and containment | ✅ | ✅ | ✅ |
| Gateway plugins (Kong, Envoy, NGINX, Traefik, Tyk, Bifrost, ContextForge, LiteLLM, Docker MCP Gateway, ToolHive and others) | ✅ | ✅ | ✅ |
| Decoys managed from one console | up to 3 | up to 25 | unlimited |
| Bait and persona management, fleet reports | | ✅ | ✅ |
| Priority support | | | ✅ |

Free means free for your whole organisation, including commercial use, on as many servers as you like. Pro and
Enterprise switch on with a licence key: ask [info@xsignon.com](mailto:info@xsignon.com).

## Install

### Windows

Install and start [Docker Desktop](https://www.docker.com/products/docker-desktop/), then paste this into PowerShell:

```powershell
irm https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install.ps1 | iex
```

It downloads Camoy into `%LOCALAPPDATA%\Chimera`, creates fresh secrets on your computer, checks the image's
signature, starts Camoy and prints the dashboard address and password. Run the same line again to upgrade. To
remove it: `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Chimera\uninstall.ps1"`.

### Mac

Install and start [Docker Desktop](https://www.docker.com/products/docker-desktop/) (Apple silicon or Intel), then
paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install-mac.sh | bash
```

It downloads Camoy into `~/Chimera`, creates fresh secrets on your Mac, checks the image's signature, starts
Camoy and prints the dashboard address and password. No `sudo` needed. Run the same line again to upgrade. To
remove it: `bash ~/Chimera/uninstall-mac.sh`.

### Linux server

On a fresh Linux server (Ubuntu, Debian, RHEL, Rocky, Alma, Oracle Linux, Amazon Linux or Fedora):

```bash
curl -fsSL https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install.sh | sudo bash
```

The installer sets up Docker if needed, creates fresh secrets on your server (they are never sent anywhere),
checks the image's signature, and starts Camoy as a service. When it finishes it prints how to reach the
dashboard: over SSH by default, so it is never on the internet. For a public HTTPS link as well, run it as
`curl -fsSL .../install.sh | sudo CHIMERA_TUNNEL=yes bash` (anyone with the link reaches the sign-in page).
Run `sudo chimera-ctl setup` afterwards to connect alerts and integrations from a menu.

Prefer to read it first? Download [install.sh](install.sh), look through it, then run `sudo bash install.sh`.

The ready-to-run image is `ghcr.io/xsignon-secure/chimera-community:2.10.0` (linux/amd64 and linux/arm64), for
Docker Compose ([docker-compose.yml](docker-compose.yml)) or Kubernetes ([Helm chart](deploy/helm/chimera)).

## Documentation

- [How it works](docs/HOW-IT-WORKS.md)
- [Deploying](docs/DEPLOYMENT.md) and [behind your API gateway](docs/DEPLOYMENT-GATEWAY.md)
- [Integrations](docs/INTEGRATIONS.md): SIEM, chat, paging and ticketing
- [The multi-decoy console](docs/CONSOLE.md)
- [Security design](docs/SECURITY.md)
- [Uninstalling](docs/UNINSTALL.md)

## Licence

Camoy is free to download and use under the [Camoy Community Licence](LICENSE). It is not open source: you may
use it for your own organisation, but not resell it, host it for others, or reverse engineer it. Open-source
components inside it keep their own licences ([THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)).

## Contact

Security reports, Pro and Enterprise licences, partner terms: XSignOn Corporation, info@xsignon.com,
+1 469-897-9399, [xsignon.com](https://xsignon.com).
