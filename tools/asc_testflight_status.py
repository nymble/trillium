#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Report (and optionally fix) TestFlight state for one app through the
App Store Connect API. Never prints key material; tester addresses are
masked because Actions logs on this repository are public.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (PEM or base64), ASC_APP_ID,
     FIX=1 to apply safe fixes, BUILD=<number> to target, WHAT_TO_TEST.
     INVITE_INTERNAL=1 plus ASC_INVITE_EMAIL, ASC_INVITE_FIRST,
     ASC_INVITE_LAST to check or refresh an App Store Connect user
     invitation (least role that can be an internal tester) and add
     them to internal TestFlight groups once they are a user.
     ASC_INVITE_ROLE (default MARKETING), ASC_INVITE_BUNDLES
     (comma-separated extra bundle ids, default com.m-of-n.weft).
"""
import base64, json, os, sys, time, urllib.parse, urllib.request, urllib.error
from datetime import datetime, timezone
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


def same_email(a, b):
    return (a or "").strip().lower() == (b or "").strip().lower()


def summarize_errors(payload):
    return payload.get("errors", "")


def parse_when(value):
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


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


def summarize_errors_safe(payload):
    return payload.get("errors", "")


def pick_internal_group(app_id, preferred_name):
    s, groups = call("GET", f"/v1/apps/{app_id}/betaGroups?limit=50")
    if s != 200:
        print(f"    beta groups for {app_id}: {s} {summarize_errors_safe(groups)}")
        return None, []
    internals = []
    for g in groups.get("data", []):
        a = g["attributes"]
        print(f"    group {a.get('name')}: internal={a.get('isInternalGroup')} allBuilds={a.get('hasAccessToAllBuilds')}")
        if a.get("isInternalGroup"):
            internals.append((g["id"], a.get("name") or ""))
    if preferred_name:
        for gid, name in internals:
            if name == preferred_name:
                return (gid, name), internals
    if len(internals) == 1:
        return internals[0], internals
    named = []
    for gid, name in internals:
        lower = name.lower()
        if "@" in name:
            continue
        if lower == "testers" or "internal" in lower:
            named.append((gid, name))
    if named:
        for gid, name in named:
            if name.lower() == "testers":
                return (gid, name), internals
        return named[0], internals
    return (internals[0] if internals else None), internals


def tester_in_group(gid, email):
    s, t = call("GET", f"/v1/betaGroups/{gid}/betaTesters?limit=200")
    if s != 200:
        print(f"    list testers: {s} {summarize_errors_safe(t)}")
        return False, None
    for x in t.get("data", []):
        if same_email(x["attributes"].get("email"), email):
            return True, x["id"]
    return False, None


def find_beta_tester(email):
    q = urllib.parse.quote(email)
    s, bt = call("GET", f"/v1/betaTesters?filter[email]={q}&limit=10")
    if s != 200:
        print(f"    find tester: {s} {summarize_errors_safe(bt)}")
        return None
    testers = bt.get("data", [])
    return testers[0]["id"] if testers else None


def add_to_internal_group(label, app_id, email, first, last, preferred_name):
    print(f"  {label}")
    picked, internals = pick_internal_group(app_id, preferred_name)
    if not picked:
        print("    no internal group found")
        return False
    gid, gname = picked
    print(f"    using internal group {gname}")
    present, tester_id = tester_in_group(gid, email)
    if present:
        print("    already in the group")
        return True
    tester_id = find_beta_tester(email)
    if tester_id:
        s, r = call("POST", f"/v1/betaGroups/{gid}/relationships/betaTesters",
                    {"data": [{"type": "betaTesters", "id": tester_id}]})
        print(f"    add existing tester -> {s} {summarize_errors_safe(r)}")
        present, _ = tester_in_group(gid, email)
        print(f"    in group after attempts: {present}")
        return present
    s, r = call("POST", "/v1/betaTesters", {"data": {
        "type": "betaTesters",
        "attributes": {"email": email, "firstName": first, "lastName": last},
        "relationships": {
            "betaGroups": {"data": [{"type": "betaGroups", "id": gid}]},
        },
    }})
    print(f"    create tester in group -> {s} {summarize_errors_safe(r)}")
    present, _ = tester_in_group(gid, email)
    print(f"    in group after attempts: {present}")
    return present


def create_invitation(email, first, last, role, visible):
    body = {"data": {
        "type": "userInvitations",
        "attributes": {
            "email": email,
            "firstName": first,
            "lastName": last,
            "roles": [role],
            "allAppsVisible": False,
            "provisioningAllowed": False,
        },
        "relationships": {
            "visibleApps": {"data": [{"type": "apps", "id": i} for i in visible]},
        },
    }}
    s, r = call("POST", "/v1/userInvitations", body)
    attrs = (r.get("data") or {}).get("attributes", {})
    print(f"  user invitation -> {s} roles={attrs.get('roles')} allApps={attrs.get('allAppsVisible')} "
          f"expires={attrs.get('expirationDate')} errors={summarize_errors_safe(r)}")
    if s not in (200, 201) and role != "DEVELOPER":
        errs = str(summarize_errors_safe(r)).upper()
        if "DUPLICATE" not in errs and "ALREADY" not in errs:
            print("  retrying invitation with DEVELOPER role")
            body["data"]["attributes"]["roles"] = ["DEVELOPER"]
            s, r = call("POST", "/v1/userInvitations", body)
            attrs = (r.get("data") or {}).get("attributes", {})
            print(f"  user invitation (DEVELOPER) -> {s} roles={attrs.get('roles')} "
                  f"expires={attrs.get('expirationDate')} errors={summarize_errors_safe(r)}")
    return s, attrs, r


if os.environ.get("INVITE_INTERNAL") == "1":
    print("== Invite internal tester")
    email = os.environ.get("ASC_INVITE_EMAIL", "").strip()
    first = os.environ.get("ASC_INVITE_FIRST", "").strip()
    last = os.environ.get("ASC_INVITE_LAST", "").strip()
    role = os.environ.get("ASC_INVITE_ROLE", "MARKETING").strip() or "MARKETING"
    extra_bundles = [b.strip() for b in os.environ.get("ASC_INVITE_BUNDLES", "com.m-of-n.weft").split(",") if b.strip()]
    if not email or not first or not last:
        print("  missing ASC_INVITE_EMAIL, ASC_INVITE_FIRST or ASC_INVITE_LAST")
        sys.exit(1)
    print(f"  target {mask(email)} role={role}")

    print("== Apps")
    s, apps_resp = call("GET", "/v1/apps?limit=50")
    apps_by_bundle = {}
    if s != 200:
        print("  apps:", s, summarize_errors_safe(apps_resp))
    else:
        for x in apps_resp.get("data", []):
            a = x["attributes"]
            apps_by_bundle[a.get("bundleId")] = x
            print(f"  {a.get('name')} bundle={a.get('bundleId')} id={x['id']}")

    visible = [app]
    extra_apps = []
    for bundle in extra_bundles:
        rec = apps_by_bundle.get(bundle)
        if rec:
            print(f"  extra app {rec['attributes'].get('name')} bundle={bundle} id={rec['id']}")
            visible.append(rec["id"])
            extra_apps.append(rec)
        else:
            print(f"  extra app not found for bundle {bundle}")

    found_user = None
    s, users = call("GET", "/v1/users?limit=200")
    if s != 200:
        print("  users:", s, summarize_errors_safe(users))
    else:
        for x in users.get("data", []):
            if same_email(x["attributes"].get("username"), email):
                found_user = x
                a = x["attributes"]
                print(f"  already a user {mask(email)} roles={a.get('roles')} allApps={a.get('allAppsVisible')}")

    found_invite = None
    s, invitations = call("GET", "/v1/userInvitations?limit=200")
    if s != 200:
        print("  invitations:", s, summarize_errors_safe(invitations))
    else:
        for x in invitations.get("data", []):
            if same_email(x["attributes"].get("email"), email):
                found_invite = x
                a = x["attributes"]
                print(f"  invitation record {mask(email)} roles={a.get('roles')} expires={a.get('expirationDate')}")

    now = datetime.now(timezone.utc)
    invite_expires = parse_when((found_invite or {}).get("attributes", {}).get("expirationDate")) if found_invite else None
    invite_pending = bool(found_invite and invite_expires and invite_expires > now)
    invite_expired = bool(found_invite and (not invite_expires or invite_expires <= now))

    if found_user:
        state = "user"
    elif invite_pending:
        state = "pending"
    elif invite_expired or not found_invite:
        state = "expired_or_missing"
    else:
        state = "expired_or_missing"
    print(f"  STATUS: {state} expires={((found_invite or {}).get('attributes') or {}).get('expirationDate')}")

    def lookup():
        user = None
        invite = None
        q = urllib.parse.quote(email)
        s, users = call("GET", f"/v1/users?filter[username]={q}&limit=10")
        print(f"  filtered users -> {s} {summarize_errors_safe(users) if s != 200 else 'count=' + str(len(users.get('data', [])))}")
        if s == 200:
            for x in users.get("data", []):
                if same_email(x["attributes"].get("username"), email):
                    user = x
        s, invitations = call("GET", f"/v1/userInvitations?filter[email]={q}&limit=10")
        print(f"  filtered invitations -> {s} {summarize_errors_safe(invitations) if s != 200 else 'count=' + str(len(invitations.get('data', [])))}")
        if s == 200:
            for x in invitations.get("data", []):
                if same_email(x["attributes"].get("email"), email):
                    invite = x
        if not user:
            s, users = call("GET", "/v1/users?limit=200")
            for x in (users.get("data") or []):
                if same_email(x["attributes"].get("username"), email):
                    user = x
        if not invite:
            s, invitations = call("GET", "/v1/userInvitations?limit=200")
            for x in (invitations.get("data") or []):
                if same_email(x["attributes"].get("email"), email):
                    invite = x
        return user, invite

    def invite_still_pending(rec):
        if not rec:
            return False
        expires = parse_when((rec.get("attributes") or {}).get("expirationDate"))
        return bool(expires and expires > datetime.now(timezone.utc))

    if state == "pending":
        print("  ASC has no resend endpoint for user invitations; leaving the pending invite in place")
    elif state == "expired_or_missing":
        # Do not cancel again. If a previous attempt already cancelled an
        # expired record, wait and create a new invitation only.
        for attempt in range(1, 4):
            print(f"  create attempt {attempt}")
            s, attrs, r = create_invitation(email, first, last, role, visible)
            if s in (200, 201):
                break
            errs = str(summarize_errors_safe(r))
            print(f"  waiting 20s after {s} {errs}")
            time.sleep(20)
            TOK = token()
            found_user, found_invite = lookup()
            if found_user:
                print("  user appeared after wait")
                state = "user"
                break
            if invite_still_pending(found_invite):
                a = found_invite["attributes"]
                print(f"  pending invite now visible expires={a.get('expirationDate')} roles={a.get('roles')}")
                state = "pending"
                break
    elif state == "user":
        print("  user already accepted; will add to internal groups")

    add_to_internal_group("Trillium Sense", app, email, first, last, "Trillium internal")
    for rec in extra_apps:
        name = rec["attributes"].get("name") or rec["id"]
        preferred = "Testers" if "weft" in (rec["attributes"].get("bundleId") or "").lower() else None
        add_to_internal_group(name, rec["id"], email, first, last, preferred)

    print("== Team users after invite (masked)")
    s, u = call("GET", "/v1/users?limit=50")
    for x in u.get("data", []):
        a = x["attributes"]
        print(f"  user {mask(a.get('username'))} roles={a.get('roles')} allApps={a.get('allAppsVisible')}")
    s, inv = call("GET", "/v1/userInvitations?limit=50")
    listed = False
    for x in inv.get("data", []):
        a = x["attributes"]
        print(f"  pending invite {mask(a.get('email'))} roles={a.get('roles')} expires={a.get('expirationDate')}")
        if same_email(a.get("email"), email):
            listed = True
            print(f"  TARGET pending expires={a.get('expirationDate')} roles={a.get('roles')}")
    if found_user:
        print("  TARGET is an accepted user")
    elif not listed:
        print("  TARGET invitation not yet visible in list (retry list once)")
        time.sleep(2)
        s, inv = call("GET", "/v1/userInvitations?limit=50")
        for x in inv.get("data", []):
            a = x["attributes"]
            if same_email(a.get("email"), email):
                print(f"  TARGET pending expires={a.get('expirationDate')} roles={a.get('roles')}")
                listed = True
        if not listed:
            print("  TARGET invitation still not in list")
