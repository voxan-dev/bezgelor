#!/usr/bin/env python3
"""Serve the ability editor and the instance files on http://127.0.0.1:8790.

Works in any browser (Firefox included) and from WSL: the editor loads the files
from this checkout and saves them back here. Listens on localhost only.

    python3 -I tools/ability_editor/serve.py [--port 8790] [--data DIR]
"""
import argparse
import http.server
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
DEFAULT_DATA = REPO / "apps" / "bezgelor_data" / "priv" / "data" / "instances"
NAME = re.compile(r"^[A-Za-z0-9_.-]+\.json$")
MAX_BODY = 64 * 1024 * 1024


SCRIPTS = REPO / "apps" / "bezgelor_world" / "lib" / "bezgelor_world" / "scripts"
MODULE_PATH = re.compile(r"^[a-z0-9_]+(/[a-z0-9_]+)*\.ex$")


def module_file(rel: str):
    """A file under the world's scripts folder, by its path there (`protogames_academy/cycle.ex`)."""
    if not MODULE_PATH.match(rel):
        return None
    path = (SCRIPTS / rel).resolve()
    return path if SCRIPTS.resolve() in path.parents else None


def make_handler(data_dir: Path):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            if self.command != "GET":
                sys.stderr.write("%s %s\n" % (self.command, self.path))

        def send(self, code, body, ctype="application/json; charset=utf-8"):
            data = body if isinstance(body, bytes) else body.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def file_for(self, name):
            if not NAME.match(name):
                return None
            path = (data_dir / name).resolve()
            return path if path.parent == data_dir.resolve() else None

        def same_origin(self):
            # refuse writes from other sites (a page elsewhere posting to localhost)
            origin = self.headers.get("Origin")
            host = self.headers.get("Host", "")
            return origin is None or origin in (f"http://{host}",)

        def do_GET(self):
            if self.path in ("/", "/index.html"):
                return self.send(200, (HERE / "index.html").read_bytes(), "text/html; charset=utf-8")
            if self.path == "/api/files":
                names = sorted(p.name for p in data_dir.glob("*.json"))
                return self.send(200, json.dumps({"dir": str(data_dir), "files": names}))
            if self.path.startswith("/api/file/"):
                path = self.file_for(self.path[len("/api/file/"):])
                if path and path.is_file():
                    return self.send(200, path.read_bytes())
            if self.path.startswith("/api/find/"):
                # the file that defines BezgelorWorld.Scripts.<name>
                name = self.path[len("/api/find/"):]
                if re.match(r"^[A-Za-z0-9_.]+$", name):
                    pat = re.compile(r"^\s*defmodule\s+BezgelorWorld\.Scripts\." + re.escape(name) + r"\s+do\b", re.M)
                    for p in sorted(SCRIPTS.rglob("*.ex")):
                        if pat.search(p.read_text(encoding="utf-8", errors="replace")):
                            return self.send(200, json.dumps({"path": str(p.relative_to(SCRIPTS))}))
                return self.send(404, '{"error": "not found"}')
            if self.path.startswith("/api/module/"):
                # the file and the other .ex files of its folder
                path = module_file(self.path[len("/api/module/"):])
                if path and path.is_file():
                    folder = sorted(str(p.relative_to(SCRIPTS)) for p in path.parent.glob("*.ex"))
                    return self.send(200, json.dumps({"text": path.read_text(encoding="utf-8"), "folder": folder}))
                return self.send(404, json.dumps({"error": "not found", "scripts": str(SCRIPTS)}))
            self.send(404, '{"error": "not found"}')

        def do_PUT(self):
            if self.path.startswith("/api/module/") and self.same_origin():
                path = module_file(self.path[len("/api/module/"):])
                length = int(self.headers.get("Content-Length") or 0)
                if not path or not path.is_file() or length <= 0 or length > MAX_BODY:
                    return self.send(400, '{"error": "bad request"}')
                body = self.rfile.read(length)
                tmp = path.with_suffix(".ex.tmp")
                tmp.write_bytes(body)
                os.replace(tmp, path)
                return self.send(200, '{"ok": true}')
            if not self.path.startswith("/api/file/") or not self.same_origin():
                return self.send(403, '{"error": "forbidden"}')
            path = self.file_for(self.path[len("/api/file/"):])
            length = int(self.headers.get("Content-Length") or 0)
            if not path or not path.is_file() or length <= 0 or length > MAX_BODY:
                return self.send(400, '{"error": "bad request"}')
            body = self.rfile.read(length)
            try:
                json.loads(body.decode("utf-8"))
            except ValueError as e:
                return self.send(400, json.dumps({"error": f"not JSON: {e}"}))
            tmp = path.with_suffix(".json.tmp")
            tmp.write_bytes(body)
            os.replace(tmp, path)
            self.send(200, '{"ok": true}')

    return Handler


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--port", type=int, default=8790)
    ap.add_argument("--data", type=Path, default=DEFAULT_DATA, help="the instances folder")
    args = ap.parse_args()
    if not args.data.is_dir():
        sys.exit(f"no instances folder at {args.data}")
    server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(args.data))
    print(f"Ability editor: http://localhost:{args.port}/  (files: {args.data})")
    print("Ctrl+C stops it.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
