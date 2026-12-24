#!/usr/bin/env python3
"""
push-template.py - Push the CyberNet walled-garden template to a MikroTik
router WITHOUT touching any existing configuration.

Primary transport: RouterOS API over a raw socket - zero third-party
dependencies (no librouteros/paramiko required).
Lab target: hEX / RouterOS 6.49.23, api service on port 8729.

  join (default):
    python push-template.py --host 192.168.137.250 --port 8729 \
        --user admin --pass secret --lan bridge-lab

  --lan list:NAME    use in-interface-list=NAME instead of in-interface=
  --api-host2 H2     backup garden hostname (line is dropped if empty)
  --no-guard         skip the cyber-guard watchdog scheduler
  --ensure-dns       also set /ip dns allow-remote-requests=yes
                     (global change - needed only if clients resolve via
                     the router and it is currently disabled)
  --ssl              wrap socket for the api-ssl service
  --via ssh          fallback transport through paramiko (if installed)

  --check            report current cyber-* element counts, change nothing
  --unjoin           remove every cyber-* element (same as unjoin.rsc)
  --dry-run          render the template locally and print it - no connect

Verification after a successful join:
  /ip firewall filter print count-only where comment~"cyber"     -> 6
  /ip firewall address-list print where list="cyber-garden"      -> >=1
"""

import argparse
import getpass
import hashlib
import os
import re
import shlex
import socket
import ssl as sslmod
import sys
import time
from pathlib import Path

DEFAULT_TEMPLATE = Path(__file__).with_name("walled-garden.tmpl.rsc")
CYBER = "cyber"


# ---------------------------------------------------------------------------
# RouterOS API over a raw socket (protocol: length-prefixed word sentences)
# ---------------------------------------------------------------------------

def _enc_len(n):
    """RouterOS API word-length encoding."""
    if n < 0x80:
        return bytes([n])
    if n < 0x4000:
        return bytes([0x80 | (n >> 8), n & 0xFF])
    if n < 0x200000:
        return bytes([0xC0 | (n >> 16), (n >> 8) & 0xFF, n & 0xFF])
    if n < 0x10000000:
        return bytes([0xE0 | (n >> 24), (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF])
    return bytes([0xF0, (n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF])


def _recv_exact(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("router closed the connection")
        buf += chunk
    return buf


def _read_len(sock):
    first = _recv_exact(sock, 1)[0]
    if first & 0x80 == 0:
        return first
    if first & 0xC0 == 0x80:
        return ((first & 0x3F) << 8) | _recv_exact(sock, 1)[0]
    if first & 0xE0 == 0xC0:
        return ((first & 0x1F) << 16) | int.from_bytes(_recv_exact(sock, 2), "big")
    if first & 0xF0 == 0xE0:
        return ((first & 0x0F) << 24) | int.from_bytes(_recv_exact(sock, 3), "big")
    return int.from_bytes(_recv_exact(sock, 4), "big")


class ApiError(Exception):
    def __init__(self, message):
        super().__init__(message)
        self.message = message


class RosApi:
    def __init__(self, host, port, username, password, use_ssl=False, timeout=10.0):
        sock = socket.create_connection((host, port), timeout=timeout)
        if use_ssl:
            ctx = sslmod.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = sslmod.CERT_NONE
            sock = ctx.wrap_socket(sock, server_hostname=host)
        self.sock = sock
        self._last_done = {}
        self._login(username, password)

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass

    def _send_sentence(self, words):
        for w in words:
            data = w.encode("utf-8")
            self.sock.sendall(_enc_len(len(data)) + data)
        self.sock.sendall(b"\x00")          # sentence terminator

    def _recv_sentence(self):
        words = []
        while True:
            n = _read_len(self.sock)
            if n == 0:
                return words
            words.append(_recv_exact(self.sock, n).decode("utf-8", "replace"))

    def talk(self, words):
        """Send one sentence, return list of !re attribute dicts."""
        self._send_sentence(words)
        reply = []
        while True:
            s = self._recv_sentence()
            if not s:
                continue
            attrs = {}
            for w in s[1:]:
                if w.startswith("="):
                    k, _, v = w[1:].partition("=")
                    attrs[k] = v
            if s[0] == "!re":
                reply.append(attrs)
            elif s[0] == "!trap":
                raise ApiError(attrs.get("message", "API !trap"))
            elif s[0] == "!fatal":
                raise ApiError(attrs.get("message", "API !fatal"))
            elif s[0] == "!done":
                self._last_done = attrs
                return reply

    def _login(self, user, password):
        # ROS >= 6.43: credentials in the first /login sentence.
        try:
            self.talk(["/login", "=name=" + user, "=password=" + password])
            return
        except ApiError:
            pass
        # Legacy challenge flow (pre-6.43).
        self.talk(["/login"])
        challenge = bytes.fromhex(self._last_done.get("ret", ""))
        digest = hashlib.md5(b"\x00" + password.encode() + challenge).hexdigest()
        self.talk(["/login", "=name=" + user, "=password=00" + digest])

    # -- helpers -------------------------------------------------------------
    def get(self, menu):
        return self.talk([menu + "/print"])

    def call(self, menu, cmd, **args):
        words = [menu + "/" + cmd] + ["=" + k + "=" + str(v) for k, v in args.items()]
        return self.talk(words)

    def remove_ids(self, menu, ids):
        for i in ids:
            self.call(menu, "remove", numbers=i)

    def run_script(self, name, source):
        """Run a RouterOS script body via /system script (supports terminal
        syntax such as [find ...] which plain API words cannot express)."""
        self.call("/system/script", "add", name=name, source=source)
        sid = self._last_done.get("ret", name)   # v6 returns =ret=*N on add
        try:
            self.talk(["/system/script/run", "=number=" + sid])
        finally:
            for row in self.get("/system/script"):
                if row.get("name") == name:
                    self.call("/system/script", "remove", numbers=row[".id"])


# ---------------------------------------------------------------------------
# Template rendering
# ---------------------------------------------------------------------------

def render_template(text, lan, api_host, api_host2, no_guard=False, extra=None):
    """Return executable template lines with {{PARAMS}} substituted.
    Lines whose placeholders resolve to empty are dropped (e.g. {{API_HOST2}}).
    Comment/blank lines are skipped."""
    params = {"LAN_IFACE": lan, "API_HOST": api_host, "API_HOST2": api_host2}
    params.update(extra or {})
    lan_is_list = lan.startswith("list:")
    if lan_is_list:
        params["LAN_IFACE"] = lan[5:]
    lines = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if no_guard and "cyber:guard" in line:
            continue
        drop = False
        for key in re.findall(r"\{\{(\w+)\}\}", line):
            val = params.get(key, "")
            if val == "":
                drop = True
            line = line.replace("{{%s}}" % key, val)
        if drop:
            continue
        if "{{" in line:
            raise SystemExit("unresolved placeholder: " + line)
        if lan_is_list:
            line = line.replace("in-interface=", "in-interface-list=")
        lines.append(line)
    return lines


def line_to_words(line):
    """'/ip firewall filter add chain=forward k="v"' -> (menu, cmd, args)."""
    toks = shlex.split(line, posix=True)
    i = 0
    while i < len(toks) and "=" not in toks[i]:
        i += 1
    path = "/" + "/".join(t.strip("/") for t in toks[:i])
    menu, cmd = path.rsplit("/", 1)
    args = {}
    for t in toks[i:]:
        k, _, v = t.partition("=")
        # '\$' in the template escapes $ for the terminal-paste path; the API
        # stores values verbatim so the escape must be removed again.
        args[k] = v.replace("\\$", "$")
    return menu, cmd, args


# ---------------------------------------------------------------------------
# Cyber element sweeps (join keeps runtime grants; unjoin removes everything)
# ---------------------------------------------------------------------------

def _has(key, needle):
    return lambda r: needle in r.get(key, "")


JOIN_SWEEP = [
    ("/system/scheduler",           lambda r: r.get("name", "").startswith("cyber-")),
    ("/system/script",              lambda r: r.get("name", "").startswith("cyber-")),
    ("/ip/firewall/filter",         _has("comment", "cyber")),
    ("/ip/firewall/address-list",   lambda r: r.get("list") == "cyber-garden"),
]

UNJOIN_SWEEP = [
    ("/system/scheduler",           lambda r: r.get("name", "").startswith("cyber-")),
    ("/system/script",              lambda r: r.get("name", "").startswith("cyber-")),
    ("/ip/firewall/filter",         _has("comment", "cyber")),
    ("/ip/firewall/nat",            _has("comment", "cyber")),
    ("/ip/firewall/mangle",         _has("comment", "cyber")),
    ("/ip/firewall/raw",            _has("comment", "cyber")),
    ("/ip/firewall/layer7-protocol", _has("name", "cyber")),
    ("/ip/firewall/address-list",
     lambda r: "cyber" in r.get("comment", "") or r.get("list", "").startswith("cyber")),
]


def sweep(api, spec):
    total = 0
    for menu, match in spec:
        try:
            rows = api.get(menu)
        except ApiError as e:
            print("  ! {}: print failed ({})".format(menu, e.message))
            continue
        ids = [r[".id"] for r in rows if match(r)]
        if ids:
            api.remove_ids(menu, ids)
        total += len(ids)
        print("  {:<32} removed {}".format(menu, len(ids)))
    return total


def report(api):
    rules = [r.get("comment", "") for r in api.get("/ip/firewall/filter")
             if "cyber" in r.get("comment", "")]
    garden = [r for r in api.get("/ip/firewall/address-list") if r.get("list") == "cyber-garden"]
    auth = [r for r in api.get("/ip/firewall/address-list") if r.get("list") == "cyber-auth"]
    sched = [r for r in api.get("/system/scheduler") if r.get("name", "").startswith("cyber")]
    print("\n--- verification -----------------------------------------")
    print("filter rules  comment~\"cyber\" : {}".format(len(rules)))
    for c in sorted(rules):
        print("    - " + c)
    print("address-list  cyber-garden    : {}".format(len(garden)))
    for r in garden:
        print("    - {} ({})".format(r.get("address"), r.get("comment", "")))
    print("address-list  cyber-auth      : {} (runtime grants)".format(len(auth)))
    print("scheduler     cyber-*         : {}".format(len(sched)))
    print('CLI check: /ip firewall filter print count-only where comment~"cyber"')
    return len(rules)


# ---------------------------------------------------------------------------
# SSH fallback transport (optional - requires paramiko)
# ---------------------------------------------------------------------------

def ssh_push(a, lines):
    try:
        import paramiko
    except ImportError:
        sys.exit("paramiko not installed - use the default --via api transport")
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(a.host, port=a.ssh_port, username=a.user, password=a.password,
              timeout=a.timeout, look_for_keys=False, allow_agent=False)
    chan = c.invoke_shell(width=240)
    chan.settimeout(2.0)

    def drain(t):
        end = time.time() + t
        buf = b""
        while time.time() < end:
            if chan.recv_ready():
                buf += chan.recv(65535)
            else:
                time.sleep(0.05)
        return buf.decode("utf-8", "replace")

    drain(1.0)
    output = []
    for line in lines:
        chan.send(line + "\n")
        output.append(drain(0.15))
    chan.send('/ip firewall filter print count-only where comment~"cyber"\n')
    output.append(drain(1.5))
    c.close()
    text = "".join(output)
    m = re.search(r"comment~\"cyber\"\s*(\d+)", text)
    errors = re.findall(
        r"(?:failure|bad command|input does not match|expected end of command"
        r"|syntax error|no such item)[^\r\n]*", text, re.I)
    print("--- ssh output tail --------------------------------------")
    print(text[-1500:])
    if m:
        print("filter rules comment~\"cyber\": " + m.group(1))
    if errors:
        print("possible errors detected:")
        for e in errors[:10]:
            print("  " + e)
        return 1
    return 0


# ---------------------------------------------------------------------------

def main(argv=None):
    p = argparse.ArgumentParser(
        description="Push the CyberNet walled-garden template to MikroTik "
                    "(RouterOS API, zero-dependency raw socket).")
    p.add_argument("--host", help="router IP/DNS name")
    p.add_argument("--port", type=int, default=8729, help="api port (lab: 8729)")
    p.add_argument("--user", default="admin")
    p.add_argument("--pass", dest="password",
                   help="or set env MT_PASSWORD / get prompted")
    p.add_argument("--lan", default="bridge-lab",
                   help="client LAN interface, or list:NAME for interface list")
    p.add_argument("--api-host", default="staging.saiberwifi.net")
    p.add_argument("--api-host2", default="")
    p.add_argument("--template", type=Path, default=DEFAULT_TEMPLATE)
    p.add_argument("--via", choices=["api", "ssh"], default="api")
    p.add_argument("--ssh-port", type=int, default=22)
    p.add_argument("--ssl", action="store_true", help="api-ssl service")
    p.add_argument("--no-guard", action="store_true",
                   help="skip the cyber-guard watchdog scheduler")
    p.add_argument("--ensure-dns", action="store_true",
                   help="set /ip dns allow-remote-requests=yes (global change)")
    p.add_argument("--unjoin", action="store_true",
                   help="remove every cyber-* element (same as unjoin.rsc)")
    p.add_argument("--check", action="store_true",
                   help="report cyber-* counts, change nothing")
    p.add_argument("--dry-run", action="store_true",
                   help="render template locally, no connection")
    p.add_argument("--timeout", type=float, default=10.0)
    p.add_argument("--param", action="append", default=[], metavar="K=V",
                   help="extra template parameter, repeatable")
    a = p.parse_args(argv)

    extra = dict(kv.split("=", 1) for kv in a.param)
    lines = render_template(a.template.read_text(encoding="utf-8"),
                            a.lan, a.api_host, a.api_host2,
                            no_guard=a.no_guard, extra=extra)

    if a.dry_run:
        print("--- rendered template ({}) --------------------------".format(
            a.template.name))
        for l in lines:
            print(l)
        return 0

    if not a.host:
        p.error("--host is required (unless --dry-run)")

    password = a.password or os.environ.get("MT_PASSWORD") \
        or getpass.getpass("RouterOS password: ")

    if a.via == "ssh":
        return ssh_push(a, lines)

    api = RosApi(a.host, a.port, a.user, password, use_ssl=a.ssl,
                 timeout=a.timeout)
    try:
        if a.unjoin:
            print("removing all cyber-* elements:")
            n = sweep(api, UNJOIN_SWEEP)
            # drop watchdog state variables (script runs terminal syntax)
            api.run_script("cyber-unjoin",
                           ':global cyberU;:global cyberF;'
                           ':unset cyberU;:unset cyberF')
            print("done - {} elements removed".format(n))
            return 0

        if a.check:
            report(api)
            return 0

        print("cleanup of previous join (cyber-auth grants preserved):")
        sweep(api, JOIN_SWEEP)

        applied, skipped, errors = 0, 0, []
        for line in lines:
            # terminal-only constructs are handled by the native sweep above
            if "[find" in line or line.startswith(":"):
                skipped += 1
                continue
            menu, cmd, args = line_to_words(line)
            try:
                api.call(menu, cmd, **args)
                applied += 1
            except ApiError as e:
                errors.append((line, e.message))
                print("  ! {} -> {}".format(line, e.message))

        if a.ensure_dns:
            api.call("/ip/dns", "set", **{"allow-remote-requests": "yes"})
            print("set /ip dns allow-remote-requests=yes")

        print("\napplied {} lines ({} cleanup lines handled natively)".format(
            applied, skipped))
        n_rules = report(api)
        if errors or n_rules < 4:
            print("\nJOIN FAILED - see errors above")
            return 1
        print("\nJOIN OK")
        return 0
    finally:
        api.close()


if __name__ == "__main__":
    sys.exit(main())
