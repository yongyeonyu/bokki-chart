"""Use a fresh synthetic workspace for every run, never the active queue."""
import json, os, shutil, subprocess, sys, tempfile, time
from pathlib import Path
base=Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(dir=base) as tmp:
    d=Path(tmp)
    for f in ("agent.py","engine","LookPalette.json","LookSensors.json","LookPreview.plist","LookSensorPreview.plist","AdaptiveFormula.plist"):
        shutil.copyfile(base/f,d/f)
    shutil.copytree(base/"Charts",d/"Charts")
    (d/"engine").chmod(0o700)
    sys.path.insert(0,tmp)
    import agent as a
    src=a.PHOTOS/"IMG001.jpg"
    subprocess.run(["sips","-s","format","jpeg",sys.argv[2],"--out",src],check=True)
    stamp=src.stat().st_mtime
    before=src.read_bytes()
    assert len(a.submit(dict(action="list_looks"))["looks"])==57
    assert len(a.submit(dict(action="list_charts"))["charts"])==8
    assert len(a.submit(dict(action="get_chart",chart="cc24_after2014"))["patches"])==24
    for name in sorted(a.ADAPTIVE):
        for cam in ["P3","A6"]:
            q=a.submit(dict(action="create_qr",look=name,camera=cam))
            assert q["payload"].startswith("BOKKI:2:"+cam+":N:8:")
        assert len(a.submit(dict(action="get_palette",look=name))["rgb"])==24
        assert a.native("preview",before,look=name,level=8,adaptive=True).startswith(b"\xff\xd8")
    assert a.submit(dict(action="create_qr",look="Rome",profile="M"))["payload"].startswith("BOKKI:1:")
    assert a.submit(dict(action="recommend_look"))["items"][0]["settings"]["look"] in a.ADAPTIVE
    assert a.submit(dict(action="preview_look",date="2000-01-01"))["items"]==[]
    q=dict(action="request_save",look="Seoul",level=8,adaptive=True)
    a.store(a.INBOX/"job.json",q)
    a.drain()
    dest=a.PHOTOS/"IMG001_seoul.jpg"
    assert not dest.exists()
    assert a.submit(dict(action="get_command_results",commandId="job"))["status"]=="pending"
    pending=a.submit(dict(action="get_command_results",commandId="job"))["items"]
    assert "IMG001_seoul.jpg" in a.review_page("job",pending).read_text()
    try: a.decide("job",0,True,"stale")
    except ValueError: pass
    else: raise AssertionError("stale review")
    assert not dest.exists()
    assert a.decide("job",0,True,pending[0]["reviewHash"])=="saved"
    assert src.stat().st_mtime==stamp and src.read_bytes()==before
    assert abs(dest.stat().st_mtime-time.time())<10 and dest.read_bytes()!=before
    a.drain()
    assert a.submit(dict(q,id="again"))["status"]=="pending"
    assert a.decide("again",0,True)=="exists"
    assert a.submit(dict(q,id="decline"))["status"]=="pending"
    assert a.decide("decline",0,False)=="rejected"
    assert a.submit(dict(q,id="changed",look="Rome"))["status"]=="pending"
    src.write_bytes(before+b"x")
    assert a.decide("changed",0,True)=="failed"
    assert not (a.PHOTOS/"IMG001_rome.jpg").exists()
    src.write_bytes(before)
    assert a.submit(dict(q,id="lutnew",look="Tokyo"))["status"]=="pending"
    table=d/"AdaptiveFormula.plist"
    saved=table.read_bytes()
    table.write_bytes(saved+b"x")
    assert a.decide("lutnew",0,True)=="failed"
    table.write_bytes(saved)
    assert not (a.PHOTOS/"IMG001_tokyo.jpg").exists()
    assert a.submit(dict(action="approve"))["status"]=="failed"
    assert a.submit(dict(q,folder="/"))["status"]=="failed"
    for mode,n in [([],8),(["--request-save"],9)]:
        reqs=[{"jsonrpc":"2.0","method":m,"id":i} for i,m in enumerate(["initialize","tools/list","tools/call"])]
        reqs[-1]["params"]={"name":"request_save","arguments":{"date":"2000-01-01"}}
        proc=subprocess.run([sys.executable,"-B",d/"agent.py","mcp",*mode],input="".join(json.dumps(r)+"\n" for r in reqs),text=True,capture_output=True,check=True)
        replies=[json.loads(l) for l in proc.stdout.splitlines()]
        assert len(replies[1]["result"]["tools"])==n
        assert ("error" in replies[2])==bool(not mode)
    print("PASS Chart, QR, preview, recommendation, human approval, duplicate, refusal, mutation, local MCP")
    shutil.copyfile(base/"room.py",d/"room.py")
    import room
    config=dict(agent="Chart",senders=["Pickle"],allowRequests=True,reply=True)
    messages=[dict(sender="Pickle",id="1",text='@Chart {"action":"list_charts"}')]
    replies=[]
    def fake(body=None,query=None):
        if body: replies.append(body)
        else: return {"messages":messages}
    room.sync(config,fake)
    assert not replies
    messages.extend([dict(sender="unknown",id="2",text=messages[0]["text"]),
        dict(sender="Pickle",id="3",seq=3,text='@Chart {"action":"request_save","look":"Rome"}')])
    room.sync(config,fake)
    room.sync(config,fake)
    assert len(replies)==1 and replies[0]["reply_to"]=="3"
    prev=json.loads(replies[0]["text"])["id"]
    assert "IMG001" not in str(replies)
    assert room.still_current(prev,config,lambda mid:{"message":messages[-1]})
    assert not room.still_current(prev,config,lambda mid:{"message":dict(messages[-1],sender="other")})
    assert not room.still_current(prev,config,lambda mid:{"message":dict(messages[-1],deleted=True)})
    messages[-1]["text"]='@Chart {"action":"request_save","look":"Tokyo"}'
    assert not room.still_current(prev,config,lambda mid:{"message":messages[-1]})
    room.sync(config,fake)
    assert len(replies)==2
    assert a.submit(dict(action="get_command_results",commandId=prev))["items"][0]["status"]=="rejected"
    current=json.loads(replies[-1]["text"])["id"]
    room.sync(config,lambda **kw: {"messages":[],"deleted":[3]})
    assert a.submit(dict(action="get_command_results",commandId=current))["items"][0]["status"]=="rejected"
    print("PASS simulated room, baseline, sender, replay, modification, redaction")
