// One place in every season, weather and hour. Everything is painted in daylight colours;
// the night painting uses the same colours seen by moonlight, and the hour blends the two.
const W=390,H=560,Q=3;
const rng=s=>()=>{s|=0;s=s+0x6D2B79F5|0;let t=Math.imul(s^s>>>15,1|s);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296};
const cv=(w,h)=>{const c=document.createElement('canvas');c.width=w;c.height=h;return c};
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)),css=(a,o=1)=>`rgba(${a.map(v=>Math.max(0,Math.min(255,v))|0).join()},${o})`;
const asHex=a=>'#'+a.map(v=>Math.round(v).toString(16).padStart(2,'0')).join('');
const mix=(a,b,t)=>a.map((v,i)=>v+(b[i]-v)*t),lerp=(a,b,t)=>a+(b-a)*t,sm=t=>{t=Math.max(0,Math.min(1,t));return t*t*(3-2*t)};
const moonlit=a=>[a[0]*.36+10,a[1]*.34+8,a[2]*.54+24];
// The ground by moonlight: its own brightness, in blue, so that green and brown grass don't turn to mud.
const moonground=a=>{const l=a[0]*.3+a[1]*.59+a[2]*.11;return mix(moonlit(a),[l*.27+10,l*.36+14,l*.6+36],.72)};
// Snow by moonlight: toward the blue of the other lands' ground, and still the lightest of them.
const snowlit=a=>{const l=a[0]*.3+a[1]*.59+a[2]*.11,s=Math.max(0,Math.min(1,(Math.min(...a)-130)/60));return mix(moonlit(a),[l*.31+14,l*.385+14,l*.6+28],.72*s)};
const ink=(night,cover)=>(h,o=1)=>css(night?(cover?snowlit:moonlit)(hex(h)):hex(h),o);
const lg=(c,x0,y0,x1,y1,st)=>{const g=c.createLinearGradient(x0,y0,x1,y1);st.forEach((s,i)=>g.addColorStop(i/(st.length-1),s));return g};
const glow=(c,x,y,r,rgb,a=1)=>{const g=c.createRadialGradient(x,y,0,x,y,r);[.62,.22,.06,0].forEach((v,i)=>g.addColorStop(i/3,css(rgb,v*a)));c.fillStyle=g;c.fillRect(x-r,y-r,r*2,r*2)};
const poly=(c,f,...p)=>{c.fillStyle=f;c.beginPath();p.forEach(([x,y],i)=>i?c.lineTo(x,y):c.moveTo(x,y));c.closePath();c.fill()};
const shape=(c,d,f)=>{c.fillStyle=f;c.fill(new Path2D(d))},line=(c,d,w,s)=>{c.strokeStyle=s;c.lineWidth=w;c.stroke(new Path2D(d))};
const oval=(c,x,y,a,b,f,r=0)=>{c.fillStyle=f;c.beginPath();c.ellipse(x,y,a,b,r,0,7);c.fill()},box=(c,x,y,w,h,f,r=0)=>{c.fillStyle=f;c.beginPath();c.roundRect(x,y,w,h,r);c.fill()};
const star=(c,x,y,r,f)=>{c.fillStyle=f;c.beginPath();for(let i=0;i<10;i++){const a=i*Math.PI/5-Math.PI/2,q=i%2?r*.5:r;c.lineTo(x+Math.cos(a)*q,y+Math.sin(a)*q)}c.fill()};

const SNOW=[['#F3E6E4','#CFD6EA','#B4C4E2'],['#FFF7EE','#DCE2F0','#C3D0E8'],['#FFFDF8','#F0EEF0','#E9E6EC']];
const LAND={
 spring:[['#E3EBC4','#BBD3A2','#9CC08E'],['#DDEBA6','#A9CF82','#7DB56C'],['#CDE490','#93C472','#74AC62']],
 summer:[['#D6E3AC','#A6C68C','#82AE7A'],['#CBDD88','#86B563','#5C9650'],['#B4D070','#6EA552','#4F8A48']],
 autumn:[['#F0DDB0','#D9B884','#BE9868'],['#F1D08A','#D2A35A','#AE7C44'],['#E7BE72','#C08C4A','#9C6C3C']],
 winter:[['#D5DADD','#B3B8BE','#9299B2'],['#CBCDBE','#A3A59A','#858999'],['#C2C2AE','#999A8D','#80839A']]};
const LEAF={spring:['#CF7F9C','#F0AFC2','#FFE0E6'],summer:['#2F6B45','#4C9152','#8FC468'],autumn:['#93401E','#D4722A','#F4B044']};
const PAPER={spring:'#F1F5E4',summer:'#EDF4DC',autumn:'#FBF0DD',winter:'#F6F2EE'};
const FAR='M-20 352C40 318 96 330 150 340S270 322 320 312S390 322 420 316V640H-20Z',MID='M-20 418C40 384 120 366 200 368S340 384 420 404V640H-20Z',NEAR='M-20 476C60 446 130 462 210 470S340 458 420 474V640H-20Z';
const PATHWAY='M246 400C250 420 214 428 218 450S262 484 236 580';

// The same three rises further to the left, for `far`, 420 points over. Each runs into its own at the seam,
// and no roll crosses it (`k.whole`).
const LEFT=['M-20 338C60 320 130 326 200 344S350 380 400 352H402V900H-20Z','M-20 396C70 374 170 382 250 408S350 446 400 418H402V900H-20Z','M-20 470C60 450 170 462 230 482S320 506 400 476H402V900H-20Z'];

const CAM={wide:[0,0,1],far:[-430,168.5,.46],yard:[0,0,1],tree:[-18,128.5,1.17],door:[138,262,1.56],lights:[108,262,1.95]};
/// A clip for what runs on over the crest of a rise: it starts a little above the crest, so that no line of it shows through.
const raised=d=>{const p=new Path2D();p.addPath(new Path2D(d),new DOMMatrix([1,0,0,1,0,-1.4]));return p};
/// Paints within it as one piece. Clipped one by one, each layer would leave a little of the last along the edge.
function over(c,d,paint){const o=cv(c.canvas.width,c.canvas.height),g=o.getContext('2d');g.setTransform(c.getTransform());g.lineCap=g.lineJoin='round';paint(g);c.save();c.clip(raised(d));c.setTransform(1,0,0,1,0,0);c.drawImage(o,0,0);c.restore()}
const cache=new Map();
function land(se,cover,night,cam,lit){const key=[se,cover,night,cam,lit].join();if(cache.has(key))return cache.get(key);if(cache.size>26)cache.delete(cache.keys().next().value);
 const o=cv(W*Q,H*Q),c=o.getContext('2d'),[x,y,z]=CAM[cam],k={se,cover,night,C:ink(night,cover),G:night&&!cover?(h,o=1)=>css(moonground(hex(h)),o):ink(night,cover)};c.scale(Q*z,Q*z);c.translate(-x,-y);c.lineCap=c.lineJoin='round';
 if(cam==='far'){leftward(c,{...k,whole:q=>q[1]<=400});k.whole=q=>q[0]>=-20}
 const seen=k.path=cam!=='yard';hill(c,k,FAR,320,420,0);village(c,k);hill(c,k,MID,368,560,1);
 if(seen){c.save();c.clip(new Path2D(MID));pathway(c,k,399,480);c.restore()}
 meadow(c,k,1,408,466);tree(c,k);pine(c,k,304,398,58,5);pine(c,k,338,404,112,2);pine(c,k,368,414,78,3);if(seen)house(c,k,214,398,1.05,lit);if(seen&&night)windowlight(c,k);
 const near=cam==='far'?NEAR.replace('V640','V900'):NEAR;hill(c,k,near,456,580,2);if(seen){over(c,near,g=>pathway(g,k,466,640))}meadow(c,k,2,478,620);pine(c,k,14,496,96,7);if(cam==='far'){c.setTransform(Q,0,0,Q,0,0);foreground(c,k)}cache.set(key,o);return o}

// Open land to the left of the tree, with pines across the hollow and no one's house.
function leftward(c,k){c.save();c.translate(-420,0);hill(c,k,LEFT[0],320,420,0);for(const[x,y,h,s]of[[96,342,26,11],[112,344,34,12],[131,345,24,13],[262,372,20,14],[274,375,27,15]])pine(c,k,x,y,h,s);
 hill(c,k,LEFT[1],368,560,1);meadow(c,k,1,424,470);pond(c,k,160,455,84,12);pine(c,k,40,404,74,16);pine(c,k,66,408,52,17);hill(c,k,LEFT[2],456,580,2);shrub(c,k,262,470,26,5);meadow(c,k,2,492,620);c.restore()}

// The hour: how much daylight, how much of the low gold light.
const SUN={winter:[7.3,16.6],spring:[6.3,19.5],summer:[5.5,20.4],autumn:[7,18.3]};
function light(se,h){const[a,b]=SUN[se],e=h>a&&h<b?Math.sin(Math.PI*(h-a)/(b-a)):-Math.min(1,Math.min(Math.abs(h-a),Math.abs(h-b))*.4);return{day:sm((e+.14)/.42),gold:Math.exp(-(((e-.05)/.2)**2)),up:e>-.05}}
const SKY={night:['#171A42','#252A62','#46407F','#6A5590'],day:['#79B6E6','#A8D4F0','#D6ECF3','#F8F0DC'],gold:['#4A559C','#A07AAE','#F0A088','#FFD094'],greyN:['#1E2240','#2C3154','#3D4168','#50527A'],greyD:['#93A1B4','#AEB9C6','#C6CED6','#DADDDD']};for(const k in SKY)SKY[k]=SKY[k].map(hex);
const bodyAt=h=>{const u=(h-6)/17;return[34+322*u,168-60*Math.sin(Math.PI*u)]};
const parts=(()=>{const r=rng(5);return Array.from({length:240},()=>({x:r()*W,y:r()*H,z:r(),p:r()*7}))})();

// s: se,h,cloud,rain,snow,fog,wind,storm,cover, lan(terns), feet, lit, fresh
function outdoors(c,w,h,s,cam='wide'){const L=light(s.se,s.h),k=w/W,Hh=h/k,o=s.cloud||0,[cx,cy,z]=CAM[cam];c.save();c.scale(k,k);c.beginPath();c.rect(0,0,W,Hh);c.clip();
 const sky=SKY.night.map((n,i)=>{let a=mix(n,SKY.day[i],L.day);a=mix(a,SKY.gold[i],L.gold*.88*(1-o*.55));a=mix(a,mix(SKY.greyN[i],SKY.greyD[i],L.day),o*.82);return s.storm?mix(a,[38,42,66],s.storm*.55):a});
 c.fillStyle=lg(c,0,0,0,370,sky.map(a=>css(a)));c.fillRect(0,0,W,H);
 c.save();c.scale(z,z);c.translate(-cx,-cy);
 const dark=1-L.day;if(dark>.35&&o<.8){const r=rng(12);for(let i=0;i<46;i++){const x=r()*W,y=20+r()*250,a=(dark-.35)*1.5*(1-o);glow(c,x,y,5+r()*7,[255,236,200],a*.6);oval(c,x,y,.7+r(),.7+r(),`rgba(255,246,220,${a})`)}}
 if(cam==='wide'||cam==='yard'){const[x,y]=bodyAt(Math.max(6,Math.min(23,s.h))),a=1-sm((o-.4)/.4);c.globalAlpha=a;glow(c,x,y,L.up?120:100,L.up?[255,224,150]:[255,230,190],.95);const g=c.createRadialGradient(x-6,y-6,0,x,y,34);(L.up?['#FFFDF0','#FFE9A8','#FFC868']:['#FFF9E6','#FFEBC2','#EFCB94']).forEach((q,i)=>g.addColorStop(i/2,q));oval(c,x,y,27,27,g);if(!L.up)[[8,-6,5],[-7,7,7],[5,12,4]].forEach(q=>oval(c,x+q[0],y+q[1],q[2],q[2]*.8,'rgba(206,164,116,.35)'));c.globalAlpha=1}
 const r=rng(33),n=4+Math.round(o*16),st=s.storm||0,top=mix(mix(moonlit([200,186,236]),[255,255,255],L.day),[255,206,180],L.gold*.7*(1-o)),low=mix(mix([58,58,104],[176,192,216],L.day),[206,130,150],L.gold*.7*(1-o));
 const T1=mix(mix(top,[166,176,194],o*.45*L.day),[92,98,124],st*.7),T2=mix(mix(low,[122,134,160],o*.5*L.day),[48,52,78],st*.7),deck=sm((o-.5)/.35);
 if(deck>0)ceiling(c,deck,T1,T2);
 for(let i=0;i<Math.round(4+o*5);i++){const x=r()*450-30,y=deck?112+(i%4)*32+r()*16:104+r()*120;cloud(c,x,y,.7+r()*.65+o*.5,i,T1,T2,(.9-deck*.25)*(.5+Math.min(.5,o*2)))}
 if(cam==='wide'&&o>.55){const[x,y]=bodyAt(Math.max(6,Math.min(23,s.h)));glow(c,x,y,70,L.day>.4?[255,250,230]:[220,214,240],.75)}
 if(s.storm>.5){line(c,'M300 150L282 206L298 204L274 270L290 266L270 318',5,'rgba(255,246,210,.25)');line(c,'M300 150L282 206L298 204L274 270L290 266L270 318',1.8,'#FFF8DC')}
 c.restore();
 const N=land(s.se,s.cover,true,cam,s.lit),D=land(s.se,s.cover,false,cam,s.lit);c.drawImage(N,0,0,W,H);c.globalAlpha=L.day;c.drawImage(D,0,0,W,H);c.globalAlpha=1;
 c.save();c.scale(z,z);c.translate(-cx,-cy);
 if(L.gold>.1){c.globalCompositeOperation='soft-light';const ga=L.gold*.5*(1-o*.6);c.fillStyle=lg(c,0,180,0,350,[css([255,170,110],0),css([255,170,110],ga)]);c.fillRect(-20,180,440,500);c.globalCompositeOperation='source-over'}
 if(dark>.25&&cam!=='yard'){c.globalCompositeOperation='screen';const a=Math.min(1,dark*1.15)*.75,lit=s.lit||[1,1,1,1,1];LIGHTS.forEach((v,i)=>lit[i]&&glow(c,214+(v[0]+v[2]/2)*1.05,398+(v[1]+v[3]/2)*1.05,42,[255,176,92],a));if(lit[4])glow(c,...porchLight(),30,[255,200,120],a);c.globalCompositeOperation='source-over'}
 if(s.rain>.2)[[214,452,26],[252,486,34],[150,440,22],[312,448,28]].forEach(([x,y,q])=>{oval(c,x,y,q,q*.17,css(mix(sky[2],[255,255,255],.12),s.rain*.75));line(c,`M${x-q*.5} ${y}h${q*.7}`,.9,`rgba(255,255,255,${s.rain*.5})`)});
 if(o>.4){c.globalCompositeOperation='multiply';c.fillStyle=css([120,132,166],(o-.4)*(.38+(s.storm||0)*.55));c.fillRect(-20,-20,440,660);c.globalCompositeOperation='source-over'}
 if(s.feet)footprints(c,s,dark);
 if(s.lan)lanterns(c,s.lan,dark,s.fresh,s.themes);
 if(s.se==='summer'&&dark>.6&&!s.rain){const q=rng(9);for(let i=0;i<30;i++){const x=q()*W,y=380+q()*130;glow(c,x,y,9,[226,255,140],.9);oval(c,x,y,1.3,1.3,'#F4FFC2')}}
 c.restore();
 if(s.fog){for(const[y,a]of[[300,.7],[370,.85],[440,.8]]){c.fillStyle=lg(c,0,y-80,0,y+80,[0,s.fog*a,0].map(v=>css(mix([104,104,152],[240,242,244],L.day),v)));c.fillRect(0,y-80,W,160)}c.fillStyle=css(mix([104,104,152],[236,239,243],L.day),s.fog*.25);c.fillRect(0,0,W,H)}
 falling(c,s,L);c.restore();return L}

function falling(c,s,L){if(s.rain)for(const p of parts.slice(0,s.rain*210)){const l=9+p.z*20,sl=.2+(s.storm||0)*.35;line(c,`M${p.x} ${p.y}l${-l*sl} ${l}`,.5+p.z*.9,L.day>.5?`rgba(250,253,255,${.4+p.z*.5})`:`rgba(196,210,246,${.22+p.z*.38})`)}
 if(s.snow)for(const p of parts.slice(0,s.snow*230))oval(c,p.x,p.y,.7+p.z*p.z*2.6,.7+p.z*p.z*2.6,`rgba(255,255,255,${.45+p.z*.5})`);
 const drift=s.wind||(s.se==='autumn'&&!s.rain&&!s.snow?.25:0);if(drift&&!s.snow){const l=(LEAF[s.se]||['#A39A88','#C9BFA8','#E6DDCB']).map(ink(L.day<.5));for(const p of parts.slice(0,drift*70))oval(c,p.x,150+p.y*.65,2+p.z*2.4,1+p.z*1.2,l[p.p%3|0],p.p+p.y*.02);if(s.wind)for(let i=0;i<7;i++)line(c,`M${i*70-30} ${190+i*37%150}q40 -9 74 0t52 -4`,1.2,`rgba(255,255,255,${s.wind*.4})`)}}
const drift=(s,e)=>{const w=s.wind||0;for(const p of parts){if(s.rain){const v=(9+p.z*9)*e;p.y+=v;p.x-=v*(.2+(s.storm||0)*.35)}else if(s.snow){p.y+=(.5+p.z*1.5)*e;p.x+=(Math.sin(p.y*.02+p.p)*.4-w*2)*e}else{p.y+=(.3+p.z*.6)*e;p.x+=(.4+w*4+p.z)*e}if(p.y>H){p.y=-12;p.x=Math.random()*W}if(p.x<-12)p.x=W+8;if(p.x>W+12)p.x=-8}};

function lanterns(c,n,dark,fresh,themes){const l=hang(),a=.3+dark*.7,small=n>60;for(let i=0;i<Math.min(n,l.length);i++){const[x,y]=l[i],b=themes&&x<72,last=fresh&&i===n-1,q=last?1.7:small?.62:1;if(!small||last||i%4===0)glow(c,x,y+4,(last?34:15)*(small&&!last?.8:1),b?[255,150,180]:[255,196,110],a);
  if(b){for(let j=0;j<5;j++)oval(c,x+Math.cos(j*1.257)*2,y+4+Math.sin(j*1.257)*2,1.7,1.3,'#FFC6D4',j*1.257);oval(c,x,y+4,1,1,'#FFF0B0')}else{line(c,`M${x} ${y}v${2.4*q}`,.7,'#4A372D');oval(c,x,y+5*q,2.3*q,2.8*q,'#E28B3E');oval(c,x,y+5*q,1.7*q,2.3*q,'#FFE3A0')}}}
// In snow it's footprints up the path. The rest of the year it's shoes by the door.
function footprints(c,s,dark){const t=new Path2D(PATHWAY);if(s.cover){const col=ink(dark>.5)('#6E82B4',.95),lane=[[236,560],[243,540],[249,520],[250,502],[244,487],[233,473],[222,461],[217,448],[221,435],[232,426],[242,417]];for(let w=0;w<s.feet;w++)lane.forEach(([x,y],i)=>{const q=w===2?.55:1,g=y/480;oval(c,x+[-5,6,1][w]*g+(i%2?1.7:-1.7)*q*g,y+(w?4:0),2*g*q,3.2*g*q,col,.15)})}
 else{const C=ink(dark>.5);for(let w=0;w<s.feet;w++){const x=262+[0,9,17][w],q=[1,.82,.5][w],f=['#3E5A86','#D9593F','#F2B63C'][w];for(const d of[0,3.4*q]){box(c,x+d,393-6*q,2.6*q,6*q,C(f),1);box(c,x+d,398-3*q,4*q,2.4*q,C(f),1)}}}}

// Her room, at every age. The window looks out on the same tree, and the star stays on the sill.
function room(c,w,h,s,age,item){const L=light(s.se,s.h),k=w/W;c.save();c.scale(k,k);c.lineCap=c.lineJoin='round';
 const paint=night=>{const o=cv(W*Q,H*Q),c=o.getContext('2d'),C=ink(night);c.scale(Q,Q);c.lineCap='round';if(age===0){WALLS.paint(c,night);return o}const wl=[['#F6DDCB','#FBEEDF'],['#DCEBE6','#F2F5EA'],['#D3DAEC','#EDEBF4'],['#F0E4D6','#FAF3EA']][age];
  c.fillStyle=lg(c,0,0,0,400,wl.map(x=>C(x)));c.fillRect(0,0,W,H);const q=rng(3);for(let i=0;i<80;i++){const x=(i%10)*42+((i/10|0)%2)*21,y=(i/10|0)*50+14;if(age===1)star(c,x,y,3,C('#5E9A8A',.16))}
  c.fillStyle=lg(c,0,396,0,560,[C('#D9AE84'),C('#F3E2CC')]);c.fillRect(0,396,W,170);for(let i=0;i<9;i++)line(c,`M${i*56-30} 396L${i*76-110} 560`,1,C('#8A5A38',.22));box(c,0,388,W,9,C('#FFFFFF'));
  c.clearRect(98,104,194,214);c.strokeStyle=C('#E2CDB6');c.lineWidth=14;c.strokeRect(98,104,194,214);c.strokeStyle=C('#FFF8EC');c.lineWidth=8;c.strokeRect(97,103,194,214);line(c,'M195 104V318M98 200H292',4.5,C('#FFF8EC'));box(c,80,322,230,12,C('#FFF8EC'),2);box(c,80,332,230,4,C('#D9BFA4'));
  const cu=[['#EDB99F','#F9DCC6'],['#8EC1B4','#CDE6DC'],['#8D94C4','#C9CDE8'],['#E0C4A6','#F5E6D4']][age];for(const f of[0,1]){c.save();if(f){c.translate(W,0);c.scale(-1,1)}c.beginPath();c.moveTo(-6,66);c.lineTo(104,66);c.bezierCurveTo(108,180,74,300,92,392);for(let q=92;q>-6;q-=14)c.quadraticCurveTo(q-7,396.500,q-14,392.500);c.lineTo(-6,66);c.closePath();c.save();c.shadowColor=C('#4A2A3A',.45);c.shadowBlur=9;c.shadowOffsetY=5;c.fillStyle=C(cu[0]);c.fill();c.restore();c.clip();c.fillStyle=lg(c,0,0,110,0,[C(cu[0]),C(cu[1]),C(cu[0])]);c.fillRect(-6,60,120,340);for(let i=0;i<8;i++)line(c,`M${i*14} 66Q${i*14+8} 230 ${i*13} 392`,5,i%2?C('#FFFFFF',.16):C('#4A2A3A',.12));c.fillStyle=lg(c,0,372,0,397,[C('#4A2A3A',0),C('#4A2A3A',.1)]);c.fillRect(-6,372,120,26);line(c,'M-6 387.500H100',.8,C('#4A2A3A',.2));c.restore()}line(c,'M-4 66H396',6,C('#9C6B4C'));
  // The app draws the mobile, because it stirs. The crib, its cloth, the lamp, the bookcase and the box are furniture.js's.
  if(age===1){oval(c,170,470,160,12,C('#5E4A38',.28));box(c,40,350,12,110,C('#C98F5E'),4);box(c,300,372,12,88,C('#C98F5E'),4);box(c,46,400,262,46,C('#B97E50'),5);box(c,50,384,254,34,C('#FFFFFF'),8);oval(c,86,380,34,15,C('#FFFFFF'));shape(c,'M118 376C180 364 260 366 306 380V438H112Z',C('#F2B63C'));for(let i=0;i<5;i++)for(let j=0;j<2;j++)star(c,140+i*36,396+j*26,6,C(j%2?'#E8607C':'#FFFFFF'));
   box(c,318,436,24,24,C('#E8607C'),3);box(c,344,436,24,24,C('#5E9ACB'),3);box(c,331,412,24,24,C('#7DB56C'),3);poly(c,C('#E8607C'),[338,96],[362,124],[338,164],[316,124]);line(c,'M338 96V164M316 124H362M338 164q-14 22 2 40t-6 30',1.5,C('#7A3E50'));box(c,18,120,52,40,C('#FFFFFF'),2);shape(c,'M26 150l12 -14l12 14v6h-24zM56 156v-12',C('#E07B2C'));oval(c,56,140,7,8,C('#7DB56C'));oval(c,92,370,9,8,C('#A8764E'));oval(c,92,358,7,7,C('#A8764E'));oval(c,87,352,3,3,C('#A8764E'));oval(c,97,352,3,3,C('#A8764E'))}
  if(age===2){oval(c,196,474,170,11,C('#3E3A58',.26));box(c,60,384,272,12,C('#A8764E'),3);box(c,70,394,9,78,C('#8A5A38'));box(c,313,394,9,78,C('#8A5A38'));box(c,246,396,68,40,C('#B98558'),3);line(c,'M272 416h16',3,C('#5E3A24'));[['#D9593F',44],['#3E5A86',52],['#F2B63C',40],['#7DB56C',48],['#B58BD9',44]].forEach(([f,q],i)=>box(c,78+i*11,384-q,10,q,C(f),1));box(c,180,352,52,30,C('#5A6078'),3);box(c,184,355,44,24,night?'#A9C4F0':C('#DCE8F4'),2);box(c,170,381,72,4,C('#7A8098'),2);
   box(c,150,424,60,10,C('#5E9ACB'),5);line(c,'M180 434V466M160 472L180 460L200 472',5,C('#4A5068'));oval(c,358,436,18,21,C('#D98A4A'));oval(c,358,408,13,15,C('#D98A4A'));oval(c,358,428,6,6,C('#4A2A1A'));box(c,355,326,6,84,C('#5E3A24'),2);line(c,'M8 84Q80 124 150 86T300 88T384 84',1.2,C('#4A5068'));for(let i=0;i<13;i++)oval(c,16+i*30,90+Math.abs(Math.sin(i*1.35))*14,3,4,night?'#FFE3A0':C('#F7D88C'));line(c,'M300 384V350L318 334',3.5,C('#4A5068'));poly(c,night?'#FFDFA0':C('#F2B63C'),[308,326],[330,336],[322,350],[304,340])}
  if(age===3){oval(c,150,470,150,11,C('#5E4A38',.24));box(c,30,346,12,114,C('#C98F5E'),4);box(c,276,372,12,88,C('#C98F5E'),4);box(c,36,404,246,40,C('#B97E50'),5);box(c,40,384,240,36,C('#FFFFFF'),8);shape(c,'M98 380C160 374 240 374 282 384V436H94Z',C('#E9DCCB'));oval(c,72,378,32,13,C('#FFFFFF'));box(c,304,402,66,56,C('#C99A66'),2);poly(c,C('#E0B684'),[304,402],[318,384],[384,384],[370,402]);line(c,'M337 402V458',5,C('#E8D2A8'));box(c,326,376,30,20,C('#D9593F'),2);box(c,322,370,36,8,C('#3E5A86'),1);[[18,120,50,38],[322,112,44,56]].forEach(a=>{c.strokeStyle=C('#C9B49C',.7);c.lineWidth=1.5;c.setLineDash([4,4]);c.strokeRect(...a);c.setLineDash([])})}
  return o};
 const key='room'+age,get=n=>{const q=key+n;if(!cache.has(q))cache.set(q,paint(n));return cache.get(q)};
 c.save();c.beginPath();c.rect(98,104,194,214);c.clip();c.translate(98,104-62);outdoors(c,194,280,{...s,lan:s.lan||29,feet:0},'yard');c.restore();
 c.drawImage(get(true),0,0,W,H);c.globalAlpha=L.day;c.drawImage(get(false),0,0,W,H);c.globalAlpha=1;
 const dark=1-L.day;if(dark>.2){c.globalCompositeOperation='screen';if(age===0)glow(c,352,334,210,[255,186,104],dark*.95);if(age===1)glow(c,196,260,260,[255,190,130],dark*.35);if(age===2){glow(c,300,360,170,[255,196,110],dark*.95);glow(c,205,366,80,[150,190,255],dark*.5)}if(age===3)glow(c,196,240,230,[220,200,255],dark*.35);c.globalCompositeOperation='source-over'}
 if(item){glow(c,126,310,34,[255,206,120],.6+dark*.4);star(c,126,310,11,'#C9853A');star(c,125.4,309,9.6,'#FFE09A')}
 if(age===3){shape(c,'M232 246C220 236 204 232 190 236C204 238 212 243 220 250C212 254 208 258 206 264C216 260 226 260 236 260C246 259 252 254 254 249L261 247L254 244C250 240 242 241 238 244Z','#F0A24E');shape(c,'M228 252C224 236 228 222 242 210C242 226 244 236 240 248Z','#FFD894')}
 c.restore();return L}
