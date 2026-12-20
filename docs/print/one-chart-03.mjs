import fs from 'node:fs'
import {deflateSync,crc32} from 'node:zlib'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
const icc=fs.readFileSync('/System/Library/ColorSync/Profiles/sRGB Profile.icc')
const colors=[
 'DB493F','E6B637','49AB66','31ADBC','5363CF',
 '353535','565656','767676','AAAAAA','E9E9E9',
 '984F77','925740','E2A580','829552','73A5CE'
]

let s='0 g 0 0 842 596 re f\n0.438484252 0 0 0.438484252 0 60.6929 cm\n/C cs\n'
const fill=c=>c.match(/../g).map(x=>(parseInt(x,16)/255).toFixed(7)).join(' ')+' scn '
function pane(sx,sy,ids){
 s+='q '+sx+' 0 0 '+sy+' 960 524 cm\n'+
 '17 17 m 820 17 l 848 17 870 39 870 67 c 870 375 l 870 403 848 425 820 425 c 67 425 l 39 425 17 403 17 375 c h W n\n'
 s+=fill(colors[ids[0]])+'0 0 900 450 re f\n'
 for(let i=1;i<ids.length;i++){
 let x=ids.length===4?[0,678,485,292][i]:[0,615,370][i]
 for(let k of [14,0]){
 let a=x+k
 s+=(k?fill('000000'):fill(colors[ids[i]]))+'0 0 m '+(a-105)+' 0 l '+(a-95)+' 230 '+(a+75)+' 195 '+(a+92)+' 450 c 0 450 l h f\n'
 }
 }
 s+='Q\n'
}
pane(-1,1,[0,1,2,3])
pane(1,1,[9,8,6,5])
pane(-1,-1,[10,11,12])
pane(1,-1,[4,14,13])
function circle(r,c){
 let k=r*0.55228475
 s+='q 1 0 0 1 960 524 cm '+fill(c)+[r,0,'m',r,k,k,r,0,r,'c',-k,r,-r,k,-r,0,'c',-r,-k,-k,-r,0,-r,'c',k,-r,r,-k,r,0,'c f Q'].join(' ')+'\n'
}
circle(174,'000000');circle(149,colors[7])
for(let i=0;i<4;i++)s+=fill(i===3?'888888':'FFFFFF')+(93+i%2*25)+' '+(1027-Math.floor(i/2)*25)+' 20 20 re f\n'
for(let [x,y,z,label] of [[156,1006,46,'BOKKI Chart'],[810,1006,48,'ONE CHART'],[1701,1008,36,'OC-03'],[92,42,26,'BOKKIYAW.COM'],[681,42,26,'18% GRAY     /     sRGB     /     15 PATCHES'],[1661,42,26,'SERIES   03']])s+='q 1 g BT /F '+z+' Tf '+x+' '+y+' Td ('+label+') Tj ET Q\n'
const objs=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 841.889764 595.275591] /Resources << /Font << /F 4 0 R >> /ColorSpace << /C [/ICCBased 5 0 R] >> >> /Contents 6 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>','<< /N 3 /Length '+icc.length+' >>\nstream\n'+icc.toString('latin1')+'\nendstream','<< /Length '+s.length+' >>\nstream\n'+s+'endstream']
let pdf='%PDF-1.4\n',refs=''
objs.forEach((o,i)=>{refs+=String(pdf.length).padStart(10,'0')+' 00000 n \n';pdf+=(i+1)+' 0 obj\n'+o+'\nendobj\n'})
fs.writeFileSync('BOKKI-ONE-OC03-A4.pdf',pdf+'xref\n0 7\n0000000000 65535 f \n'+refs+'trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n'+pdf.length+'\n%%EOF\n','latin1')
