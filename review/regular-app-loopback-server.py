import json
import runpy
from http.server import ThreadingHTTPServer
from pathlib import Path

root = Path(__file__).resolve().parents[1]
fixture = runpy.run_path(str(root / "fixture-engine" / "review" / "normal-local-http-browser.fixture.py"))
with ThreadingHTTPServer(("127.0.0.1", 0), fixture["Handler"]) as server:
    print(json.dumps({"port": server.server_port, "tokens": list(fixture["ACTORS"]), "actors": list(fixture["ACTORS"].values())}), flush=True)
    server.serve_forever()
