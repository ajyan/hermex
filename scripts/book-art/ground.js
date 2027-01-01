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
 faded(c,x0,x1,g=>{g.fillStyle=lg(g,0,y-h-d*.55,0,y,[k.G(k.cover?'#94A9D8':col[2],0),k.G(k.cover?'#94A9D8':col[2],k.cover?.68:.62)]);g.fill(new Path2D(s+`V${y-h-d*.6}H${x0}Z`));
  g.globalCompositeOperation='destination-out';g.fill(new Path2D(s+`V${y+d}H${x0}Z`));g.globalCompositeOperation='source-over';
  g.fillStyle=lg(g,0,y-h,0,y+d,[k.G(k.cover?'#FFFFFF':col[0],k.cover?.95:.7),k.G(k.cover?'#FFFFFF':col[0],k.cover?.5:.25),k.G(k.cover?'#FFFFFF':col[0],0)]);g.fill(new Path2D(s+`V${y+d}H${x0}Z`))},.45)}

const softOval=(c,x,y,a,b,C,col,o)=>{c.save();c.translate(x,y);c.scale(1,b/a);const g=c.createRadialGradient(0,0,0,0,0,a);[1,.8,.35,0].forEach((v,i)=>g.addColorStop(i/3,C(col,o*v)));c.fillStyle=g;c.fillRect(-a,-a,a*2,a*2);c.restore()};
/// A tuft of grass. In a winter without snow its tips are white with frost.
function blades(c,k,x,y,h,n,cols,r){for(let i=0;i<n;i++){const u=n>1?i/(n-1)*2-1:0,a=x+u*h*.38,lean=u*h*.42+(r()-.5)*h*.25,t=h*(1-.35*Math.abs(u))*(.75+r()*.45),w=h*.085+.12;c.beginPath();c.moveTo(a-w,y);c.quadraticCurveTo(a+lean*.15-w*.6,y-t*.6,a+lean,y-t);c.quadraticCurveTo(a+lean*.3+w,y-t*.5,a+w,y);c.fillStyle=k.G(cols[(i*2+(r()*2|0))%cols.length]);c.fill();
 // Frost lies along the upper side of most blades, a third as wide as the blade, and runs out to a point at either end.
 if(k.se==='winter'&&!k.cover&&h>1.6&&i%3!==2){const s=Math.abs(lean)<h*.06?-1:-Math.sign(lean),at=q=>{const v=1-q,side=s<0?-1:1,m=s<0?[a+lean*.15-w*.6,y-t*.6]:[a+lean*.3+w,y-t*.5],e=a+side*w;return[v*v*e+2*v*q*m[0]+q*q*(a+lean),v*v*y+2*v*q*m[1]+q*q*(y-t)]},p=[.34,.55,.78,1].map(at),d=w*.66*-s;
  c.beginPath();c.moveTo(...p[0]);c.quadraticCurveTo(p[1][0],p[1][1],...p[2]);c.lineTo(...p[3]);c.lineTo(p[2][0]+d*.5,p[2][1]+w*.3);c.quadraticCurveTo(p[1][0]+d,p[1][1],...p[0]);c.fillStyle=k.G('#F2F6FB',.85);c.fill()}}}
const GRASS={spring:['#5F9E5A','#7DB56C','#A9CF82'],summer:['#3F7C41','#5C9650','#8DBE66'],autumn:['#8F6B34','#B5873F','#D9B05E'],winter:['#6C6159','#94815C','#BFA676']};
function flower(c,k,x,y,s,kind,r){const {se,C}=k,lean=(r()-.5)*s*1.4,fy=y-s*(4.2+r()*1.6),fx=x+lean;line(c,`M${x} ${y}Q${x} ${y-s*2.4} ${fx} ${fy}`,s*.34,C('#4F8A4C'));c.beginPath();leafAt(c,x+s*.7,y-s*1.3,s*2,-.7);c.fillStyle=C('#5E9A58');c.fill();
 if(se==='spring'){const f=['#E8607C','#F6C64B','#FFF6F0'][kind%3];c.beginPath();leafAt(c,fx-s*.55,fy-s*.8,s*2.6,-1.85);leafAt(c,fx+s*.55,fy-s*.8,s*2.6,-1.29);c.fillStyle=C(f);c.fill();c.beginPath();leafAt(c,fx,fy-s*.7,s*2.5,-1.57);c.fillStyle=C(asHex(mix(hex(f),[90,30,60],.16)));c.fill()}
 else{c.beginPath();for(let j=0;j<9;j++){const a=j*.698;leafAt(c,fx+Math.cos(a)*s*1.05,fy+Math.sin(a)*s*.72,s*1.5,a)}c.fillStyle=C(kind%3?'#FFFDF6':'#F7D24A');c.fill();oval(c,fx,fy,s*.52,s*.4,C(kind%3?'#E8A62C':'#C97F22'))}}

/// Dry stems standing in the snow, which closes over their foot.
function stems(c,k,x,y,h,r){const {C}=k;for(let i=0;i<4;i++){const l=(r()-.45)*h*.7,t=h*(.6+r()*.5),b=x+(i-1.5)*.9;line(c,`M${b} ${y}Q${b+l*.2} ${y-t*.6} ${b+l} ${y-t}`,.42,C('#A08A78'));c.beginPath();for(let j=0;j<4;j++)leafAt(c,b+l*(1-j*.09),y-t+j*1.1,1.7,-1.2+(j%2)*.9);c.fillStyle=C('#8C7564');c.fill()}
 faded(c,x-8,x+9,g=>{g.fillStyle=lg(g,0,y-1.4,0,y+3,[C('#FFFFFF'),C('#FFFFFF',0)]);g.fill(new Path2D(`M${x-8} ${y+3}V${y}Q${x} ${y-3} ${x+9} ${y}V${y+3}Z`))})}

/// Bare twigs that still have their dark red berries.
function berries(c,k,x,y,h,r){const {C}=k,fruit=[];softOval(c,x+h*.3,y+.4,h*.7,h*.12,C,'#3C3E5E',.4);
 for(let i=0;i<8;i++){const u=i/7*2-1,lean=u*h*.62+(r()-.5)*h*.16,t=h*(1-.3*Math.abs(u))*(.8+r()*.3),b=x+u*h*.1,at=q=>[b+lean*q*q*.9+lean*.1*q,y-t*q*(1.12-.12*q)];line(c,smooth([0,.2,.4,.6,.8,1].map(at)),h*.032,C(i%2?'#6B4640':'#855A4C'));
  for(const q of[.52,.7,.86,1]){const[a,e]=at(q),d=(i+q*10|0)%2?1:-1,l=h*.11;line(c,`M${a} ${e}l${d*l} ${-l*.5}`,h*.02,C('#6B4640'));fruit.push([a+d*l,e-l*.4,h*(.036+r()*.014)]);if(r()<.5)fruit.push([a,e-l*.3,h*.034])}}
 for(const[a,b,s]of fruit){oval(c,a,b,s,s*1.05,C('#8E2230'));oval(c,a-s*.22,b-s*.28,s*.5,s*.46,C('#CF4A4C'))}
 blades(c,k,x-h*.2,y+1,h*.2,4,GRASS.winter,r);blades(c,k,x+h*.22,y+1.2,h*.17,4,GRASS.winter,r)}

/// Grass in drifts of tufts, thicker to the front, and flowers in small groups. In snow, only a few dry stems.
function meadow(c,k,n,top,bot){const {se,cover,C}=k,r=rng(71+n*9),items=[],away=(x,y)=>k.path&&Math.abs(x-pathAt(y)[0])<pathAt(y)[1]+3;
 if(cover){if(n===2)for(const[x,y,h]of[[60,520,9],[66,523,7],[306,512,8],[352,566,12],[361,570,9],[118,588,13],[127,592,10]])stems(c,k,x,y,h,r)
  return}
 for(let i=0;i<(n===2?46:24);i++){const x=r()*430-20,y=top+4+Math.pow(r(),.8)*(bot-top),near=(y-380)/200,count=2+r()*4;for(let j=0;j<count;j++)items.push([x+(r()-.5)*26*(.5+near),y+(r()-.5)*7*(.5+near),near])}
 items.sort((a,b)=>a[1]-b[1]);const g=GRASS[se];
 for(const[x,y,near]of items){if(away(x,y)||y<top+2)continue;blades(c,k,x,y,(2.2+Math.max(0,near)*6.5)*(.7+r()*.6),3+(r()*3|0),g,r)}
 if(n===2||se!=='winter'){if(se==='spring'||se==='summer')for(let i=0;i<(n===2?15:6);i++){const x=r()*410-10,y=top+10+r()*(bot-top-10),near=Math.max(.1,(y-390)/200),kind=r()*3|0;for(let j=0;j<2+r()*3;j++){const a=x+(r()-.5)*20*(.4+near),b=y+(r()-.5)*7;if(!away(a,b))flower(c,k,a,b,.55+near*.95,kind,r)}}
  if(se==='autumn')for(let i=0;i<(n===2?150:70);i++){const x=r()*420-15,y=top+5+r()*(bot-top),s=1.6+Math.max(0,(y-390)/200)*3;if(Math.sin(x*.04+y*.07)+r()*1.4<.55)continue;c.beginPath();plump(c,x,y,s*(.8+r()*.5),r()*.9-.45);c.fillStyle=C(FOLIAGE.autumn[1+(r()*5|0)]);c.fill()}}
 if(n===2&&se==='winter')for(const[x,y,h]of[[63,519,17],[300,508,13],[356,549,15]])berries(c,k,x,y,h,r);
 // A few stones, half in the ground.
 if(n===2)for(const[x,y,s]of[[78,506,5],[86,508,3],[322,528,6],[314,531,3.4],[150,590,8],[161,593,4.6]]){oval(c,x+s*.5,y+s*.12,s*1.2,s*.26,C('#2E4030',.22));shape(c,`M${x-s} ${y}C${x-s*1.05} ${y-s*.6} ${x-s*.4} ${y-s*.85} ${x+s*.1} ${y-s*.8}S${x+s*1.1} ${y-s*.4} ${x+s} ${y}Q${x} ${y+s*.2} ${x-s} ${y}Z`,C('#8E8486'));shape(c,`M${x-s*.9} ${y-s*.2}C${x-s} ${y-s*.6} ${x-s*.4} ${y-s*.85} ${x+s*.1} ${y-s*.8}S${x+s*.5} ${y-s*.6} ${x+s*.35} ${y-s*.5}S${x-s*.4} ${y-s*.5} ${x-s*.9} ${y-s*.2}Z`,C('#C2B8B2'));blades(c,k,x-s*.8,y+.6,s*.7,4,g,r);blades(c,k,x+s*.9,y+.6,s*.6,3,g,r)}}

function hill(c,k,d,top,bot,n,rolls=ROLLS[n]){const {G:C,se,cover}=k,col=cover?SNOW[n]:LAND[se][n],r=rng(top*3+n);
 c.save();c.clip(new Path2D(d));c.fillStyle=lg(c,0,top,0,bot,col.map(x=>C(x)));c.fillRect(-20,top-70,440,700);rolls.forEach((q,i)=>{if(!k.whole||k.whole(q))roll(c,k,n,q,i)});
 if(cover)for(let i=0;i<46*n;i++){const y=top+r()*(bot-top),x=r()*430-20;oval(c,x,y,.4+r()*.4,.3,C(i%3?'#FFFFFF':'#A9BAE0',.8))}
 // Frost lies where the ground is open to the sky: a pale bloom on the rises, and a glint here and there.
 if(se==='winter'&&!cover){for(const q of rolls)if(!k.whole||k.whole(q))softOval(c,(q[0]+q[1])/2,q[2]-q[3]*.3+5,(q[1]-q[0])*.4,q[4]*.34+3,C,'#EDF2F8',.2);for(let i=0;i<50*n+20;i++){const y=top+r()*(bot-top),x=r()*430-20,w=.5+(y-top)/(bot-top)*1.1;line(c,`M${x} ${y}h${w}`,.3+w*.14,C('#FFFFFF',.55))}}
 // The crest of the hill, a clean lit edge.
 const e=d.split('V')[0];line(c,e,3.2,C(cover?'#FFFFFF':col[0],.55));line(c,e,1.3,C(cover?'#FFFFFF':col[0],.95));c.restore()}

// The path, from the door over the front rise and out of the picture: [x, y, half width].
const PATH=[[246,399,6.4],[245,410,7],[238,421,7.6],[226,431,8.1],[218,442,8.5],[218,453,9],[226,465,9.7],[237,478,10.6],[246,492,11.7],[250,508,13],[248,526,14.6],[241,548,16.8],[231,574,19.8],[219,606,24],[208,640,29]];
const trail=P=>{let m;return()=>m||(m=spline(P.map(p=>[p[0],p[1]]),2).map(([x,y])=>{let i=1;while(i<P.length-1&&P[i][1]<y)i++;const a=P[i-1],b=P[i],u=(y-a[1])/(b[1]-a[1]);return[x,y,a[2]+(b[2]-a[2])*u]}))},PATHLINE=trail(PATH);
const pathAt=(y,at=PATHLINE)=>{let best=at()[0];for(const p of at())if(Math.abs(p[1]-y)<Math.abs(best[1]-y))best=p;return[best[0],best[2]]};
function pathway(c,k,y0,y1,at=PATHLINE){const {cover,se}=k,C=k.night&&!cover?(h,o=1)=>css(mix(moonlit(hex(h)),moonground(hex(h)),.8).map(v=>v*.9),o):k.C,r=rng(44),p=at().filter(q=>q[1]>=y0-3&&q[1]<=y1+3),side=(u,w=0)=>p.map(([x,y,h],i)=>[x+u*(h+w)+Math.sin(y*.31+u)*.35*h/9+Math.sin(y*.83+u*3)*.2*h/9,y+u*h*.04]);
 const fill=(a,b,f)=>{c.fillStyle=f;c.fill(new Path2D(band(a,b)))};
 if(cover){// Trodden snow: a shallow trough with a bank on either side.
  const soft=(w,a,b,col,o)=>{c.save();c.filter=`blur(${w*c.getTransform().a}px)`;fill(a,b,C(col,o));c.restore()};
  soft(1.3,side(-1),side(1),'#D3DCEF',.8);soft(1.4,side(-1),side(-.68),'#BECBE6',.4);soft(1.8,side(-.6),side(.9),'#F6F6FB',.8);soft(1,side(.95),side(1.1),'#FFFFFF',.8);}// Only their prints mark it, and the app draws those.
 else{const[a,b,d]=se==='winter'?['#6F6878','#9A93A0','#C2BEC6']:se==='autumn'?['#94703F','#CBA672','#E0C292']:['#A58A66','#D6C09A','#E8D8B6'];
  fill(side(-1,.7),side(1,.7),C(LAND[se][1][2]));fill(side(-1),side(1),C(a));fill(side(-.86),side(1),C(b));fill(side(-.45),side(.72),C(d));
  for(const[x,y,h]of p)for(let j=0;j<3;j++){const u=(r()-.5)*1.7,s=h*(.035+r()*.05);if(r()<.55)continue;oval(c,x+u*h+s*.3,y+r()*2+s*.25,s*1.1,s*.5,C(a,.55));oval(c,x+u*h,y+r()*2,s,s*.5,C(r()<.5?a:'#F1E6CC',.75))}
  if(se==='winter')for(const u of[-1,1]){c.save();c.filter=`blur(${.5*c.getTransform().a}px)`;line(c,smooth(side(u*.97)),1.1,C('#F2F6FC',.7));c.restore()}
  for(const u of[-1,1])side(u,.4).forEach(([x,y],i)=>{const h=p[i][2];if(r()<.62)blades(c,k,x+u*r()*h*.08,y+h*.06,h*(.22+r()*.2),3,GRASS[se],r)})}}

// Two more rises in front of `far`, down to the picture's foot, with the path running on. All in the picture's own points.
const FRONT=[
 ['M-20 238C50 212 120 206 190 216S300 200 410 224V600H-20Z',208,340,[[-60,170,290,8,44,12],[180,440,306,6,40,-10]]],
 ['M-20 356C70 378 130 368 210 350S340 326 410 346V600H-20Z',344,560,[[-60,210,452,10,60,14],[200,440,486,9,60,-14]]]];
const FRONTLINE=trail([[301.5,196,10.6],[297,214,11.6],[288,238,12.8],[273,264,14.4],[257,288,16.2],[250,312,17.4],[252,336,18.8],[261,360,20.2],[270,386,22],[272,416,24],[262,452,26.5],[245,492,29.5],[228,530,33],[216,575,37]]);
/// A pond in the hollow: the sky in it, rushes at its edge, and ice on it in winter.
function pond(c,k,x,y,w,h){const {C,cover,se,night}=k,ice=se==='winter',r=rng(58),rim=(s,dy=0)=>{const p=[];for(let i=0;i<=28;i++){const a=i%28/28*Math.PI*2,e=s*(1+.1*Math.sin(a*2+1)+.1*Math.sin(a*3+.6)+.05*Math.sin(a*5+2)),b=Math.sin(a);p.push([x+Math.cos(a)*w*e+b*w*.06,y+dy+(b<0?-Math.pow(-b,.9)*h*.78:Math.pow(b,.72)*h*1.22)*e])}return new Path2D(smooth(p)+'Z')};
 c.fillStyle=k.G(cover?'#A9BBE2':ice?'#6F6A70':GRASS[se][0],.9);c.fill(rim(1.05,-1));c.fillStyle=k.G(cover?'#FFFFFF':LAND[se][2][0],.8);c.fill(rim(1.05,.9));
 const sky=night?ice?['#5C66A8','#6E78BA','#8890CC']:['#3A4488','#4C559C','#7A78B4']:ice?cover?['#9DB9D6','#BBD1E4','#D9E7F1']:['#8298AE','#9CB0C2','#B9C8D3']:['#6FA6CC','#9CC8E2','#D2E8F0'];
 c.save();c.clip(rim(1));c.fillStyle=lg(c,0,y-h,0,y+h,sky);c.fillRect(x-w*1.2,y-h*1.3,w*2.4,h*2.6);
 c.fillStyle=lg(c,0,y-h,0,y-h*.35,[css(night?[22,26,66]:[52,84,96],.5),css(night?[22,26,66]:[52,84,96],0)]);c.fillRect(x-w*1.2,y-h*1.3,w*2.4,h*1.2);// the bank's shade
 if(ice){for(const[a,b,l,t]of[[-.5,-.1,.5,.05],[-.1,.35,.6,-.04],[.3,-.25,.4,.08],[-.25,.1,.2,-.2]])line(c,`M${x+a*w} ${y+b*h}q${l*w*.5} ${-h*.14} ${l*w} ${t*h*2}`,.55,night?'rgba(206,214,250,.45)':'rgba(255,255,255,.9)');if(cover)for(const[a,b,s]of[[-.72,.3,.34],[.62,.42,.4],[.2,-.72,.3]])softOval(c,x+a*w,y+b*h,w*s,h*.5,C,'#FFFFFF',.95)}
 else for(const[a,b,l]of[[-.45,.05,.34],[.1,.42,.5],[.3,-.2,.22],[-.2,-.42,.2]])line(c,`M${x+a*w} ${y+b*h}h${l*w}`,.6,night?'rgba(190,196,240,.4)':'rgba(255,255,255,.75)');
 c.restore();
 // Rushes, a few of them with their brown heads.
 for(const[a,b,n]of[[-.98,.12,7],[-.84,.5,5],[.93,-.1,6],[.72,-.72,4]])for(let i=0;i<n;i++){const q=x+a*w+(i-n/2)*1.9,f=y+b*h+r()*1.6,t=9+r()*7,l=(r()-.4)*4;if(cover&&i%2)continue;line(c,`M${q} ${f}Q${q} ${f-t*.6} ${q+l} ${f-t}`,.75,k.G(cover||ice?'#9A8668':GRASS[se][i%3]));if(i%3===0){const e=q+l*.86,g=f-t*.9;line(c,`M${e} ${g-1.6}v3.4`,1.5,C('#6B4630'))}}}

/// A low round bush: in leaf, in berry, or under its snow.
function shrub(c,k,x,y,s,seed){const {C,se,cover}=k,r=rng(seed);softOval(c,x+s*.45,y+.3,s*1.35,s*.2,C,cover?'#6E86BE':'#2E4030',.55);
 if(se==='winter'){berries(c,cover?{...k,se:'snow'}:k,x,y,s*.95,r);if(cover){drifts(c,k,[[x-s*.7,x+s*.75,y+s*.12,s*.16,s*.2]]);for(const[a,b,w]of[[-.3,-.62,.2],[.08,-.86,.22],[.36,-.6,.18]]){c.fillStyle=C('#B4C4E6');c.beginPath();c.ellipse(x+a*s,y+b*s+.5,w*s,w*s*.42,0,0,7);c.fill();c.fillStyle=C('#FFFFFF');c.beginPath();c.ellipse(x+a*s,y+b*s,w*s,w*s*.4,0,0,7);c.fill()}}return}
 const cols=se==='spring'?['#3E7A4C','#5F9E5A','#7DB56C','#98C77E','#BCDC9A','#DDEFC0']:FOLIAGE[se],q={...k,se:'summer'};
 c.save();c.translate(x,y);c.scale(s/16,s/16);c.translate(-CROWN.x,-CROWN.y);for(const[a,b,R]of[[-8,-7,9],[8,-6.5,8.5],[0,-12,9.5],[-2,-4.5,8]])clump(c,q,{x:CROWN.x+a,y:CROWN.y+b,R},seed*9+a+20,cols);c.restore();
 for(let i=0;i<9;i++)blades(c,k,x+(i-4)*s*.19,y+1.4,s*(.16+r()*.12),3,GRASS[se],r)}

/// A split-rail fence along the rise, ending short of the path.
function fence(c,k){const {C,cover}=k,r=rng(91),at=x=>[x,229-16*Math.sin((x+20)/250*1.9)+(x>150?(x-150)*.03:0)],posts=[];for(let i=0,x=-12;x<236;i++){const q=x/236;posts.push([...at(x),16.5-q*2.2+r()*1.4,(r()-.5)*1.3]);x+=36-q*4+r()*4}
 const wood=['#54463F','#85736A','#B8A698'],rail=(a,b,u0,u1,w)=>{const p=[];for(let i=0;i<=6;i++){const t=-.04+i/6*1.08;p.push([lerp(a[0]+a[3]*u0,b[0]+b[3]*u1,t),lerp(a[1]-a[2]*u0,b[1]-b[2]*u1,t)+Math.sin(t*3.1)*.7+(r()-.5)*.4])}
  const edge=d=>p.map(([x,y],i)=>[x,y+d*(1-.3*Math.abs(i/3-1))]);c.fillStyle=C(wood[0]);c.fill(new Path2D(band(edge(-w),edge(w))));c.fillStyle=C(wood[1]);c.fill(new Path2D(band(edge(-w),edge(w*.35))));c.fillStyle=C(cover?'#FFFFFF':wood[2]);c.fill(new Path2D(band(edge(cover?-w*1.9:-w),edge(-w*.42))))};
 // Each post's shadow starts at its foot and lies along the ground to the lower right; the rails' run from one to the next.
 const dusk=cover?'#6E86BE':'#2E4030',cast=(x,y,u)=>[x+.6+u*11,y+.5+u*3.4];c.save();c.filter=`blur(${.35*c.getTransform().a}px)`;
 for(let i=0;i<posts.length;i++){const[x,y,h]=posts[i],[a,b]=cast(x,y,1);poly(c,lg(c,x,y,a,b,[C(dusk,.5),C(dusk,.12)]),[x-1,y+.5],[x+1.6,y+.3],[a+.6,b-.5],[a-.6,b+.5]);if(i)for(const u of[.4,.78])line(c,`M${cast(posts[i-1][0],posts[i-1][1],u).join(' ')}L${cast(x,y,u).join(' ')}`,1,C(dusk,.34-u*.2))}c.restore();
 for(let i=0;i<posts.length-1;i++){const[a,b]=[posts[i],posts[i+1]];rail(a,b,.38+r()*.05,.38+r()*.05,1.05);rail(a,b,.76+r()*.05,.76+r()*.05,1)}
 for(const[x,y,h,l]of posts){const w=1.55;c.fillStyle=C(wood[1]);c.fill(new Path2D(`M${x-w} ${y+.8}L${x+l-w*.86} ${y-h+.7}L${x+l+w*.2} ${y-h-.5}L${x+l+w*.9} ${y-h+.9}L${x+w} ${y+.8}Z`));c.fillStyle=C(wood[2]);c.fill(new Path2D(`M${x-w} ${y+.8}L${x+l-w*.86} ${y-h+.7}L${x+l+w*.2} ${y-h-.5}L${x+l-w*.1} ${y-h+1}L${x-w*.3} ${y+.8}Z`));c.fillStyle=C(wood[0]);c.fill(new Path2D(`M${x+w*.45} ${y+.8}L${x+l+w*.45} ${y-h+.6}L${x+l+w*.9} ${y-h+.9}L${x+w} ${y+.8}Z`));
  if(cover){c.fillStyle=C('#FFFFFF');c.beginPath();c.ellipse(x+l,y-h+.2,w*1.35,1.5,0,0,7);c.fill();drifts(c,k,[[x-7,x+8,y+1.6,1.6,2.4]])}else blades(c,k,x+.6,y+1.4,3.6+r()*2,5,GRASS[k.se],r)}}

/// A low wall of field stones, its foot in the grass, that runs out of the picture on the right.
function wall(c,k){const {C,cover,se}=k,r=rng(36),top=x=>338-(x-288)*.045+Math.sin(x*.05)*1.2,stone=['#6E6770','#968E92','#C3BBB6'],done=[];softOval(c,352,352,86,4.5,C,cover?'#6E86BE':'#2E4030',.5);
 for(let row=2;row>=0;row--)for(let x=292+(2-row)*-3+r()*4+row*4;x<398;){const w=8+r()*7,h=5.2+r()*1.6,y=top(x+w/2)+13-row*4.6,m=x+w/2,tone=r(),p=[];for(let i=0;i<=12;i++){const a=i%12/12*Math.PI*2,e=1+((i%12*7+row*3)%5-2)*.022;p.push([m+Math.sign(Math.cos(a))*Math.pow(Math.abs(Math.cos(a)),.62)*w*.53*e,y-h/2+Math.sign(Math.sin(a))*Math.pow(Math.abs(Math.sin(a)),.68)*h*.54*e])}
   const d=new Path2D(smooth(p)+'Z');c.fillStyle=C('#3E3A4A');c.save();c.translate(.35,.55);c.fill(d);c.restore();c.save();c.clip(d);c.fillStyle=lg(c,m-w*.3,y-h*1.1,m+w*.3,y,[stone[2],stone[1],stone[0]].map(q=>C(asHex(mix(hex(q),tone<.3?[150,128,112]:[120,124,140],.22)))));c.fillRect(x-4,y-h-4,w+8,h+8);for(let i=0;i<5;i++)oval(c,x+r()*w,y-r()*h,.5+r()*.7,.3,C(r()<.5?'#DDD6D0':'#575262',.5));if(!cover&&se!=='winter'&&r()<.3)softOval(c,x+w*.3,y-h*.95,w*.45,h*.42,C,'#6E9A55',.85);c.restore();
   if(row===2)done.push([m,y-h,w]);x+=w+.5}
 if(cover){const a=[],b=[];const[x0,y0,w0]=done[0];a.push([x0-w0*.62,y0+2.2],[x0-w0*.55,y0-.6]);b.push([x0-w0*.62,y0+2.2],[x0-w0*.42,y0+2.8]);done.forEach(([x,y,w],i)=>{a.push([x-w*.25,y-2.2-r()*.9],[x+w*.25,y-2.7-r()*.5]);b.push([x-w*.25,y+1+r()*.6],[x+w*.15,y+1.7+r()*.8],[x+w*.5,y+.2])});for(const[dy,f]of[[.9,'#AFC0E4'],[0,'#FFFFFF']]){c.fillStyle=C(f);c.fill(new Path2D(band(a.map(([x,y])=>[x,y+dy]),b.map(([x,y])=>[x,y+dy]))))}
  // It has drifted over the lowest stones.
  bank(c,k,262,470,351.5,6,13,3)}
 else for(let i=0;i<34;i++){const x=284+i*3.4;blades(c,k,x,top(x)+15+r()*1.6,4+r()*4.5,4,GRASS[se],r)}}

/// Calm and sparse, a little larger to the front: a few tufts with flowers or fallen leaves, or stems in the snow.
function foreground(c,k){const {se,cover,C}=k,r=rng(203),clear=(x,y)=>Math.abs(x-pathAt(y,FRONTLINE)[0])>pathAt(y,FRONTLINE)[1]+5;
 FRONT.forEach(([d,top,bot,rolls],n)=>{hill(c,{...k,whole:null},d,top,bot,2,rolls);over(c,d,g=>pathway(g,k,top-10,n?580:372,FRONTLINE));if(n){wall(c,k);shrub(c,k,42,392,23,8)}else{fence(c,k);shrub(c,k,344,247,17,7)}
  for(const[x,y]of[[[44,252],[128,262],[206,246],[352,250],[22,318],[104,330],[182,300],[330,304],[376,336]],[[58,408],[150,396],[332,384],[206,440],[96,476],[368,452],[24,520],[172,530],[330,528]]][n]){const s=(y-200)/360;
   if(cover){if((x+y)%3!==1)continue;c.save();c.translate(x,y);c.scale(.62+s*.5,.62+s*.5);stems(c,k,0,0,12,r);stems(c,k,7,3,8,r);c.restore();continue}
   const near=[];for(let j=0;j<5+r()*3;j++)near.push([x+(r()-.5)*(34+s*30),y+(r()-.5)*(8+s*8)]);near.sort((a,b)=>a[1]-b[1]);
   for(const[a,b]of near)if(clear(a,b))blades(c,k,a,b,(4.4+s*6)*(.7+r()*.6),3+(r()*3|0),GRASS[se],r);
   if(se==='spring'||se==='summer'){const kind=r()*3|0;if(r()<.7)for(let j=0;j<2+r()*2;j++){const a=x+(r()-.5)*(24+s*20),b=y+3+(r()-.5)*7;if(clear(a,b))flower(c,k,a,b,.8+s*.8,kind,r)}}
   if(se==='autumn')for(let j=0;j<9;j++){const a=x+(r()-.5)*(60+s*30),b=y+(r()-.5)*(20+s*16);c.beginPath();plump(c,a,b,(2.2+s*1.8)*(.8+r()*.4),r()*.9-.45);c.fillStyle=C(FOLIAGE.autumn[1+(r()*5|0)]);c.fill()}}})}

function village(c,k){const {C,se,cover,night}=k,r=rng(4),ground=new Path2D(FAR),shade=(...a)=>{c.save();c.clip(ground);softOval(...a);c.restore()},yy=x=>343-(x>200?(x-200)*.13:x<60?(60-x)*-.05:0);
 // Trees and bushes in groups, each standing on the hill with its shade beside it.
 const bush=(x,y,s,seed)=>{const q=rng(seed);shade(c,x+s*.35,y+.2,s*1.1,s*.2,C,cover?'#7F95CB':'#3E5240',.55);
  if(se==='winter'){line(c,`M${x} ${y}V${y-s*.5}`,s*.09,C('#7A6E78',.9));const arm=(x,y,a,l,w)=>{if(l<s*.085)return;const ex=x+Math.cos(a)*l,ey=y+Math.sin(a)*l;line(c,`M${x} ${y}Q${x+Math.cos(a)*l*.5+(q()-.5)*l*.2} ${y+Math.sin(a)*l*.5} ${ex} ${ey}`,w,C('#857883',.85));arm(ex,ey,a-.42-q()*.2,l*.68,w*.68);arm(ex,ey,a+.38+q()*.2,l*.66,w*.68)};arm(x,y-s*.28,-1.95,s*.4,s*.065);arm(x,y-s*.33,-1.2,s*.4,s*.065);arm(x,y-s*.45,-1.57,s*.44,s*.065);return}
  // The same leaves as the big tree's, seen through the air between: paler by day, and by night sunk in the hill's own dark.
  const haze=(h,o=1)=>{const a=mix(hex(h),[206,222,210],.26);return css(night?mix(moonlit(a),moonground(hex(LAND[se][0][1])),.55):a,o)},q2={...k,se:se==='spring'?'summer':se,night:false,C:haze},cols=FOLIAGE[se];
  line(c,`M${x} ${y}V${y-s*.5}`,s*.13,haze('#6B5142'));c.save();c.translate(x,y);c.scale(s/26,s/26);for(const[a,b,R]of[[-7.5,-14,8.5],[7.5,-13.5,8.5],[0,-21,9.5],[.5,-12.5,8.5]]){c.save();c.translate(a-CROWN.x,b-CROWN.y);clump(c,q2,{x:CROWN.x,y:CROWN.y,R},seed*7+(a|0)+30,cols);c.restore()}c.restore()};
 [[22,8],[52,11],[60,7],[92,9],[101,12],[126,8],[134,10],[168,9],[196,10],[232,12],[241,8],[262,9],[276,12],[285,9],[300,8],[345,11],[374,9],[381,12]].forEach(([x,s],i)=>bush(x,yy(x)-1.2,s,i+3));
 [4,31,66,207,324,353,384].forEach((a,i)=>{const x=a+r()*4,w=11+r()*5,g=6+r()*2,h=7+r()*2,y=yy(x)+1,rf=cover?['#FFFFFF','#D9E0F0']:['#8E8194','#6E647A'],f=i%2?1:-1;shade(c,x+w*.68,y+.3,w*1.25,2.4,C,cover?'#7F95CB':'#3E5240',.7);c.save();c.translate(x+w/2,y);c.scale(f,1);
  poly(c,C('#E2C0AC'),[-w*.7,0],[-w*.7,-h],[-w*.7+g/2,-h-g*.62],[-w*.7+g,-h],[-w*.7+g,0]);poly(c,C('#BF9C94'),[-w*.7+g,0],[-w*.7+g,-h],[w*.7,-h],[w*.7,0]);poly(c,lg(c,0,-h-g*.7,0,-h,rf.map(q=>C(q))),[-w*.7+g/2-.3,-h-g*.74],[w*.7-g*.35,-h-g*.74],[w*.7+.9,-h+.4],[-w*.7+g+.6,-h+.4]);line(c,`M${-w*.7-.8} ${-h+.3}L${-w*.7+g/2} ${-h-g*.72}L${-w*.7+g+.7} ${-h+.3}`,.9,C(rf[0]));
  box(c,w*.25,-h-g*1.05,1.7,g*.55,C('#A77768'));if(cover)box(c,w*.25-.2,-h-g*1.05-.6,2.1,.9,C('#FFFFFF'),.4);const lit=night?'#FFC777':C('#7F8FA6');box(c,-w*.7+g/2-.8,-h*.62,1.7,2.1,lit);box(c,-w*.7+g+1.5,-h*.66,1.9,2.2,lit);box(c,-w*.7+g+5,-h*.66,1.9,2.2,lit);c.restore();
  // Snow or grass closes over its foot.
  if(cover)faded(c,x-w*.45,x+w*1.5,q=>{q.fillStyle=lg(q,0,y-1.3,0,y+2.6,[C('#FFFFFF'),C('#F6EEF0',0)]);q.fill(new Path2D(smooth([[x-w*.45,y-.2],[x-w*.1,y-1.1],[x+w*.4,y-.4],[x+w*.9,y-1.2],[x+w*1.5,y-.2]])+`V${y+3}H${x-w*.45}Z`))},.2);
  else for(let j=0;j<11;j++)blades(c,k,x-w*.25+j*w*.15,y+.7,1.5+r()*1.1,3,se==='winter'?['#A89D8A','#BDB5A4']:LAND[se][0].slice(1).concat(GRASS[se][1]),r)})}

/// Snow that has closed over the foot of something: whole, so that nothing shows through, and gone into the ground below
/// it and at either end.
function bank(c,k,x0,x1,y,h,d,seed){const a=[],n=22,wide=x1-x0;for(let i=0;i<=n;i++){const u=i/n;a.push([x0+wide*u,y-h*(.45+.55*Math.sin(Math.PI*u))*(.84+.16*Math.sin(u*11+seed)+.1*Math.sin(u*23+seed*2))])}
 faded(c,x0,x1,g=>{g.fillStyle=lg(g,0,y-h,0,y+d,[k.C('#FFFFFF'),k.C('#FFFFFF'),k.C('#FFFFFF',.5),k.C('#FFFFFF',0)]);g.fill(new Path2D(smooth(a)+`V${y+d}H${x0}Z`))},.16)}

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
 if(cover){c.fillStyle=C('#FFFFFF');c.fill(new Path2D(`M${tx-q*.9} ${top+h*.045}Q${tx-q*.6} ${top+h*.012} ${tx+q*.2} ${top-h*.003}Q${tx+q*.7} ${top+h*.02} ${tx+q*.6} ${top+h*.036}Q${tx} ${top+h*.03} ${tx-q*.9} ${top+h*.045}Z`));bank(c,k,x-h*.42,x+h*.45,y+h*.006,h*.038,h*.085,seed)}
 else for(let i=0;i<9;i++)blades(c,k,x+(i-4)*h*.035,y+h*.02+r()*h*.012,h*(.045+r()*.03),4,GRASS[k.se],r)}

/// What falls out of the lit windows and the door onto the ground: each pane's own patch, low and wide because the ground
/// is seen at a slant, sharp and bright by the wall and lost a little way out. The shrubs under the sill catch some.
function windowlight(c,k){const warm=(o,f=1)=>css([236*f,156*f,80*f],o),ground=new Path2D(MID);c.save();c.clip(ground);c.globalCompositeOperation='screen';
 const soft=(b,f)=>{c.save();c.filter=`blur(${b*c.getTransform().a}px)`;f();c.restore()};
 for(const[x,w]of[[150.5,30],[171.5,30],[206.7,40]])soft(1.6,()=>softOval(c,x,397.5,w*.62,5.5,(_,o)=>warm(o),0,.34));
 // [left, right] of each window, and how far its light reaches. Its two rows of panes land one beyond the other.
 for(const[l,r,far]of[[142.6,158.4,15],[163.6,179.4,15],[196.2,217.2,19]])soft(.8,()=>{const m=(l+r)/2,top=399.2,at=(x,v)=>[m+(x-m)*(1+v*.34)+v*7,top+v*far];
  for(const[v0,v1]of[[0,.42],[.5,1]])for(const[a,b]of[[l,m-.7],[m+.7,r]])poly(c,lg(c,0,top,0,top+far,[warm(.62),warm(.3),warm(0)]),at(a,v0),at(b,v0),at(b,v1),at(a,v1))});
 // The door's lies over the steps and down the first bend of the path.
 soft(.8,()=>{const p=PATHLINE().filter(q=>q[1]>=405&&q[1]<=437),e=(u,i)=>{const[x,y,h]=p[i];return[x+u*h*.8,y]};if(p.length>2){c.fillStyle=lg(c,0,404,0,437,[warm(.6),warm(.26),warm(0)]);c.fill(new Path2D(band(p.map((q,i)=>e(-1,i)),p.map((q,i)=>e(1,i)))))}
  poly(c,warm(.3),[238,399],[253,399],[255,405],[236,405])});
 c.restore()}
