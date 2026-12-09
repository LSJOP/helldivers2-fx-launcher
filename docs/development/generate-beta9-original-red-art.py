# Independently drawn for the project's red theme. Writes no files by default.
import argparse
import random, math
from pathlib import Path
parser = argparse.ArgumentParser(description="Generate the original Beta.9 artwork SVGs")
parser.add_argument("--output", type=Path, required=True)
OUT = parser.parse_args().output
OUT.mkdir(parents=True, exist_ok=True)
def build(kind,w,h,seed):
 R=random.Random(seed); a=[]
 def add(s):a.append(s)
 def path(d,c,extra=''): add(f'<path d="{d}" fill="{c}" {extra}/>')
 def rect(x,y,w,h,c,extra=''): add(f'<rect x="{x:.2f}" y="{y:.2f}" width="{w:.2f}" height="{h:.2f}" fill="{c}" {extra}/>')
 def ellipse(x,y,rx,ry,c,extra=''): add(f'<ellipse cx="{x:.2f}" cy="{y:.2f}" rx="{rx:.2f}" ry="{ry:.2f}" fill="{c}" {extra}/>')
 def line(x,y,x2,y2,c,sw,op): add(f'<line x1="{x:.2f}" y1="{y:.2f}" x2="{x2:.2f}" y2="{y2:.2f}" stroke="{c}" stroke-width="{sw:.2f}" opacity="{op:.2f}"/>')
 def poly(pts,c,extra=''):add(f'<polygon points="{" ".join(f"{x:.1f},{y:.1f}" for x,y in pts)}" fill="{c}" {extra}/>')
 def body(x,y,s,k=0):
  add(f'<g transform="translate({x} {y}) scale({s}) rotate({k})">')
  path('M-210 -6 -151 -35 -74 -49 -45 -43 -20 -72 39 -75 75 -50 145 -49 218 -9 177 6 126 10 112 25 66 29 32 44 -49 47 -59 37 -113 33 -171 15Z','#141014','stroke="#68322d" stroke-width="1.6"')
  path('M-207 -6 -151 -35 -73 -49 -45 -43 -20 -72 40 -75 75 -50 145 -49 218 -9 133 -18 78 -31 50 -34 -76 -29 -125 -13Z','#2a1b21')
  path('M-42 -43 -20 -72 39 -75 75 -50 42 -58 -11 -56 -32 -42Z','#48282a')
  path('M-147 15 -109 11 -62 22 -23 22 43 17 88 6 140 4 122 13 93 18 46 31 -46 41 -62 34 -116 32Z','#24181a')
  line(-150,3,169,-8,'#ba5041',2,.68); line(-128,-7,-74,-17,'#ec7767',1.8,.67); line(1,-57,35,-59,'#ed9275',2,.80)
  for j in range(14): rect(-110+j*15,-1-j*.57,3.2,2.1,'#f79572',f'opacity="{R.uniform(.28,.8):.2f}"')
  for j in range(4):
   line(-210-j*18,-4+j*4,-200,-4+j*4,'#ff7753',1.9,.42)
  add('</g>')
 add(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">')
 add('''<defs>
 <linearGradient id="sky" x2="0" y2="1" gradientUnits="objectBoundingBox"><stop stop-color="#0b090e"/><stop offset=".62" stop-color="#1c1219"/><stop offset="1" stop-color="#29151c"/></linearGradient>
 <radialGradient id="dawn"><stop stop-color="#da4c39" stop-opacity=".83"/><stop offset=".34" stop-color="#973327" stop-opacity=".59"/><stop offset=".71" stop-color="#692527" stop-opacity=".30"/><stop offset="1" stop-color="#4e1c24" stop-opacity="0"/></radialGradient>
 <radialGradient id="glow"><stop stop-color="#ffc47d" stop-opacity=".73"/><stop offset=".23" stop-color="#db4230" stop-opacity=".47"/><stop offset="1" stop-color="#cb322e" stop-opacity="0"/></radialGradient>
 <radialGradient id="mist"><stop stop-color="#e37157" stop-opacity=".24"/><stop offset=".67" stop-color="#ae4538" stop-opacity=".1"/><stop offset="1" stop-color="#481920" stop-opacity="0"/></radialGradient>
 <linearGradient id="fade"><stop stop-color="#0a090c" stop-opacity=".99"/><stop offset=".19" stop-color="#0a090c" stop-opacity=".83"/><stop offset=".50" stop-color="#100b11" stop-opacity=".15"/><stop offset="1" stop-color="#100b11" stop-opacity="0"/></linearGradient>
 <linearGradient id="topfade" x2="0" y2="1"><stop stop-color="#0a090d"/><stop offset=".58" stop-color="#0b0a0e" stop-opacity=".9"/><stop offset=".87" stop-color="#0b090e" stop-opacity=".15"/><stop offset="1" stop-color="#0b090e" stop-opacity="0"/></linearGradient>
 <linearGradient id="ground" x2="0" y2="1"><stop stop-color="#0b080d" stop-opacity="0"/><stop offset=".37" stop-color="#0b080d" stop-opacity=".9"/><stop offset="1" stop-color="#08080c"/></linearGradient>
 </defs>''')
 rect(0,0,w,h,'url(#sky)')
 y=h*({'hero':.60,'sidebar':.83,'footer':.45}[kind]); x=w*({'hero':.78,'sidebar':.61,'footer':.56}[kind])
 ellipse(x,y,w*.64,h*.70,'url(#dawn)')
 ellipse(x,y+70,w*.41,h*.26,'url(#glow)')
 for i in range(180):
  xx=R.uniform(0,w); yy=R.uniform(y-h*.55,y+15)
  ellipse(xx,yy,R.uniform(.45,2.25),R.uniform(.4,1.4),R.choice(['#f0a080','#ee633f','#e7afa0']),f'opacity="{R.uniform(.07,.46):.2f}"')
 for j in range(123):
  xx=R.uniform(0,w); yy=R.gauss(y-45,h*.155); rx=R.uniform(w*.037,w*.24); ry=R.uniform(h*.016,h*.071)
  ellipse(xx,yy,rx,ry,'url(#mist)',f'opacity="{R.uniform(.11,.83):.2f}" transform="rotate({R.uniform(-19,14):.1f} {xx:.1f} {yy:.1f})"')
 if kind=='hero':
  body(w*.80,h*.32,1.56,-10);body(w*.60,h*.40,.43,-10);body(w*.92,h*.47,.54,-10)
 elif kind=='footer':
  body(w*.79,h*.20,1.25,-8);body(w*.17,h*.34,.83,-9);body(w*.46,h*.28,.35,-8);body(w*.91,h*.40,.42,-11)
 else:
  body(w*.59,h*.68,1.22,-10);body(w*.28,h*.731,.44,-11);body(w*.81,h*.747,.37,-9)
 for dep in range(3):
  horizon=y+(dep-1)*(29 if kind!='sidebar' else 41)
  tint=['#42262b','#311c22','#20141a'][dep]
  hi=['#b65943','#dc5f47','#cb5848'][dep]
  pos=-32
  while pos<w+40:
   bw=R.uniform(8,42+dep*10); bh=R.triangular(10,87+dep*21,37)
   if R.random()<.12: bh*=1.50
   base=horizon+R.uniform(12,48); top=base-bh; tilt=R.uniform(1,bw*.31); tier=R.uniform(2,8)
   poly([(pos,base),(pos,top+tier),(pos+tilt,top+tier),(pos+tilt+1,top),(pos+bw-tilt,top),(pos+bw-tilt+1,top+tier),(pos+bw,top+tier),(pos+bw,base)],tint)
   if R.random()<.6:
    antenna=R.uniform(8,25); xx=pos+bw*.60
    line(xx,top,xx,top-antenna,tint,R.uniform(1,3),.9)
    ellipse(xx,top-antenna,1.5,1.5,hi,'opacity=".74"')
   if R.random()<.66:
    rect(pos+R.uniform(1,5),top+tier+2,bw*.07,bh*.71,'#f7745c','opacity=".17"')
    for d in range(int(bh/12)):
     for k in range(int(bw/9)):
      if R.random()<.28:rect(pos+4+8*k,top+tier+7+11*d,2.6,1.45,hi,f'opacity="{R.uniform(.24,.72):.2f}"')
   pos+=bw+R.uniform(1,14)
  shape=[(-20,h)]
  for i in range(35):
   xx=i*w/34; yy=horizon+R.uniform(30,53)+math.sin(i*.67+dep)*12
   shape.append((xx,yy))
  shape += [(w+20,horizon+60),(w+20,h)]
  poly(shape,tint)
 # Foreground terrain and faulted ridges, well out of left text area.
 for dep in range(3):
  mid=y+([75,119,179][dep] if kind!='sidebar' else [55,107,167][dep])
  pts=[(-20,h)]
  for i in range(30):
   xx=i*w/29
   yy=mid+math.sin(i*.34+dep*1.16)*R.uniform(13,42)+R.uniform(-26,19)
   pts.append((xx,yy))
  pts.extend([(w+20,h),(w+20,h+5)])
  poly(pts,['#2b2129','#1b1720','#100f15'][dep])
  for i in range(53):
   xx=R.uniform(3,w); yy=R.uniform(mid+25,max(mid+26,h))
   span=R.uniform(5,65)
   poly([(xx,yy),(xx+span*.62,yy-R.uniform(2,18)),(xx+span,yy+3),(xx+span*.36,yy+R.uniform(3,10))],['#342831','#2a232c','#19151d'][dep],f'opacity="{R.uniform(.13,.60):.2f}"')
 # Tiny industrial pin lights. Geometry deliberately generic: no letters nor imagery derived from existing work.
 for i in range(100):
  xx=R.uniform(0,w); yy=R.gauss(y+54,h*.06)
  ellipse(xx,yy,R.uniform(.45,1.8),R.uniform(.45,1.6),'#ff7851',f'opacity="{R.uniform(.14,.65):.2f}"')
 if kind=='hero':rect(0,0,w,h,'url(#fade)')
 if kind=='sidebar':rect(0,0,w,h*.91,'url(#topfade)')
 rect(0,h*.85,w,h*.15,'url(#ground)')
 add('</svg>')
 (OUT/(kind+'.svg')).write_text('\n'.join(a))
build('hero',2172,724,8179); build('sidebar',724,2172,8932); build('footer',2172,724,527)
