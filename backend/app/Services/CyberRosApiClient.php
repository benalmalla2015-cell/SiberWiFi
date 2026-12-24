<?php

namespace App\Services;

use RuntimeException;

/*
|--------------------------------------------------------------------------
| Minimal RouterOS API client (binary word protocol, ROS 6.x)
|--------------------------------------------------------------------------
| Enough surface for the CyberNet roam gate: login, /ip/firewall/
| address-list add|set|remove|print. Words are length-prefixed;
| sentences end with an empty word. No external dependency.
*/
class CyberRosApiClient
{
    /** @var resource */
    private $sock;

    private function __construct($sock)
    {
        $this->sock = $sock;
    }

    public static function connect(string $host, int $port, string $user, string $pass, float $timeout = 6.0): self
    {
        $errno = 0; $errstr = '';
        $sock = @fsockopen($host, $port, $errno, $errstr, $timeout);
        if (!$sock) {
            throw new RuntimeException("ROS connect failed: {$errstr} ({$errno})");
        }
        stream_set_timeout($sock, (int) $timeout, (int) (($timeout - (int) $timeout) * 1e6));
        $c = new self($sock);
        $reply = $c->run('/login', ['name' => $user, 'password' => $pass]);
        if (isset($reply['trap'])) {
            $c->close();
            throw new RuntimeException('ROS login failed: '.($reply['trap'][0]['message'] ?? 'auth'));
        }
        return $c;
    }

    /** Run one API sentence; returns ['re'=>[attrs...], 'done'=>bool, 'trap'=>[...]] */
    public function run(string $path, array $params = [], array $query = []): array
    {
        $words = [$path];
        foreach ($params as $k => $v) {
            $words[] = "={$k}={$v}";
        }
        foreach ($query as $k => $v) {
            $words[] = "?{$k}={$v}";
        }
        $this->writeSentence($words);

        $out = ['re' => [], 'trap' => [], 'done' => false];
        while (true) {
            $s = $this->readSentence();
            if ($s === null) {
                throw new RuntimeException('ROS connection closed mid-reply');
            }
            $type = array_shift($s);
            $attrs = [];
            foreach ($s as $w) {
                if (str_starts_with($w, '=')) {
                    $parts = explode('=', substr($w, 1), 2);
                    $attrs[$parts[0]] = $parts[1] ?? '';
                }
            }
            if ($type === '!done') { $out['done'] = true; break; }
            if ($type === '!re')   { $out['re'][] = $attrs; }
            if ($type === '!trap') { $out['trap'][] = $attrs; }
            if ($type === '!fatal'){ $out['trap'][] = $attrs; break; }
        }
        return $out;
    }

    /** Add a client IP to a firewall address-list (or refresh its timeout). */
    public function grantAddress(string $list, string $ip, int $timeoutSec, string $comment = 'cyber'): void
    {
        $found = $this->run('/ip/firewall/address-list/print', [], ['list' => $list, 'address' => $ip]);
        if (!empty($found['re'])) {
            $id = $found['re'][0]['.id'] ?? null;
            if ($id !== null) {
                $this->run('/ip/firewall/address-list/set', ['numbers' => $id, 'timeout' => $timeoutSec]);
                return;
            }
        }
        $r = $this->run('/ip/firewall/address-list/add', [
            'list' => $list, 'address' => $ip, 'timeout' => $timeoutSec, 'comment' => $comment,
        ]);
        if (!empty($r['trap'])) {
            throw new RuntimeException('ROS grant failed: '.($r['trap'][0]['message'] ?? 'trap'));
        }
    }

    public function revokeAddress(string $list, string $ip): void
    {
        $found = $this->run('/ip/firewall/address-list/print', [], ['list' => $list, 'address' => $ip]);
        foreach ($found['re'] as $row) {
            if (isset($row['.id'])) {
                $this->run('/ip/firewall/address-list/remove', ['numbers' => $row['.id']]);
            }
        }
    }

    public function close(): void
    {
        if ($this->sock) { fclose($this->sock); $this->sock = null; }
    }

    public function __destruct() { $this->close(); }

    /* ---- wire protocol ---- */

    private function writeSentence(array $words): void
    {
        $buf = '';
        foreach ($words as $w) {
            $buf .= self::encLen(strlen($w)).$w;
        }
        $buf .= "\x00";
        if (fwrite($this->sock, $buf) === false) {
            throw new RuntimeException('ROS write failed');
        }
    }

    private function readSentence(): ?array
    {
        $words = [];
        while (true) {
            $len = $this->readLen();
            if ($len === null) return null;
            if ($len === 0) return $words;
            $w = '';
            while (strlen($w) < $len) {
                $chunk = fread($this->sock, $len - strlen($w));
                if ($chunk === false || $chunk === '') return null;
                $w .= $chunk;
            }
            $words[] = $w;
        }
    }

    private function readLen(): ?int
    {
        $b = fread($this->sock, 1);
        if ($b === false || $b === '') return null;
        $c = ord($b);
        if (($c & 0x80) === 0) return $c;
        if (($c & 0xC0) === 0x80) return (($c & ~0x80) << 8) | ord(fread($this->sock, 1));
        if (($c & 0xE0) === 0xC0) {
            $r = fread($this->sock, 2);
            return (($c & ~0xC0) << 16) | (ord($r[0]) << 8) | ord($r[1]);
        }
        if (($c & 0xF0) === 0xE0) {
            $r = fread($this->sock, 3);
            return (($c & ~0xE0) << 24) | (ord($r[0]) << 16) | (ord($r[1]) << 8) | ord($r[2]);
        }
        $r = fread($this->sock, 4);
        return (ord($r[0]) << 24) | (ord($r[1]) << 16) | (ord($r[2]) << 8) | ord($r[3]);
    }

    private static function encLen(int $l): string
    {
        if ($l < 0x80)      return chr($l);
        if ($l < 0x4000)    return chr(0x80 | ($l >> 8)).chr($l);
        if ($l < 0x200000)  return chr(0xC0 | ($l >> 16)).chr($l >> 8).chr($l);
        if ($l < 0x10000000) return chr(0xE0 | ($l >> 24)).chr($l >> 16).chr($l >> 8).chr($l);
        return "\xF0".chr($l >> 24).chr($l >> 16).chr($l >> 8).chr($l);
    }
}
