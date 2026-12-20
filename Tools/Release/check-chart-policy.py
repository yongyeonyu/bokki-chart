"""Prepare a review copy only. Requires beautifulsoup4 for the website extractor."""
from pathlib import Path
import json, re, shutil, subprocess, sys

site = Path(sys.argv[1]).resolve()
work = Path(sys.argv[2]).resolve()
if work.exists() or site in work.parents:
    raise SystemExit("Use a new folder outside the website checkout")
work.mkdir(parents=True)
source = site / "web/content"
out = work / "web/content"
out.mkdir(parents=True)
(work / "web/scripts").mkdir()
shutil.copy(site / "web/scripts/extract-docs.py", work / "web/scripts")
for name in ("pages.json", "docs.json"):
    shutil.copy(source / name, out)
patch = Path(__file__).resolve().parents[2] / "docs/store/chart-privacy-review.patch"
subprocess.run(["git", "apply", str(patch)], cwd=work, check=True)
docs=json.loads((out/'docs.json').read_text())
file=source/'pages.json'
src=file.read_text()
text=src
routes=['/ko/privacy/chart/','/privacy/chart/']
for row in json.loads(src):
 k=row['path']
 if k not in routes:continue
 ko=k==routes[0]
 body=docs[k]['body']['html']
 new=row['html']
 for pattern in ['<h2 id="summary">.*?(?=<h2 id="local-app-data">)','<p>기본 차트 이용에 가입은 필요하지 않습니다.*?</p>']:
  updated=re.search(pattern,body)[0]
  new,n=re.subn(pattern if 'summary' in pattern else '<p>BOKKI Chart는 개인정보를 수집하지 않습니다.*?</p>',lambda m:updated,new)
  assert n==1
 meta='BOKKI Chart의 기기 내 사진 처리와 PRO 구매, 선택형 AI Agents 연결 및 QR 전송에 관한 안내입니다.' if ko else 'Learn how BOKKI Chart handles photos on your device, PRO purchases, optional AI Agents connections and QR delivery.'
 for old,v in [(row['html'],new),(row['meta']['description'],meta)]:
  old=json.dumps(old,ensure_ascii=False); assert text.count(old)==1
  text=text.replace(old,json.dumps(v,ensure_ascii=False))
 (work/('ko.html' if ko else 'en.html')).write_text('<!doctype html><meta charset=utf-8><style>body{max-width:760px;margin:40px auto;font:18px/1.7 system-ui;padding:16px}aside{background:#eee;padding:16px}</style><aside>1.1.1 · 검토용 초안 · 시행일 미확정</aside>'+body)
(out/'pages.json').write_text(text)
subprocess.run([sys.executable,'web/scripts/extract-docs.py'],cwd=work,check=True)
generated=json.loads((out/'docs.json').read_text())
for k in routes:
 assert docs[k]==generated[k],k
 print('MATCH',k)
orig=json.loads((source/'docs.json').read_text())
assert set(k for k in docs if docs[k]!=orig[k])==set(routes)
assert [s['path'] for s,t in zip(json.loads(src),json.loads(text)) if s!=t]==routes
(out/"docs.json").write_text(json.dumps(docs, ensure_ascii=False, indent=1)+"\n")
print("Verified both Chart pages. Review copy only:", work)
