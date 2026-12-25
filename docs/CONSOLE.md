# Multi-decoy console

The fleet console runs inside the responder at **`/console`**. It shows every Chimera decoy, gateway decision
service and deflection proxy that reports to the responder, on one screen, with the same sign-in as the incident
dashboard (the admin password, or SSO roles).

| Page | What it is for |
| --- | --- |
| **Overview** | Decoys online, alerts and high or critical alerts in the last 24 hours, isolations waiting, attackers seen on more than one decoy, a card per decoy. |
| **Decoys** | Every decoy with its status, last heartbeat and version. Admins give a decoy its own key here. |
| **Decoy page** | Health, delivery counters, the incidents and alerts from that decoy, its baits and persona (Pro), key replacement and retirement. |
| **Events** | Every alert from every decoy, filtered by decoy, severity, kind, period or text. CSV export for analysts. |
| **Approvals** | Every isolation waiting for a person, most severe first, with one-click Isolate and Dismiss. |
| **Reports** (Pro) | A printable report for 7, 30 or 90 days: alerts and incidents per decoy, techniques, tools attackers reached for, canary trips, isolations and median minutes to approve. Also CSV and JSON. |
| **Licence** | The edition, how many decoys it covers, and a box to paste a licence key. |

`GET /console/api/fleet` returns the same fleet data as JSON for scripts.

Roles: a **viewer** reads everything, an **analyst** also isolates, dismisses and exports, an **admin** also enrols
and retires decoys, changes baits and personas and installs the licence.

## Naming decoys

Give each decoy a name with `CHIMERA_SENSOR_NAME` (letters, digits, dot, dash, underscore). A decoy appears on the
console with its first heartbeat, one minute after it starts. Decoys from before 2.4 appear when they send an
alert and show "Alerts only (no heartbeat)".

## Own keys for each decoy

By default every decoy signs alerts with the shared `CHIMERA_WEBHOOK_SECRET`. On **Decoys**, an admin can give a
decoy its own key: the console shows the three lines to put in that decoy's `.env` once. From then on:

* only that key is accepted for that decoy name, and that key is accepted for no other name, so one
  compromised decoy cannot fake alerts for the rest of the fleet;
* **Replace key** issues a new key at once (the decoy's alerts wait in its own queue until it restarts with it);
* **Retire decoy** revokes the key and removes the decoy from the console; its past alerts and incidents stay.

When every decoy has its own key, set `RESPONDER_REQUIRE_ENROLLED_SENSORS=true` to refuse the shared secret.

## Baits and personas (Pro)

On a decoy's page an admin chooses its persona (the decoy profile), the server name and version it advertises, and
which baits are on. **Rotate bait** makes a fresh set of fake credentials and data; canaries already handed out
keep working.

How the settings reach the decoy keeps it isolated:

* the console never connects to a decoy. The settings travel in the responder's answer to the decoy's own signed
  heartbeat, so no new port or network path is opened;
* the answer is signed with a key derived from the decoy's secret, so an alert signature cannot be replayed as
  settings, and the decoy checks that the settings name it;
* only deception settings can be changed: never where a decoy sends data, its secrets, upstreams or network
  exposure. A compromised console cannot turn a decoy into a pivot;
* settings are saved on the decoy and take effect at its next restart. The decoy page says whether a version is
  waiting to be sent, received and waiting for a restart, or applied;
* `CHIMERA_CONSOLE_CONFIG=false` on a decoy refuses console settings entirely.

## Silence alerts per decoy

With two or more decoys, each one that stops sending heartbeats raises its own "decoy silent" alert (audit log,
SIEM and chat or phone, as configured) and a "back" alert when it returns. Prometheus gets
`chimera_fleet_sensor_up{sensor,role}` and `chimera_fleet_sensor_heartbeat_age_seconds{sensor}`.

## Editions and licence keys

| | Community | Pro | Enterprise |
| --- | --- | --- | --- |
| Decoys managed on the console | 3 | 25 | Unlimited |
| Alerts, incidents, one-click isolation, SIEM apps | ✓ | ✓ | ✓ |
| Fleet overview, events, approvals, own keys per decoy | ✓ | ✓ | ✓ |
| Baits and personas, bait rotation | | ✓ | ✓ |
| Fleet reports | | ✓ | ✓ |

A licence only limits what the console manages. **Alerts, incidents and containment are never limited**: a decoy
past the limit is still shown, and its alerts open incidents as usual; only its console management is off.

Put the key in `RESPONDER_LICENCE_KEY` or paste it on the **Licence** page. Keys are checked offline with
XSignOn's public key; Chimera never contacts XSignOn. An expired key keeps Pro features for 14 days, then the
console falls back to Community.

XSignOn staff issue keys with `scripts/issue_licence.py` and the private signing key, which is never stored in this
repository or in a customer image.
