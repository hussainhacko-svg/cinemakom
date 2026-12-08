#!/usr/bin/env python3
"""An HTTP CONNECT proxy that cuts real downloads partway (docs/DOWNLOADS.md
§13, F1): a transfer from the live CDN, stopped after some bytes the way a
dropped connection stops it, to see the app resume it.

The first --cuts tunnels to a host containing --host (default "cndw", the
CDN's nodes) that reach --cut-after bytes from the server are closed there
(a download's one-byte probe never counts: F4 runs ranges after one). Every
other tunnel is passed through. TLS stays end to end: the proxy only counts bytes.

Each tunnel is logged as one JSON line when it closes: the host, the bytes
each way, and whether it was cut. GET http://<proxy>/_log returns them all;
GET /_arm?cuts=<n>&after=<bytes> sets how many of the next tunnels are cut,
and where, and clears the log.

  tool/cut_proxy.py [--port 8799] [--cut-after 10000000] [--cuts 1]
"""
import argparse
import json
import socket
import threading
import time

ARGS = None
LOCK = threading.Lock()
LOG = []
CUTS_LEFT = 0


def pipe(src, dst, counter, key, limit=None, on_limit=None):
    try:
        while True:
            want = 65536
            if limit is not None:
                want = min(want, limit - counter[key])
                if want <= 0:
                    # A cut is taken when a tunnel reaches the limit; once
                    # they're all taken, the rest pass through.
                    if on_limit():
                        return
                    limit = None
                    continue
            chunk = src.recv(want)
            if not chunk:
                break
            dst.sendall(chunk)
            counter[key] += len(chunk)
    except OSError:
        pass
    finally:
        for s in (src, dst):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


def handle(client):
    global CUTS_LEFT
    try:
        head = b''
        while b'\r\n\r\n' not in head:
            chunk = client.recv(4096)
            if not chunk:
                return
            head += chunk
        line = head.split(b'\r\n', 1)[0].decode()
        method, target, _ = line.split(' ', 2)
        if method == 'GET' and '/_arm' in target:
            from urllib.parse import parse_qs, urlsplit
            q = {k: v[-1] for k, v in parse_qs(urlsplit(target).query).items()}
            with LOCK:
                CUTS_LEFT = int(q.get('cuts', '1'))
                ARGS.cut_after = int(q.get('after', ARGS.cut_after))
                LOG.clear()
                body = json.dumps({'cuts': CUTS_LEFT,
                                   'after': ARGS.cut_after}).encode()
            client.sendall(b'HTTP/1.1 200 OK\r\nContent-Type: application/json'
                           b'\r\nContent-Length: %d\r\nConnection: close\r\n'
                           b'\r\n' % len(body) + body)
            return
        if method == 'GET' and target.endswith('/_log'):
            with LOCK:
                body = json.dumps(LOG).encode()
            client.sendall(b'HTTP/1.1 200 OK\r\nContent-Type: application/json'
                           b'\r\nContent-Length: %d\r\nConnection: close\r\n'
                           b'\r\n' % len(body) + body)
            return
        if method != 'CONNECT':
            client.sendall(b'HTTP/1.1 405 Method Not Allowed\r\n'
                           b'Content-Length: 0\r\n\r\n')
            return
        host, port = target.rsplit(':', 1)
        upstream = socket.create_connection((host, int(port)), timeout=30)
        upstream.settimeout(None)
        client.sendall(b'HTTP/1.1 200 Connection established\r\n\r\n')
        cut = ARGS.host in host
        counter = {'up': 0, 'down': 0}
        opened = time.time()
        state = {'cut': False}

        def cut_now():
            global CUTS_LEFT
            with LOCK:
                if CUTS_LEFT <= 0:
                    return False
                CUTS_LEFT -= 1
            state['cut'] = True
            return True

        a = threading.Thread(target=pipe, args=(client, upstream, counter,
                                                'up'))
        a.start()
        pipe(upstream, client, counter, 'down',
             ARGS.cut_after if cut else None, cut_now)
        a.join(timeout=5)
        entry = {'host': host, 'down': counter['down'], 'up': counter['up'],
                 'cut': state['cut'],
                 'seconds': round(time.time() - opened, 2)}
        with LOCK:
            LOG.append(entry)
        print(json.dumps(entry), flush=True)
    except Exception as e:  # noqa: BLE001 - a test tool: log and go on
        print(json.dumps({'error': repr(e)}), flush=True)
    finally:
        try:
            client.close()
        except OSError:
            pass


def main():
    global ARGS, CUTS_LEFT
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--port', type=int, default=8799)
    ap.add_argument('--cut-after', type=int, default=10_000_000)
    ap.add_argument('--cuts', type=int, default=1)
    ap.add_argument('--host', default='cndw')
    ARGS = ap.parse_args()
    CUTS_LEFT = ARGS.cuts
    server = socket.socket()
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(('127.0.0.1', ARGS.port))
    server.listen(64)
    print(json.dumps({'ready': True, 'port': ARGS.port}), flush=True)
    while True:
        client, _ = server.accept()
        threading.Thread(target=handle, args=(client,), daemon=True).start()


if __name__ == '__main__':
    main()
