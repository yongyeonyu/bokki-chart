"""Local test broker. No network listener, shell commands, Photos, or caller-selected directories."""
import base64, datetime, fcntl, hashlib, json, os, re, secrets, stat, subprocess, sys, tempfile
from pathlib import Path

os.umask(0o077)
BASE = Path(__file__).resolve().parent
ROOT = BASE / "Test"
PHOTOS, INBOX, RESULTS, REVIEW = [ROOT / n for n in ("Photos", "inbox", "results", "review")]
for folder in (ROOT, PHOTOS, INBOX, RESULTS, REVIEW):
    folder.mkdir(mode=0o700, exist_ok=True)
    if folder.is_symlink() or folder.stat().st_uid != os.getuid():
        raise PermissionError("Unsafe working directory")
LOOKS = json.loads((BASE / "LookPalette.json").read_text())
SENSORS = json.loads((BASE / "LookSensors.json").read_text())
ADAPTIVE = {"Seoul", "Otaru", "Jeonju", "Rome", "Tokyo"}
slug = lambda s: s.lower().replace(" ", "_")
SUFFIXES = tuple("_"+slug(x["name"]) for x in LOOKS)
TOOLS = {
    "list_looks":"List available Chart looks and strengths",
    "list_charts":"List bundled reference charts",
    "get_chart":"Read reference patches by chart id",
    "get_palette":"Get 24 Display P3 samples for a look and level",
    "create_qr":"Generate a local Chart QR and return its payload",
    "recommend_look":"Recommend looks using local brightness and colour only",
    "preview_look":"Generate local previews without transmitting images",
    "request_save":"Stage local previews for human approval. Does not save automatically",
    "get_command_results":"Check a command by commandId"
}
FIELDS = {"look":{"type":"string"}, "level":{"type":"integer","minimum":0,"maximum":10},
          "adaptive":{"type":"boolean"}, "sensor":{"enum":["3200-5500","200-2800","200-9000"]},
          "date":{"type":"string","description":"today or YYYY-MM-DD, local capture date"},
          "camera":{"enum":["P3","A6"]},"profile":{"enum":["N","M"]},"chart":{"type":"string"},
          "commandId":{"type":"string"},"id":{"type":"string"}}
PARAMS = {"list_looks":"","list_charts":"","get_chart":"chart","get_palette":"look level sensor",
          "create_qr":"look level adaptive camera profile","recommend_look":"date",
          "preview_look":"date look level adaptive sensor","request_save":"date look level adaptive sensor",
          "get_command_results":"commandId"}

def check(ok):
    if not ok: raise ValueError("invalid or unsupported request")

def valid(s):
    check(isinstance(s,str) and re.fullmatch(r"[A-Za-z0-9_-]{1,80}",s))
    return s

def read(path, limit=65536):
    with os.fdopen(os.open(path,os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK),"rb") as f:
        st=os.fstat(f.fileno())
        check(stat.S_ISREG(st.st_mode) and st.st_nlink==1 and st.st_size<=limit)
        data=f.read(limit+1)
        check(len(data)<=limit)
        return data

def atomic(path, data, replace=False):
    fd,tmp=tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd,"wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if replace: os.replace(tmp,path)
        else: os.link(tmp,path)
    finally: Path(tmp).unlink(missing_ok=True)

def store(path,obj,replace=False):
    atomic(path,json.dumps(obj,ensure_ascii=False).encode(),replace)

def native(action, data=b"", **kw):
    p=subprocess.run([BASE/"engine", json.dumps(dict(kw,action=action))],input=data,
                     capture_output=True,timeout=120)
    if p.returncode: raise ValueError("unsupported input or render failure")
    return p.stdout if action in ("preview","filter") else json.loads(p.stdout)

def digest(data): return hashlib.sha256(data).hexdigest()

def render_version():
    # Recheck executable and tables at approval. Rendering changes require a new preview.
    h=hashlib.sha256()
    for name in ("engine","LookPalette.json","AdaptiveFormula.plist","LookPreview.plist","LookSensorPreview.plist"):
        with (BASE/name).open("rb") as f:
            for chunk in iter(lambda: f.read(1<<20),b""): h.update(chunk)
    return h.hexdigest()

def photos(q,job):
    date=q.get("date","today")
    date=datetime.date.today() if date=="today" else datetime.date.fromisoformat(date)
    version=None
    items=[]
    for path in sorted(PHOTOS.iterdir()):
        if path.name.startswith(".") or path.suffix.lower() not in (".jpg",".jpeg",".heic",".png") or path.stem.lower().endswith(SUFFIXES): continue
        try:
            if q["action"]=="request_save" and version is None: version=render_version()
            data=read(path,128<<20)
            info=native("inspect",data,look=q.get("look","auto"))
            shot=info["capture"]
            day=datetime.datetime.strptime(shot[:10],"%Y:%m:%d").date() if shot else datetime.date.fromtimestamp(path.stat().st_birthtime)
            if day!=date: continue
            city=info["look"]
            args={k:q[k] for k in ("level","adaptive","sensor") if k in q}
            args.update(look=city,level=q.get("level",8))
            args.setdefault("adaptive",city in ADAPTIVE and args["level"]>0 and "sensor" not in args)
            record={"captureDay":date.isoformat(),"faceProtection":False,"output":"JPEG","index":len(items),"settings":args,"brightness":round(info["brightness"],3),
                    "dateSource":"EXIF" if shot else "fileCreation"}
            if q["action"]!="recommend_look":
                preview=native("preview",data,**args)
                prefix=job+"-"+str(len(items))
                atomic(REVIEW/(prefix+".jpg"),preview)
                if q["action"]=="request_save":
                    plan=dict(version=version,source=path.name,sha=digest(data),preview=digest(preview),settings=args)
                    store(REVIEW/(prefix+".json"),plan)
                    record["reviewHash"]=digest(json.dumps(plan,sort_keys=True).encode())
                    record["status"]="pending"
            items.append(record)
        except (OSError,ValueError,subprocess.TimeoutExpired):
            items.append({"index":len(items),"status":"skipped"})
    return {"items":items,"status":"pending" if any(i.get("status")=="pending" for i in items) else "done"}

def execute(q,job):
    a=q["action"]
    if a=="filter": a=q["action"]="request_save"
    check(a in TOOLS and not set(q)-set(PARAMS[a].split())-{"action","format","version","id"})
    check(q.get("format","bokki-command")=="bokki-command" and q.get("version",1)==1)
    check(type(q.get("level",8)) is int and 0<=q.get("level",8)<=10 and type(q.get("adaptive",True)) is bool)
    for k in ("sensor","profile","camera"):
        if k in q: check(q[k] in FIELDS[k]["enum"])
    if a=="get_command_results":
        return json.loads(read(RESULTS/(valid(q["commandId"])+".json"),16<<20))
    if a=="list_looks":
        return {"levels":[0,10],"looks":[dict(id=x["id"],name=x["name"],adaptive=x["name"] in ADAPTIVE) for x in LOOKS]}
    charts={f.stem:f for f in (BASE/"Charts").glob("*.json")}
    if a=="list_charts": return {"charts":sorted(charts)}
    if a=="get_chart": return json.loads(charts[q["chart"]].read_text())
    name=q.get("look","auto")
    if name!="auto" or a in ("create_qr","get_palette"):
        x=next((x for x in LOOKS if name==x["id"] or name.lower()==x["name"].lower()),None)
        check(x is not None)
        q["look"]=x["name"]
        if a=="get_palette":
            grid=SENSORS[x["id"]+"@"+q["sensor"]] if "sensor" in q else x["levels"]
            return {"space":"Display P3","rgb":[f"{c:06X}" for c in grid[q.get("level",8)]]}
        if a=="create_qr":
            data=native("qr",**{k:q[k] for k in PARAMS[a].split() if k in q})
            atomic(REVIEW/(job+".png"),base64.b64decode(data["png"]))
            return {"payload":data["payload"]}
    return photos(q,job)

def submit(q,forced=None):
    job=valid(q.get("id",forced or secrets.token_hex(12)))
    check(not forced or forced==job)
    if q.get("action")=="get_command_results": return execute(q,job)
    path=RESULTS/(job+".json")
    token=digest(json.dumps(q,sort_keys=True).encode())
    if path.exists():
        old=json.loads(read(path,16<<20))
        check(old["hash"]==token)
        return old
    try: out=execute(dict(q),job)
    except Exception: out={"status":"failed"}
    out.update(id=job,hash=token,status=out.get("status","done"))
    store(path,out)
    return out

def decide(job,index,approve,expected=None):
    # Accessible only from a separate local reviewer, never an MCP or queue action.
    path=RESULTS/(valid(job)+".json")
    out=json.loads(read(path,16<<20))
    check(index>=0)
    rec=out["items"][index]
    check(rec["status"]=="pending" and (expected is None or expected==rec["reviewHash"]))
    prefix=job+"-"+str(index)
    plan=json.loads(read(REVIEW/(prefix+".json")))
    check(rec["reviewHash"]==digest(json.dumps(plan,sort_keys=True).encode()))
    check(plan["source"]==Path(plan["source"]).name and rec["settings"]==plan["settings"])
    src=PHOTOS/plan["source"]
    dest=PHOTOS/(src.stem+"_"+slug(rec["settings"]["look"])+".jpg")
    check(dest.parent==PHOTOS)
    if approve:
        try:
            def authorized():
                if job.startswith("room-"):
                    import room
                    return room.still_current(job)
                if job.startswith("api-"):
                    from gateway import permitted
                    return permitted(job)
                return True
            check(authorized() and plan.get("version")==render_version())
            data=read(src,128<<20)
            check(digest(data)==plan["sha"] and digest(read(REVIEW/(prefix+".jpg"),8<<20))==plan["preview"])
            rendered=native("filter",data,**rec["settings"])
            check(digest(read(src,128<<20))==plan["sha"])
            check(authorized() and plan["version"]==render_version())
            atomic(dest,rendered)
            rec["status"]="saved"
        except FileExistsError: rec["status"]="exists"
        except (OSError,subprocess.TimeoutExpired): return "retry"
        except Exception: rec["status"]="failed"
    else: rec["status"]="rejected"
    if not any(i.get("status")=="pending" for i in out["items"]): out["status"]="done"
    store(path,out,True)
    return rec["status"]

def locked(fn,*args):
    with (ROOT/".lock").open("a") as f:
        fcntl.flock(f,fcntl.LOCK_EX)
        return fn(*args)

def drain():
    for path in sorted(INBOX.glob("*.json")):
        try:
            job=valid(path.stem)
            if job.startswith(("room-","api-")) or (RESULTS/path.name).exists(): continue
            try: submit(json.loads(read(path)),job)
            except Exception: store(RESULTS/path.name,dict(id=job,status="failed"))
        except (ValueError,OSError): continue

def rpc(req,write,*,remote=False):
    method=req["method"]
    if method=="initialize":
        version=req.get("params",{}).get("protocolVersion")
        return {"protocolVersion":version if version in ("2024-11-05","2025-03-26","2025-06-18","2025-11-25") else "2025-06-18","capabilities":{"tools":{}},"serverInfo":{"name":"bokki-chart","version":"1.0"}}
    if method=="ping": return {}
    available={n:d for n,d in TOOLS.items() if write or n!="request_save"}
    if method=="tools/list":
        return {"tools":[{"name":n,"description":d,"inputSchema":{"type":"object","additionalProperties":False,
            "properties":{k:FIELDS[k] for k in PARAMS[n].split()+["id"]},
            "required":[k for k in ("chart","commandId","look") if k in PARAMS[n].split() and n in ("create_qr","get_palette","get_chart","get_command_results")]}} for n,d in available.items()]}
    check(method=="tools/call")
    p=req["params"]
    check(p["name"] in available)
    args=p.get("arguments",{})
    if not remote:
        for k in ("commandId","id"):
            if k in args: check(not valid(args[k]).startswith(("api-","room-")))
    out=locked(submit,dict(args,action=p["name"]))
    for item in out.get("items",[]): item.pop("reviewHash",None)
    out.pop("hash",None)
    return {"content":[{"type":"text","text":json.dumps(out,ensure_ascii=False)}],"isError":out["status"]=="failed"}

def review_page(job,batch):
    from html import escape
    rows=[]
    valid(job)
    for rec in batch:
        i=rec["index"]
        prefix=job+"-"+str(i)
        plan=json.loads(read(REVIEW/(prefix+".json")))
        check(rec["reviewHash"]==digest(json.dumps(plan,sort_keys=True).encode()))
        check(plan["source"]==Path(plan["source"]).name and rec["settings"]==plan["settings"])
        data=read(PHOTOS/plan["source"],128<<20)
        after=read(REVIEW/(prefix+".jpg"),8<<20)
        check(digest(data)==plan["sha"] and digest(after)==plan["preview"])
        before=native("preview",data,level=0,look="Seoul",adaptive=False)
        opts=plan["settings"]
        name=Path(plan["source"]).stem+"_"+slug(opts["look"])+".jpg"
        mode="적응형" if opts["adaptive"] else "기본"
        rows.append(f'<article><b>{i+1} · {escape(opts["look"])} {opts["level"]}/10 · {mode}</b>'
                    f'<p>{escape(plan["source"])} → {escape(name)}</p>')
        for label,pic in [("원본",before),("보정 미리보기",after)]:
            rows.append(f'<figure><img alt="{label}" src="data:image/jpeg;base64,{base64.b64encode(pic).decode()}"><figcaption>{label}</figcaption></figure>')
        rows.append("</article>")
    head="""<!doctype html><html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BOKKI Chart · 저장 전 확인</title><style>
body{margin:24px auto;max-width:950px;padding:0 20px;background:#17191c;color:#fff;font:16px/1.55 system-ui}
figure{display:inline-block;width:48%;vertical-align:top;margin:0 2% 0 0}img{width:100%;border-radius:9px}
p,figcaption{color:#bdc4cd;overflow-wrap:anywhere}b{color:#98eed3}article{border-top:1px solid #545859;padding:24px 0}
</style><small>BOKKI CHART &nbsp; / &nbsp; NORMAL SDR</small><h1>저장 전 확인</h1>
<p>원본은 유지합니다. 승인한 사진만 같은 폴더에 JPEG로 저장하며, 이미 있는 파일은 건너뜁니다.</p>"""
    page=REVIEW/(job+"-review.html")
    atomic(page,(head+"".join(rows)+"</html>").encode(),True)
    return page

if __name__=="__main__":
    if sys.argv[1:]==["drain"]: locked(drain)
    elif sys.argv[1:]==["review"]:
        for p in sorted(RESULTS.glob("*.json")):
            try:
                out=json.loads(read(p,16<<20))
                batch=[item for item in out.get("items",[]) if item.get("status")=="pending"]
                if not batch: continue
                page=review_page(p.stem,batch)
            except (ValueError, OSError, KeyError, TypeError, AttributeError, subprocess.SubprocessError):
                print("이 요청을 확인할 수 없어 보류했습니다. 미리보기를 다시 요청하세요.")
                continue
            subprocess.run(["/usr/bin/qlmanage","-p",page],check=True)
            print(f"{p.stem} · {len(batch)}장 · 원본 유지 · JPEG 사본")
            answer=input("저장할 번호를 공백으로 구분하세요. 전체 저장 save-all / 전체 거절 reject / 보류 Enter > ").strip()
            if not answer: continue
            selected={str(rec["index"]+1) for rec in batch}
            if answer not in ("save-all","reject"):
                numbers=set(answer.split())
                if not numbers <= selected:
                    print("번호가 잘못되어 보류했습니다.")
                    continue
                selected=numbers
            for rec in batch:
                if str(rec["index"]+1) in selected:
                    print(rec["index"]+1,locked(decide,p.stem,rec["index"],answer!="reject",rec["reviewHash"]))
    elif sys.argv[1:] in (["mcp"],["mcp","--request-save"]):
        for line in sys.stdin:
            req={}
            try:
                req=json.loads(line)
                if "id" not in req: continue
                reply={"result":rpc(req,"--request-save" in sys.argv)}
            except Exception: reply={"error":{"code":-32602,"message":"Unavailable tool or invalid request"}}
            print(json.dumps({"jsonrpc":"2.0","id":req.get("id") if isinstance(req,dict) else None,**reply}),flush=True)
    else: sys.exit("Use drain, review or mcp [--request-save]")
