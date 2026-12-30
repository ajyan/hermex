// Everything that grows or stands on the hill, drawn as whole forms: one light from the upper left,
// limbs that taper and fuse, snow that settles unevenly, leaves shaped like leaves.
const N2=Math.hypot;
const smooth=p=>{let d=`M${p[0][0].toFixed(2)} ${p[0][1].toFixed(2)}`;for(let i=1;i<p.length-1;i++)d+=`Q${p[i][0].toFixed(2)} ${p[i][1].toFixed(2)} ${((p[i][0]+p[i+1][0])/2).toFixed(2)} ${((p[i][1]+p[i+1][1])/2).toFixed(2)}`;const l=p[p.length-1];return d+`L${l[0].toFixed(2)} ${l[1].toFixed(2)}`};
const band=(a,b)=>smooth(a)+'L'+smooth(b.slice().reverse()).slice(1)+'Z';
const leafAt=(c,x,y,l,a)=>{const s=Math.sin(a),k=Math.cos(a),q=l*.34;c.moveTo(x-k*l*.5,y-s*l*.5);c.quadraticCurveTo(x-s*q,y+k*q,x+k*l*.5,y+s*l*.5);c.quadraticCurveTo(x+s*q,y-k*q,x-k*l*.5,y-s*l*.5)};

function hill(c,k,d,top,bot,n){const {C,se,cover}=k,col=cover?SNOW[n]:LAND[se][n],r=rng(top*3+n);
 c.save();c.clip(new Path2D(d));c.fillStyle=lg(c,0,top,0,bot,col.map(x=>C(x)));c.fillRect(-20,top-70,440,700);
 // Long rolls of ground: a clean crest that catches light, and shade that fades away below it.
 for(let i=0;i<9+n*3;i++){const x=r()*380-50,w=110+r()*190,y=top+8+(i+r())*(bot-top)/(8+n*3),h=5+r()*7,crest=[],foot=[];for(let j=0;j<=10;j++){const u=j/10,arc=Math.sin(Math.PI*u);crest.push([x+u*w,y-arc*h+Math.sin(u*5+i)*1.3]);foot.push([x+u*w,y+arc*(h*1.6+6)])}
  const p=band(crest,foot);c.fillStyle=lg(c,0,y-h,0,y+h*1.6+6,[C(cover?'#8FA6D6':col[2],cover?.34:.5),C(cover?'#8FA6D6':col[2],0)]);c.fill(new Path2D(p));line(c,smooth(crest.slice(1,-1)),.9,C(cover?'#FFFFFF':col[0],cover?.8:.5))}
 if(cover)for(let i=0;i<90*n;i++){const y=top+r()*(bot-top),x=r()*430-20;oval(c,x,y,.5+r()*.5,.35,C(i%3?'#FFFFFF':'#A9BAE0',.8))}
 if(!cover&&n)for(let i=0;i<(n===2?900:420);i++){const x=r()*430-20,y=top+2+Math.pow(r(),.8)*(bot-top),dens=Math.sin(x*.05+y*.09)+Math.sin(x*.021-y*.05);if(dens<-.5&&i%4)continue;const s=(n===2?1.35:.8)*(.6+y/600)*(.7+r()*.6);
  c.beginPath();for(let j=-2;j<3;j++){const t=j*s*.75,h=s*(3.4-Math.abs(j)*.6)*(.8+r()*.4);c.moveTo(x+j*s*.35-s*.2,y);c.quadraticCurveTo(x+j*s*.4,y-h*.6,x+t+s*.4,y-h);c.quadraticCurveTo(x+j*s*.5+s*.2,y-h*.5,x+j*s*.35+s*.25,y)}c.fillStyle=C(i%3?col[2]:col[0],.8);c.fill();
  if(se==='spring'&&i%13===0){const f=['#E8607C','#F6C64B','#FFFFFF','#B58BD9'][i/13%4|0],fy=y-s*5;line(c,`M${x} ${y}Q${x-s*.4} ${y-s*2.5} ${x} ${fy}`,s*.35,C('#5E9A58'));c.beginPath();leafAt(c,x-s*.5,fy-s*.7,s*2.4,-1.8);leafAt(c,x+s*.5,fy-s*.7,s*2.4,-1.3);c.fillStyle=C(f);c.fill();c.beginPath();leafAt(c,x,fy-s*.6,s*2.3,-1.57);c.fillStyle=C(f,.75);c.fill()}
  if(se==='summer'&&i%19===0){const fy=y-s*4.6;line(c,`M${x} ${y}L${x} ${fy}`,s*.3,C('#5E9A58'));c.beginPath();for(let j=0;j<7;j++)leafAt(c,x+Math.cos(j*.9)*s*.9,fy+Math.sin(j*.9)*s*.6,s*1.3,j*.9);c.fillStyle=C(i%38?'#FFFFFF':'#F7D24A');c.fill();oval(c,x,fy,s*.5,s*.42,C('#E8A62C'))}
  if(se==='autumn'&&i%3===0){c.beginPath();leafAt(c,x,y,s*2.6,r()*6);c.fillStyle=C(LEAF.autumn[i%3?1:(i/3)%3|0],.95);c.fill()}}
 c.restore();line(c,d.split('V')[0],1.6,C(cover?'#FFFFFF':col[0],.95))}

function village(c,k){const {C,se,cover,night}=k,r=rng(4),yy=x=>343-(x>200?(x-200)*.13:x<60?(60-x)*-.05:0);
 for(let i=0;i<60;i++){const x=r()*420-15,s=5+r()*6,y=yy(x)-1;if(se==='winter'){c.beginPath();for(let j=0;j<7;j++){const a=-1.57+(j-3)*.22;c.moveTo(x,y);c.quadraticCurveTo(x+Math.cos(a)*s*.5,y-s*.6,x+Math.cos(a)*s,y+Math.sin(a)*s)}c.strokeStyle=C('#7A6E78',.55);c.lineWidth=.45;c.stroke()}
  else{const l=LEAF[se];c.fillStyle=C(l[0],.85);c.beginPath();for(let j=0;j<16;j++)leafAt(c,x+(r()-.5)*s*1.3,y-s*.55+(r()-.5)*s,s*.55,r()*6);c.fill();c.fillStyle=C(l[1],.9);c.beginPath();for(let j=0;j<10;j++)leafAt(c,x-s*.15+(r()-.5)*s,y-s*.75+(r()-.5)*s*.6,s*.42,r()*6);c.fill()}}
 [4,31,66,148,178,207,324,353,384].forEach((a,i)=>{const x=a+r()*4,w=11+r()*5,g=6+r()*2,h=7+r()*2,y=yy(x)+1,rf=cover?['#FFFFFF','#D9E0F0']:['#8E8194','#6E647A'],f=i%2?1:-1;c.save();c.translate(x+w/2,y);c.scale(f,1);
  poly(c,C('#E2C0AC'),[-w*.7,0],[-w*.7,-h],[-w*.7+g/2,-h-g*.62],[-w*.7+g,-h],[-w*.7+g,0]);poly(c,C('#BF9C94'),[-w*.7+g,0],[-w*.7+g,-h],[w*.7,-h],[w*.7,0]);poly(c,lg(c,0,-h-g*.7,0,-h,rf.map(q=>C(q))),[-w*.7+g/2-.3,-h-g*.74],[w*.7-g*.35,-h-g*.74],[w*.7+.9,-h+.4],[-w*.7+g+.6,-h+.4]);line(c,`M${-w*.7-.8} ${-h+.3}L${-w*.7+g/2} ${-h-g*.72}`,.9,C(rf[0]));
  box(c,w*.25,-h-g*1.05,1.7,g*.55,C('#A77768'));const lit=night?'#FFC777':C('#7F8FA6');box(c,-w*.7+g/2-.8,-h*.62,1.7,2.1,lit);box(c,-w*.7+g+1.5,-h*.66,1.9,2.2,lit);box(c,-w*.7+g+5,-h*.66,1.9,2.2,lit);c.restore()})}

function pine(c,k,x,y,h,seed){const {C,cover}=k,r=rng(seed*31+(h|0)),cols=['#24463C','#356352','#4E8A70','#79AE8E'].map(q=>C(q));oval(c,x+h*.06,y+h*.005,h*.26,h*.025,C(cover?'#6E86BE':'#2E4A34',.32));
 poly(c,C('#4A372D'),[x-h*.018,y+1],[x-h*.004,y-h*.9],[x+h*.004,y-h*.9],[x+h*.02,y+1]);
 const rows=Math.round(15+h/14);for(let i=0;i<rows;i++){const t=1-i/rows,yy=y-h*.07-h*.92*(1-t),w=h*(.025+.27*Math.pow(t,.88));
  for(const side of[-1,1,0]){const n=side?1:2;for(let q=0;q<n;q++){const ww=w*(side?.86+r()*.26:.45),dir=side||(q?1:-1),dy=h*(.035+.045*t)*(.8+r()*.4),ex=x+dir*ww,ey=yy+dy,mx=x+dir*ww*.55,my=yy+dy*.28,top=[],low=[],m=9;
   for(let j=0;j<=m;j++){const u=j/m,a=(1-u)*(1-u),b=2*u*(1-u),g=u*u,px=a*x+b*mx+g*ex,py=a*yy+b*my+g*ey+(u>.8?-(u-.8)*h*.05:0),th=h*.034*Math.sin(Math.PI*Math.min(1,.25+u*.75))*(.7+t*.5);top.push([px,py-th*.3]);low.push([px+dir*h*.006,py+th*(j%2?1.35:.55)])}
   c.fillStyle=lg(c,x,0,ex,0,side===1?[cols[0],cols[1]]:side?[cols[0],cols[2]]:[cols[1],cols[1]]);c.fill(new Path2D(band(top,low)));
   c.beginPath();for(let j=2;j<=m*2;j++){const u=j/(m*2),p=top[Math.min(m,u*m|0)],l=h*.026*(.6+r()*.7);c.moveTo(p[0],p[1]);c.lineTo(p[0]+dir*l*.75,p[1]+l*(.5+r()*.6))}c.strokeStyle=side===1?cols[2]:cols[3];c.globalAlpha=.75;c.lineWidth=Math.max(.35,h*.0038);c.stroke();c.globalAlpha=1;
   if(cover&&r()<.86){const s0=2+(r()*2|0),s1=m-(r()*2|0),a=[],b=[];for(let j=s0;j<=s1;j++){const v=Math.sin(Math.PI*(j-s0)/(s1-s0)),th=h*.02*v*(.7+r()*.6);a.push([top[j][0],top[j][1]-th]);b.push([top[j][0],top[j][1]+th*.7+(j%2?h*.006:0)])}c.fillStyle=C(side===1?'#D5DDF0':'#FFFFFF');c.fill(new Path2D(band(a,b)))}}}}
 line(c,`M${x} ${y-h*.9}L${x} ${y-h*1.03}`,Math.max(.7,h*.01),cols[2]);if(cover){const a=[],b=[];for(let j=0;j<=8;j++){a.push([x-h*.2+j*h*.05,y+1-Math.sin(Math.PI*j/8)*h*.03]);b.push([x-h*.2+j*h*.05,y+3])}c.fillStyle=C('#FFFFFF');c.fill(new Path2D(band(a,b)))}}

// One tree. Limbs wander, reach for light and share their thickness with the branches they carry.
const GROWN=new Map();
function limbs(x,y,S){const key=[x,y,S].join();if(GROWN.has(key))return GROWN.get(key);const r=rng(41),out=[];
 const grow=(x,y,a,len,w0,dep,bend)=>{const n=Math.max(4,Math.round(len/(S*.017))),st=len/n,p=[[x,y,w0*(dep?1:2.05),a]],kids=[];let turn=0,flip=r()<.5?1:-1;const end=dep>=5||w0<S*.0034?.25:.56;
  for(let i=1;i<=n;i++){const t=i/n;turn=turn*.62+(r()-.5)*(dep?.3:.09);a+=turn*.55+bend/n;if(dep>0&&dep<4)a+=(-Math.PI/2-a)*.018*t;if(dep>=4)a+=Math.cos(a)>0?.012:-.012;x+=Math.cos(a)*st;y+=Math.sin(a)*st;const w=w0*(1-(1-end)*Math.pow(t,.85))*(dep?1:1+.95*Math.exp(-t*11));p.push([x,y,w,a]);
   if(dep>0&&dep<6&&t>.22&&t<.94&&r()<(dep<3?.36:.44)){kids.push([x,y,a+flip*(.5+r()*.5),len*(.4+r()*.3)*(1.15-t*.45),w*(.42+r()*.2),dep+1+(r()<.25?1:0)]);flip=-flip}}
  out.push({p,dep,w0});if(!dep)return p;
  if(dep<6&&w0>S*.0026){const w=p[n][2];kids.push([x,y,a+.18+r()*.28,len*(.6+r()*.16),w*.86,dep+1],[x,y,a-.18-r()*.3,len*(.56+r()*.18),w*.76,dep+1])}
  kids.forEach(q=>q[4]>S*.0011&&grow(...q,(r()-.5)*.5));return p};
 const t=grow(x,y+S*.008,-Math.PI/2+.05,S*.33,S*.088,0,-.1),at=i=>t[Math.round((t.length-1)*i)],[tx,ty]=at(1);
 grow(...at(.7).slice(0,2),-2.86,S*.3,S*.036,1,.62);grow(...at(.82).slice(0,2),-.62,S*.17,S*.03,1,-.5);grow(tx,ty,-2.34,S*.29,S*.045,1,.2);grow(tx,ty,-1.74,S*.25,S*.05,1,.06);grow(tx,ty,-1.2,S*.24,S*.042,1,-.1);grow(tx,ty,-.8,S*.24,S*.044,1,-.2);
 out.sort((a,b)=>b.w0-a.w0);GROWN.set(key,out);return out}
const edge=(p,u,extra=0)=>p.map(([x,y,w,a])=>[x+Math.sin(a)*(w/2*u+Math.sign(u)*extra),y-Math.cos(a)*(w/2*u+Math.sign(u)*extra)]);
function tree(c,k,x,y,S){const {C,se,cover}=k,L=limbs(x,y,S),r=rng(5),B=['#33251F','#4A372D','#6B5142','#8F705A','#BE9C80'].map(b=>C(b));
 // shadow on the ground, falling away from the light
 c.save();c.translate(x,y);c.transform(1,0,.9,.16,0,0);const sh=c.createRadialGradient(0,-8,4,40,0,S*.42);sh.addColorStop(0,C(cover?'#6E86BE':'#2E4030',.42));sh.addColorStop(1,C(cover?'#6E86BE':'#2E4030',0));c.fillStyle=sh;c.beginPath();c.ellipse(S*.08,0,S*.46,S*.3,0,0,7);c.fill();c.restore();
 const ends=[];L.forEach(l=>{if(l.dep>=3)ends.push(l.p[l.p.length-1])});
 const foliage=(back)=>{const f=LEAF[se],q=rng(back?3:8),big=S*(se==='summer'?.036:.03);const tone=back?[f[0]]:[f[0],f[1],f[2]];tone.forEach((col,ti)=>{c.beginPath();for(const [ex,ey] of ends){const n=back?3:se==='autumn'?2.2:2.6;for(let i=0;i<n;i++){if(se==='autumn'&&q()<.2)continue;const a=q()*6.3,d=S*.05*Math.sqrt(q()),px=ex+Math.cos(a)*d*1.15-(ti===2?S*.012:0),py=ey+Math.sin(a)*d*.8-(ti===2?S*.014:0)+(ti===0?S*.01:0);if(ti===2&&q()<.45)continue;leafAt(c,px,py,big*(.6+q()*.5)*(ti===2?.72:1),q()*6.3)}}c.fillStyle=C(col,back?.9:.96);c.fill()});
  if(se==='spring'&&!back){c.beginPath();for(const[ex,ey]of ends)if(q()<.35)leafAt(c,ex+(q()-.5)*S*.07,ey+(q()-.5)*S*.05,big*.6,q()*6);c.fillStyle=C('#8DBF6E');c.fill()}};
 if(se!=='winter')foliage(true);
 // roots that run into the ground, then the whole silhouette as one colour
 const w=S*.088;[[-1,.5,.42],[-.62,.34,.5],[.62,.36,.5],[1,.56,.4]].forEach(([d,len,th])=>{const a=[],b=[];for(let i=0;i<=8;i++){const u=i/8,px=x+d*w*(.5+len*u*1.3),py=y-w*.42*Math.pow(1-u,1.7)+w*.12+Math.sin(u*4+d)*w*.03,t=w*th*(1-u*.93);a.push([px-t*.35,py-t*.55]);b.push([px+t*.35,py+t*.4])}c.fillStyle=B[1];c.fill(new Path2D(band(a,b)))});
 L.slice().reverse().forEach(l=>{c.fillStyle=l.w0<S*.0036?B[2]:B[1];c.fill(new Path2D(band(edge(l.p,1),edge(l.p,-1))))});
 // form: shade on the far side, light on the near side, bark that follows each limb
 L.forEach(l=>{if(l.w0<S*.0045)return;const p=l.dep?l.p.slice(1):l.p,s=l.p[l.p.length>>1][3],lit=(Math.sin(s)*-.62+ -Math.cos(s)*-.78)>0?1:-1;
  const wob=(u,am)=>edge(p.map(q=>[q[0],q[1],q[2]*(1+(r()-.5)*am),q[3]]),u);
  c.fillStyle=B[0];c.globalAlpha=.75;c.fill(new Path2D(band(wob(-lit*.12,.9),edge(p,-lit))));c.globalAlpha=1;
  if(p.length>3){c.fillStyle=B[2];c.fill(new Path2D(band(wob(lit*.22,.7),edge(p,lit*.98))));const q=p.slice(1,-1);if(q.length>2&&l.w0>S*.008){c.fillStyle=B[3];c.globalAlpha=.8;c.fill(new Path2D(band(edge(q.map(z=>[z[0],z[1],z[2]*(1+(r()-.5)*.3),z[3]]),lit*.62),edge(q,lit*.92))));c.globalAlpha=1}}
  if(l.w0>S*.014){const m=l.dep?p.length*5:190;for(let i=0;i<m;i++){const j=r()*(p.length-1)|0,z=p[j],z2=p[Math.min(p.length-1,j+1+(r()*2|0))],u=(r()*1.7-.85),v=u+(r()-.5)*.3,f=(q,u)=>[q[0]+Math.sin(q[3])*q[2]/2*u,q[1]-Math.cos(q[3])*q[2]/2*u],a=f(z,u),b=f(z2,v),lt=u*lit>.1;line(c,`M${a[0]} ${a[1]}Q${(a[0]+b[0])/2+(r()-.5)*l.w0*.08} ${(a[1]+b[1])/2} ${b[0]} ${b[1]}`,(.25+r()*.55)*S/226,lt?(i%3?B[1]:B[4]):(i%4?B[0]:B[2]))}}});
 // a knot, and roots catching light
 const t0=L[0].p,kn=t0[Math.round(t0.length*.42)];for(let i=0;i<3;i++){c.beginPath();c.ellipse(kn[0]+w*.08,kn[1],w*(.17-i*.05),w*(.24-i*.07),.15,0,7);c.strokeStyle=i?B[0]:B[2];c.lineWidth=w*.035;c.stroke()}oval(c,kn[0]+w*.08,kn[1],w*.06,w*.09,B[0],.15);
 if(cover){c.fillStyle=C('#FFFFFF',.97);L.forEach(l=>{if(l.w0<S*.0032)return;let q=[];const flush=()=>{if(q.length>2){const up=Math.cos(q[1][3])>0?1:-1,a=[],b=[],n=q.length-1;q.forEach((z,i)=>{const v=Math.pow(Math.sin(Math.PI*Math.min(.96,Math.max(.04,i/n))),.5),th=Math.min(S*.0115,z[2]*.42+S*.0012)*v*(.6+r()*.7);a.push([z[0]+Math.sin(z[3])*z[2]/2*up*.98,z[1]-Math.cos(z[3])*z[2]/2*up*.98-th]);b.push([z[0]+Math.sin(z[3])*z[2]/2*up*(.98-.75*v*(.5+r()*.5)),z[1]-Math.cos(z[3])*z[2]/2*up*(.98-.75*v*(.5+r()*.5))])});c.fill(new Path2D(band(a,b)))}q=[]};
   l.p.forEach((z,i)=>{if(i&&Math.abs(Math.cos(z[3]))>.42&&r()<.93)q.push(z);else flush()});flush()})}
 if(se!=='winter')foliage(false);
 // the ground closes over the roots
 if(cover){const a=[],b=[];for(let i=0;i<=16;i++){const u=i/16,q=x-w*2.1+u*w*4.3;a.push([q,y+w*.2-Math.sin(Math.PI*u)*w*.16-(i%3===1?w*.1:0)*Math.sin(Math.PI*u)]);b.push([q,y+w*.62])}c.fillStyle=lg(c,0,y,0,y+w*.6,[C('#FFFFFF'),C('#FFFFFF',0)]);c.fill(new Path2D(band(a,b)))}
 else{const g=LAND[se][1];for(let i=0;i<70;i++){const q=x+(r()-.5)*w*4,h=w*(.16+r()*.2),yy=y+w*(.16+r()*.16);c.beginPath();c.moveTo(q-.5,yy);c.quadraticCurveTo(q,yy-h*.6,q+(r()-.4)*h*.7,yy-h);c.quadraticCurveTo(q+.5,yy-h*.5,q+.6,yy);c.fillStyle=C(g[i%3]);c.fill()}
  if(se!=='winter'&&se!=='summer'){const f=LEAF[se];for(let i=0;i<130;i++){c.beginPath();leafAt(c,x+(r()-.5)*S*1.05,y+w*.1+r()*S*.13,S*.016*(.7+r()*.6),r()*.9-.4);c.fillStyle=C(f[i%3]);c.fill()}}}
 return L}
// Places on the boughs where a lantern can hang: along the undersides, spread through the crown.
const hang=(()=>{let m;return()=>{if(m)return m;const r=rng(77),all=[];limbs(96,404,226).forEach(l=>{if(l.dep<1||l.w0<.55)return;l.p.forEach((z,i)=>{if(i>1&&Math.abs(Math.cos(z[3]))>.35&&z[0]>4&&z[0]<146&&z[1]<352)all.push([z[0],z[1]+z[2]/2])})});all.sort(()=>r()-.5);const out=[];let gap=15;while(out.length<380&&gap>2){for(const a of all){if(out.length>=380)break;if(out.every(b=>N2(a[0]-b[0],a[1]-b[1])>gap))out.push(a)}gap*=.72}return m=out}})();

const LIGHTS=[[3,-85,13,15],[-17,-45,20,24],[-68,-33,15,17],[-48,-33,15,17]];
function house(c,k,x,y,s,lit=[1,1,1,1,1]){const {C,se,cover,night}=k,r=rng(19);c.save();c.translate(x,y);c.scale(s,s);const warm=se==='spring'||se==='summer';
 c.fillStyle=lg(c,0,0,0,13,[C(cover?'#5F78B4':'#2E4030',.5),C(cover?'#5F78B4':'#2E4030',0)]);c.fill(new Path2D('M-74 0H52L74 9Q40 15 -10 13T-66 8Z'));
 if(!warm)for(let i=0;i<14;i++){const u=i/13,q=33+Math.sin(i*.62)*(2+u*7)+u*17,p=-119-u*66,g=c.createRadialGradient(q-1,p-1,0,q,p,3.6+u*9);g.addColorStop(0,C('#FFFFFF',.55*(1-u)));g.addColorStop(1,C('#FFFFFF',0));c.fillStyle=g;c.fillRect(q-14,p-14,28,28)}
 const boards=(clip,x0,x1,y0,y1,cols)=>{c.save();c.clip(new Path2D(clip));c.fillStyle=lg(c,x0,0,x1,0,cols.map(q=>C(q)));c.fillRect(x0,y0,x1-x0,y1-y0);for(let q=y1;q>y0;q-=3.4){line(c,`M${x0} ${q}H${x1}`,.55,C('#4E1F16',.42));line(c,`M${x0} ${q+.55}H${x1}`,.35,C('#F3B08E',.35));for(let i=0;i<5;i++){const a=x0+r()*(x1-x0);line(c,`M${a} ${q-3.2}v3`,.35,C('#4E1F16',.35));box(c,a,q-3,5+r()*12,2.6,C(r()<.5?'#F0A483':'#7E3426',.1))}}c.restore()};
 // chimney of bricks
 c.fillStyle=lg(c,27,0,39,0,[C('#C27A60'),C('#87483A')]);c.fillRect(27.5,-112,11,36);for(let q=0;q<11;q++){line(c,`M27.5 ${-109+q*3}h11`,.4,C('#E8C2AE',.6));for(let j=0;j<3;j++)line(c,`M${29+j*4+(q%2)*2} ${-109+q*3}v3`,.35,C('#E8C2AE',.5))}box(c,26,-114,14,3,C('#7A4032'),.6);if(cover)c.fillStyle=C('#FFFFFF'),c.fill(new Path2D('M25.6 -114Q27 -118.500 33 -118.200T40.400 -114Z'));
 const rf=['#9AA0B4','#6C7289','#50566E'];
 // wing
 boards('M-72 1V-42H-27V1Z',-72,-27,-44,2,['#C9704F','#A85440']);c.fillStyle=lg(c,0,-41,0,-31,[C('#3A1812',.6),C('#3A1812',0)]);c.fillRect(-72,-41,45,10);
 const slope=(d,x0,x1,y0,y1)=>{c.save();c.clip(new Path2D(d));c.fillStyle=lg(c,0,y0,0,y1,rf.slice(0,2).map(q=>C(q)));c.fillRect(x0,y0,x1-x0,y1-y0);for(let q=y0+3;q<y1+2;q+=3){line(c,`M${x0} ${q}H${x1}`,.5,C(rf[2],.8));for(let j=x0+(q*7%5);j<x1;j+=4+r()*2)line(c,`M${j} ${q}v-3`,.4,C(rf[2],.6))}c.restore()};
 slope('M-78 -40L-67 -64H-25V-40Z',-80,-24,-64,-40);box(c,-78.5,-40.6,52,2.6,C('#F6E9DC'),.8);
 // main gable
 shape(c,'M-29 -58V-66L10 -104.5L49 -66V-58Z',lg(c,-30,0,50,0,['#D9835F','#BC6448','#9C4C3B'].map(q=>C(q)))); // siding behind the trim, so no sky shows through
 boards('M-29 1V-62L10 -100L49 -62V1Z',-30,50,-102,2,['#D9835F','#BC6448','#9C4C3B']);
 c.fillStyle=lg(c,-29,0,-20,0,[C('#3A1812',.35),C('#3A1812',0)]);c.fillRect(-29,-62,8,62);
 shape(c,'M-31 -60L10 -100.500L49.5 -61.500V-51.500L10 -90L-31 -50Z',C('#3A1812',.34));
 box(c,-29.5,-62,2.6,63,C('#F6E9DC'));box(c,47,-62,2.6,63,C('#E5D2C4'));box(c,-72.5,-40,2.2,41,C('#F6E9DC'));
 shape(c,'M-37 -55L10 -101.500L57 -55L60.500 -58.500L10 -109L-40.500 -58.500Z',C('#F6E9DC'));shape(c,'M10 -101.500L57 -55L60.500 -58.500L10 -109Z',C('#D9C4B8'));shape(c,'M-40.500 -58.500L10 -109L60.500 -58.500L62 -60.500L10 -113L-42 -60.500Z',C(rf[1]));
 line(c,'M10 -100.500V-93M4 -95.500H16',1.4,C('#F6E9DC'));
 // stone footing
 for(const[a,b]of[[-72.5,-29],[-29,21],[41,49.5]])for(let q=a;q<b;){const w=Math.min(b-q,3.5+r()*4);box(c,q,-2.8,w-.5,4.4,C(['#A79C9A','#8E8486','#BDB2AC'][r()*3|0]),1);q+=w}
 // door, porch, steps
 box(c,20.5,-37.5,20,39,C('#F6E9DC'),.6);c.fillStyle=lg(c,22.5,0,38.500,0,[C('#6D9079'),C('#4C6C5A')]);c.fillRect(22.5,-35.5,16,37);[[24.5,-16,5],[31.500,-16,5]].forEach(([a,b,w])=>{box(c,a,b,w,12,C('#456352'),.5);box(c,a+.7,b+.7,w-.7,11.300,C('#64886F'),.4)});box(c,24.5,-32.5,12,12.5,C('#3E5A4A'),1);c.fillStyle=night?lg(c,0,-32,0,-20,['#FFE7AE','#F0A24E']):lg(c,24,-32,36,-20,[C('#DCEAF0'),C('#8FB0C4')]);c.fillRect(25.3,-31.7,10.4,10.9);line(c,'M30.5 -31.700V-20.800M25.300 -26.300H35.700',.8,C('#3E5A4A'));oval(c,36.700,-15.500,.95,.95,C('#F3D48C'));
 if(se==='winter'){for(let i=0;i<26;i++){const a=i*.2417,l=3.9;c.beginPath();leafAt(c,30.5+Math.cos(a)*l,-26+Math.sin(a)*l,2.7,a+1.1+(i%2)*.8);c.fillStyle=C(['#3F7A55','#6BA77A','#2C5A40'][i%3]);c.fill()}oval(c,28.200,-22.800,.65,.65,C('#D9493F'));oval(c,33.500,-23.300,.65,.65,C('#D9493F'));c.beginPath();leafAt(c,29,-21.600,3.4,2.500);leafAt(c,32,-21.600,3.4,.6);c.fillStyle=C('#C9403A');c.fill()}
 shape(c,'M15.500 -38L30.500 -49L45.500 -38V-35.800H15.500Z',C('#F6E9DC'));shape(c,'M20.500 -38.300L30.500 -45.500L40.500 -38.300Z',C('#C88A72'));shape(c,'M14 -38.200L30.500 -50.600L47 -38.200L45.800 -36.800L30.500 -48L15.200 -36.800Z',C(rf[1]));
 box(c,18,1,25,2.6,C('#C9BDB0'),.5);box(c,15.500,3.4,30,2.8,C('#B3A69A'),.5);
 line(c,'M44.500 -28q3 0 3 2',.8,C('#33251F'));box(c,45.700,-26,3.6,5,night&&lit[4]?'#FFE9B0':C('#EDE3C8'),.8);line(c,'M45.300 -26h4.400M45.700 -21h3.600M47.500 -26v5',.6,C('#33251F'));
 LIGHTS.forEach(([a,b,w,h],i)=>{const on=night&&lit[i];box(c,a-2.6,b-2.8,w+5.2,h+5,C('#F6E9DC'),.7);box(c,a-3.2,b-4.2,w+6.4,2,C('#FFFFFF'),.5);c.fillStyle=on?lg(c,a,b,a,b+h,['#FFF2C6','#FFCF7E','#F09A4A']):lg(c,a,b,a+w,b+h,[C('#CFE0EC'),C('#86A6BE'),C('#5E7C98')]);c.fillRect(a,b,w,h);
  c.fillStyle=on?'rgba(206,108,58,.55)':C('#F3E4DC',.6);c.fill(new Path2D(`M${a} ${b}h${w*.36}Q${a+w*.26} ${b+h*.5} ${a+w*.1} ${b+h*.72}V${b+h}H${a}ZM${a+w} ${b}h${-w*.36}Q${a+w*.74} ${b+h*.5} ${a+w*.9} ${b+h*.72}V${b+h}H${a+w}Z`));if(!on)poly(c,C('#FFFFFF',.35),[a+w*.2,b+h],[a+w*.62,b],[a+w*.8,b],[a+w*.38,b+h]);
  const f=on?'#7A4334':C('#F6E9DC');box(c,a+w/2-.55,b,1.1,h,f);box(c,a,b+h*.46,w,1.1,f);line(c,`M${a} ${b+.4}H${a+w}`,.8,C('#3A1812',.4));box(c,a-3.6,b+h+1.8,w+7.2,1.8,C('#FFFFFF'),.5);
  if(i&&warm&&!cover){box(c,a-2.5,b+h+3.4,w+5,4,C('#7A4A32'),.6);c.beginPath();for(let j=0;j<22;j++)leafAt(c,a-2+r()*(w+4),b+h+3.2-r()*2.4,2.6,r()*6);c.fillStyle=C('#4F8F52');c.fill();for(let j=0;j<11;j++){const p=a-1.500+r()*(w+3),q=b+h+2-r()*2.6;c.beginPath();for(let z=0;z<5;z++)leafAt(c,p+Math.cos(z*1.26)*.7,q+Math.sin(z*1.26)*.7,1.3,z*1.26);c.fillStyle=C(se==='spring'?['#F6C64B','#F4A6BC'][j%2]:['#E8607C','#FFFFFF'][j%2]);c.fill()}}
  if(cover){c.fillStyle=C('#FFFFFF');c.fill(new Path2D(`M${a-3.8} ${b+h+2.2}Q${a+w*.2} ${b+h-1.200} ${a+w*.55} ${b+h+.3}T${a+w+3.8} ${b+h+2.2}Z`))}});
 if(cover){const S1=C('#FFFFFF'),S2=C('#C9D3EC');const lay=(d,e)=>{shape(c,d,S1);if(e)line(c,e,.9,S2)};
  lay('M-80 -39.500C-79 -46 -72 -61 -67.500 -67.500C-60 -70 -40 -69 -25 -68.500V-40.500C-31 -37.500 -36 -41 -42 -38.800S-54 -38 -60 -39.500S-74 -36.500 -80 -39.500Z','M-78 -40.200C-72 -38 -66 -40.500 -60 -40.200S-48 -39.400 -42 -39.600S-31 -39 -26 -41');
  lay('M-43.500 -58.500C-41 -63 -8 -99 4 -111.500C8 -116.500 13 -116.500 17 -112C32 -97 60 -68 63.500 -60C62 -56.500 58 -57 56 -60C46 -70 24 -92 10 -105.500C-4 -92 -24 -72 -35 -60C-38 -56.500 -42 -55.500 -43.500 -58.500Z','M-41 -58.500C-32 -68 -6 -93 10 -106.500C26 -92 48 -69 59 -59');
  lay('M12.500 -37.500C16 -42 25 -49.500 30.500 -52.500C36 -49.500 45 -42 48.500 -37.500C47 -35.500 44 -37 42 -39C38 -42.500 34 -45.500 30.500 -47.500C27 -45.500 23 -42.500 19 -39C17 -37 14 -35.500 12.500 -37.500Z');
  c.fillStyle=C('#E6EEFA',.9);for(const[a,b,n]of[[-76,-38.500,15],[17,-36,6]])for(let i=0;i<n;i++){const q=a+i*3.4+r()*1.500,h=1.500+r()*4;c.beginPath();c.moveTo(q-.6,b);c.lineTo(q+.6,b);c.lineTo(q,b+h);c.fill()}
  shape(c,'M-82 5C-78 -3 -70 -5 -62 -3S-48 -1 -40 -2.500S-26 -6 -18 -2.500S2 -2 8 -1.500S16 1 17 5ZM45 5C47 0 52 -4 58 -2.500S70 1 76 5Z',lg(c,0,-6,0,6,[S1,S1,C('#DCE4F4')]));shape(c,'M17 1.500Q24 -1 31 .3T44 1.500L46 4.500H15Z',S1)}
 else for(let i=0;i<34;i++){const a=-77+i*3.900+(i>23?22:0);if(a>62)continue;const w=2.5+r()*2,h=4+r()*4.500,g=se==='winter'?['#6E6458','#8E8470','#A79A84']:se==='autumn'?['#7E6A34','#A8853E','#C9A552']:['#3F7A44','#5C9A55','#83BC6C'];for(let t=0;t<3;t++){c.beginPath();for(let j=0;j<8;j++)leafAt(c,a+(r()-.5)*w*2-t*.4,1.500-r()*h-t*.9,2.6-t*.3,r()*6);c.fillStyle=C(g[t]);c.fill()}}
 if(se==='autumn')[[12,4.6],[4.500,3.4],[46,3.8]].forEach(([a,q])=>{for(const[o,w,f]of[[-.6,.5,'#B85A1E'],[.6,.5,'#B85A1E'],[-.32,.55,'#D97428'],[.32,.55,'#D97428'],[0,.5,'#F09A40']])oval(c,a+o*q,2.500-q*.8,q*w,q*.82,C(f));line(c,`M${a} ${2.500-q*1.55}q.3 -1.800 1.800 -2.200`,1.200,C('#5E7F4C'))});
 c.restore()}

// A cloud is one mass with a flat foot, lit from above.
const CLOUDS=[[[0,0,17],[-20,3,12],[18,2,14],[-34,7,8],[34,6,9],[-9,-10,13],[9,-8,12],[26,-3,9]],[[0,0,14],[-16,2,11],[17,-3,13],[32,4,9],[-30,6,8],[5,-9,11],[45,8,6]],[[0,0,19],[-22,-2,14],[-40,5,10],[21,3,13],[37,7,8],[-12,-12,13],[7,-13,12],[-52,9,6]]];
const CLIP=CLOUDS.map(q=>{const p=new Path2D();q.forEach(([x,y,r])=>{p.moveTo(x+r,y);p.arc(x,y,r,0,7)});return p});
function cloud(c,x,y,s,i,top,low,a,flat=.62){const n=i%3;c.save();c.translate(x,y);c.scale(s*(i%2?-1:1),s*flat);c.globalAlpha=a;c.beginPath();c.rect(-90,-40,180,51);c.clip();c.clip(CLIP[n]);c.fillStyle=lg(c,0,-24,0,12,[css(top),css(mix(top,low,.45)),css(low)]);c.fillRect(-90,-40,180,52);
 CLOUDS[n].slice().sort((p,q)=>p[1]-q[1]).forEach(([p,q,r])=>{const g=c.createRadialGradient(p-r*.35,q-r*.6,r*.05,p-r*.1,q-r*.1,r);g.addColorStop(0,css(top,.95));g.addColorStop(.6,css(top,.35));g.addColorStop(1,css(top,0));c.fillStyle=g;c.fillRect(p-r,q-r,r*2,r*2)});c.restore()}
// Overcast: a low ceiling of long soft rolls, darker underneath.
function ceiling(c,o,top,low){for(let i=0;i<6;i++){const y=30+i*36,a=[],r=rng(60+i);for(let j=0;j<=14;j++)a.push([-30+j*33,y+Math.sin(j*.9+i*1.7)*7+(r()-.5)*13]);const d=smooth([[-40,y],...a,[450,y]]);c.save();c.globalAlpha=o;c.restore();const p=new Path2D(d+'V-40H-40Z');
  c.save();c.globalAlpha=o*(.92-i*.09);c.fillStyle=lg(c,0,y-46,0,y+14,[css(top,0),css(mix(top,low,.35),.75),css(low,.95)]);c.fill(p);c.restore();line(c,smooth(a.map(([x,q])=>[x,q+1.2])),1.6,css(top,o*.34))}}
