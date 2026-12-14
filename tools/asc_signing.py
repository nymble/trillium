#!/usr/bin/env python3
# Copyright (C) 2026 Paul Lambert
# SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
"""Signing certificate and profile maintenance through the App Store
Connect API. Never prints key material. Actions logs are public, so
certificate holder names are reduced to initials (API-created names kept).

MODE=list    list certificates, bundle IDs and profiles
MODE=revoke  revoke REVOKE_IDS (development certificate types only)
MODE=builds  processing state of BUILD (add to another mode with a comma)
MODE=create  create an Apple Distribution and a Mac Installer Distribution
             certificate from CSR_DIST / CSR_INST and App Store profiles for
             BUNDLE_ID; writes them to OUT_DIR (public data only)
"""
import base64, datetime, json, os, re, sys, time, urllib.request, urllib.error
import jwt
from cryptography import x509

API = "https://api.appstoreconnect.apple.com"
DEV_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT", "MAC_APP_DEVELOPMENT"}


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


def mask(name):
    if not name:
        return name
    if "via API" in name or "Created via" in name:
        return name
    head, sep, rest = name.partition(": ")
    if not sep:
        head, rest = "", name
    team = ""
    m = re.search(r"\s*\(([A-Z0-9]{10})\)$", rest)
    if m:
        team, rest = m.group(0), rest[:m.start()]
    ini = " ".join(w[:1] + "." for w in rest.split())
    return (head + sep if sep else "") + ini + team


def certs():
    out, path = [], "/v1/certificates?limit=200"
    while path:
        s, b = call("GET", path)
        if s != 200:
            print("list certificates failed", s, b.get("errors"))
            sys.exit(1)
        out += b.get("data", [])
        nxt = b.get("links", {}).get("next")
        path = nxt[len(API):] if nxt else None
    return out


def describe(c):
    a = c["attributes"]
    nb = "?"
    try:
        der = base64.b64decode(a.get("certificateContent") or "")
        nb = x509.load_der_x509_certificate(der).not_valid_before_utc.strftime("%Y-%m-%d %H:%M")
    except Exception:
        pass
    return {"id": c["id"], "type": a.get("certificateType"), "name": mask(a.get("name")),
            "displayName": mask(a.get("displayName")), "platform": a.get("platform"),
            "created": nb, "expires": (a.get("expirationDate") or "")[:16],
            "activated": a.get("activated")}


modes = set(os.environ.get("MODE", "list").split(","))
mode = "create" if "create" in modes else "revoke" if "revoke" in modes else "list" if "list" in modes else ""

if mode in ("list", "revoke", "create"):
    cs = certs()
    print(f"{len(cs)} certificates")
    extra = sorted({k for c in cs for k in c["attributes"]} - {"certificateContent", "csrContent", "serialNumber"})
    print("attribute keys:", extra)
    for d in sorted((describe(c) for c in cs), key=lambda d: (d["type"] or "", d["created"])):
        print(json.dumps(d))

if mode == "list":
    bid = os.environ.get("BUNDLE_ID", "net.nymbus.trillium")
    s, b = call("GET", f"/v1/bundleIds?filter[identifier]={bid}&limit=50")
    for x in b.get("data", []):
        print("bundleId", x["id"], x["attributes"].get("identifier"), x["attributes"].get("platform"))
    s, b = call("GET", "/v1/profiles?limit=200&include=bundleId")
    for x in b.get("data", []):
        a = x["attributes"]
        print("profile", x["id"], a.get("name"), a.get("profileType"), a.get("profileState"), (a.get("expirationDate") or "")[:10])

if mode == "revoke":
    ids = [i.strip() for i in os.environ.get("REVOKE_IDS", "").split(",") if i.strip()]
    by = {c["id"]: c for c in cs}
    for i in ids:
        c = by.get(i)
        if not c:
            print("skip (not found)", i)
            continue
        if c["attributes"].get("certificateType") not in DEV_TYPES:
            print("REFUSE (not a development certificate)", i, c["attributes"].get("certificateType"))
            continue
        s, b = call("DELETE", f"/v1/certificates/{i}")
        print("revoke", i, describe(c)["created"], "->", s, b.get("errors", ""))
    print(f"{len(certs())} certificates after revoke")

if mode == "create":
    outd = os.environ.get("OUT_DIR", "signing-out")
    os.makedirs(outd, exist_ok=True)
    bid = os.environ.get("BUNDLE_ID", "net.nymbus.trillium")
    made = {}
    for ctype, envn in (("DISTRIBUTION", "CSR_DIST"), ("MAC_INSTALLER_DISTRIBUTION", "CSR_INST")):
        csr = os.environ.get(envn, "").strip()
        if not csr:
            print("missing", envn)
            sys.exit(1)
        csr = re.sub(r"-----[^-]+-----|\s", "", csr)
        s, b = call("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {
            "certificateType": ctype, "csrContent": csr}}})
        if s != 201:
            print("create", ctype, "failed", s, b.get("errors"))
            sys.exit(1)
        d = b["data"]
        made[ctype] = d["id"]
        print("created", json.dumps(describe(d)))
        with open(os.path.join(outd, ctype + ".cer"), "wb") as f:
            f.write(base64.b64decode(d["attributes"]["certificateContent"]))
    s, b = call("GET", f"/v1/bundleIds?filter[identifier]={bid}&limit=50")
    bids = [x for x in b.get("data", []) if x["attributes"].get("identifier") == bid]
    if not bids:
        print("bundle id not found", bid)
        sys.exit(1)
    bundle = bids[0]["id"]
    s, b = call("GET", "/v1/profiles?limit=200")
    for ptype, pname in (("IOS_APP_STORE", "Trillium CI iOS App Store"), ("MAC_APP_STORE", "Trillium CI Mac App Store")):
        for x in b.get("data", []):
            if x["attributes"].get("name") == pname:
                print("delete old profile", pname, call("DELETE", f"/v1/profiles/{x['id']}")[0])
        s2, p = call("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {
            "name": pname, "profileType": ptype},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle}},
                              "certificates": {"data": [{"type": "certificates", "id": made["DISTRIBUTION"]}]}}}})
        if s2 != 201:
            print("profile", ptype, "failed", s2, p.get("errors"))
            sys.exit(1)
        a = p["data"]["attributes"]
        print("profile", ptype, a.get("name"), a.get("uuid"), a.get("profileState"), (a.get("expirationDate") or "")[:10])
        ext = ".mobileprovision" if ptype.startswith("IOS") else ".provisionprofile"
        with open(os.path.join(outd, ptype + ext), "wb") as f:
            f.write(base64.b64decode(a["profileContent"]))

if "builds" in modes and os.environ.get("ALL_BUILDS") == "1":
    s, b = call("GET", "/v1/builds?filter[app]=" + os.environ.get("ASC_APP_ID", "6836153137") + "&sort=-uploadedDate&limit=12&include=preReleaseVersion")
    inc1 = {(q["type"], q["id"]): q for q in b.get("included", [])}
    for q in b.get("data", []):
        pvv = inc1.get(("preReleaseVersions", (q["relationships"]["preReleaseVersion"]["data"] or {}).get("id")), {})
        print("recent", q["attributes"].get("version"), pvv.get("attributes", {}).get("platform"), pvv.get("attributes", {}).get("version"),
              q["attributes"].get("processingState"), (q["attributes"].get("uploadedDate") or "")[:19])

if "builds" in modes:
    target = os.environ.get("BUILD", "")
    app = os.environ.get("ASC_APP_ID", "6836153137")
    s, b = call("GET", f"/v1/builds?filter[app]={app}&filter[version]={target}&include=preReleaseVersion,betaGroups,buildBetaDetail&limit=10")
    inc = {(x["type"], x["id"]): x for x in b.get("included", [])}
    for x in b.get("data", []):
        pv = inc.get(("preReleaseVersions", (x["relationships"]["preReleaseVersion"]["data"] or {}).get("id")), {})
        a = x["attributes"]
        print("build", target, pv.get("attributes", {}).get("platform"), pv.get("attributes", {}).get("version"),
              a.get("processingState"), "expired" if a.get("expired") else "", (a.get("uploadedDate") or "")[:19],
              "minOs", a.get("minOsVersion"), "issues:", a.get("buildAudienceType"))
        sv, tv = call("GET", f"/v1/buildBundles?filter[build]={x['id']}&limit=5")
        for bb in (tv.get("data", []) if sv == 200 else []):
            ba = bb["attributes"]
            print("  bundle", ba.get("bundleType"), "sdk", ba.get("sdkBuild"), "platformBuild", ba.get("platformBuild"))
        sv, tv = call("GET", f"/v1/buildBundles?filter[build]={x['id']}&include=buildBundleFileSizes&limit=5")
        ids = [bb["id"] for bb in (tv.get("data", []) if sv == 200 else [])] or [x["id"]]
        for bid_ in ids:
            bw, w = call("GET", f"/v1/buildBundles/{bid_}/betaAppReviewSubmission")
            bw2, w2 = call("GET", f"/v1/buildBundles/{bid_}/buildDeliveryFiles?limit=20")
            if bw2 == 200:
                for f_ in w2.get("data", []):
                    print("  delivery", f_["attributes"].get("assetType"), f_["attributes"].get("assetState"))
        s4, bl = call("GET", f"/v1/buildUploads?filter[build]={x['id']}&limit=5")
        if s4 == 200:
            for u in bl.get("data", []):
                ua = u["attributes"]
                print("  upload state", (ua.get("state") or {}).get("state"), "errors", [e.get("code") or e.get("description") for e in (ua.get("state") or {}).get("errors") or []],
                      "warnings", [e.get("code") or e.get("description") for e in (ua.get("state") or {}).get("warnings") or []])
        else:
            print("  buildUpload lookup", s4)
        groups = [inc.get(("betaGroups", g["id"]), {}).get("attributes", {}).get("name")
                  for g in (x["relationships"].get("betaGroups", {}).get("data") or [])]
        bd = inc.get(("buildBetaDetails", (x["relationships"].get("buildBetaDetail", {}).get("data") or {}).get("id")), {})
        print("  groups", groups, "internal", bd.get("attributes", {}).get("internalBuildState"),
              "external", bd.get("attributes", {}).get("externalBuildState"))
