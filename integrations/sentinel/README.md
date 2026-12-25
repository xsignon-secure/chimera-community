# Chimera for Microsoft Sentinel

Sends every Chimera event, incident change and sensor-health change into Microsoft Sentinel through the
Azure Monitor Logs Ingestion API, with four analytics rules and a workbook.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fxsignon-secure%2FChimera%2Fmain%2Fintegrations%2Fsentinel%2Fazuredeploy.json)

## What gets deployed

| Resource | Purpose |
|---|---|
| Table `ChimeraHoneypot_CL` | One row per record: `record_type` is `event`, `incident` or `sensor` |
| Data collection endpoint and rule | Where Chimera sends rows (stream `Custom-ChimeraHoneypot_CL`) |
| Role assignment (optional) | Gives Chimera's app registration *Monitoring Metrics Publisher* on that one rule, nothing else |
| Analytics rules | Fake credential used · Critical honeypot activity · Incident awaiting approval · Honeypot sensor silent. Attacker addresses are mapped to IP entities. |
| Workbook "Chimera Honeypot" | Headline numbers, activity over time, top attackers, bait tools, MITRE ATT&CK and ATLAS techniques, incidents with links back to Chimera |

## Setup (about 10 minutes)

1. **Register an app** for Chimera: Microsoft Entra ID → App registrations → New registration. No redirect URI and
   no API permissions are needed. Under *Certificates & secrets* create a client secret. Note the
   **Directory (tenant) ID**, **Application (client) ID** and the secret value.
2. Find the app's **service principal object id**: Enterprise applications → your app → *Object ID*.
3. Click **Deploy to Azure** above. Choose the resource group and name of the workspace that has Sentinel enabled,
   and paste the object id from step 2.
4. When the deployment finishes, open its **Outputs**: `RESPONDER_SENTINEL_DCE_URL` and `RESPONDER_SENTINEL_DCR_ID`.
5. On the Chimera server, re-run the installer with the five values (it keeps the rest of your configuration):

   ```bash
   curl -fsSL https://raw.githubusercontent.com/xsignon-secure/chimera-community/main/install.sh | sudo \
     CHIMERA_SENTINEL_TENANT_ID=<tenant id> \
     CHIMERA_SENTINEL_CLIENT_ID=<client id> \
     CHIMERA_SENTINEL_CLIENT_SECRET=<secret> \
     CHIMERA_SENTINEL_DCE_URL=<output 1> \
     CHIMERA_SENTINEL_DCR_ID=<output 2> bash
   ```

   Or add the matching `RESPONDER_SENTINEL_*` lines to `/opt/chimera/.env` and run `chimera-ctl restart`.

New role assignments can take up to 30 minutes to apply. Until then Chimera keeps the records queued and retries,
so nothing is lost. `chimera_siem_sent{siem="sentinel"}` on the metrics page counts what was delivered.

## Using the CLI instead

```bash
az deployment group create -g <resource group> \
  --template-file integrations/sentinel/azuredeploy.json \
  --parameters workspaceName=<workspace> servicePrincipalObjectId=<object id> \
  --query properties.outputs
```

## Editing

`azuredeploy.json` is generated: change `build_template.py` and run `python integrations/sentinel/build_template.py`.
A test fails if the table is missing a column Chimera sends, or if the JSON is out of date.

## Cost

Chimera sends a handful of small rows per attack, so ingestion normally stays well inside a workspace's free
allowance. Retention defaults to 90 days, which Sentinel includes at no extra charge.
