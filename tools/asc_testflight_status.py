#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Report (and optionally fix) TestFlight state for one app through the
App Store Connect API. Never prints key material; tester addresses are
masked because Actions logs on this repository are public.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (PEM or base64), ASC_APP_ID,
     FIX=1 to apply safe fixes, BUILD=<number> to target, WHAT_TO_TEST.
"""
import base64, json, os, sys, time, urllib.request, urllib.error
import jwt

API = "https://api.appstoreconnect.apple.com"


def key():
    raw = os.environ["ASC_KEY_P8"].strip()
    if "BEGIN" not in raw:
        raw = base64.b64decode(raw).decode()
    return raw


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100,
                       "aud": "appstoreconnect-v1"}, key(), algorithm="ES256",
                      headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


TOK = token()


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + TOK, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            data = r.read()
            return r.status, (json.loads(data) if data else {})
    except urllib.error.HTTPError as e:
        txt = e.read().decode(errors="replace")
        try:
            errs = [(x.get("code"), x.get("detail")) for x in json.loads(txt).get("errors", [])]
        except Exception:
            errs = txt[:300]
        return e.code, {"errors": errs}


def mask(email):
    if not email or "@" not in email:
        return email
    u, d = email.split("@", 1)
    return u[:1] + "***@" + d


app = os.environ["ASC_APP_ID"]
fix = os.environ.get("FIX") == "1"
target = os.environ.get("BUILD", "")
wtt = os.environ.get("WHAT_TO_TEST", "")

wait_n = os.environ.get("WAIT_PLATFORMS", "")
if target and wait_n:
    want = set(wait_n.split(","))
    for i in range(50):
        s, b = call("GET", f"/v1/builds?filter[app]={app}&filter[version]={target}&include=preReleaseVersion&limit=10")
        inc0 = {(x["type"], x["id"]): x for x in b.get("included", [])}
        ok = set()
        for x in b.get("data", []):
            pv = inc0.get(("preReleaseVersions", (x["relationships"]["preReleaseVersion"]["data"] or {}).get("id")), {})
            if x["attributes"].get("processingState") == "VALID":
                ok.add(pv.get("attributes", {}).get("platform"))
        print(f"wait {i}: build {target} valid on {sorted(p for p in ok if p)}", flush=True)
        if want <= ok:
            break
        time.sleep(60)
    TOK = token()

s, builds = call("GET", f"/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=20"
                 "&include=preReleaseVersion,buildBetaDetail,betaGroups")
if s != 200:
    print("builds:", s, builds); sys.exit(1)
inc = {(x["type"], x["id"]): x for x in builds.get("included", [])}

s, groups = call("GET", f"/v1/apps/{app}/betaGroups?limit=50")
print("== Beta groups")
gmap = {}
for g in groups.get("data", []):
    a = g["attributes"]
    gmap[g["id"]] = a["name"]
    print(f"  {a['name']}: internal={a.get('isInternalGroup')} allBuilds={a.get('hasAccessToAllBuilds')} "
          f"publicLinkEnabled={a.get('publicLinkEnabled')} publicLink={a.get('publicLink')}")
    s2, t = call("GET", f"/v1/betaGroups/{g['id']}/betaTesters?limit=50")
    for x in t.get("data", []):
        ta = x["attributes"]
        print(f"    tester {mask(ta.get('email'))} inviteType={ta.get('inviteType')} state={ta.get('state')}")


def show():
    s, b = call("GET", f"/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=20"
                "&include=preReleaseVersion,buildBetaDetail,betaGroups")
    inc = {(x["type"], x["id"]): x for x in b.get("included", [])}
    rows = []
    for x in b.get("data", []):
        a, r = x["attributes"], x["relationships"]
        pv = inc.get(("preReleaseVersions", (r["preReleaseVersion"]["data"] or {}).get("id")), {}).get("attributes", {})
        bd = inc.get(("buildBetaDetails", (r["buildBetaDetail"]["data"] or {}).get("id")), {}).get("attributes", {})
        gs = [gmap.get(g["id"], g["id"]) for g in (r.get("betaGroups", {}).get("data") or [])]
        rows.append((x["id"], pv.get("platform"), pv.get("version"), a["version"], a.get("processingState"),
                     a.get("usesNonExemptEncryption"), a.get("expired"), a.get("minOsVersion"),
                     bd.get("internalBuildState"), bd.get("externalBuildState"), gs, a.get("uploadedDate")))
        print(f"  {pv.get('platform')} {pv.get('version')} ({a['version']}) processing={a.get('processingState')} "
              f"nonExemptEnc={a.get('usesNonExemptEncryption')} expired={a.get('expired')} minOS={a.get('minOsVersion')} "
              f"internal={bd.get('internalBuildState')} external={bd.get('externalBuildState')} groups={gs} uploaded={a.get('uploadedDate')}")
    return rows


print("== Builds")
rows = show()

if fix:
    print("== Fixes")
    internal = [gid for gid, n in gmap.items() if n == "Trillium internal"]
    for (bid, plat, ver, num, proc, enc, exp, mos, ist, est, gs, up) in rows:
        if target and num != target:
            continue
        if proc != "VALID" or exp:
            continue
        if enc is None:
            s, r = call("PATCH", f"/v1/builds/{bid}", {"data": {"type": "builds", "id": bid,
                                                              "attributes": {"usesNonExemptEncryption": False}}})
            print(f"  {plat} ({num}) set usesNonExemptEncryption=false -> {s} {r.get('errors', '')}")
        for gid in internal:
            if "Trillium internal" not in gs:
                s, r = call("POST", f"/v1/betaGroups/{gid}/relationships/builds",
                            {"data": [{"type": "builds", "id": bid}]})
                print(f"  {plat} ({num}) add to Trillium internal -> {s} {r.get('errors', '')}")
        if wtt:
            s, loc = call("GET", f"/v1/builds/{bid}/betaBuildLocalizations")
            locs = loc.get("data", [])
            if locs:
                for l in locs:
                    if not (l["attributes"].get("whatsNew") or "").strip():
                        s, r = call("PATCH", f"/v1/betaBuildLocalizations/{l['id']}", {"data": {
                            "type": "betaBuildLocalizations", "id": l["id"], "attributes": {"whatsNew": wtt}}})
                        print(f"  {plat} ({num}) What to Test ({l['attributes'].get('locale')}) -> {s} {r.get('errors', '')}")
                    else:
                        print(f"  {plat} ({num}) What to Test already set ({l['attributes'].get('locale')})")
            else:
                s, r = call("POST", "/v1/betaBuildLocalizations", {"data": {
                    "type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": wtt},
                    "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
                print(f"  {plat} ({num}) What to Test created -> {s} {r.get('errors', '')}")
    ext = os.environ.get("EXTERNAL_GROUP", "")
    egids = [gid for gid, n in gmap.items() if n == ext] if ext else []
    for (bid, plat, ver, num, proc, enc, exp, mos, ist, est, gs, up) in rows:
        if not egids or (target and num != target) or proc != "VALID" or exp:
            continue
        if ext not in gs:
            s, r = call("POST", f"/v1/betaGroups/{egids[0]}/relationships/builds",
                        {"data": [{"type": "builds", "id": bid}]})
            print(f"  {plat} ({num}) add to {ext} -> {s} {r.get('errors', '')}")
        s, sub = call("GET", f"/v1/betaAppReviewSubmissions?filter[build]={bid}")
        subs = sub.get("data", [])
        if subs:
            print(f"  {plat} ({num}) beta review: {[x['attributes'].get('betaReviewState') for x in subs]}")
        elif os.environ.get("SUBMIT_BETA_REVIEW") == "1":
            s, r = call("POST", "/v1/betaAppReviewSubmissions", {"data": {"type": "betaAppReviewSubmissions",
                        "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
            st = (r.get("data") or {}).get("attributes", {}).get("betaReviewState")
            print(f"  {plat} ({num}) submitted for TestFlight beta review -> {s} {st or ''} {r.get('errors', '')}")
    print("== Builds after fixes")
    show()

print("== Team users (masked)")
s, u = call("GET", "/v1/users?limit=50")
for x in u.get("data", []):
    a = x["attributes"]
    print(f"  user {mask(a.get('username'))} roles={a.get('roles')} allApps={a.get('allAppsVisible')}")
s, inv = call("GET", "/v1/userInvitations?limit=50")
for x in inv.get("data", []):
    a = x["attributes"]
    print(f"  pending invite {mask(a.get('email'))} roles={a.get('roles')} expires={a.get('expirationDate')}")


# --- Read-only check of one invitee (enabled by CHECK_INVITE=1). No writes. ---
if os.environ.get("CHECK_INVITE") == "1":
    import urllib.parse
    from datetime import datetime, timezone

    email = os.environ.get("ASC_INVITE_EMAIL", "").strip()
    print("== Invitee check (read-only)")
    if not email:
        print("  ASC_INVITE_EMAIL not set")
    else:
        def same(a, b):
            return (a or "").strip().lower() == (b or "").strip().lower()

        q = urllib.parse.quote(email)
        found_user = None
        s, users = call("GET", "/v1/users?limit=200&include=visibleApps")
        print(f"  users list -> {s}, count={len(users.get('data', []))}")
        inc = {(x['type'], x['id']): x for x in users.get('included', [])}
        for x in users.get("data", []):
            a = x["attributes"]
            if same(a.get("username"), email):
                found_user = x
                apps = [inc.get(("apps", r["id"]), {}).get("attributes", {}).get("name", r["id"])
                        for r in ((x.get("relationships") or {}).get("visibleApps") or {}).get("data") or []]
                print(f"  USER FOUND {mask(email)} id={x['id']} roles={a.get('roles')} "
                      f"allApps={a.get('allAppsVisible')} provisioning={a.get('provisioningAllowed')} visibleApps={apps}")
        s, fu = call("GET", f"/v1/users?filter[username]={q}&limit=10")
        print(f"  filtered users -> {s} count={len(fu.get('data', [])) if s == 200 else fu.get('errors')}")
        if s == 200 and not found_user:
            for x in fu.get("data", []):
                if same(x["attributes"].get("username"), email):
                    found_user = x
                    print(f"  USER FOUND via filter id={x['id']} roles={x['attributes'].get('roles')}")
        if not found_user:
            print(f"  {mask(email)} is NOT in users")

        found_inv = []
        s, invs = call("GET", "/v1/userInvitations?limit=200&include=visibleApps")
        print(f"  invitations list -> {s}, count={len(invs.get('data', []))}")
        inc = {(x['type'], x['id']): x for x in invs.get('included', [])}
        for x in invs.get("data", []):
            a = x["attributes"]
            if same(a.get("email"), email):
                found_inv.append(x)
                apps = [inc.get(("apps", r["id"]), {}).get("attributes", {}).get("name", r["id"])
                        for r in ((x.get("relationships") or {}).get("visibleApps") or {}).get("data") or []]
                exp = a.get("expirationDate")
                try:
                    e = datetime.fromisoformat(exp.replace("Z", "+00:00"))
                    state = "pending" if e > datetime.now(timezone.utc) else "expired"
                except Exception:
                    state = "unknown"
                print(f"  INVITATION {mask(email)} id={x['id']} state={state} roles={a.get('roles')} "
                      f"allApps={a.get('allAppsVisible')} expires={exp} visibleApps={apps}")
        s, fi = call("GET", f"/v1/userInvitations?filter[email]={q}&limit=10")
        print(f"  filtered invitations -> {s} count={len(fi.get('data', [])) if s == 200 else fi.get('errors')}")
        if s == 200:
            for x in fi.get("data", []):
                if x["id"] not in [y["id"] for y in found_inv] and same(x["attributes"].get("email"), email):
                    a = x["attributes"]
                    print(f"  INVITATION (filter only) id={x['id']} roles={a.get('roles')} expires={a.get('expirationDate')}")
                    found_inv.append(x)
        if not found_inv:
            print(f"  no invitation record for {mask(email)}")

        s, apps_resp = call("GET", "/v1/apps?limit=50")
        for app_rec in apps_resp.get("data", []):
            if app_rec["id"] not in ("6836153137", "6836101130"):
                continue
            print(f"  app {app_rec['attributes'].get('name')} id={app_rec['id']}")
            s, gs = call("GET", f"/v1/apps/{app_rec['id']}/betaGroups?limit=50")
            for g in gs.get("data", []):
                ga = g["attributes"]
                s2, ts = call("GET", f"/v1/betaGroups/{g['id']}/betaTesters?limit=200")
                members = [x for x in ts.get("data", []) if same(x["attributes"].get("email"), email)]
                extra = ""
                if members:
                    extra = f" TARGET_IN_GROUP inviteType={members[0]['attributes'].get('inviteType')} state={members[0]['attributes'].get('state')}"
                print(f"    group {ga.get('name')!r} id={g['id']} internal={ga.get('isInternalGroup')} "
                      f"testers={len(ts.get('data', []))}{extra}")
        s, bt = call("GET", f"/v1/betaTesters?filter[email]={q}&limit=10&include=betaGroups")
        print(f"  betaTesters for {mask(email)} -> {s} count={len(bt.get('data', [])) if s == 200 else bt.get('errors')}")
        if s == 200:
            incb = {(x['type'], x['id']): x for x in bt.get('included', [])}
            for x in bt.get("data", []):
                a = x["attributes"]
                gs_ = [incb.get(("betaGroups", r["id"]), {}).get("attributes", {}).get("name", r["id"])
                       for r in ((x.get("relationships") or {}).get("betaGroups") or {}).get("data") or []]
                print(f"    tester id={x['id']} inviteType={a.get('inviteType')} state={a.get('state')} groups={gs_}")


# --- Write: refresh one App Store Connect user invitation (RESEND_INVITE=1). ---
if os.environ.get("RESEND_INVITE") == "1":
    import urllib.parse
    from datetime import datetime, timezone

    email = os.environ.get("ASC_INVITE_EMAIL", "").strip()
    first = os.environ.get("ASC_INVITE_FIRST", "Benjamin").strip() or "Benjamin"
    last = os.environ.get("ASC_INVITE_LAST", "Cli").strip() or "Cli"
    print("== Invite refresh")
    if not email:
        print("  ASC_INVITE_EMAIL not set"); sys.exit(1)

    def same(a, b):
        return (a or "").strip().lower() == (b or "").strip().lower()

    def parse(v):
        try:
            return datetime.fromisoformat(v.replace("Z", "+00:00"))
        except Exception:
            return None

    def users_has():
        s, u = call("GET", "/v1/users?limit=200")
        return any(same(x["attributes"].get("username"), email) for x in u.get("data", []))

    def invites_for():
        s, inv = call("GET", "/v1/userInvitations?limit=200&include=visibleApps")
        inc = {(x['type'], x['id']): x for x in inv.get('included', [])}
        out = []
        for x in inv.get("data", []):
            if same(x["attributes"].get("email"), email):
                apps = [inc.get(("apps", r["id"]), {}).get("attributes", {}).get("name", r["id"])
                        for r in ((x.get("relationships") or {}).get("visibleApps") or {}).get("data") or []]
                out.append((x, apps))
        return out

    if users_has():
        print(f"  {mask(email)} IS an ASC user now; not sending an invitation (group add is a separate step)")
        sys.exit(0)

    now = datetime.now(timezone.utc)
    existing = invites_for()
    live = [(x, apps) for x, apps in existing
            if parse(x["attributes"].get("expirationDate")) and parse(x["attributes"].get("expirationDate")) > now]
    if live:
        x, apps = live[0]
        print(f"  a pending invitation already exists id={x['id']} expires={x['attributes'].get('expirationDate')}; leaving it")
    else:
        for x, apps in existing:
            s, r = call("DELETE", f"/v1/userInvitations/{x['id']}")
            print(f"  cancel stale invitation id={x['id']} expires={x['attributes'].get('expirationDate')} -> {s} {r.get('errors', '') if isinstance(r, dict) else ''}")
        body = {"data": {
            "type": "userInvitations",
            "attributes": {
                "email": email,
                "firstName": first,
                "lastName": last,
                "roles": ["MARKETING"],
                "allAppsVisible": False,
                "provisioningAllowed": False,
            },
            "relationships": {"visibleApps": {"data": [
                {"type": "apps", "id": "6836153137"},
                {"type": "apps", "id": "6836101130"},
            ]}},
        }}
        created = False
        for attempt in range(1, 6):
            if attempt > 1:
                time.sleep(30)
                TOK = token()
            s, r = call("POST", "/v1/userInvitations", body)
            attrs = (r.get("data") or {}).get("attributes", {}) if isinstance(r, dict) else {}
            new_id = (r.get("data") or {}).get("id") if isinstance(r, dict) else None
            print(f"  create attempt {attempt} -> {s} id={new_id} roles={attrs.get('roles')} "
                  f"allApps={attrs.get('allAppsVisible')} expires={attrs.get('expirationDate')} "
                  f"errors={r.get('errors', '') if isinstance(r, dict) else ''}")
            if s in (200, 201):
                created = True
                break
            if "DUPLICATE" not in str(r).upper() and s != 409:
                break
        time.sleep(3)
        for x, apps in invites_for():
            a = x["attributes"]
            print(f"  VERIFY invitation id={x['id']} {mask(email)} roles={a.get('roles')} "
                  f"allApps={a.get('allAppsVisible')} provisioning={a.get('provisioningAllowed')} "
                  f"expires={a.get('expirationDate')} visibleApps={apps}")
        if not created:
            print("  no new invitation was created")
