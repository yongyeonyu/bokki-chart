import concurrent.futures, io, json, pathlib, shutil, sys, tempfile

with tempfile.TemporaryDirectory(dir=sys.argv[1]) as tmp:
    d=pathlib.Path(tmp)
    for f in ("gateway.py","agent.py"): shutil.copyfile(pathlib.Path(__file__).with_name(f),d/f)
    for f in ("LookSensors.json","LookPalette.json"): shutil.copyfile(pathlib.Path("BOKKIColor/Resources")/f,d/f)
    sys.path.insert(0,tmp)
    from gateway import Gateway
    now=[0]
    g=Gateway("owner",d/"test.db",lambda:now[0])
    def denied(fn,*args):
        try: fn(*args)
        except PermissionError: return
        raise AssertionError()
    uid,code=g.invite("Pickle")
    assert g.handle("GET","/invite","",{})["product"]=="com.bokki.checker"
    def attempt(i):
        try: return g.exchange(code)
        except PermissionError: return None
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        keys=[k for k in pool.map(attempt,range(4)) if k]
    assert len(keys)==1
    auth="Bearer "+keys[0]
    request=("POST","/tools/list_looks",auth,{"id":"one"})
    result=g.handle(*request)
    assert len(result["looks"])==57 and result==g.handle(*request)
    denied(g.handle,"POST","/tools/request_save",auth,{})
    denied(Gateway("other",d/"test.db").handle,*request)
    assert len(g.handle("GET","/openapi.json",auth,{})["paths"])==8
    m={"method":"tools/list","id":1}
    assert len(g.handle("POST","/mcp",auth,m)["result"]["tools"])==8
    _,code2=g.invite("Writer",True)
    writer="Bearer "+g.exchange(code2)
    denied(g.handle,"POST","/tools/get_command_results",writer,{"commandId":result["id"]})
    body=json.dumps({"method":"tools/call","params":{"name":"request_save","arguments":{}},"id":2}).encode()
    status=[]
    reply=g({"REQUEST_METHOD":"POST","wsgi.url_scheme":"https","PATH_INFO":"/mcp","HTTP_AUTHORIZATION":writer,
             "CONTENT_LENGTH":str(len(body)),"wsgi.input":io.BytesIO(body)},lambda s,h:status.append(s))
    assert status==["200 OK"] and not json.loads(reply[0])["result"]["isError"]
    _,code=g.invite("Rotated",agent_id=uid)
    denied(g.handle,*request)
    new="Bearer "+g.exchange(code)
    g.revoke(uid)
    denied(g.handle,"POST","/mcp",new,m)
    _,code=g.invite("Expired")
    now[0]=601
    denied(g.exchange,code)
    now[0]=86401
    denied(g.handle,"POST","/mcp",writer,m)
    print("PASS WSGI, REST, MCP, scopes, replay, cross-owner, cross-agent, concurrent exchange, expiry, rotation, revocation")
