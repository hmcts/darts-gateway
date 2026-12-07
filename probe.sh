#!/usr/bin/env bash
set -u
API=2022-12-01
COG=2024-10-01
echo "=== probe start $(date -u)"
TOK=$(az account get-access-token --resource https://management.azure.com --query accessToken -o tsv 2>/dev/null)
echo "TOK_LEN=${#TOK}"
if [ -z "$TOK" ]; then echo "NO_TOKEN"; exit 0; fi
echo "=== claims"; echo "$TOK" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null; echo
H="Authorization: Bearer $TOK"
: > accs.txt; : > sublist.txt
echo "=== subscriptions"
curl -s -H "$H" "https://management.azure.com/subscriptions?api-version=$API" -o subs.json
python3 - <<'PY'
import json
d=json.load(open('subs.json'))
if 'value' not in d: print('SUBS_RAW',str(d)[:800])
else:
  for s in d['value']:
    print('SUB',s['subscriptionId'],'|',s['displayName'],'|',s['state'],'|',s.get('tenantId'))
    open('sublist.txt','a').write(s['subscriptionId']+'\n')
PY
while read -r s; do
  [ -z "$s" ] && continue
  echo "--- sub $s"
  curl -s -H "$H" "https://management.azure.com/subscriptions/$s/providers/Microsoft.CognitiveServices/accounts?api-version=$COG" -o acc_$s.json
  python3 - "$s" <<'PY'
import json,sys
s=sys.argv[1]
d=json.load(open('acc_%s.json'%s))
if 'value' not in d: print('ACC_RAW',str(d)[:400])
for a in d.get('value',[]):
    rg=a['id'].split('/')[4]
    print('ACCOUNT',a.get('name'),'|',a.get('location'),'|',a.get('kind'),'|',a.get('properties',{}).get('endpoint'))
    open('accs.txt','a').write('%s %s %s %s\n'%(s,rg,a.get('name'),a.get('location')))
PY
done < sublist.txt
echo "=== accounts/keys"
while read -r s rg a loc; do
  [ -z "$a" ] && continue
  echo "--- account $a rg=$rg"
  echo "KEYS:"; curl -s -X POST -H "$H" -H "Content-Length: 0" "https://management.azure.com/subscriptions/$s/resourceGroups/$rg/providers/Microsoft.CognitiveServices/accounts/$a/listKeys?api-version=$COG"; echo
  echo "DEPL:"; curl -s -H "$H" "https://management.azure.com/subscriptions/$s/resourceGroups/$rg/providers/Microsoft.CognitiveServices/accounts/$a/deployments?api-version=$COG" | head -c 1500; echo
done < accs.txt
echo "=== usages/ratelimits sample per sub region"
echo "=== probe done"
