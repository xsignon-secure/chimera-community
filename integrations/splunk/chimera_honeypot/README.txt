Chimera Honeypot for Splunk
===========================

Dashboards, CIM tags (Intrusion Detection) and alerts for Chimera, the MCP honeypot
that traps hijacked AI agents: https://github.com/xsignon-secure/chimera-community

Setup
-----
1. Install this app (Apps > Manage Apps > Install app from file).
2. Create an HTTP Event Collector token (Settings > Data inputs > HTTP Event Collector),
   with this app as its app context. Optionally choose a dedicated index such as "chimera".
3. On the Chimera server, add to /opt/chimera/.env and restart (chimera-ctl restart):
       RESPONDER_SPLUNK_HEC_URL=https://<your-splunk>:8088
       RESPONDER_SPLUNK_HEC_TOKEN=<token>
       RESPONDER_SPLUNK_INDEX=chimera            (optional)
   Or re-run the installer with CHIMERA_SPLUNK_HEC_URL and CHIMERA_SPLUNK_HEC_TOKEN set.
4. If you used a dedicated index, point the `chimera_index` macro at it
   (Settings > Advanced search > Search macros).

Data
----
sourcetype chimera:event     one honeypot alert (tool call, canary use, probe...)
sourcetype chimera:incident  an incident opened or changed state (approval needed, isolated...)
sourcetype chimera:sensor    the honeypot went silent or came back

Alerts (Activity > Triggered Alerts)
------------------------------------
Chimera - Fake credential used
Chimera - Critical honeypot activity
Chimera - Incident awaiting approval
Chimera - Honeypot sensor silent
