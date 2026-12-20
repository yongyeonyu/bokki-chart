"""Generate an opt-in user agent manifest and a local MCP configuration."""
import json, pathlib, plistlib, sys
root=pathlib.Path(sys.argv[1]).resolve()
assert root.is_dir() and (root/'engine').is_file()
label="com.bokki.chart.test"
manifest=dict(Label=label,ProgramArguments=[sys.executable,"-B",str(root/"room.py")],
              StartInterval=300,RunAtLoad=True,ProcessType="Background",Umask=0o077)
(root/(label+".plist")).write_bytes(plistlib.dumps(manifest))
(root/"mcp.json").write_text(json.dumps({"mcpServers":{"bokki-chart-test":{
    "command":sys.executable,"args":["-B",str(root/"agent.py"),"mcp","--request-save"]}}},indent=2))
