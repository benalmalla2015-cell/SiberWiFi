#!/usr/bin/env python3
"""
CyberNet Roam edge agent — polls the backend for pending grants and
applies them to the MikroTik `cyber-auth` address-list via RouterOS API.
Runs on the owner LAN (lab: the laptop at 137.x). Pull-only = NAT safe.

Usage:
  py roam_agent.py --host 192.168.137.250 --port 8729 --user admin --pass PW \
      --api https://staging.saiberwifi.net/api --token TOKEN --nas lab
"""
import argparse, json, socket, struct, sys, time, urllib.request

# ---------- minimal RouterOS API client (word protocol) ----------
def enc_len(l):
    if l < 0x80: return bytes([l])
    if l < 0x4000: return bytes([0x80 | (l >> 8), l & 0xff])
    if l < 0x200000: return bytes([0xC0 | (l >> 16), (l >> 8) & 0xff, l & 0xff])
    if l < 0x10000000: return bytes([0xE0 | (l >> 24), (l >> 16) & 0xff, (l >> 8) & 0xff, l & 0xff])
    return bytes([0xF0, (l >> 24) & 0xff, (l >> 16) & 0xff, (l >> 8) & 0xff, l & 0xff])

class Ros:
    def __init__(self, host, port, user, pw, timeout=6):
        self.s = socket.create_connection((host, port), timeout)
        self.s.settimeout(timeout)
        r = self.run('/login', {'name': user, 'password': pw})
        if r['trap']:
            raise RuntimeError('login failed: %s' % r['trap'])

    def run(self, path, params=None, query=None):
        words = [path]
        for k, v in (params or {}).items(): words.append('=%s=%s' % (k, v))
        for k, v in (query or {}).items(): words.append('?%s=%s' % (k, v))
        buf = b''.join(enc_len(len(w.encode())) + w.encode() for w in words) + b'\x00'
        self.s.sendall(buf)
        out = {'re': [], 'trap': []}
        while True:
            s = self._sentence()
            if s is None: raise RuntimeError('closed')
            t = s[0]
            attrs = {}
            for w in s[1:]:
                if w.startswith('='):
                    kv = w[1:].split('=', 1)
                    attrs[kv[0]] = kv[1] if len(kv) > 1 else ''
            if t == '!done': return out
            if t == '!re': out['re'].append(attrs)
            if t in ('!trap', '!fatal'): out['trap'].append(attrs)
                # keep reading till done
            if t == '!fatal': return out

    def _word(self):
        b = self.s.recv(1)
        if not b: return None
        c = b[0]
        if c & 0x80 == 0: n = c
        elif c & 0xC0 == 0x80: n = ((c & ~0x80) << 8) | self.s.recv(1)[0]
        elif c & 0xE0 == 0xC0:
            r = self.s.recv(2); n = ((c & ~0xC0) << 16) | (r[0] << 8) | r[1]
        elif c & 0xF0 == 0xE0:
            r = self.s.recv(3); n = ((c & ~0xE0) << 24) | (r[0] << 16) | (r[1] << 8) | r[2]
        else:
            r = self.s.recv(4); n = (r[0] << 24) | (r[1] << 16) | (r[2] << 8) | r[3]
        if n == 0: return ''
        w = b''
        while len(w) < n:
            w += self.s.recv(n - len(w))
        return w.decode('utf-8', 'replace')

    def _sentence(self):
        ws = []
        while True:
            w = self._word()
            if w is None: return None
            if w == '': return ws
            ws.append(w)

    # ---- address-list ops ----
    def auth_list_ids(self, lst):
        return self.run('/ip/firewall/address-list/print', query={'list': lst})['re']

    def grant(self, lst, ip, ttl, comment='cyber'):
        found = self.run('/ip/firewall/address-list/print', query={'list': lst, 'address': ip})['re']
        if found and '.id' in found[0]:
            self.run('/ip/firewall/address-list/set', {'numbers': found[0]['.id'], 'timeout': ttl, 'comment': comment})
        else:
            self.run('/ip/firewall/address-list/add', {'list': lst, 'address': ip, 'timeout': ttl, 'comment': comment})

    def revoke(self, lst, ip):
        for row in self.run('/ip/firewall/address-list/print', query={'list': lst, 'address': ip})['re']:
            if '.id' in row:
                self.run('/ip/firewall/address-list/remove', {'numbers': row['.id']})

# ---------- agent loop ----------
def get_pending(api, token, nas):
    req = urllib.request.Request(
        '%s/cyber/roam/pending?nas=%s' % (api, nas),
        headers={'X-Roam-Token': token, 'Accept': 'application/json'})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.loads(r.read().decode())

def main():
    p = argparse.ArgumentParser()
    p.add_argument('--host', default='192.168.137.250')
    p.add_argument('--port', type=int, default=8729)
    p.add_argument('--user', default='admin')
    p.add_argument('--passwd', required=True)
    p.add_argument('--api', default='https://staging.saiberwifi.net/api')
    p.add_argument('--token', required=True)
    p.add_argument('--nas', default='lab')
    p.add_argument('--list', default='cyber-auth')
    p.add_argument('--interval', type=int, default=8)
    a = p.parse_args()

    print('[roam-agent] router %s:%s  api %s  nas %s' % (a.host, a.port, a.api, a.nas))
    ros = Ros(a.host, a.port, a.user, a.passwd)
    print('[roam-agent] router login ok')
    applied = set()
    while True:
        try:
            resp = get_pending(a.api, a.token, a.nas)
            ttl = int(resp.get('ttl_sec', 180))
            want = {g['client_ip'] for g in resp.get('grants', [])}
            for ip in want:
                ros.grant(a.list, ip, ttl, 'cyber roam')
                if ip not in applied:
                    print('[roam-agent] GRANT %s (ttl %ss)' % (ip, ttl))
            for ip in applied - want:
                ros.revoke(a.list, ip)
                print('[roam-agent] REVOKE %s' % ip)
            applied = want
        except Exception as e:
            print('[roam-agent] err: %s' % e)
            try:
                ros = Ros(a.host, a.port, a.user, a.passwd)
            except Exception as e2:
                print('[roam-agent] ros reconnect failed: %s' % e2)
        time.sleep(a.interval)

if __name__ == '__main__':
    main()
