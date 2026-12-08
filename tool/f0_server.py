#!/usr/bin/env python3
"""F0 spike (docs/DOWNLOADS.md §13.4): a stand-in for the CDN, to see what
background_downloader does with each way the real one behaves or fails.

Two ports, so the redirect crosses origins like cdn.shabakaty.com -> cndwN:
  front (default 8771): every GET or HEAD answers 302 to the node, same path
                        and query. /_meta, /_log and /_reset live here.
  node  (front + 1):    serves one file (random bytes, fixed seed) the way the
                        CDN nodes do (docs/API.md §3): single ranges only, a
                        strong ETag (the MD5), never Accept-Ranges, HEAD 403,
                        If-Match 412 on a mismatch, If-Range ignored, 416 past
                        the end.

Node paths are /<mode>/<anything>; the mode decides how it misbehaves:
  ok          serve normally
  cutalways   send half the asked bytes, then close cleanly (a short body)
  cutonce     the first request of this path is cut, later ones are served
  silent      send 1 MiB, then send nothing and keep the connection open
  changed     the ETag is "v1" on the first request of this path, "v2" after
  fail503     503 from HAProxy, like a broken node

A ?rate=<bytes/s> query overrides --rate for that request. --file serves a
file from disk instead of the random bytes (for big files).

Every request is logged (method, path, Range, If-Match, the header names);
GET /_log on the front returns the log as JSON, /_reset clears it and the
per-path counters. Throttled to --rate bytes per second per connection.

  tool/f0_server.py [--port 8771] [--size-mib 32] [--rate 4000000]
"""
import argparse
import hashlib
import json
import mmap
import random
import re
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ARGS = None
DATA = b''
ETAG = ''
LOG = []
COUNTS = {}
LOCK = threading.Lock()


def log(entry):
    entry['t'] = round(time.time(), 3)
    with LOCK:
        LOG.append(entry)
    print(json.dumps(entry), flush=True)


def count(path):
    with LOCK:
        COUNTS[path] = COUNTS.get(path, 0) + 1
        return COUNTS[path]


class Front(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *a):
        pass

    def _json(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == '/_meta':
            return self._json({'size': len(DATA), 'etag': ETAG,
                               'md5': hashlib.md5(DATA).hexdigest(),
                               'rate': ARGS.rate})
        if self.path == '/_log':
            with LOCK:
                return self._json(list(LOG))
        if self.path == '/_reset':
            with LOCK:
                LOG.clear()
                COUNTS.clear()
            return self._json({'ok': True})
        self._redirect()

    def do_HEAD(self):
        self._redirect()

    def _redirect(self):
        log({'port': 'front', 'method': self.command, 'path': self.path,
             'range': self.headers.get('Range'),
             'ifMatch': self.headers.get('If-Match'),
             'headers': sorted(self.headers.keys())})
        host = self.headers.get('Host', '127.0.0.1').rsplit(':', 1)[0]
        self.send_response(302)
        self.send_header('Location',
                         f'http://{host}:{ARGS.port + 1}{self.path}')
        self.send_header('Cache-Control', 'no-cache')
        self.send_header('Content-Length', '0')
        self.end_headers()


class Node(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *a):
        pass

    def _empty(self, code, extra=()):
        self.send_response(code)
        for k, v in extra:
            self.send_header(k, v)
        self.send_header('Content-Length', '0')
        self.end_headers()

    def do_HEAD(self):
        log({'port': 'node', 'method': 'HEAD', 'path': self.path})
        self._empty(403)  # signed for GET only, like the CDN

    def do_GET(self):
        mode = self.path.split('/')[1] if self.path.count('/') >= 2 else 'ok'
        n = count(self.path.split('?')[0])
        rng = self.headers.get('Range')
        if_match = self.headers.get('If-Match')
        etag = '"v2"' if mode == 'changed' and n > 1 else (
            '"v1"' if mode == 'changed' else ETAG)
        entry = {'port': 'node', 'method': 'GET', 'path': self.path,
                 'n': n, 'range': rng, 'ifMatch': if_match,
                 'headers': sorted(self.headers.keys())}
        if mode == 'fail503':
            entry['answer'] = 503
            log(entry)
            body = b'<html><body><h1>503 Service Unavailable</h1>\n' \
                   b'No server is available to handle this request.\n' \
                   b'</body></html>\n'
            self.send_response(503)
            self.send_header('Content-Length', str(len(body)))
            self.send_header('Connection', 'close')
            self.end_headers()
            self.wfile.write(body)
            return
        if if_match is not None and if_match != etag:
            entry['answer'] = 412
            log(entry)
            return self._empty(412)
        size = len(DATA)
        start, end, status = 0, size - 1, 200
        if rng:
            m = re.fullmatch(r'bytes=(\d*)-(\d*)', rng.split(',')[0].strip())
            if not m or (m.group(1) == '' and m.group(2) == ''):
                entry['answer'] = 416
                log(entry)
                return self._empty(416, [('Content-Range', f'bytes */{size}')])
            if m.group(1) == '':
                start, end = max(0, size - int(m.group(2))), size - 1
            else:
                start = int(m.group(1))
                end = min(int(m.group(2)), size - 1) if m.group(2) else size - 1
            if start >= size:
                entry['answer'] = 416
                log(entry)
                return self._empty(416, [('Content-Range', f'bytes */{size}')])
            status = 206
        length = end - start + 1
        send = length
        if mode == 'cutalways' or (mode == 'cutonce' and n == 1):
            send = length // 2
        entry.update(answer=status, start=start, end=end, sending=send)
        log(entry)
        self.send_response(status)
        if status == 206:
            self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.send_header('Content-Length', str(length))
        self.send_header('Content-Type', 'video/mp4')
        self.send_header('ETag', etag)
        self.send_header('Last-Modified', 'Mon, 01 Apr 2024 10:00:00 GMT')
        self.send_header('Content-Disposition',
                         'attachment; filename="video.mp4"')
        self.end_headers()
        q = dict(kv.split('=', 1) for kv in self.path.partition('?')[2].split('&')
                 if '=' in kv)
        rate = float(q.get('rate', ARGS.rate))
        sent = 0
        chunk = 256 * 1024
        began = time.monotonic()
        try:
            while sent < send:
                if mode == 'silent' and sent >= (1 << 20):
                    log({'port': 'node', 'path': self.path, 'event': 'silent',
                         'sent': sent})
                    # Keep the socket open and quiet until the client leaves.
                    self.connection.settimeout(1.0)
                    quiet = time.monotonic()
                    while time.monotonic() - quiet < 1800:
                        try:
                            if self.connection.recv(1, socket.MSG_PEEK) == b'':
                                break
                        except socket.timeout:
                            continue
                        except OSError:
                            break
                    log({'port': 'node', 'path': self.path,
                         'event': 'client-left',
                         'quietFor': round(time.monotonic() - quiet, 1)})
                    return
                piece = DATA[start + sent:start + sent + min(chunk, send - sent)]
                self.wfile.write(piece)
                sent += len(piece)
                due = began + sent / rate
                if due > time.monotonic():
                    time.sleep(due - time.monotonic())
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError) as e:
            log({'port': 'node', 'path': self.path, 'event': 'client-gone',
                 'sent': sent, 'error': type(e).__name__})
            return
        if send < length:
            log({'port': 'node', 'path': self.path, 'event': 'cut',
                 'sent': sent, 'promised': length})
            self.close_connection = True
            try:
                self.connection.shutdown(socket.SHUT_WR)
            except OSError:
                pass


def main():
    global ARGS, DATA, ETAG
    p = argparse.ArgumentParser()
    p.add_argument('--port', type=int, default=8771)
    p.add_argument('--size-mib', type=int, default=32)
    p.add_argument('--rate', type=float, default=4_000_000)
    p.add_argument('--host', default='127.0.0.1')
    p.add_argument('--file', help='serve this file instead (memory-mapped)')
    ARGS = p.parse_args()
    if ARGS.file:
        f = open(ARGS.file, 'rb')
        DATA = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    else:
        DATA = random.Random(20261208).randbytes(ARGS.size_mib << 20)
    ETAG = '"' + hashlib.md5(DATA).hexdigest() + '"'
    front = ThreadingHTTPServer((ARGS.host, ARGS.port), Front)
    node = ThreadingHTTPServer((ARGS.host, ARGS.port + 1), Node)
    front.daemon_threads = node.daemon_threads = True
    threading.Thread(target=node.serve_forever, daemon=True).start()
    print(json.dumps({'ready': True, 'size': len(DATA), 'etag': ETAG}),
          flush=True)
    front.serve_forever()


if __name__ == '__main__':
    main()
