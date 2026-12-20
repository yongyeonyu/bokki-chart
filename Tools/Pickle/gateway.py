"""Single-user test gateway. No listener is opened. Mount only behind an owner-controlled TLS endpoint."""
import hashlib, json, secrets, sqlite3, time
import agent as a

PRODUCT="com.bokki.checker"
def fingerprint(token):
    return hashlib.sha256(token.encode()).hexdigest()

class Gateway:
    def __init__(self, owner, path, clock=time.time):
        self.owner=owner
        self.path=path
        self.clock=clock
        with self.db() as db:
            db.execute("""CREATE TABLE IF NOT EXISTS agents (
                id TEXT PRIMARY KEY, owner TEXT, product TEXT, name TEXT, can_request INTEGER,
                invite TEXT UNIQUE, until REAL, token TEXT UNIQUE, expiry REAL)""")

    def db(self):
        return sqlite3.connect(self.path,timeout=20)

    def invite(self,name,write=False,days=1,agent_id=None):
        # Owner-side Python API only. Reissue invalidates both old credentials immediately.
        a.check(type(days) is int and 1<=days<=90 and type(write) is bool and name.strip())
        code=secrets.token_urlsafe(32)
        now=self.clock()
        with self.db() as db:
            if agent_id is not None:
                if not db.execute("DELETE FROM agents WHERE owner=? AND product=? AND id=?",
                        (self.owner,PRODUCT,agent_id)).rowcount: raise PermissionError()
            uid=agent_id or secrets.token_hex(16)
            db.execute("INSERT INTO agents VALUES (?,?,?,?,?,?,?,?,?)",
                       (uid,self.owner,PRODUCT,name,write,fingerprint(code),now+600,None,now+days*86400))
        return uid,code

    def exchange(self,code):
        key=secrets.token_urlsafe(32)
        with self.db() as db:
            n=db.execute("UPDATE agents SET invite=NULL,token=? WHERE owner=? AND product=? AND invite=? AND until>?",
                (fingerprint(key),self.owner,PRODUCT,fingerprint(code),self.clock())).rowcount
            if n!=1: raise PermissionError()
        return key

    def revoke(self,uid):
        with self.db() as db:
            db.execute("DELETE FROM agents WHERE owner=? AND product=? AND id=?",(self.owner,PRODUCT,uid))

    def handle(self,method,path,auth,body):
        if method=="GET" and path=="/invite":
            return {"product":PRODUCT,"exchange":"POST /exchange with JSON code within 10 minutes"}
        if method=="POST" and path=="/exchange": return {"access_token":self.exchange(body["code"])}
        if not auth.startswith("Bearer "): raise PermissionError()
        with self.db() as db:
            row=db.execute("SELECT id,can_request FROM agents WHERE owner=? AND product=? AND token=? AND expiry>?",
                (self.owner,PRODUCT,fingerprint(auth[7:]),self.clock())).fetchone()
        if not row: raise PermissionError()
        uid,write=row
        if path=="/openapi.json" and method=="GET":
            return schema(write)
        mcp=path=="/mcp"
        a.check(method=="POST")
        req=body if mcp else {"id":1,"method":"tools/call","params":{"name":path.removeprefix("/tools/"),"arguments":body}}
        if req["method"]=="tools/call":
            params=dict(req["params"])
            args=dict(params.get("arguments",{}))
            if params["name"]=="request_save" and not write: raise PermissionError()
            if params["name"]=="get_command_results":
                if not a.valid(args["commandId"]).startswith("api-"+uid+"-"): raise PermissionError()
            else:
                requested=a.valid(args.get("id",secrets.token_hex(12)))
                args["id"]="api-"+uid+"-"+fingerprint(requested)[:32]
            params["arguments"]=args
            req=dict(req,params=params)
        result=a.rpc(req,write,remote=True)
        return {"jsonrpc":"2.0","id":req.get("id"),"result":result} if mcp else json.loads(result["content"][0]["text"])

    def __call__(self,env,start_response):
        status="200 OK"
        try:
            a.check(env["wsgi.url_scheme"]=="https")
            size=int(env.get("CONTENT_LENGTH") or 0)
            a.check(0<=size<=65536)
            data=self.handle(env["REQUEST_METHOD"],env["PATH_INFO"],env.get("HTTP_AUTHORIZATION",""),
                             json.loads(env["wsgi.input"].read(size) or b"{}"))
        except PermissionError: status,data="403 Forbidden",{"error":"denied"}
        except Exception: status,data="400 Bad Request",{"error":"invalid_request"}
        start_response(status,[("Content-Type","application/json"),("Cache-Control","no-store")])
        return [json.dumps(data).encode()]

def schema(write):
    tools=a.rpc({"method":"tools/list"},write)["tools"]
    paths={"/tools/"+t["name"]:{"post":{"operationId":t["name"],"description":t["description"],
        "requestBody":{"required":True,"content":{"application/json":{"schema":t["inputSchema"]}}},
        "responses":{"200":{"description":"Local result"},"403":{"description":"Permission denied"}}}} for t in tools}
    return {"openapi":"3.1.0","info":{"title":"BOKKI Chart test","version":"1.0"},
            "components":{"securitySchemes":{"agent":{"type":"http","scheme":"bearer"}}},
            "security":[{"agent":[]}],"paths":paths}


def permitted(job):
    # Only a local owner-created database can authorize a live request.
    path=a.ROOT/"agents.sqlite"
    if not path.is_file() or path.is_symlink(): return False
    with sqlite3.connect(path) as db:
        return bool(db.execute("SELECT 1 FROM agents WHERE id=? AND product=? AND can_request=1 AND token IS NOT NULL AND expiry>?",
            (job.split("-")[1],PRODUCT,time.time())).fetchone())
