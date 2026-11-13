"""Verify growth block + new free/paid split on staging entitlements."""
import json
import os
import re
import sys
import urllib.error
import urllib.request

sys.stdout.reconfigure(encoding='utf-8')

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
API = "https://staging.saiberwifi.net/api"

_src = open(os.path.join(ROOT, "staging_deploy.py"), encoding="utf-8").read()
_ = _src  # same credential source pattern as other tools; API only below


def api(method, path, token=None, data=None):
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(API + path, data=body, headers=headers,
                                 method=method)
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode() or "{}")


c, res = api("POST", "/auth/login",
             data={"phone": "700000002", "password": "123456"})
tok = (res.get("data") or {}).get("token") or res.get("token")
if not tok:
    print("LOGIN FAILED", json.dumps(res, ensure_ascii=False)[:400])
    sys.exit(1)

c, r = api("GET", "/network-owner/mikrotik/entitlements", tok)
print(f"[{c}] mikrotik entitlements:")
print(json.dumps({k: r.get(k) for k in
                  ('enforce', 'status', 'features', 'growth')},
                 ensure_ascii=False, indent=1)[:2000])

c, r2 = api("GET", "/network-owner/mikrotik/plans", tok)
print(f"\n[{c}] plans knobs:")
print(json.dumps({k: r2.get(k) for k in ('trial_days', 'free_features', 'enforce')},
                 ensure_ascii=False, indent=1))
