
"""Localhost-only synthetic adapter over disposable PostgreSQL/real normal engine."""
import json, os, re, secrets, shutil, subprocess, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from uuid import UUID

ACTORS = {secrets.token_urlsafe(24): f"00000000-0300-0000-0000-{i:012d}" for i in (31,32,33,34,35)}
OPS = {
    "/q": (("table", "table"), ("config", "config")),
    "/join": (("token", "uuid"), ("request", "uuid"), ("fc", "amount"), ("diamonds", "amount")),
    "/board": (("table","table"),),
}
SQL = {
    "/q": "SELECT public.fixture_normal_quote(:'table'::bigint,:'config'::smallint);",
    "/join": "SELECT public.fixture_normal_admit(:'token'::uuid,:'request'::uuid,:'fc'::numeric,:'diamonds'::numeric);",
    "/board": "SELECT public.fixture_normal_board(:'table'::bigint);",
}
ALLOWED = re.compile(r"\b(?:REGULAR_API_[A-Z_]+|EXACT_DIAMOND_NO_FC)\b")

def pg(sql, vals):
    argv = ["docker","exec","-i",os.environ["PG_CONTAINER"],"psql","-XAtq","-v","ON_ERROR_STOP=1",
            "-U","postgres","-d","engine_guard_fixture"]
    for k,v in vals.items():
        argv.extend(["-v", k+"="+v])
    return subprocess.run(argv,input=sql,text=True,capture_output=True,timeout=15)

def query(op,actor,raw):
    if not isinstance(raw,dict) or set(raw)!={k for k,_ in OPS[op]}:
        raise ValueError
    vals={"actor":actor}
    for k,t in OPS[op]:
        v=raw[k]
        if t=="uuid":
            v=str(UUID(str(v)))
        elif t=="amount":
            if not isinstance(v,str) or not re.fullmatch(r"(?:0|[1-9][0-9]{0,3})(?:\.[0-9]{1,3})?",v):
                raise ValueError
        else:
            if type(v) is not int or not 1<=v<10000:
                raise ValueError
            v=str(v)
        vals[k]=v
    result=pg("BEGIN;\nSET LOCAL ROLE dfc_fixture_regular_client;\nSET LOCAL fixture.synthetic_actor=:'actor';\n"+SQL[op]+"\nCOMMIT;\n",vals)
    if result.returncode:
        found=ALLOWED.search(result.stderr)
        return 409, {"error":found.group(0) if found else "fixture_db_rejected"}
    data=json.loads(result.stdout)
    if op=="/join" and data.get("hand_id") and data.get("status")=="joined" and not data.get("replayed"):
        timed=pg("SELECT dfc_private.fixture_normal_api_unlock_clock(:'table'::bigint);\n",{"table":str(data["table_id"])})
        if timed.returncode:
            return 500, {"error": "fixture_real_engine_failed"}
    return 200,data

PAGE = """<!doctype html><meta charset=utf-8><title>Mesas · verificación local</title>
<h1>Mesas · verificación local</h1><output id="result" data-state="pending">Esperando</output>
<ul id="pot"></ul>
<script>
const [a,b,c,d,outsider]=__ACTORS__;
const out=document.querySelector("#result");
async function call(path,key,body) {
 const r=await fetch(path,{method:"POST",headers:{"Authorization":"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(body)});
 return [r.status,await r.json()];
}
const request=(n)=>"00000000-0333-0000-0000-"+String(n).padStart(12,"0");
function check(cond,label){if(!cond)throw new Error(label);}
async function test(plan) {
 const {table,config,mode,game,fc,stake,diamonds,potFC,potD,a,b,seq}=plan;
 const [bad]=await call("/q",a,{table,config:config+1});
 check(bad===409,"wrong physical config");
 const [hidden]=await call("/q",a,{table:table-1,config});
 check(hidden===409,"hidden sibling");
 const [state,q1]=await call("/q",a,{table,config});
 check(state===200 && q1.table_id===table && q1.config_id===config && q1.mode===mode && q1.game_mode===game && q1.revision===1 && Number(q1.hand_stake_diamonds)===stake,"exact quote");
 const [foreign,f]=await call("/join",b,{token:q1.token,request:request(seq+2),fc,diamonds});
 check(foreign===409 && f.error==="REGULAR_API_QUOTE_NOT_OWNED","foreign quote accepted");
 if (mode==="diamond"){
   const [wrong,c]=await call("/join",a,{token:q1.token,request:request(seq),fc:"1",diamonds});
   check(wrong===409 && c.error==="EXACT_DIAMOND_NO_FC","diamond-only FC charge");
 }
 const [first,j1]=await call("/join",a,{token:q1.token,request:request(seq),fc,diamonds});
 check(first===200 && j1.status==="joined" && j1.table_id===table && j1.hand_id===null,"first seat");
 const [wb,waiting]=await call("/board",a,{table});
 check(wb===200 && waiting.state==="waiting" && waiting.your_tiles.length===0,"waiting view");
 const [blocked,bo]=await call("/board",outsider,{table});
 check(blocked===409 && bo.error==="REGULAR_API_BOARD_NOT_OWNED","foreign board");
 const [,q2]=await call("/q",b,{table,config});
 const [second,j2]=await call("/join",b,{token:q2.token,request:request(seq+1),fc,diamonds});
 check(second===200&&j2.status==="joined"&&j2.table_id===table&&j2.hand_id, "second seat: "+(j2.error||"-"));
 const [,one]=await call("/board",a,{table}); const [,two]=await call("/board",b,{table});
 check(one.state==="playing" && two.state==="playing" && one.hand_id===j2.hand_id && two.hand_id===one.hand_id &&
       one.participants===2 && one.your_tiles.length===7 && two.your_tiles.length===7 &&
       !("opponent_tiles" in one) && !("players" in one) &&
       new Set([...one.your_tiles,...two.your_tiles].map(JSON.stringify)).size===14,"real dealt own-board privacy");
 check(Number(one.pot_fc)===potFC && Number(one.pot_diamonds)===potD
       && Number(one.wallet_fc)===Number(fc)-potFC/2 && Math.abs(Number(one.wallet_diamonds)-(Number(diamonds)-stake))<1e-6,"real reserve balances");
 const [re,receipt]=await call("/join",a,{token:q1.token,request:request(seq),fc,diamonds});
 check(re===200 && receipt.replayed===true && receipt.seat_id===j1.seat_id,"no charge replay");
 const li=document.createElement("li");li.textContent=game+": "+one.pot_fc+" FC / "+one.pot_diamonds+" diamonds";document.querySelector("#pot").append(li);
}
(async()=>{
 const [status,stale]=await call("/join",outsider,{token:request(99),request:request(100),fc:"3.2",diamonds:"9.1"});
 check(status===409 && stale.error==="REGULAR_API_TERMS_STALE","stale quote");
 await test({table:7602,config:9,mode:"both",game:"paid_pass",fc:"3.2",stake:1.5,diamonds:"9.1",potFC:.48,potD:3,a,b,seq:11});
 await test({table:7702,config:10,mode:"diamond",game:"normal",fc:"0",stake:1,diamonds:"9.1",potFC:0,potD:2,a:c,b:d,seq:21});
 out.dataset.state="passed"; out.textContent="Real regular engine, two routes passed";
})().catch(e=>{out.dataset.state="failed";out.textContent=e.message;});
</script>""".replace("__ACTORS__",json.dumps(list(ACTORS))).encode()

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*_):
        pass
    def send(self,status,data,mime):
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        self.send(200,PAGE,"text/html; charset=utf-8") if self.path=="/" else self.send(404,b"", "text/plain")
    def do_POST(self):
        if self.path not in OPS:
            return self.send(404,b"", "text/plain")
        who=ACTORS.get(self.headers.get("Authorization","").removeprefix("Bearer "))
        if who is None:
            return self.send(401,b'{"error":"fixture_auth_required"}',"application/json")
        try:
            n=int(self.headers.get("Content-Length","0"))
            if not 0<n<=2048:
                raise ValueError
            st,result=query(self.path,who,json.loads(self.rfile.read(n)))
        except (ValueError,TypeError):
            st,result=400,{"error":"fixture_invalid_input"}
        self.send(st,json.dumps(result).encode(),"application/json")

if __name__=="__main__":
    with ThreadingHTTPServer(("127.0.0.1",0),Handler) as server:
        threading.Thread(target=server.serve_forever,daemon=True).start()
        url=f"http://127.0.0.1:{server.server_port}"
        try:
            urlopen(Request(url+"/q",data=b"{}",method="POST"),timeout=3)
            raise AssertionError("anonymous quote unexpectedly allowed")
        except HTTPError as e:
            if e.code!=401:
                raise
        chrome=shutil.which("google-chrome") or shutil.which("chromium")
        if chrome is None:
            raise RuntimeError("Preinstalled Chrome/Chromium required")
        r=subprocess.run([chrome,"--headless","--no-sandbox","--disable-gpu","--disable-background-networking",
                          "--disable-component-update","--disable-sync","--no-first-run","--dump-dom",
                          "--virtual-time-budget=25000",url],text=True,capture_output=True,timeout=50)
        if r.returncode or 'data-state="passed"' not in r.stdout:
            status=re.search(r'<output[^>]*>[^<]*</output>',r.stdout)
            raise AssertionError("Normal loopback failed: "+(status.group(0) if status else "no output"))
        print("Chrome loopback: scoped exact quote/admit, real hand/custody and own-board for Pintintin BOTH and Por gane diamonds-only.")
        server.shutdown()
