"""Localhost-only smoke harness. No real credentials, OAuth, prod URLs or data."""
import json
import os
import re
import secrets
import shutil
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from uuid import UUID

ACTORS = {secrets.token_urlsafe(24): f"51000000-0000-0000-0000-00000000000{x}" for x in (1, 2)}
CONFIG = "51000000-0000-0000-0000-000000000010"
REQ_A = "51000000-0000-0000-0000-000000000031"
REQ_B = "51000000-0000-0000-0000-000000000032"
OPS = {
    "/fixture/points/quote": (("config", "uuid"), ("table", "table")),
    "/fixture/points/join": (("token", "uuid"), ("request", "uuid"), ("fc", "amount"), ("diamonds", "amount")),
    "/fixture/points/receipt": (("request", "uuid"),),
}
STATEMENTS = {
    "/fixture/points/quote": "select public.fixture_api_points_quote(:'config'::uuid,:'table'::bigint);",
    "/fixture/points/join": "select public.fixture_api_points_join(:'token'::uuid,:'request'::uuid,:'fc'::numeric,:'diamonds'::numeric);",
    "/fixture/points/receipt": "select public.fixture_api_points_receipt(:'request'::uuid);",
}
ALLOWED_ERRORS = re.compile(r"\b(API_(?:AUTH_OR_REQUEST|EXACT_TABLE|FLOAT|REQUEST_CONFLICT|GATE_DISABLED|QUOTE_NOT_OWNED|QUOTE_EXPIRED|QUOTE_BOARD_CHANGED|QUOTE_REVISION_CHANGED))\b")


def query(path, identity, raw):
    if not isinstance(raw, dict) or set(raw) != {n for n, _ in OPS[path]}:
        raise ValueError
    if identity not in ACTORS.values():
        raise ValueError
    args = [
        "docker", "exec", "-i", os.environ["PG_CONTAINER"],
        "psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "engine_guard_fixture",
        "-v", "identity=" + identity,
    ]
    for name, kind in OPS[path]:
        val = raw[name]
        if kind == "uuid":
            val = str(UUID(str(val)))
        elif kind == "table":
            if type(val) is not int or not 1 <= val <= 1000:
                raise ValueError
            val = str(val)
        elif kind == "amount":
            if not isinstance(val, str) or not re.fullmatch(r"(?:10000(?:\.0{1,3})?|(?:0|[1-9][0-9]{0,3})(?:\.[0-9]{1,3})?)", val):
                raise ValueError
        args.extend(["-v", name + "=" + val])
    sql = (
        "begin;\nset local role dfc_fixture_points_client;\n"
        "set local fixture.synthetic_actor = :'identity';\n"
        + STATEMENTS[path] + "\ncommit;\n"
    )
    result = subprocess.run(args, input=sql, capture_output=True, text=True, timeout=12, check=False)
    if result.returncode != 0:
        found = ALLOWED_ERRORS.search(result.stderr)
        return 409, {"state": "rejected", "error": found.group(1) if found else "fixture_db_rejected"}
    return 200, json.loads(result.stdout)


PAGE = """<!doctype html><meta charset=utf-8><title>Disposable Points fixture</title>
<output id=result data-state=pending>Waiting</output><div id=fc></div><div id=diamonds></div>
<script>
const [a,b] = __ACTORS__;
const config = "__CONFIG__";
const A = "__REQ_A__", B = "__REQ_B__";
const result = document.querySelector("#result");
async function call(path, token, body) {
 const response = await fetch("/fixture/points/" + path, {method:"POST",
  headers:{"Authorization":"Bearer " + token,"Content-Type":"application/json"},body:JSON.stringify(body)});
 return [response.status, await response.json()];
}
function ok(condition, label) { if (!condition) throw new Error(label); }
(async () => {
  const [status, qa] = await call("quote",a,{config,table:51});
  ok(status===200 && qa.exact_table_id===51 && qa.quote.mode==="both","exact quote");
  const [blocked] = await call("join",b,{token:qa.quote_token,request:B,fc:"1",diamonds:"4"});
  ok(blocked===409,"foreign token");
  const [sa, ja] = await call("join",a,{token:qa.quote_token,request:A,fc:"1",diamonds:"4"});
  ok(sa===200 && ja.state==="waiting","first exact join");
  const [sb, qb] = await call("quote",b,{config,table:51});
  ok(sb===200 && Number(qb.confirmed_pots.fc)===0.5 && Number(qb.confirmed_pots.diamonds)===5,"actual reserve totals");
  document.querySelector("#fc").textContent=qb.confirmed_pots.fc+" FC";
  document.querySelector("#diamonds").textContent=qb.confirmed_pots.diamonds+" diamonds";
  const [s2, j2] = await call("join",b,{token:qb.quote_token,request:B,fc:"1",diamonds:"4"});
  ok(s2===200 && j2.state==="playing","second exact join");
  const [rs, receipt] = await call("receipt",a,{request:A});
  ok(rs===200 && JSON.stringify(receipt)===JSON.stringify(ja),"durable receipt");
  result.dataset.state="passed"; result.textContent="Real disposable backend passed";
})().catch(e=>{result.dataset.state="failed";result.textContent=e.message;});
</script>"""
PAGE = (PAGE.replace("__ACTORS__", json.dumps(list(ACTORS))).replace("__CONFIG__", CONFIG)
        .replace("__REQ_A__", REQ_A).replace("__REQ_B__", REQ_B)).encode()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, status, body, mime):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/":
            self.send(200, PAGE, "text/html; charset=utf-8")
        else:
            self.send(404, b"Not found", "text/plain")

    def do_POST(self):
        if self.path not in OPS:
            self.send(404, b"Not found", "text/plain")
            return
        token = self.headers.get("Authorization", "").removeprefix("Bearer ")
        actor = ACTORS.get(token)
        if actor is None:
            self.send(401, b'{"error":"fixture_auth_required"}', "application/json")
            return
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if not 0 < n <= 2048:
                raise ValueError
            result = query(self.path, actor, json.loads(self.rfile.read(n)))
        except (ValueError, TypeError):
            result = 400, {"error": "fixture_bad_request"}
        self.send(result[0], json.dumps(result[1]).encode(), "application/json")


def main():
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{server.server_port}"
        try:
            urlopen(Request(url + "/fixture/points/quote", data=b"{}", method="POST"), timeout=3)
            raise AssertionError("anonymous request got through")
        except HTTPError as err:
            if err.code != 401:
                raise
        chrome = shutil.which("google-chrome") or shutil.which("chromium")
        if not chrome:
            raise RuntimeError("This browser fixture requires preinstalled Chrome/Chromium")
        run = subprocess.run([chrome, "--headless", "--no-sandbox", "--disable-gpu",
                              "--disable-background-networking", "--disable-component-update",
                              "--disable-sync", "--no-first-run", "--dump-dom",
                              "--virtual-time-budget=12000", url], text=True, capture_output=True, timeout=40)
        if run.returncode != 0 or 'data-state="passed"' not in run.stdout:
            safe_status = re.search(r'<output[^>]*>[^<]*</output>',run.stdout)
            raise AssertionError("Browser contract did not pass: " + (safe_status.group(0) if safe_status else "no output"))
        print("Disposable Points HTTP + Chrome: two identities, exact dual pot data, candidate joins and stable receipt passed.")
        server.shutdown()


if __name__ == "__main__":
    main()
