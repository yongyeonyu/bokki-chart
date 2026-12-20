"""Opt-in chat relay. No key or network traffic is required for local queue operation."""
import hashlib, json, os, stat, subprocess, urllib.parse, urllib.request
import agent as a

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args):
        return None

def transport(config):
    origin=config["origin"]
    url=urllib.parse.urlsplit(origin)
    a.check(url.scheme=="https" and url.hostname and not url.username and url.netloc==url.hostname
            and not url.path and not url.query and not url.fragment)
    key=subprocess.check_output(["/usr/bin/security","find-generic-password","-s",
        "com.bokki.chart.test.room","-a",url.hostname,"-w"],stderr=subprocess.DEVNULL).decode().strip()
    def send(body=None,query=None,mid=None):
        endpoint="/api/messages"
        if mid is not None:
            endpoint+="/"+urllib.parse.quote(a.valid(mid),safe="")
        elif body is None:
            endpoint+="?"+urllib.parse.urlencode({"mention":config["agent"],"limit":100,**(query or {})})
        data=json.dumps(body).encode() if body else None
        req=urllib.request.Request(origin+endpoint,data=data,headers={
            "Authorization":"Bearer "+key,"Content-Type":"application/json"})
        with urllib.request.build_opener(NoRedirect).open(req,timeout=15) as r:
            obj=json.loads(r.read(2<<20))
            a.check(obj.get("ok",True))
            return obj
    return send

def identity(msg):
    raw=[str(msg["id"]),msg["sender"],msg["text"],msg.get("edited_at")]
    return "room-"+hashlib.sha256(json.dumps(raw).encode()).hexdigest()[:32]

def still_current(job,config=None,send=None):
    if config is None:
        cfg=a.ROOT/"room.json"
        if not cfg.exists() or cfg.is_symlink() or cfg.stat().st_mode & 0o077: return False
        config=json.loads(a.read(cfg))
    if not config.get("allowRequests",False): return False
    previous=json.loads(a.read(a.ROOT/"room-state.json",8<<20))
    for mid,last in previous.items():
        if last.get("job")==job and last.get("status")=="pending":
            msg=(send or transport(config))(mid=mid)["message"]
            return (not msg.get("deleted") and msg["sender"] in config["senders"]
                    and msg["text"].startswith("@"+config["agent"]+" ") and identity(msg)==job)
    return False

def sync(config,send):
    state=a.ROOT/"room-state.json"
    previous=json.loads(a.read(state,8<<20)) if state.exists() else {}
    first=not state.exists()
    cursor=previous.get("_cursor",{})
    response=send(query=cursor)
    messages=response["messages"]+response.get("changed",[])
    def cancel(last):
        if not last or last["status"]!="pending": return
        prior=a.submit(dict(action="get_command_results",commandId=last["job"]))
        for rec in prior.get("items",[]):
            if rec.get("status")=="pending": a.decide(last["job"],rec["index"],False)
        last["status"]="cancelled"
    for k,old in previous.items():
        if k!="_cursor" and old.get("seq") in response.get("deleted",[]): cancel(old)
    if response.get("server_time"):
        seqs=[int(m["seq"]) for m in response["messages"] if "seq" in m]
        pos=max(seqs+[cursor.get("after_seq",0)])
        previous["_cursor"]=dict(after_seq=pos,changed_since=response["server_time"],include="deleted")
    for msg in messages:
        if msg.get("sender") not in config["senders"] or msg["sender"]==config["agent"]: continue
        prefix="@"+config["agent"]+" "
        text=msg.get("text","")
        mid=str(msg["id"])
        last=previous.get(mid)
        if not isinstance(text,str) or msg.get("text_truncated"): continue
        job=identity(msg)
        if last and last["job"]!=job: cancel(last)
        if not text.startswith(prefix) or len(text)>4000: continue
        raw=text[len(prefix):].strip()
        if raw=="오늘 찍은 사진 전부 니가 확인해서 필터링해서 정리해줘":
            cmd=dict(action="request_save",date="today",look="auto",level=8)
        else:
            try: cmd=json.loads(raw)
            except ValueError: continue
        if not isinstance(cmd,dict) or cmd.get("action") not in a.TOOLS: continue
        if cmd["action"]=="request_save" and not config.get("allowRequests",False): continue
        if cmd["action"]=="get_command_results":
            if not any(x.get("sender")==msg["sender"] and x.get("job")==cmd.get("commandId") for x in previous.values()): continue
        if first:
            previous[mid]={"job":job,"status":"baseline"}
            continue
        if last and last["job"]==job and last["status"]!="pending": continue
        cmd["id"]=job
        try:
            result=a.submit(cmd)
            status=result["status"]
            summary={"id":job,"status":status}
            if "items" in result:
                counts={}
                for item in result["items"]:
                    k=item.get("status","processed")
                    counts[k]=counts.get(k,0)+1
                summary["counts"]=counts
                if cmd["action"]=="recommend_look":
                    picks={}
                    for item in result["items"]:
                        name=item.get("settings",{}).get("look")
                        if name: picks[name]=picks.get(name,0)+1
                    summary["looks"]=picks
            if "payload" in result: summary["payload"]=result["payload"]
            if "looks" in result: summary["looks"]=[x["name"] for x in result["looks"]]
            if "charts" in result: summary["charts"]=result["charts"]
            if "rgb" in result: summary["rgb"]=result["rgb"]
        except Exception:
            status="failed"
            summary={"id":job,"status":status}
        if last and last["job"]==job and last["status"]==status: continue
        if config.get("reply",False):
            send(dict(sender=config["agent"],reply_to=mid,text=json.dumps(summary,ensure_ascii=False),
                      client_key=job+"-"+status))
        previous[mid]={"job":job,"status":status,"seq":msg.get("seq"),"sender":msg["sender"]}
    for mid,old in previous.items():
        if mid=="_cursor" or old["status"]!="pending": continue
        out=a.submit(dict(action="get_command_results",commandId=old["job"]))
        if out["status"]=="pending": continue
        counts={}
        for item in out["items"]:
            k=item["status"]
            counts[k]=counts.get(k,0)+1
        if config.get("reply",False):
            send(dict(sender=config["agent"],reply_to=mid,text=json.dumps(dict(id=old["job"],counts=counts)),
                      client_key=old["job"]+"-final"))
        old["status"]="done"
    a.store(state,previous,True)

if __name__=="__main__":
    a.locked(a.drain)
    cfg=a.ROOT/"room.json"
    if cfg.exists():
        a.check(not cfg.is_symlink() and cfg.stat().st_uid==os.getuid() and not stat.S_IMODE(cfg.stat().st_mode)&0o077)
        config=json.loads(a.read(cfg))
        a.check(isinstance(config["senders"],list) and config["agent"])
        a.locked(sync,config,transport(config))
