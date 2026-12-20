"""Build an offline comparison from the unmodified PNG outputs of main.swift."""
from pathlib import Path
from base64 import b64encode
from html import escape

import os
root = Path(os.environ.get("CHART_CHECK_DIR","build/five"))
rows = (root / "output.log").read_text().splitlines()
assert rows[-1] == "PASS"
records = [row.split() for row in rows if " level " in row]
cities = ["Otaru","Jeonju","Rome","Tokyo","Seoul"]
assert len(records) in (120,440)
for city in cities:
    assert len({(r[1],r[3]) for r in records if r[0]==city}) == len(records)//len(cities)
def image(name, key):
    return "data:image/png;base64," + b64encode((root / f"{name}{key}.png").read_bytes()).decode()
html = """<!doctype html><html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Adaptive · 5개 도시 미리보기 비교</title>
<style>
body{background:#17191c;color:#fafafa;max-width:1080px;margin:auto;padding:24px;font:16px/1.6 system-ui}
p{color:#ccd1d8}small{color:#9dd9b9}section{display:grid;gap:14px;grid-template-columns:repeat(3,1fr)}
img{width:100%;border-radius:6px;display:block;margin-top:6px}button{border:1px solid #9fa7ad;background:#272b30;color:white;padding:10px 15px;margin:5px;border-radius:8px;font:inherit}
button[aria-pressed=true]{background:#b9f4d5;color:#182a22}
table{border-collapse:collapse;width:100%;font-size:14px}td,th{padding:8px;text-align:right;border-bottom:1px solid #353a40}td:first-child,th:first-child{text-align:left}
@media(max-width:680px){section{grid-template-columns:1fr}body{padding:12px}td,th{padding:4px}}
</style>
<small>BOKKI CHART &nbsp; / &nbsp; ADAPTIVE &nbsp; · &nbsp; SDR</small>
<h1>같은 24색, 다른 주변 밝기</h1>
<p>강도 8/10으로 계산한 결과입니다. 양쪽 배경에서 같은 색 패치가 어떻게 달라지는지 비교하세요. CAM은 공용 보정 엔진의 직접 출력이고 Chart는 앱의 사진 미리보기 출력입니다.</p>
<nav id="cities"></nav>
<div id="scenes"><button aria-pressed="true" onclick="showScene(0)">어두운 배경</button>
<button aria-pressed="false" onclick="showScene(1)">밝은 배경</button></div>
"""
for city in cities:
    html += f'<article data-city="{city}"><h2>{city}</h2>'
    for key in [-1,-2]:
        html += '<section>'
        for name,label in [('Standard','Chart 기본 룩'),('Chart','Chart 적응형'),('CAM','CAM 적응형')]:
            html += f'<div>{label}<img alt="{city} {label}" src="{image(city+"-"+name,key)}"></div>'
        html += '</section>'
    html += """<h3>Chart와 CAM의 적응형 RGB 차이</h3>
<p>8비트 Display P3 채널별 절대 차이입니다. 95%는 95번째 백분위수입니다. 합성 표본 기준이며 실제 촬영과 영상 압축, 얼굴 보호, HDR은 포함하지 않습니다.</p>
<table><tr><th>표본</th><th>강도</th><th>평균</th><th>95%</th><th>최대</th></tr>"""
    for row in records:
        if row[0] != city:
            continue
        key = row[1]
        label = {'-1':'어두운 차트','-2':'밝은 차트','70':'회색 70','222':'회색 222'}.get(key, '그라데이션 '+key)
        html += '<tr>'+''.join('<td>'+escape(v)+'</td>' for v in [label,row[3],f'{float(row[5]):.3f}',row[7],row[9]])+'</tr>'
    html += '</table></article>'
html += """<script>
const pages=Array.from(document.querySelectorAll('article'))
const nav=document.querySelector('#cities')
pages.forEach((page,i)=>{
 const b=document.createElement('button')
 b.textContent=page.dataset.city
 b.onclick=()=>pages.forEach((p,j)=>{
  p.hidden=i!==j
  nav.children[j].setAttribute('aria-pressed',i===j)
 })
 nav.appendChild(b)
})
function showScene(n){
 pages.forEach(page=>page.querySelectorAll('section').forEach((s,i)=>s.style.display=n===i?'grid':'none'))
 document.querySelectorAll('#scenes button').forEach((s,i)=>s.setAttribute('aria-pressed',n===i))
}
nav.firstChild.click()
showScene(0)
</script></html>"""
(root/'FiveLooks.html').write_text(html)
