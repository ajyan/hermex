// The ground and what stands on it far away and near: hills with soft rolls or drifts, the path, grass and flowers,
// the houses across the valley and the pines. One light from the upper left.

// Each roll or drift, back to front: [left, right, height on the page, rise, how far it reaches down, slope].
// No two alike and none level with the next, so that they never stack like steps.
const ROLLS=[
 [[-60,150,352,5,26,3],[170,430,341,8,34,-6]],
 [[-60,120,433,8,22,-7],[150,440,424,4,34,9],[250,450,452,12,26,-8]],
 [[-80,150,504,15,36,14],[200,480,512,5,60,-16],[-90,215,566,11,50,-22],[205,480,588,24,60,18]]];

/// One rise of the ground: its crest catches the light, and the hollow behind it lies in shade. Both fade away.
function roll(c,k,n,[x0,x1,y,h,d,tilt],i){const col=k.cover?SNOW[n]:LAND[k.se][n],crest=[],m=16;for(let j=0;j<=m;j++){const u=j/m;crest.push([x0+u*(x1-x0),y+tilt*(u-.5)-h*Math.pow(Math.sin(Math.PI*u),1.3)+Math.sin(u*7+i*2+n)*h*.16])}const s=smooth(crest);
 faded(c,x0,x1,g=>{g.fillStyle=lg(g,0,y-h-d*.55,0,y,[k.C(k.cover?'#94A9D8':col[2],0),k.C(k.cover?'#94A9D8':col[2],k.cover?.68:.62)]);g.fill(new Path2D(s+`V${y-h-d*.6}H${x0}Z`));
  g.globalCompositeOperation='destination-out';g.fill(new Path2D(s+`V${y+d}H${x0}Z`));g.globalCompositeOperation='source-over';
  g.fillStyle=lg(g,0,y-h,0,y+d,[k.C(k.cover?'#FFFFFF':col[0],k.cover?.95:.7),k.C(k.cover?'#FFFFFF':col[0],k.cover?.5:.25),k.C(k.cover?'#FFFFFF':col[0],0)]);g.fill(new Path2D(s+`V${y+d}H${x0}Z`))},.45)}

const softOval=(c,x,y,a,b,C,col,o)=>{c.save();c.translate(x,y);c.scale(1,b/a);const g=c.createRadialGradient(0,0,0,0,0,a);[1,.8,.35,0].forEach((v,i)=>g.addColorStop(i/3,C(col,o*v)));c.fillStyle=g;c.fillRect(-a,-a,a*2,a*2);c.restore()};
function blades(c,k,x,y,h,n,cols,r){for(let i=0;i<n;i++){const u=n>1?i/(n-1)*2-1:0,a=x+u*h*.38,lean=u*h*.42+(r()-.5)*h*.25,t=h*(1-.35*Math.abs(u))*(.75+r()*.45),w=h*.085+.12;c.beginPath();c.moveTo(a-w,y);c.quadraticCurveTo(a+lean*.15-w*.6,y-t*.6,a+lean,y-t);c.quadraticCurveTo(a+lean*.3+w,y-t*.5,a+w,y);c.fillStyle=k.C(cols[(i*2+(r()*2|0))%cols.length]);c.fill()}}
const GRASS={spring:['#5F9E5A','#7DB56C','#A9CF82'],summer:['#3F7C41','#5C9650','#8DBE66'],autumn:['#8F6B34','#B5873F','#D9B05E'],winter:['#7C705C','#978A72','#B8AC92']};
function flower(c,k,x,y,s,kind,r){const {se,C}=k,lean=(r()-.5)*s*1.4,fy=y-s*(4.2+r()*1.6),fx=x+lean;line(c,`M${x} ${y}Q${x} ${y-s*2.4} ${fx} ${fy}`,s*.34,C('#4F8A4C'));c.beginPath();leafAt(c,x+s*.7,y-s*1.3,s*2,-.7);c.fillStyle=C('#5E9A58');c.fill();
 if(se==='spring'){const f=['#E8607C','#F6C64B','#FFF6F0'][kind%3];c.beginPath();leafAt(c,fx-s*.55,fy-s*.8,s*2.6,-1.85);leafAt(c,fx+s*.55,fy-s*.8,s*2.6,-1.29);c.fillStyle=C(f);c.fill();c.beginPath();leafAt(c,fx,fy-s*.7,s*2.5,-1.57);c.fillStyle=C(css(mix(hex(f),[90,30,60],.16)).replace(/rgba\((\d+),(\d+),(\d+).*/,(_,a,b,d)=>'#'+[a,b,d].map(v=>(+v).toString(16).padStart(2,'0')).join('')));c.fill()}
 else{c.beginPath();for(let j=0;j<9;j++){const a=j*.698;leafAt(c,fx+Math.cos(a)*s*1.05,fy+Math.sin(a)*s*.72,s*1.5,a)}c.fillStyle=C(kind%3?'#FFFDF6':'#F7D24A');c.fill();oval(c,fx,fy,s*.52,s*.4,C(kind%3?'#E8A62C':'#C97F22'))}}

/// Dry stems standing in the snow, which closes over their foot.
function stems(c,k,x,y,h,r){const {C}=k;for(let i=0;i<4;i++){const l=(r()-.45)*h*.7,t=h*(.6+r()*.5),b=x+(i-1.5)*.9;line(c,`M${b} ${y}Q${b+l*.2} ${y-t*.6} ${b+l} ${y-t}`,.42,C('#A08A78'));c.beginPath();for(let j=0;j<4;j++)leafAt(c,b+l*(1-j*.09),y-t+j*1.1,1.7,-1.2+(j%2)*.9);c.fillStyle=C('#8C7564');c.fill()}
 faded(c,x-8,x+9,g=>{g.fillStyle=lg(g,0,y-1.4,0,y+3,[C('#FFFFFF'),C('#FFFFFF',0)]);g.fill(new Path2D(`M${x-8} ${y+3}V${y}Q${x} ${y-3} ${x+9} ${y}V${y+3}Z`))})}

/// Grass in drifts of tufts, thicker to the front, and flowers in small groups. In snow, only a few dry stems.
function meadow(c,k,n,top,bot){const {se,cover,C}=k,r=rng(71+n*9),items=[],away=(x,y)=>k.path&&Math.abs(x-pathAt(y)[0])<pathAt(y)[1]+3;
 if(cover){if(n===2)for(const[x,y,h]of[[60,520,9],[66,523,7],[306,512,8],[352,566,12],[361,570,9],[118,588,13],[127,592,10]])stems(c,k,x,y,h,r)
  return}
 for(let i=0;i<(n===2?46:24);i++){const x=r()*430-20,y=top+4+Math.pow(r(),.8)*(bot-top),near=(y-380)/200,count=2+r()*4;for(let j=0;j<count;j++)items.push([x+(r()-.5)*26*(.5+near),y+(r()-.5)*7*(.5+near),near])}
 items.sort((a,b)=>a[1]-b[1]);const g=GRASS[se];
 for(const[x,y,near]of items){if(away(x,y)||y<top+2)continue;blades(c,k,x,y,(2.2+Math.max(0,near)*6.5)*(.7+r()*.6),3+(r()*3|0),g,r)}
 if(n===2||se!=='winter'){if(se==='spring'||se==='summer')for(let i=0;i<(n===2?15:6);i++){const x=r()*410-10,y=top+10+r()*(bot-top-10),near=Math.max(.1,(y-390)/200),kind=r()*3|0;for(let j=0;j<2+r()*3;j++){const a=x+(r()-.5)*20*(.4+near),b=y+(r()-.5)*7;if(!away(a,b))flower(c,k,a,b,.55+near*.95,kind,r)}}
  if(se==='autumn')for(let i=0;i<(n===2?150:70);i++){const x=r()*420-15,y=top+5+r()*(bot-top),s=1.6+Math.max(0,(y-390)/200)*3;if(Math.sin(x*.04+y*.07)+r()*1.4<.55)continue;c.beginPath();plump(c,x,y,s*(.8+r()*.5),r()*.9-.45);c.fillStyle=C(FOLIAGE.autumn[1+(r()*5|0)]);c.fill()}}
 // A few stones, half in the ground.
 if(n===2)for(const[x,y,s]of[[78,506,5],[86,508,3],[322,528,6],[314,531,3.4],[150,590,8],[161,593,4.6]]){oval(c,x+s*.5,y+s*.12,s*1.2,s*.26,C('#2E4030',.22));shape(c,`M${x-s} ${y}C${x-s*1.05} ${y-s*.6} ${x-s*.4} ${y-s*.85} ${x+s*.1} ${y-s*.8}S${x+s*1.1} ${y-s*.4} ${x+s} ${y}Q${x} ${y+s*.2} ${x-s} ${y}Z`,C('#8E8486'));shape(c,`M${x-s*.9} ${y-s*.2}C${x-s} ${y-s*.6} ${x-s*.4} ${y-s*.85} ${x+s*.1} ${y-s*.8}S${x+s*.5} ${y-s*.6} ${x+s*.35} ${y-s*.5}S${x-s*.4} ${y-s*.5} ${x-s*.9} ${y-s*.2}Z`,C('#C2B8B2'));blades(c,k,x-s*.8,y+.6,s*.7,4,g,r);blades(c,k,x+s*.9,y+.6,s*.6,3,g,r)}}

function hill(c,k,d,top,bot,n,rolls=ROLLS[n]){const {C,se,cover}=k,col=cover?SNOW[n]:LAND[se][n],r=rng(top*3+n);
 c.save();c.clip(new Path2D(d));c.fillStyle=lg(c,0,top,0,bot,col.map(x=>C(x)));c.fillRect(-20,top-70,440,700);rolls.forEach((q,i)=>{if(!k.whole||k.whole(q))roll(c,k,n,q,i)});
 if(cover)for(let i=0;i<46*n;i++){const y=top+r()*(bot-top),x=r()*430-20;oval(c,x,y,.4+r()*.4,.3,C(i%3?'#FFFFFF':'#A9BAE0',.8))}
 // The crest of the hill, a clean lit edge.
 const e=d.split('V')[0];line(c,e,3.2,C(cover?'#FFFFFF':col[0],.55));line(c,e,1.3,C(cover?'#FFFFFF':col[0],.95));c.restore()}

// The path, from the door over the front rise and out of the picture: [x, y, half width].
const PATH=[[246,399,6.4],[245,410,7],[238,421,7.6],[226,431,8.1],[218,442,8.5],[218,453,9],[226,465,9.7],[237,478,10.6],[246,492,11.7],[250,508,13],[248,526,14.6],[241,548,16.8],[231,574,19.8],[219,606,24],[208,640,29]];
const trail=P=>{let m;return()=>m||(m=spline(P.map(p=>[p[0],p[1]]),2).map(([x,y])=>{let i=1;while(i<P.length-1&&P[i][1]<y)i++;const a=P[i-1],b=P[i],u=(y-a[1])/(b[1]-a[1]);return[x,y,a[2]+(b[2]-a[2])*u]}))},PATHLINE=trail(PATH);
const pathAt=(y,at=PATHLINE)=>{let best=at()[0];for(const p of at())if(Math.abs(p[1]-y)<Math.abs(best[1]-y))best=p;return[best[0],best[2]]};
function pathway(c,k,y0,y1,at=PATHLINE){const {C,cover,se}=k,r=rng(44),p=at().filter(q=>q[1]>=y0-3&&q[1]<=y1+3),side=(u,w=0)=>p.map(([x,y,h],i)=>[x+u*(h+w)+Math.sin(y*.31+u)*.35*h/9+Math.sin(y*.83+u*3)*.2*h/9,y+u*h*.04]);
 const fill=(a,b,f)=>{c.fillStyle=f;c.fill(new Path2D(band(a,b)))};
 if(cover){// Trodden snow: a shallow trough with a bank on either side.
  const soft=(w,a,b,col,o)=>{c.save();c.filter=`blur(${w*c.getTransform().a}px)`;fill(a,b,C(col,o));c.restore()};
  soft(1.3,side(-1),side(1),'#D3DCEF',.8);soft(1.4,side(-1),side(-.68),'#BECBE6',.4);soft(1.8,side(-.6),side(.9),'#F6F6FB',.8);soft(1,side(.95),side(1.1),'#FFFFFF',.8);
  for(const[x,y,h]of p){if(r()>.16)continue;const u=(r()-.5)*1.25,s=h*(.13+r()*.09),px=x+u*h,a=r()*.5-.25;for(const[dy,col,o]of[[s*.1,'#FFFFFF',.8],[0,'#C3CEE8',.6]]){c.save();c.translate(px,y+dy);c.rotate(a);c.beginPath();c.ellipse(0,0,s,s*.46,0,0,7);c.fillStyle=C(col,o);c.fill();c.restore()}}}
 else{const[a,b,d]=se==='winter'?['#8A7D68','#ABA08A','#C4BBA6']:se==='autumn'?['#94703F','#CBA672','#E0C292']:['#A58A66','#D6C09A','#E8D8B6'];
  fill(side(-1,.7),side(1,.7),C(LAND[se][1][2]));fill(side(-1),side(1),C(a));fill(side(-.86),side(1),C(b));fill(side(-.45),side(.72),C(d));
  for(const[x,y,h]of p)for(let j=0;j<3;j++){const u=(r()-.5)*1.7,s=h*(.035+r()*.05);if(r()<.55)continue;oval(c,x+u*h+s*.3,y+r()*2+s*.25,s*1.1,s*.5,C(a,.55));oval(c,x+u*h,y+r()*2,s,s*.5,C(r()<.5?a:'#F1E6CC',.75))}
  for(const u of[-1,1])side(u,.4).forEach(([x,y],i)=>{const h=p[i][2];if(r()<.62)blades(c,k,x+u*r()*h*.08,y+h*.06,h*(.22+r()*.2),3,GRASS[se],r)})}}

// Two more rises in front of `far`, down to the picture's foot, with the path running on. All in the picture's own points.
const FRONT=[
 ['M-20 238C50 212 120 206 190 216S300 200 410 224V600H-20Z',208,340,[[-60,170,290,8,44,12],[180,440,306,6,40,-10]]],
 ['M-20 356C70 378 130 368 210 350S340 326 410 346V600H-20Z',344,560,[[-60,210,452,10,60,14],[200,440,486,9,60,-14]]]];
const FRONTLINE=trail([[301.5,196,10.6],[297,214,11.6],[288,238,12.8],[273,264,14.4],[257,288,16.2],[250,312,17.4],[252,336,18.8],[261,360,20.2],[270,386,22],[272,416,24],[262,452,26.5],[245,492,29.5],[228,530,33],[216,575,37]]);
/// Calm and sparse, a little larger to the front: a few tufts with flowers or fallen leaves, or stems in the snow.
function foreground(c,k){const {se,cover,C}=k,r=rng(203),clear=(x,y)=>Math.abs(x-pathAt(y,FRONTLINE)[0])>pathAt(y,FRONTLINE)[1]+5;
 FRONT.forEach(([d,top,bot,rolls],n)=>{hill(c,{...k,whole:null},d,top,bot,2,rolls);c.save();c.clip(new Path2D(d));pathway(c,k,top-10,n?580:372,FRONTLINE);c.restore();
  for(const[x,y]of[[[44,252],[128,262],[206,246],[352,250],[22,318],[104,330],[182,300],[330,304],[376,336]],[[58,408],[150,396],[332,384],[206,440],[96,476],[368,452],[24,520],[172,530],[330,528]]][n]){const s=(y-200)/360;
   if(cover){if((x+y)%3!==1)continue;c.save();c.translate(x,y);c.scale(.62+s*.5,.62+s*.5);stems(c,k,0,0,12,r);stems(c,k,7,3,8,r);c.restore();continue}
   const near=[];for(let j=0;j<5+r()*3;j++)near.push([x+(r()-.5)*(34+s*30),y+(r()-.5)*(8+s*8)]);near.sort((a,b)=>a[1]-b[1]);
   for(const[a,b]of near)if(clear(a,b))blades(c,k,a,b,(4.4+s*6)*(.7+r()*.6),3+(r()*3|0),GRASS[se],r);
   if(se==='spring'||se==='summer'){const kind=r()*3|0;if(r()<.7)for(let j=0;j<2+r()*2;j++){const a=x+(r()-.5)*(24+s*20),b=y+3+(r()-.5)*7;if(clear(a,b))flower(c,k,a,b,.8+s*.8,kind,r)}}
   if(se==='autumn')for(let j=0;j<9;j++){const a=x+(r()-.5)*(60+s*30),b=y+(r()-.5)*(20+s*16);c.beginPath();plump(c,a,b,(2.2+s*1.8)*(.8+r()*.4),r()*.9-.45);c.fillStyle=C(FOLIAGE.autumn[1+(r()*5|0)]);c.fill()}}})}

function village(c,k){const {C,se,cover,night}=k,r=rng(4),ground=new Path2D(FAR),shade=(...a)=>{c.save();c.clip(ground);softOval(...a);c.restore()},yy=x=>343-(x>200?(x-200)*.13:x<60?(60-x)*-.05:0);
 // Trees and bushes in groups, each standing on the hill with its shade beside it.
 const bush=(x,y,s,seed)=>{const q=rng(seed);shade(c,x+s*.35,y+.2,s*1.1,s*.2,C,cover?'#7F95CB':'#3E5240',.55);
  if(se==='winter'){line(c,`M${x} ${y}V${y-s*.5}`,s*.09,C('#7A6E78',.9));const arm=(x,y,a,l,w)=>{if(l<s*.13)return;const ex=x+Math.cos(a)*l,ey=y+Math.sin(a)*l;line(c,`M${x} ${y}Q${x+Math.cos(a)*l*.5+(q()-.5)*l*.2} ${y+Math.sin(a)*l*.5} ${ex} ${ey}`,w,C('#857883',.85));arm(ex,ey,a-.42-q()*.2,l*.68,w*.68);arm(ex,ey,a+.38+q()*.2,l*.66,w*.68)};softOval(c,x,y-s*.75,s*.75,s*.7,C,'#9A8E9C',.42);arm(x,y-s*.3,-1.87,s*.4,s*.06);arm(x,y-s*.35,-1.25,s*.4,s*.06);arm(x,y-s*.45,-1.57,s*.42,s*.06);return}
  const f=FOLIAGE[se],haze=h=>{const a=mix(hex(h),[214,226,214],.24);return night?css(moonlit(a)):css(a)};line(c,`M${x} ${y}V${y-s*.5}`,s*.13,C('#6B5142',.9));
  const puffs=[[-.36,-.5,.36],[.36,-.48,.36],[0,-.82,.42],[.02,-.46,.4]];for(const[a,b,w]of puffs)for(const[t,dx,dy,z]of[[1,0,0,1],[2,-.05,-.06,.82],[4,-.12,-.15,.5]]){c.beginPath();const px=x+(a+dx)*s,py=y+(b+dy)*s,R=w*s*z;c.ellipse(px,py,R*.86,R*.78,0,0,7);for(let j=0;j<12;j++){const e=j*.524;plump(c,px+Math.cos(e)*R*.82,py+Math.sin(e)*R*.74,s*.2,e+(q()-.5))}c.fillStyle=haze(f[t]);c.fill()}};
 [[22,8],[52,11],[60,7],[92,9],[101,12],[126,8],[134,10],[168,9],[196,10],[232,12],[241,8],[262,9],[276,12],[285,9],[300,8],[345,11],[374,9],[381,12]].forEach(([x,s],i)=>bush(x,yy(x)-1.2,s,i+3));
 [4,31,66,207,324,353,384].forEach((a,i)=>{const x=a+r()*4,w=11+r()*5,g=6+r()*2,h=7+r()*2,y=yy(x)+1,rf=cover?['#FFFFFF','#D9E0F0']:['#8E8194','#6E647A'],f=i%2?1:-1;shade(c,x+w*.68,y+.3,w*1.25,2.4,C,cover?'#7F95CB':'#3E5240',.7);c.save();c.translate(x+w/2,y);c.scale(f,1);
  poly(c,C('#E2C0AC'),[-w*.7,0],[-w*.7,-h],[-w*.7+g/2,-h-g*.62],[-w*.7+g,-h],[-w*.7+g,0]);poly(c,C('#BF9C94'),[-w*.7+g,0],[-w*.7+g,-h],[w*.7,-h],[w*.7,0]);poly(c,lg(c,0,-h-g*.7,0,-h,rf.map(q=>C(q))),[-w*.7+g/2-.3,-h-g*.74],[w*.7-g*.35,-h-g*.74],[w*.7+.9,-h+.4],[-w*.7+g+.6,-h+.4]);line(c,`M${-w*.7-.8} ${-h+.3}L${-w*.7+g/2} ${-h-g*.72}L${-w*.7+g+.7} ${-h+.3}`,.9,C(rf[0]));
  box(c,w*.25,-h-g*1.05,1.7,g*.55,C('#A77768'));if(cover)box(c,w*.25-.2,-h-g*1.05-.6,2.1,.9,C('#FFFFFF'),.4);const lit=night?'#FFC777':C('#7F8FA6');box(c,-w*.7+g/2-.8,-h*.62,1.7,2.1,lit);box(c,-w*.7+g+1.5,-h*.66,1.9,2.2,lit);box(c,-w*.7+g+5,-h*.66,1.9,2.2,lit);c.restore();
  // Snow or grass closes over its foot.
  if(cover)faded(c,x-w*.45,x+w*1.5,q=>{q.fillStyle=lg(q,0,y-1.3,0,y+2.6,[C('#FFFFFF'),C('#F6EEF0',0)]);q.fill(new Path2D(smooth([[x-w*.45,y-.2],[x-w*.1,y-1.1],[x+w*.4,y-.4],[x+w*.9,y-1.2],[x+w*1.5,y-.2]])+`V${y+3}H${x-w*.45}Z`))},.2);
  else for(let j=0;j<11;j++)blades(c,k,x-w*.25+j*w*.15,y+.7,1.5+r()*1.1,3,se==='winter'?['#A89D8A','#BDB5A4']:LAND[se][0].slice(1).concat(GRASS[se][1]),r)})}

/// A pine in layers: each ring of boughs droops from the trunk and lies over the ring below it.
function pine(c,k,x,y,h,seed){const {C,cover}=k,r=rng(seed*31+7),G=['#1E3D35','#2B5145','#3B6A58','#548D73','#7FB093'],lean=(r()-.5)*.03;
 c.save();c.translate(x+h*.04,y);c.transform(1,.03,.6,1,0,0);c.scale(1,.2);const sh=c.createRadialGradient(h*.06,0,0,h*.06,0,h*.42);sh.addColorStop(0,C(cover?'#6E86BE':'#2E4A34',.5));sh.addColorStop(.6,C(cover?'#6E86BE':'#2E4A34',.24));sh.addColorStop(1,C(cover?'#6E86BE':'#2E4A34',0));c.fillStyle=sh;c.fillRect(-h,-h,h*2.4,h*2);c.restore();
 poly(c,C('#4A372D'),[x-h*.02,y+h*.005],[x-h*.012,y-h*.2],[x+h*.012,y-h*.2],[x+h*.024,y+h*.005]);poly(c,C('#6B5142'),[x-h*.02,y+h*.005],[x-h*.012,y-h*.2],[x-h*.003,y-h*.2],[x-h*.006,y+h*.005]);
 const tiers=Math.round(7.4+h/34),top=y-h,cx=t=>x+lean*h*(1-t);
 /// One bough: a drooping blade from the trunk, seen from the side at the edges and from the front in the middle,
 /// with needles along it and snow on whatever faces up.
 const bough=(t,ang,w,yT,tone,ring)=>{const front=Math.cos(ang),dir=Math.sin(ang),n=9,sx=cx(t)+dir*w*.05,sy=yT,ex=cx(t)+dir*w,ey=yT+ring*(.62+.5*front)+Math.abs(dir)*w*.2,mx=sx+(ex-sx)*.62,my=sy+(ey-sy)*(.3+.2*front),half=ring*(.24+.14*front)*(1+.2*front)+w*.05*front,p=[];
  for(let j=0;j<=n;j++){const u=j/n,a=(1-u)*(1-u),b=2*u*(1-u),g=u*u,tx=(1-u)*(mx-sx)+u*(ex-mx),ty=(1-u)*(my-sy)+u*(ey-my),l=N2(tx,ty)||1;p.push([a*sx+b*mx+g*ex,a*sy+b*my+g*ey,tx/l,ty/l,half*Math.pow(Math.sin(Math.PI*Math.min(1,.2+u*.8)),.75)])}
  // The two sides: `up` faces the sky, `down` hangs.
  const s=dir<0?1:-1,off=(q,v)=>[q[0]-q[3]*q[4]*v*s*-1,q[1]+q[2]*q[4]*v*s*-1],edge=(v,cut)=>{const out=[];for(let j=0;j<n;j++){const q=p[j],z=p[j+1],m=[(q[0]+z[0])/2,(q[1]+z[1])/2,(q[2]+z[2])/2,(q[3]+z[3])/2,(q[4]+z[4])/2],k0=off(q,v*(1-cut)),k1=off(m,v*(1+cut*.55*(.6+r()*.8)));out.push(k0,[k1[0]+m[2]*q[4]*.55*cut,k1[1]+m[3]*q[4]*.55*cut+half*.12*cut])}out.push([p[n][0],p[n][1]]);return out};
  const hang=dir<0?-1:1,upper=edge(-hang,.16+.3*front),lower=edge(hang,.42),d=[...upper,...lower.reverse()];
  c.fillStyle=C(G[0]);c.beginPath();d.forEach(([x,y],j)=>j?c.lineTo(x+ring*.03,y+ring*.13):c.moveTo(x+ring*.03,y+ring*.13));c.fill();
  c.fillStyle=C(G[tone]);c.beginPath();d.forEach(([x,y],j)=>j?c.lineTo(x,y):c.moveTo(x,y));c.fill();
  c.beginPath();for(let j=1;j<n*2;j++){const q=p[Math.min(n,j/2|0)],v=(r()*1.5-.75),a=off(q,v),l=ring*(.12+r()*.1),e=v<0?-1:1;c.moveTo(a[0],a[1]);c.lineTo(a[0]+q[2]*l+(-q[3])*l*.35*e*s*-1,a[1]+q[3]*l+q[2]*l*.35*e*s*-1+l*.2)}c.strokeStyle=C(G[Math.min(4,tone+1)],.85);c.lineWidth=Math.max(.35,h*.0045);c.stroke();
  // Its snow: a soft tongue from the trunk outward that leaves the needles at the end bare.
  if(cover&&r()<.9){const end=.56+r()*.24,m=7,a=[],b=[];for(let j=0;j<=m;j++){const u=j/m*end,q=p[Math.min(n,Math.round(u*n*2)/2|0)],z=p[Math.min(n,(u*n|0)+1)],f=u*n-(u*n|0),at=q.map((v,e)=>v+(z[e]-v)*f),round=(.4+.6*Math.pow(1-Math.pow(j/m,3),.6))*(1+.13*Math.sin(j*2.1+ang*5));
    a.push(off(at,-hang*(.55+.42*Math.abs(dir))*round));b.push(off(at,hang*(.72-.5*Math.abs(dir))*round))}
   snow.push([a,b,dir])}};
 let snow=[];
 // The tongues of a ring run together into one blanket, blue along its lower edge.
 const blanket=()=>{const lay=(dy,f)=>{for(const[a,b,dir]of snow){c.fillStyle=f(dir);c.fill(new Path2D(smooth([...a,...b.slice().reverse()].map(([x,y])=>[x,y+dy]))+'Z'))}},e=h*.0075;lay(e,()=>C('#A9BADF'));lay(0,d=>C(d>.55?'#DCE4F5':d>.1?'#EEF2FB':'#FFFFFF'));snow=[]};
 if(cover){c.save();c.beginPath();c.rect(x-h,y-h*2,h*2,h*2.006);c.clip()}// The lowest needles end in the snow.
 for(let i=tiers;i>=0;i--){const t=(i+.4)/(tiers+.4),yT=top+h*(.022+.783*Math.pow(t,1.3)),ring=h*(.034+.125*Math.pow(t,.75)),w=h*(.004+.28*Math.pow(t,.82))*(.9+r()*.2);
  const count=(t<.16?3:t<.4?4:t<.7?6:8)+(t>.16&&i%2),list=[];for(let j=0;j<count;j++){const u=j/(count-1)*2-1;list.push([u*1.45+(Math.abs(u)<.99?(r()-.5)*.34:0),w*(.78+r()*.4)])}
  list.sort((a,b)=>Math.abs(b[0])-Math.abs(a[0]));for(const[a,l]of list)bough(t,a,l,yT+(r()-.5)*h*.014,a<-.7?3:a<.05?2:a<.8?2-(r()<.4):1,ring);if(cover)blanket()}
 if(cover)c.restore();
 // The tip: a soft shoot that the last boughs hide the foot of.
 const tx=cx(0),q=h*.012;c.fillStyle=C(G[3]);c.fill(new Path2D(`M${tx-q} ${top+h*.07}Q${tx-q*.5} ${top+h*.03} ${tx+q*.2} ${top}Q${tx+q} ${top+h*.035} ${tx+q*1.1} ${top+h*.07}Z`));for(const s of[-1,1]){c.beginPath();leafAt(c,tx+s*q*1.1,top+h*.05,h*.05,s>0?.95:2.19);c.fillStyle=C(G[s>0?2:3]);c.fill()}
 if(cover){c.fillStyle=C('#FFFFFF');c.fill(new Path2D(`M${tx-q*.9} ${top+h*.045}Q${tx-q*.6} ${top+h*.012} ${tx+q*.2} ${top-h*.003}Q${tx+q*.7} ${top+h*.02} ${tx+q*.6} ${top+h*.036}Q${tx} ${top+h*.03} ${tx-q*.9} ${top+h*.045}Z`));drifts(c,k,[[x-h*.33,x+h*.35,y+h*.004,h*.03,h*.09]])}
 else for(let i=0;i<9;i++)blades(c,k,x+(i-4)*h*.035,y+h*.02+r()*h*.012,h*(.045+r()*.03),4,GRASS[k.se],r)}
