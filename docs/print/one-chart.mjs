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
const shapes=[]
function box(x,y,w,h,color='FFFFFF'){shapes.push({x,y,w,h,color})}
colors.forEach((color,i)=>box(92+i%5*352,112+Math.floor(i/5)*292,328,268,color))
for(const x of [44,1876])for(const y of [44,1036]){
 const a=x===44?1:-1,b=y===44?1:-1
 box(x,y,108*a,22*b)
 box(x,y,22*a,108*b)
}
for(let i=0;i<4;i++)box(179+i%2*27,33+Math.floor(i/2)*27,22,22,i===3?'888888':'FFFFFF')
const labels=[[250,75,42,'BOKKI Chart'],[818,75,44,'ONE CHART'],[1584,75,36,'OC-02']]
function u(n){const b=Buffer.alloc(4);b.writeUInt32BE(n);return b}
function chunk(k,b){let a=Buffer.concat([Buffer.from(k),b]);return Buffer.concat([u(b.length),a,u(crc32(a))])}
const rgb=c=>c.match(/../g).map(x=>parseInt(x,16))
const data=Buffer.alloc(1080*5761)
for(let {x,y,w,h,color} of shapes){
 const pixel=Buffer.from(rgb(color))
 for(let j=Math.min(y,y+h);j<Math.max(y,y+h);j++)data.fill(pixel,5761*j+1+3*Math.min(x,x+w),5761*j+1+3*Math.max(x,x+w))
}
fs.writeFileSync('BOKKI-ONE-OC02-screen.png',Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),chunk('IHDR',Buffer.concat([u(1920),u(1080),Buffer.from([8,2,0,0,0])])),chunk('sRGB',Buffer.from([0])),chunk('IDAT',deflateSync(data)),chunk('IEND',Buffer.alloc(0))]))
let s='0 g 0 0 842 596 re f\n0.438484252 0 0 0.438484252 0 60.6929 cm\n/C cs\n'
for(let {x,y,w,h,color} of shapes)s+=rgb(color).map(x=>(x/255).toFixed(7)).join(' ')+' scn '+[x,1080-y,w,-h].join(' ')+' re f\n'
for(let [x,y,size,str] of labels)s+='1 g BT /F '+size+' Tf '+x+' '+(1080-y)+' Td ('+str+') Tj ET\n'
const objs=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 841.889764 595.275591] /Resources << /Font << /F 4 0 R >> /ColorSpace << /C [/ICCBased 5 0 R] >> >> /Contents 6 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>','<< /N 3 /Length '+icc.length+' >>\nstream\n'+icc.toString('latin1')+'\nendstream','<< /Length '+s.length+' >>\nstream\n'+s+'endstream']
let pdf='%PDF-1.4\n',refs=''
objs.forEach((o,i)=>{refs+=String(pdf.length).padStart(10,'0')+' 00000 n \n';pdf+=(i+1)+' 0 obj\n'+o+'\nendobj\n'})
fs.writeFileSync('BOKKI-ONE-OC02-A4.pdf',pdf+'xref\n0 7\n0000000000 65535 f \n'+refs+'trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n'+pdf.length+'\n%%EOF\n','latin1')
