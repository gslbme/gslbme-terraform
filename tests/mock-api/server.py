#!/usr/bin/env python3
"""Minimal in-memory mock of the GSLB.me REST API v3.0 (zones, geohosts, targets, commit).

Built from https://docs.gslb.me/ and the API 3.0 source so the Terraform wiring (ids, paths,
payloads, ordering, update/destroy flow) can be exercised end to end without a
GSLB.me account. It is NOT the real service: it cannot tell you whether the real
API accepts your values. Every request is appended to --log as one JSON line.

    python3 tests/mock-api/server.py --port 8443 --cert cert.pem --key key.pem --log requests.log
"""
import argparse
import base64
import json
import re
import ssl
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

USER, PASSWORD = "tester@example.com", "not-a-real-password"
LOCK = threading.Lock()
STATE = {"zones": {}, "geohosts": {}, "targets": {}, "commits": []}
LOG_PATH = None


def ok(msg="Done"):
    return 200, {"message": msg, "returncode": "0"}


def err(code, rc, msg):
    return code, {"message": msg, "returncode": str(rc)}


# Fields the real API insists on (learned from live runs; see CHANGELOG). A create that
# omits one fails with HTTP 400 / returncode 3 and "'<field>' not found".
GEOHOST_FIELDS = ["active", "alerts", "howmanyreplies", "lbalgorithm", "ttl",
                  "cdn_cname", "cdn_minimumtargets", "cdn_offload", "cdn_offloadpercentage"]
TARGET_FIELDS = ["active", "alias", "priority", "weight", "schedule", "requiredchecks", "checks"]


def missing(body, fields):
    for f in fields:
        if f not in body:
            return err(400, 3, f"'{f}' not found")
    return None


def bad_cdn_cname(body):
    if not str(body.get("cdn_cname", "")).strip():
        return err(400, 3, "Invalid CDN CNAME")
    return None


def out_of_range(body, limits):
    for field, (low, high) in limits.items():
        try:
            if not low <= int(body[field]) <= high:
                return err(400, 3, f"Invalid {field}, must be between {low} and {high}")
        except (ValueError, TypeError):
            return err(400, 3, "Invalid parameters")
    return None


# Same ranges as the API source.
GEOHOST_LIMITS = {"ttl": (15, 86400), "howmanyreplies": (1, 16), "cdn_offloadpercentage": (1, 100)}
TARGET_LIMITS = {"priority": (1, 9999), "weight": (1, 99), "schedule": (5, 86400), "requiredchecks": (1, 9999)}


def bad_name(value, what):
    """The API's check on target addresses and aliases (note: it rejects IPv6 addresses)."""
    s = str(value)[2:] if str(value).startswith("*.") else str(value)
    if len(s) > 128 or not re.fullmatch(r"[0-9a-zA-Z._-]+", s) or re.search(r"\.\.|--|^[.-]|[.-]$", s):
        return err(400, 3, f"Invalid target {what}")
    return None


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):  # silence default stderr logging
        pass

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n) if n else b""
        return json.loads(raw) if raw else {}

    def _auth_ok(self):
        h = self.headers.get("Authorization", "")
        if not h.startswith("Basic "):
            return False
        return base64.b64decode(h[6:]).decode() == f"{USER}:{PASSWORD}"

    def _handle(self):
        body = self._body()
        with LOCK:
            if LOG_PATH:
                with open(LOG_PATH, "a") as f:
                    f.write(json.dumps({"method": self.command, "path": self.path, "body": body}) + "\n")
            if not self._auth_ok():
                code, out = 401, None
            else:
                code, out = self.route(self.command, self.path, body)
        # The API answers 401 with this plain text, not with JSON.
        data = b"badauth\n" if out is None else json.dumps(out).encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain" if out is None else "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PUT = do_DELETE = _handle

    # ------------------------------------------------------------------
    def route(self, method, path, body):
        parts = [p for p in path.split("?")[0].split("/") if p]
        if parts[:1] not in (["2.0"], ["3.0"]) or len(parts) < 2:
            return 404, {"error": "no such API"}
        version, parts = parts[0], parts[1:]
        res, rest = parts[0], parts[1:]
        z, g, t = STATE["zones"], STATE["geohosts"], STATE["targets"]

        if res == "zone":
            if method == "POST" and not rest:
                name = body.get("name")
                if name in z:
                    return err(403, 6, "Zone already exists")
                z[name] = {"name": name, "contactemail": body["contactemail"], "active": body["active"], "ttl": body["ttl"],
                           "vanitydns": body.get("vanitydns", "false")}
                return ok()
            name = rest[0] if rest else None
            if name not in z:
                return err(404, 2, "Zone not found")
            if method == "GET":
                zz = z[name]
                return 200, {"geohosts": None, "rrsets": {"rrset": []}, "urlforwards": None,
                             "zone": {"active": zz["active"], "name": name, "postmaster": zz["contactemail"],
                                      "ttl": zz["ttl"], "needscommit": "false",
                                      "vanitydns": zz["vanitydns"]}}
            if method == "PUT":
                if "name" in body:
                    return err(400, 3, "'name' cannot be modified")
                # Like the API: leaving out `vanitydns` switches it off.
                z[name].update({"vanitydns": "false", **body})
                return ok()
            if method == "DELETE":
                # Like the API: the zone's geohosts and targets go with it.
                for k in [k for k in t if k[0].endswith("." + name)]:
                    del t[k]
                for k in [k for k in g if k.endswith("." + name)]:
                    del g[k]
                del z[name]
                return ok()

        if res == "geohost":
            if method == "POST" and len(rest) == 1:
                zone = rest[0]
                if zone not in z:
                    return err(404, 2, "Zone not found")
                if "name" not in body:
                    return err(400, 3, "'name' not found")
                if (e := missing(body, GEOHOST_FIELDS) or bad_cdn_cname(body) or out_of_range(body, GEOHOST_LIMITS)):
                    return e
                fqdn = f"{body['name']}.{zone}"
                if fqdn in g:
                    return err(403, 6, "Geohost already exists")
                g[fqdn] = {k: v for k, v in body.items() if k != "name"}
                return ok()
            fqdn = rest[0] if rest else None
            if fqdn not in g:
                return err(404, 2, "Geohost not found")
            if method == "GET":
                return 200, {"geohost": {"name": fqdn, **g[fqdn]}}
            if method == "PUT":
                if "name" in body:
                    return err(400, 3, "'name' cannot be modified")
                if (e := missing(body, GEOHOST_FIELDS) or bad_cdn_cname(body) or out_of_range(body, GEOHOST_LIMITS)):
                    return e
                g[fqdn].update(body)
                return ok()
            if method == "DELETE":
                for k in [k for k in t if k[0] == fqdn]:
                    del t[k]
                del g[fqdn]
                return ok()

        if res == "target":
            fqdn = rest[0] if rest else None
            if fqdn not in g:
                return err(404, 2, "Geohost not found")
            if method == "POST" and len(rest) == 1:
                if "address" not in body:
                    return err(400, 3, "'address' not found")
                if (e := missing(body, TARGET_FIELDS) or bad_name(body["address"], "name")
                        or (body["alias"] and bad_name(body["alias"], "alias")) or out_of_range(body, TARGET_LIMITS)):
                    return e
                addr = body["address"]
                if (fqdn, addr) in t:
                    return err(403, 6, "Target already exists")
                t[(fqdn, addr)] = dict(body)
                return ok()
            addr = rest[1] if len(rest) > 1 else None
            if (fqdn, addr) not in t:
                return err(404, 2, "Target not found")
            if method == "GET":
                return 200, {"target": t[(fqdn, addr)]}
            if method == "PUT":
                # The real API answers 5xx when `newname` is missing.
                if "newname" not in body:
                    return err(500, 99, "Internal error")
                if (e := missing(body, TARGET_FIELDS) or bad_name(body["newname"], "new name")
                        or (body["alias"] and bad_name(body["alias"], "alias")) or out_of_range(body, TARGET_LIMITS)):
                    return e
                t[(fqdn, addr)].update({k: v for k, v in body.items() if k != "newname"})
                return ok()
            if method == "DELETE":
                del t[(fqdn, addr)]
                return ok()

        if res == "commit" and method == "POST" and len(rest) == 2:
            kind, name = rest
            if (kind == "geohost" and name in g) or (kind == "zone" and name in z):
                STATE["commits"].append(f"{kind}/{name}")
                return ok()
            return err(404, 2, "Not found")

        if res == "statistics" and method == "GET" and version == "3.0":
            zones = {n: {"zoneName": n, "active": True, "records": 2, "totalRequests": 0} for n in z}
            geohosts = {n: {"geohostName": n, "active": True, "totalRequests": 0} for n in g}
            if rest == ["zones"]:
                return 200, {"zones": list(zones.values())}
            if rest == ["geohosts"]:
                return 200, {"geohosts": list(geohosts.values())}
            if len(rest) == 2 and rest[0] in ("zone", "geohost"):
                found = (zones if rest[0] == "zone" else geohosts).get(rest[1])
                return (200, found) if found else err(404, 2, f"{rest[0].capitalize()} not found")

        return 404, {"error": "no such method"}


def main():
    global LOG_PATH
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8443)
    ap.add_argument("--cert", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--log")
    a = ap.parse_args()
    LOG_PATH = a.log
    srv = ThreadingHTTPServer(("127.0.0.1", a.port), Handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(a.cert, a.key)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    print(f"mock GSLB.me API listening on https://localhost:{a.port}/3.0", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
