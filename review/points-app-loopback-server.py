
import json
import runpy
from http.server import ThreadingHTTPServer
from pathlib import Path

# Execute no original browser driver; reuse only the exact engine worker's handler and synthetic identities.
root = Path(__file__).resolve().parents[1]
fixture = runpy.run_path(str(root / "fixture-engine" / "review" / "points-local-http-browser.fixture.py"))
with ThreadingHTTPServer(("127.0.0.1", 0), fixture["Handler"]) as server:
    print(json.dumps({"port": server.server_port, "tokens": list(fixture["ACTORS"]), "config": fixture["CONFIG"]}), flush=True)
    server.serve_forever()
