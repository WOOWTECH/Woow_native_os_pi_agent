#!/usr/bin/env python3
"""A package index that passes PyPI through and can fail one download on purpose. Test-only helper of tests/upgrade-rehearsal.sh.

The failure that matters for an upgrade is the one that comes after the answer: uv has resolved every package, its metadata
was served, and then one file cannot be fetched (a CDN that returns 404 or 503 for a wheel that is in the index, a connection that
dies half way). This index serves everything from PyPI itself, the project pages and the files, rewritten to point at itself, and
for the one distribution it is told to fail it serves the page and the metadata and then refuses the file.

    python3 -I -B tests/upgrade_rehearsal_index.py --log LOG [--port 0] [--ready FILE]
                                                   [--fail-file PATTERN [--fail-status 404] [--stall SECONDS]]

    --log FILE        one JSON object per request: time, method, kind (page, file, metadata), path, status; plus {"event": "stall",
                      ...} when a refusal is held back and {"event": "ready"}
    --port N          0 (default) takes a free port
    --ready FILE      written with the port when the server accepts connections (the caller waits for it)
    --fail-file GLOB  a file name pattern (fnmatch, e.g. 'omnigent-0.23.0-*.whl'): requests for such a file get --fail-status after
                      --stall seconds; its .metadata is served as usual. Without this option nothing fails.
    --stall SECONDS   how long the refusal is held back (default 0). While it is held back the client is in the middle of its
                      download, which is when a test looks at what the installer has done to the old environment.

Point uv at it with `UV_DEFAULT_INDEX=http://127.0.0.1:PORT/simple/` or an `[[index]]` of a uv.toml. Needs network access to pypi.org
and files.pythonhosted.org. Python standard library only.
"""
import argparse
import fnmatch
import http.server
import json
import os
import re
import socketserver
import sys
import threading
import time
import urllib.error
import urllib.request

UPSTREAM_PAGES = 'https://pypi.org/simple/'
UPSTREAM_FILES = 'https://files.pythonhosted.org/'
NAME = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]*$')
ACCEPT = 'application/vnd.pypi.simple.v1+json, application/vnd.pypi.simple.v1+html;q=0.2, text/html;q=0.1'


class Index(http.server.BaseHTTPRequestHandler):
    server_version = 'rehearsal-index'
    protocol_version = 'HTTP/1.0'

    def log_message(self, *args):          # the JSON log is the record; nothing on stderr
        pass

    def record(self, kind, status, **extra):
        entry = {'time': round(time.time(), 3), 'method': self.command, 'kind': kind, 'path': self.path, 'status': status, **extra}
        with self.server.log_lock:
            with open(self.server.options.log, 'a', encoding='utf-8') as handle:
                handle.write(json.dumps(entry) + '\n')

    def answer(self, status, body=b'', content_type='text/plain', kind='other', **extra):
        self.record(kind, status, **extra)
        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def fetch(self, url, accept=None):
        request = urllib.request.Request(url, headers={'User-Agent': 'rehearsal-index', **({'Accept': accept} if accept else {})})
        return urllib.request.urlopen(request, timeout=120)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        path = self.path.split('?', 1)[0]
        port = self.server.server_address[1]
        try:
            if path.startswith('/simple/'):
                name = path[len('/simple/'):].strip('/')
                if not NAME.match(name):
                    return self.answer(404, b'no such project', kind='page')
                with self.fetch(UPSTREAM_PAGES + name + '/', self.headers.get('Accept') or ACCEPT) as upstream:
                    body = upstream.read()
                    content_type = upstream.headers.get('Content-Type', 'text/html')
                # every file URL (and its .metadata, which is that URL plus a suffix) now points at this server
                body = body.replace(UPSTREAM_FILES.encode(), ('http://127.0.0.1:%d/files/' % port).encode())
                return self.answer(200, body, content_type, kind='page', project=name)
            if path.startswith('/files/'):
                rest = path[len('/files/'):]
                filename = rest.rsplit('/', 1)[-1]
                metadata = filename.endswith('.metadata')
                options = self.server.options
                if options.fail_file and not metadata and fnmatch.fnmatchcase(filename, options.fail_file):
                    if options.stall:
                        self.record('file', None, event='stall', file=filename, seconds=options.stall)
                        time.sleep(options.stall)
                    return self.answer(options.fail_status, b'refused on purpose', kind='file', file=filename, failed=True)
                try:
                    upstream = self.fetch(UPSTREAM_FILES + rest)
                except urllib.error.HTTPError as error:
                    return self.answer(error.code, b'upstream refused', kind='metadata' if metadata else 'file', file=filename)
                with upstream:
                    self.record('metadata' if metadata else 'file', 200, file=filename)
                    self.send_response(200)
                    for header in ('Content-Type', 'Content-Length'):
                        if upstream.headers.get(header):
                            self.send_header(header, upstream.headers[header])
                    self.end_headers()
                    if self.command != 'HEAD':
                        while True:
                            chunk = upstream.read(1 << 16)
                            if not chunk:
                                break
                            self.wfile.write(chunk)
                return None
            return self.answer(404, b'not here', kind='other')
        except (BrokenPipeError, ConnectionResetError):
            return None
        except Exception as error:         # an upstream that cannot be reached is a failure of the test setup, said loudly
            try:
                return self.answer(502, ('upstream failed: %s' % type(error).__name__).encode(), kind='error')
            except OSError:
                return None


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--log', required=True)
    parser.add_argument('--port', type=int, default=0)
    parser.add_argument('--ready')
    parser.add_argument('--fail-file')
    parser.add_argument('--fail-status', type=int, default=404)
    parser.add_argument('--stall', type=float, default=0.0)
    options = parser.parse_args(argv)
    server = Server(('127.0.0.1', options.port), Index)
    server.options = options
    server.log_lock = threading.Lock()
    open(options.log, 'a').close()
    with server.log_lock:
        with open(options.log, 'a', encoding='utf-8') as handle:
            handle.write(json.dumps({'event': 'ready', 'port': server.server_address[1], 'fail_file': options.fail_file}) + '\n')
    if options.ready:
        with open(options.ready + '.tmp', 'w') as handle:
            handle.write('%d\n' % server.server_address[1])
        os.replace(options.ready + '.tmp', options.ready)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == '__main__':
    sys.exit(main())
