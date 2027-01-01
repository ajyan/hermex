// The big tree. Its trunk and limbs are drawn by hand; the finer branches grow from them into the crown's outline,
// each toward the nearest open air, so they never tangle. The wood is painted as one fused solid, lit from the upper left.
const TREE={x:96,y:404};
const CROWN={x:88,y:262,w:84,h:81};
// Where the sky shows through the leaves: [x, y, radius]. Never two alike on one level, which would look like eyes.
const GAPS={
 spring:[[62,307,7.5],[79,288,4.5],[136,256,4.5]],
 summer:[[127,304,7],[111,289,4],[47,259,5]],
 autumn:[[52,288,6],[69,303,4],[117,241,7],[101,217,3.5]]};
// Each season's outline: where the leaves reach less far [angle, how much, how wide]. 0 is right, -1.57 is up.
const DIPS={
 spring:[[-2.35,.1,.3],[-.35,.16,.3]],
 summer:[[-1.95,.15,.22],[-.75,.12,.25],[2.95,.1,.3]],
 autumn:[[-1.2,.17,.25],[.15,.14,.25],[-2.7,.14,.25]]};

// By hand: [x, y] along each limb, its half width where it leaves and where it ends. The first is the trunk.
// `bare` is the share of it nearest the trunk that carries no branches.
const LIMBS=[
 {pts:[[96,414],[95.5,398],[94,382],[94.5,366],[97,352],[98,338],[96,318]],r:[10.6,2.6],bare:1},
 {pts:[[94,372],[89,362],[79,355],[65,351],[51,349.5],[38,344],[26,334],[16,321]],r:[4.9,.25],bare:.34}, // the low bough
 {pts:[[52,349.5],[40,351],[28,353.5],[17,352]],r:[1.7,.25],bare:.2},
 {pts:[[95,360],[90,338],[78,318],[62,302],[45,288],[30,272],[19,256],[13,238]],r:[6,.25],bare:.3},
 {pts:[[70,309],[58,288],[49,266],[41,244],[36,230],[35,219]],r:[3,.25],bare:.2},
 {pts:[[41,284.5],[28,279],[15,276],[5,268]],r:[2,.25],bare:.15},
 {pts:[[82,324],[66,317],[48,315],[31,308],[17,297],[9,288]],r:[2.5,.25],bare:.25},
 {pts:[[96.5,356],[98,328],[95,300],[87,273],[76,248],[67,224],[60,200],[54,181]],r:[6.2,.25],bare:.3},
 {pts:[[96,308],[100,284],[104,260],[101,236],[95,212],[93,191],[91,177]],r:[3.6,.25],bare:.2},
 {pts:[[81,259],[82,238],[80,222],[78,210]],r:[1.9,.25],bare:.2},
 {pts:[[98,358],[105,334],[116,311],[124,287],[130,262],[139,234],[149,213],[155,199]],r:[5.6,.25],bare:.3},
 {pts:[[121,297],[118,272],[121,248],[119,224],[116,209],[116,199]],r:[2.6,.25],bare:.2},
 {pts:[[128,271],[139,255],[151,246],[158,237]],r:[2.2,.25],bare:.15},
 {pts:[[98,368],[106,349],[119,334],[134,322],[149,309],[163,291],[173,272],[178,256]],r:[4.4,.25],bare:.32},
 {pts:[[129,326],[137,306],[146,288],[150,268]],r:[2.1,.25],bare:.2},
];
// Roots: where they leave the trunk and where they go under.
const ROOTS=[
 {pts:[[91,372],[89.5,386],[86,397],[78,405],[68,408.8],[57,411.5]],r:[4,.5]},
 {pts:[[93.5,376],[92.5,392],[89.5,403],[84,411],[77,417]],r:[4.6,1.6]},
 {pts:[[97.5,376],[98.5,392],[101,403],[106,411],[113,417]],r:[4.6,1.6]},
 {pts:[[100,370],[101.5,385],[105,396],[113,404],[123,408],[135,411]],r:[4,.5]},
];

const spline=(p,step)=>{const out=[],at=i=>p[Math.max(0,Math.min(p.length-1,i))];
 for(let i=0;i<p.length-1;i++){const[a,b,c,d]=[at(i-1),at(i),at(i+1),at(i+2)],n=Math.max(1,Math.round(N2(c[0]-b[0],c[1]-b[1])/step));
  for(let j=0;j<n;j++){const t=j/n,f=q=>.5*(2*b[q]+(c[q]-a[q])*t+(2*a[q]-5*b[q]+4*c[q]-d[q])*t*t+(3*b[q]-a[q]-3*c[q]+d[q])*t*t*t);out.push([f(0),f(1)])}}
 out.push(p[p.length-1].slice());return out};

const inCrown=(x,y)=>{const a=Math.atan2(y-CROWN.y,x-CROWN.x),lobe=1+.04*Math.sin(3*a+.6)+.03*Math.sin(8*a+1)+[[-2.45,-.13,.2],[-1.42,-.12,.15],[-.62,-.13,.17],[-.98,.13,.17],[-.1,.08,.18],[-1.98,.03,.15],[.2,-.08,.15]].reduce((s,[p,h,w])=>s+h*Math.exp(-Math.pow((a-p)/w,2)),0),u=(x-CROWN.x)/CROWN.w/lobe,v=(y-CROWN.y)/CROWN.h/lobe;
 if(u*u+v*v<1&&y<333-Math.abs(x-97)*.10&&!(Math.abs(x-97)<26-(333-y)*.55))return true;
 if(LIMBS.some((l,i)=>i>2&&N2(l.pts[l.pts.length-1][0]-x,(l.pts[l.pts.length-1][1]+4-y)*.8)<11)&&y>175)return true; // twigs to the very end of every limb
 return N2((x-32)/30,(y-330)/21)<1}; // the low bough's own leaves

/// Every branch as a chain of [x, y, half width], thickest first. The first few points lie inside the branch it grows from.
// `on` is the branch it grows from.
const CHAINS=(()=>{let m;return()=>{if(m)return m;const r=rng(23),step=2.1,nodes=[],chains=[];
 const add=(x,y,up,dx,dy,limb)=>{const n={x,y,up,dx,dy,limb,kids:[],r:0};if(up)up.kids.push(n);nodes.push(n);return n};
 LIMBS.forEach((l,i)=>{let up=null;const p=spline(l.pts,step),n=p.length-1,w=r()*6;if(i)p.forEach((z,j)=>{const a=Math.min(1,j/8)*(.5+j/n),s=j*step;z[0]+=a*(Math.sin(s*.19+w)*.9+Math.sin(s*.43+w*2)*.3);z[1]+=a*Math.cos(s*.27+w)*.6});p.forEach(([x,y],j)=>{up=add(x,y,up,0,0,i);up.w=l.r[1]+(l.r[0]-l.r[1])*(i?1-j/n:1-Math.pow(j/n,2.4));up.fixed=true;up.bare=j<n*l.bare})});
 // Side branches leave by turns to the left and the right, bend toward open air and stop short of what is already there.
 const cell=4,map=new Map(),put=n=>{const q=(n.x/cell|0)+','+(n.y/cell|0);map.has(q)?map.get(q).push(n):map.set(q,[n])},close=(x,y,skip,reach)=>{let best=null,d=reach;const g=Math.ceil(reach/cell);for(let i=-g;i<=g;i++)for(let j=-g;j<=g;j++)for(const n of map.get(((x/cell|0)+i)+','+((y/cell|0)+j))||[]){if(skip.has(n))continue;const e=N2(n.x-x,n.y-y);if(e<d)d=e,best=n}return[best,d]};
 nodes.forEach(put);
 const next=[[],[],[],[]],sprout=(line,depth,len,gap)=>{let side=r()<.5?1:-1,s=gap*(.3+r()*.7),n=line.length;for(let j=2;j<n;j++){if(line[j].bare)continue;s-=step;if(s>0)continue;s=gap*(.7+r()*.6);const u=j/n,a=line[j-2],b=line[j];next[depth].push([b,Math.atan2(b.y-a.y,b.x-a.x)+side*(.62+r()*.4),len*(.55+r()*.6)*(depth?1-u*.5:1.15-u*.75),depth]);side=-side}
  // The end of a branch splits.
  if(depth<3){const a=line[n-3]||line[0],b=line[n-1],t=Math.atan2(b.y-a.y,b.x-a.x);for(const e of[-1,1])next[Math.max(1,depth)].push([b,t+e*(.25+r()*.3),len*(.4+r()*.25),Math.max(1,depth)])}};
 const line=l=>nodes.filter(n=>n.limb===l);
 LIMBS.forEach((l,i)=>i&&sprout(line(i),0,30,l.r[0]>3?8.5:7));
 for(let depth=0;depth<4;depth++)for(const[from,a0,len]of next[depth]){const own=new Set([from]);let q=from;for(let i=0;i<4&&q;i++){own.add(q);q.kids.forEach(z=>{own.add(z);z.kids.forEach(w=>own.add(w))});q=q.up}
  let a=a0,x=from.x,y=from.y,up=from;const made=[from],curl=(r()-.5)*.05,n=Math.round(len/step);
  for(let i=0;i<n;i++){const free=depth<2?6.5:4.2,[w,d]=close(x+Math.cos(a)*step*1.6,y+Math.sin(a)*step*1.6,own,free);let vx=Math.cos(a),vy=Math.sin(a)-.05;if(w){const f=(free-d)/free*.75;vx+=(x-w.x)/(N2(x-w.x,y-w.y)||1)*f;vy+=(y-w.y)/(N2(x-w.x,y-w.y)||1)*f}
   a=Math.atan2(vy,vx)+curl+(r()-.5)*.2;x+=Math.cos(a)*step;y+=Math.sin(a)*step;if(!inCrown(x,y)||(i>0&&close(x,y,own,[3,2.4,1.9,1.6][depth])[0]))break;up=add(x,y,up,0,0,-1);own.add(up);made.push(up)}
  made.slice(1).forEach(put);if(made.length>3&&depth<3)sprout(made,depth+1,[0,15,9,5.5][depth+1],[0,5.6,4.2,3.4][depth+1])}
 // A branch is as thick as the twigs it feeds.
 const tip=.2;for(let i=nodes.length-1;i>=0;i--){const n=nodes[i];n.r=n.kids.length?Math.pow(n.kids.reduce((a,q)=>a+Math.pow(q.r,2.35),0),1/2.35)+.004:tip}
 nodes.forEach(n=>{if(n.fixed)n.r=n.w});
 const follow=(n,from,shift=[0,0],on=null)=>{const p=[],self={limb:from?-1:n.limb,on};for(let q=n;q;){p.push(q);let next=null;for(const kid of q.kids)if(q.fixed?kid.fixed&&kid.limb===q.limb:(!next||kid.r>next.r))next=kid;q=next}
  p.forEach(q=>{q.x+=shift[0];q.y+=shift[1]});const was=p.map(q=>[q.x,q.y]);
  if(!from)self.p=p.map(q=>[q.x,q.y,q.r]);
  else{// It leaves at an easy angle: it starts a little further down the branch that carries it.
   let q=from;for(let back=Math.min(4,1+Math.round(p.length*.3));back--&&q.up;)q=q.up;let pts=[[q.x,q.y],...was];
   for(let k=0;k<4;k++)pts=pts.map((z,i)=>i&&i<pts.length-1?[(pts[i-1][0]+z[0]*2+pts[i+1][0])/4,(pts[i-1][1]+z[1]*2+pts[i+1][1])/4]:z);
   p.forEach((q,i)=>{q.x=pts[i+1][0];q.y=pts[i+1][1]});const s=spline(pts,1.2),r0=Math.min(p[0].r,from.r*.72);self.p=s.map(([x,y],i)=>[x,y,tip*.7+(r0-tip*.7)*Math.pow(1-i/(s.length-1),.8)])}chains.push(self);
  p.forEach((q,i)=>q.kids.forEach(kid=>kid!==p[i+1]&&!kid.fixed&&follow(kid,q,[q.x-was[i][0]+shift[0],q.y-was[i][1]+shift[1]],self)))};
 nodes.filter(n=>!n.up).forEach(n=>follow(n));
 ROOTS.forEach(l=>{const s=spline(l.pts,1.2),n=s.length-1;chains.push({p:s.map(([x,y],i)=>[x,y,l.r[1]+(l.r[0]-l.r[1])*Math.pow(1-i/n,.8)]),root:true})});
 chains.forEach(l=>{l.r=l.p[0][2];const n=l.p.length-1;l.p.forEach((z,i)=>{const a=l.p[Math.max(0,i-1)],b=l.p[Math.min(n,i+1)],d=N2(b[0]-a[0],b[1]-a[1])||1;z[3]=(b[0]-a[0])/d;z[4]=(b[1]-a[1])/d})});
 // Inside the limb that carries it a limb starts thin, so its end never shows in the bark.
 chains.forEach((l,i)=>{if(l.root||l.limb>0)l.p.forEach((z,j)=>{const u=Math.min(1,(j+.5)/(l.root?16:4));z[2]*=.25+.75*u*(2-u)})});return m=chains.sort((a,b)=>b.r-a.r)}})();

/// The wood as a field over the canvas's own pixels: how far outside it a pixel is, which way it faces and which way the bark runs.
function woodField(c,chains,fuse=.9){const t=c.t||c.getTransform(),s=t.a,W0=c.w||c.canvas.width,H0=c.h||c.canvas.height,n=W0*H0,f={s,t,w:W0,h:H0,d:new Float32Array(n).fill(9),nx:new Float32Array(n),ny:new Float32Array(n),dx:new Float32Array(n),dy:new Float32Array(n),r:new Float32Array(n)},own=new Float32Array(n).fill(9),seg=new Int32Array(n),frac=new Float32Array(n);
 for(const{p}of chains){const seen=[];for(let i=0;i<p.length-1;i++){const[ax,ay,ar]=p[i],[bx,by,br]=p[i+1],m=Math.max(ar,br)*1.9+1.2/s*2,x0=Math.max(0,Math.floor((Math.min(ax,bx)-m)*s+t.e)),x1=Math.min(W0-1,Math.ceil((Math.max(ax,bx)+m)*s+t.e)),y0=Math.max(0,Math.floor((Math.min(ay,by)-m)*s+t.f)),y1=Math.min(H0-1,Math.ceil((Math.max(ay,by)+m)*s+t.f)),ux=bx-ax,uy=by-ay,l=ux*ux+uy*uy||1e-6;
   for(let y=y0;y<=y1;y++){const wy=(y+.5-t.f)/s;for(let x=x0;x<=x1;x++){const wx=(x+.5-t.e)/s;let u=((wx-ax)*ux+(wy-ay)*uy)/l;u=u<0?0:u>1?1:u;const d=Math.hypot(wx-ax-ux*u,wy-ay-uy*u)-(ar+(br-ar)*u),q=y*W0+x;if(d<own[q]){if(own[q]===9)seen.push(q);own[q]=d;seg[q]=i;frac[q]=u}}}}
  for(const q of seen){const a=p[seg[q]],b=p[seg[q]+1],u=frac[q],r=a[2]+(b[2]-a[2])*u,wx=(q%W0+.5-t.e)/s,wy=((q/W0|0)+.5-t.f)/s;let nx=(wx-a[0]-(b[0]-a[0])*u)/r,ny=(wy-a[1]-(b[1]-a[1])*u)/r;const l=N2(nx,ny);if(l>1)nx/=l,ny/=l;let dx=a[3]+(b[3]-a[3])*u,dy=a[4]+(b[4]-a[4])*u;const e=N2(dx,dy)||1,m=Math.min(1,l)*(nx*-dy+ny*dx<0?-1:1);dx/=e;dy/=e;if(u>0&&u<1||seg[q]&&seg[q]<p.length-2)nx=-dy*m,ny=dx*m;const d2=own[q],d1=f.d[q];own[q]=9;
   if(d1===9){f.d[q]=d2;f.nx[q]=nx;f.ny[q]=ny;f.dx[q]=dx;f.dy[q]=dy;f.r[q]=r;continue}
   const k=fuse*Math.min(r,f.r[q])+.05;let h=.5+.5*(d2-d1)/k;h=h<0?0:h>1?1:h;f.d[q]=d2+(d1-d2)*h-k*h*(1-h);f.nx[q]=nx+(f.nx[q]-nx)*h;f.ny[q]=ny+(f.ny[q]-ny)*h;f.dx[q]=dx+(f.dx[q]-dx)*h;f.dy[q]=dy+(f.dy[q]-dy)*h;f.r[q]=r+(f.r[q]-r)*h}}
 return f}

const BARK=['#2E211D','#463329','#62493B','#836450','#A98670'];
// By moonlight. The finer a branch, the lighter, so that the twigs show on the night sky.
const BARKNIGHT=['#1E1833','#2F2749','#463B66','#65588A','#8E82B4'];
// Warmer against a cold ground with no snow.
const BARKWARM=['#33201B','#553228','#7C4F3A','#A26F50','#CFA07E'];
const bark=(k,r)=>(k.se==='winter'&&!k.cover&&!k.night?BARKWARM:BARK).map((h,i)=>k.night?mix(moonlit(hex(h)),hex(BARKNIGHT[i]),Math.min(1,Math.max(.38,1.15-r*.2))):hex(h));
/// The same field at one size for every scene, so bark, snow and lanterns land in the same places.
const evenField=chains=>woodField({t:{a:5,e:50,f:-800},w:1050,h:1300},chains);
const WOOD=(()=>{let m;return()=>m||(m=evenField(CHAINS()))})();
const woodAt=(f,x,y)=>{const i=Math.floor(x*f.s+f.t.e),j=Math.floor(y*f.s+f.t.f);return i<0||j<0||i>=f.w||j>=f.h?-1:j*f.w+i};
/// Where the ground closes over the roots.
const FLOOR=x=>413.2-Math.abs(x-96)*.075-Math.pow(Math.abs(x-96)/34,2)*1.6+Math.sin(x*.55)*.5+Math.sin(x*.23+1)*.6;
const LIGHT=[-.66,-.48,.58];
/// Paints the field in flat tones with clean edges, like the house's paint.
function paintWood(c,k,f,floor){const o=cv(f.w,f.h),g=o.getContext('2d'),im=g.createImageData(f.w,f.h),px=im.data,sets=Array.from({length:64},(_,i)=>bark(k,i*.2)),steps=[.02,.34,.66,.9];
 for(let q=0;q<f.d.length;q++){const d=f.d[q]*f.s;if(d>1)continue;const x=q%f.w,wx=(x+.5-f.t.e)/f.s,wy=((q/f.w|0)+.5-f.t.f)/f.s,a=Math.min(1,Math.max(0,.5-d))*(floor?Math.min(1,Math.max(0,(floor(wx)-wy)*f.s+.5)):1);if(!a)continue;
  const nx=f.nx[q],ny=f.ny[q],nz=Math.sqrt(Math.max(0,1-nx*nx-ny*ny)),v=nx*LIGHT[0]+ny*LIGHT[1]+nz*LIGHT[2]+.12,thin=f.r[q]*f.s,soft=Math.min(.5,1.1/thin),tones=sets[Math.min(63,Math.round(f.r[q]*5))];let col=tones[0];
  for(let i=0;i<4;i++){const u=Math.min(1,Math.max(0,(v-steps[i])/soft+.5));if(u)col=mix(col,tones[i+1],u*(i===3?.8:1))}
  px[q*4]=col[0];px[q*4+1]=col[1];px[q*4+2]=col[2];px[q*4+3]=a*255}
 g.putImageData(im,0,0);c.save();c.setTransform(1,0,0,1,0,0);c.drawImage(o,0,0);c.restore()}

/// Bark: long furrows that run with the limb and round every joint, dark in the shade and light on the lit side.
function furrows(c,k,f){const r=rng(9),taken=new Set(),key=(x,y,g)=>Math.floor(x/g)+','+Math.floor(y/g);
 for(let i=0;i<60000;i++){const x0=r()*176-2,y0=172+r()*244,long=r(),pick=r(),q=woodAt(f,x0,y0);if(q<0||f.d[q]>-.4||f.r[q]<1.1||y0>FLOOR(x0)-1)continue;const R=f.r[q],gap=Math.min(1.15,.55+R*.07);if(taken.has(key(x0,y0,gap)))continue;
  const run=dir=>{const p=[];let x=x0,y=y0;for(let j=0;j<(3+long*12)*Math.min(1.4,R/5)/.6;j++){const z=woodAt(f,x,y);if(z<0||f.d[z]>-.28||y>FLOOR(x)-.6)break;const l=N2(f.dx[z],f.dy[z])||1;x+=f.dx[z]/l*.6*dir;y+=f.dy[z]/l*.6*dir;if(j%2===1&&taken.has(key(x,y,gap)))break;p.push([x,y])}return p};
  const p=[...run(-1).reverse(),[x0,y0],...run(1)];if(p.length<5)continue;p.forEach(([x,y])=>taken.add(key(x,y,gap)));
  const nx=f.nx[q],ny=f.ny[q],v=nx*LIGHT[0]+ny*LIGHT[1]+Math.sqrt(Math.max(0,1-nx*nx-ny*ny))*LIGHT[2]+.12,w=(.16+pick*.3)*Math.min(1.15,.45+R*.075),n=p.length-1,a=[],b=[];
  p.forEach(([x,y],j)=>{const e=p[Math.min(n,j+1)],s=p[Math.max(0,j-1)],l=N2(e[0]-s[0],e[1]-s[1])||1,h=w*Math.pow(Math.sin(Math.PI*(j+.4)/(n+.8)),.7)*(1+.25*Math.sin(j*1.3+i)),ox=-(e[1]-s[1])/l*h,oy=(e[0]-s[0])/l*h;a.push([x+ox,y+oy]);b.push([x-ox,y-oy])});
  const tone=v>.66?(pick<.3?4:2):v>.34?(pick<.22?3:1):v>.02?(pick<.3?2:0):(pick<.4?1:-1);if(tone<0)continue;
  c.fillStyle=css(bark(k,R)[tone],.9);c.fill(new Path2D(band(a,b)))}}

/// Snow on top of a limb: settled where it is flat, thin where it climbs, gone where another limb passes in front.
function limbSnow(c,k){const f=WOOD(),r=rng(31),chains=CHAINS(),grid=new Map(),cell=6,key=(x,y)=>Math.floor(x/cell)+','+Math.floor(y/cell);
 chains.forEach(l=>l.p.forEach((z,i)=>{const q=key(z[0],z[1]);grid.has(q)||grid.set(q,[]);grid.get(q).push([l,z])}));
 const covered=(l,x,y)=>{for(let i=-2;i<3;i++)for(let j=-2;j<3;j++)for(const[o,z]of grid.get(key(x+i*cell,y+j*cell))||[])if(o!==l&&o.r>l.r*.6&&N2(z[0]-x,z[1]-y)<z[2])return true;return false};
 const white=[],shade=[];
 for(const l of chains){if(l.root||l.r<.4||l.limb===0)continue;let run=[],from=0;
  const flush=(joined)=>{const n=run.length-1;if(n>=3){const a=[],b=[],b2=[],w=r()*9;run.forEach((z,i)=>{const u=i/n,e=Math.pow(Math.sin(Math.PI*Math.min(1,.5*Math.min(1,joined?1:(i+.35)/Math.min(6,n*.45))+0)),1),e2=Math.pow(Math.sin(Math.PI/2*Math.min(1,(n-i+.2)/Math.min(8,n*.5))),1),v=(joined&&i<4?1.25-.06*i:1)*e*e2,flat=Math.min(1,(z.flat-.35)/.5),h=Math.min(2.1,.3+z.r*.55)*v*(.35+.65*flat)*(1+.16*Math.sin(i*.9+w)),dip=Math.min(1.5,z.r*.8)*v*(.3+.7*flat)*(.62+.38*Math.sin(i*1.15+w*2));
     a.push([z.x+z.nx*h*.5,z.y+z.ny*h*.5-h*.5]);b.push([z.x-z.nx*dip,z.y-z.ny*dip]);b2.push([z.x-z.nx*(dip-.42*v)+.0,z.y-z.ny*(dip-.42*v)])});shade.push(band(a,b));white.push(band(a,b2))}run=[]};
  let joined=false,left=10+r()*18;l.p.forEach((z,i)=>{let nx=z[4],ny=-z[3];if(ny>0)nx=-nx,ny=-ny;const flat=-ny,x=z[0]+nx*z[2],y=z[1]+ny*z[2],hid=covered(l,x+nx*.25,y+ny*.25);left-=1.4;
   if(flat>.42&&!hid&&z[2]>.24&&left>0){if(!run.length)joined=i>0&&from===i-1&&covered(l,l.p[i-1][0],l.p[i-1][1]);run.push({x,y,nx,ny,r:z[2],flat})}else{flush(joined);if(hid)from=i;if(left<=-1.5-r()*3)left=9+r()*20}});flush(joined)}
 // In a fork it lies as a small wedge.
 const wood=(x,y)=>{const q=woodAt(f,x,y);return q>=0&&f.d[q]<0};
 for(let x=2;x<170;x+=.4)for(let y=200;y<360;y+=.4){if(wood(x,y)||!wood(x,y+.4))continue;const h=2.4;let ok=!wood(x,y-5);const q=woodAt(f,x,y+.6);if(!ok||f.r[q]<1.5)continue;
   const wall=(yy,d)=>{let z=x;for(let i=0;i<26;i++){z+=d*.2;if(wood(z,yy))return z}return null};if(wood(x-.4,y+.8)&&wood(x+.4,y+.8)){const L=[],Rr=[];for(let e=0;e<=h;e+=.4){const a=wall(y-e,-1),b=wall(y-e,1);if(a==null||b==null||f.r[woodAt(f,a-.4,y-e)]<1.3||f.r[woodAt(f,b+.4,y-e)]<1.3){ok=false;break}L.push([a-.05,y-e]);Rr.push([b+.05,y-e])}
    if(!ok||Rr[Rr.length-1][0]-L[L.length-1][0]>7||Rr[1][0]-L[1][0]>2.6||wedges.some(w=>N2(w[0]-x,w[1]-y)<4))continue;wedges.push([x,y]);const t=L[L.length-1],u=Rr[Rr.length-1],d='M'+L.map(z=>z.join(' ')).join('L')+'Q'+[(t[0]+u[0])/2,t[1]+.9,u[0],u[1]].join(' ')+'L'+Rr.slice().reverse().map(z=>z.join(' ')).join('L')+'L'+x+' '+(y+.8)+'Z';shade.push(d);white.push(d)}}
 c.fillStyle=k.night?'#6A67AA':k.C('#AFBFE2');shade.forEach(d=>c.fill(new Path2D(d)));c.fillStyle=k.night?'#8F8CCB':k.C('#FFFFFF');white.forEach(d=>c.fill(new Path2D(d)))}
const wedges=[];

/// The shadow falls to the right and toward us, away from the light.
function treeShadow(c,k){const col=k.cover?'#6E86BE':'#2E4030';c.save();c.translate(100,410);c.transform(1,.05,.5,1,0,0);for(const[x,y,a,b,o]of[[34,4,72,9,.34],[14,1,30,5,.4]]){c.save();c.translate(x,y);c.scale(1,b/a);const g=c.createRadialGradient(0,0,0,0,0,a);g.addColorStop(0,k.C(col,o));g.addColorStop(.6,k.C(col,o*.45));g.addColorStop(1,k.C(col,0));c.fillStyle=g;c.fillRect(-a,-a,a*2,a*2);c.restore()}c.restore()}

/// Paints something that fades out at its left and right ends.
function faded(c,x0,x1,paint,inner=.35){const o=cv(c.canvas.width,c.canvas.height),g=o.getContext('2d'),t=c.getTransform();g.setTransform(t);g.lineCap=g.lineJoin='round';paint(g);g.globalCompositeOperation='destination-in';const m=g.createLinearGradient(x0,0,x1,0);for(let i=0;i<=5;i++){const u=i/5,v=u*u*(3-2*u);m.addColorStop(u*inner,`rgba(0,0,0,${v})`);m.addColorStop(1-u*inner,`rgba(0,0,0,${v})`)}g.fillStyle=m;g.fillRect(-500,-500,1500,1500);c.save();c.setTransform(1,0,0,1,0,0);c.drawImage(o,0,0);c.restore()}

/// Low banks of snow that close over the roots and fade into the ground on every side.
function drifts(c,k,list){for(const[x0,x1,y,h,d]of list)faded(c,x0,x1,g=>{const a=[],n=26;for(let i=0;i<=n;i++){const u=i/n,x=x0+(x1-x0)*u;a.push([x,y-h*Math.pow(Math.sin(Math.PI*u),1.2)*(1+.25*Math.sin(u*9+x0))])}
  g.fillStyle=lg(g,0,y-h,0,y+d,[k.C('#FFFFFF'),k.C('#FFFFFF',.85),k.C('#FFFFFF',0)]);g.fill(new Path2D(smooth(a)+`V${y+d}H${x0}Z`))})}

// Leaves grow in rounded masses. Each mass is lit from the upper left in flat tones whose edges are leaves.
const FOLIAGE={
 spring:['#B97293','#D58BA6','#E397AF','#F0AFC2','#FAD0DA','#FFE9EC'],
 summer:['#1F4F3A','#2F6B45','#3E7F4C','#55994F','#7DB65C','#A6D077'],
 autumn:['#6E2C1C','#93401E','#B65823','#D4722A','#EA9738','#F8C55C']};
const SEASONS=['spring','summer','autumn'];
const CLUMPS=(()=>{const m={};return se=>{if(m[se])return m[se];const r=rng(17+SEASONS.indexOf(se)*5),spots=[],out=[],open=(x,y,R)=>GAPS[se].every(g=>N2(g[0]-x,(g[1]-y)*1.1)>g[2]+R*.86);
 CHAINS().forEach(l=>{if(l.root||l.limb===0)return;l.p.forEach((z,i)=>{const u=i/l.p.length;if(z[2]<1.1&&u>.25)spots.push([z[0],z[1]])})});
 const edge=(x,y)=>{const a=Math.atan2(y-CROWN.y,x-CROWN.x);return N2((x-CROWN.x)/CROWN.w,(y-CROWN.y)/CROWN.h)/(1-DIPS[se].reduce((s,[p,h,w])=>s+h*Math.exp(-Math.pow((a-p)/w,2)),0))};
 // The rim first, so the crown's outline is whole, then what is inside it.
 const mixed=spots.map(z=>[z,r()-(edge(...z)>.72?1:0)]).sort((a,b)=>a[1]-b[1]).map(a=>a[0]);
 for(const gap of[1,.8])for(const[x,y]of mixed){const low=y>318&&x<56,R=(low?8.5:11)+r()*(low?3:6);if(edge(x,y)>.93&&!low)continue;if(open(x,y,R)&&out.every(q=>N2(q.x-x,(q.y-y)*1.2)>(q.R+R)*.58*gap))out.push({x,y:y+1,R})}
 return m[se]=out.sort((a,b)=>a.y-b.y)}})();
function clump(c,k,q,seed,cols,back){const r=rng(seed),{x,y,R}=q,layers=cols.map(()=>[]),bloom=k.se==='spring',size=back?5.2:bloom?3.9:4.7,n=Math.round(R*R*(back?.42:bloom?1.15:.8));
 const far=(-(x-CROWN.x)*.62-(y-CROWN.y)*.78)/90; // the whole crown is a mass too
 const lobes=[1,2,3].map(i=>[r()*6.3,.05+r()*.05]);
 for(let i=0;i<n;i++){const a=i*2.39996+r()*.5,u=Math.sqrt((i+.5)/n),out=1+lobes.reduce((s,[p,h],j)=>s+h*Math.sin(a*(j+2)+p),0),dx=Math.cos(a)*u*out*1.12,dy=Math.sin(a)*u*out*.86;if(back&&dy<-.35||bloom&&!back&&u>.8&&r()<.42)continue; // none stands dark above the crown
  const v=(-dx*.55-dy*.95)*1.12+far*.42+(r()-.5)*.26-.02;let tone=v<-.62?0:v<-.2?1:v<.16?2:v<.52?3:4;if(back)tone=Math.min(1,tone);
  const turn=Math.atan2(dy+.35,dx)+(r()-.5)*1.3,l=size*(bloom?.55+r()*.75:.75+r()*.5)*(u>.85?1.05:1);layers[tone].push([x+dx*R,y+dy*R,l,turn]);
  if(!back&&tone>=3&&r()<.2)layers[5].push([x+dx*R-.5,y+dy*R-.8,l*.72,turn+(r()-.5)])}
 // Solid underneath, leaves on top.
 const body=new Path2D(),pts=[];for(let i=0;i<=20;i++){const a=i/20*Math.PI*2,out=1+lobes.reduce((s,[p,h],j)=>s+h*Math.sin(a*(j+2)+p),0);pts.push([x+Math.cos(a)*R*out*(bloom?.8:.92),y+Math.sin(a)*R*out*(bloom?.6:.7)])}
 // In bloom the edge is loose: sprays on thin twigs stand off it, with sky between.
 if(bloom&&!back&&N2((x-CROWN.x)/CROWN.w,(y-CROWN.y)/CROWN.h)>.52)for(let i=0;i<7;i++){const a=-.35-i*.42+r()*.3,far=1.08+r()*.2,X=x+Math.cos(a)*R*far*1.1,Y=y+Math.sin(a)*R*far*.9;line(c,`M${x+Math.cos(a)*R*.7} ${y+Math.sin(a)*R*.6}Q${x+Math.cos(a)*R} ${y+Math.sin(a)*R*.7} ${X} ${Y}`,.42,k.C('#7A5248'));const v=(-Math.cos(a)*.55-Math.sin(a)*.95)+(r()-.5)*.3,t=v<0?2:v<.6?3:4;for(let j=0;j<4;j++)layers[Math.min(4,t+(r()*2|0))].push([X+(r()-.5)*4.2,Y+(r()-.5)*3.4,size*(.5+r()*.35),r()*6])}
 body.addPath(new Path2D(smooth(pts)+'Z'));c.fillStyle=k.C(cols[1]);c.fill(body);
 layers.forEach((l,i)=>{c.beginPath();l.forEach(z=>!bloom?plump(c,...z):i<5?petal(c,...z):blossom(c,...z));c.fillStyle=leafTone(k,cols,i);c.fill()});
 if(bloom){c.beginPath();layers[5].forEach(([x,y,l])=>{c.moveTo(x+l*.13,y);c.arc(x,y,l*.13,0,7)});c.fillStyle=k.C('#D9688C');c.fill()}}
// Moonlight catches the tops of the masses, so the crown keeps its shape at night.
const leafTone=(k,cols,i)=>k.night?css(mix(mix(moonlit(hex(cols[i])),moonground(hex(cols[i])),k.se==='summer'?.5:.2),k.se==='autumn'?[150,104,112]:[112,122,168],[0,0,.06,.14,.24,.38][i])):k.C(cols[i]);
const blossom=(c,x,y,l,a)=>{for(let j=0;j<5;j++){const e=a+j*1.2566;petal(c,x+Math.cos(e)*l*.42,y+Math.sin(e)*l*.42,l*.72,e)}};
const petal=(c,x,y,l,a)=>{const s=Math.sin(a),k=Math.cos(a),q=l*.62;c.moveTo(x-k*l*.5,y-s*l*.5);c.bezierCurveTo(x-s*q-k*l*.2,y+k*q-s*l*.2,x-s*q*.8+k*l*.5,y+k*q*.8+s*l*.5,x+k*l*.44,y+s*l*.44);c.bezierCurveTo(x+s*q*.8+k*l*.5,y-k*q*.8+s*l*.5,x+s*q-k*l*.2,y-k*q-s*l*.2,x-k*l*.5,y-s*l*.5)};
const plump=(c,x,y,l,a)=>{const s=Math.sin(a),k=Math.cos(a),q=l*.46;c.moveTo(x-k*l*.5,y-s*l*.5);c.quadraticCurveTo(x-s*q-k*l*.08,y+k*q-s*l*.08,x+k*l*.5,y+s*l*.5);c.quadraticCurveTo(x+s*q-k*l*.08,y-k*q-s*l*.08,x-k*l*.5,y-s*l*.5)};
function foliage(c,k,back){const cols=FOLIAGE[k.se],r=rng(3);CLUMPS(k.se).forEach((q,i)=>{if(back){const x=q.x+(r()-.5)*9,y=q.y+3+(r()-.5)*7;if(r()<.6&&GAPS[k.se].every(g=>N2(g[0]-x,g[1]-y)>g[2]*.8+q.R*.9))clump(c,k,{x,y,R:q.R*.95},900+i,cols,true)}else clump(c,k,q,100+i,cols)})}

/// The wood of a leafy season: no limb's tip sticks out of the leaves, and a branch shows only on one that does.
const leafyWood=se=>{const kept=new Map(),inside=(x,y,w,h)=>CLUMPS(se).some(q=>N2((q.x-x)/w,(q.y-y)/h)<q.R);
 const keep=l=>{if(kept.has(l))return kept.get(l);let out=l;
  if(l.limb>0){let n=l.p.length;while(n>8&&!inside(l.p[n-1][0],l.p[n-1][1],.9,.7))n--;out={...l,p:l.p.slice(0,n)}}
  else if(!l.root&&l.limb<0){const on=keep(l.on),[x,y]=l.p[0];if(!on||!on.p.some(z=>N2(z[0]-x,z[1]-y)<2.5)||!l.p.every(z=>inside(z[0],z[1],.88,.6)||GAPS[se].some(g=>N2(g[0]-z[0],g[1]-z[1])<g[2]*1.5)))out=null}
  kept.set(l,out);return out};
 return CHAINS().map(keep).filter(Boolean)};
function tree(c,k){const leafy=k.se!=='winter',r=rng(12),chains=leafy?leafyWood(k.se):CHAINS();
 treeShadow(c,k);if(leafy)foliage(c,k,true);paintWood(c,k,woodField(c,chains),FLOOR);furrows(c,k,leafy?evenField(chains):WOOD());
 if(k.cover){wedges.length=0;limbSnow(c,k);drifts(c,k,[[42,84,410.6,3,5],[108,152,410.6,3,5],[62,132,414.6,2.6,9]])}
 else{// Grass stands round the roots, and in autumn the leaves lie there.
  const g=GRASS[k.se],foot=[];for(let i=0;i<64;i++){const x=54+r()*86;foot.push([x,FLOOR(x)+.6+r()*3.2])}foot.sort((a,b)=>a[1]-b[1]);if(k.se==='autumn')litter(c,k,r,150);foot.forEach(([x,y])=>blades(c,k,x,y,3+r()*3.4,4,g,r));if(k.se==='autumn'||k.se==='spring')litter(c,k,r,k.se==='autumn'?90:46)}
 if(leafy)foliage(c,k,false)}
/// What has fallen from the crown, thickest under it.
function litter(c,k,r,n){for(let i=0;i<n;i++){const a=r()*6.3,d=Math.sqrt(r()),x=94+Math.cos(a)*d*78,y=414.5+Math.sin(a)*d*8;if(y<FLOOR(x)&&Math.abs(x-96)<16)continue;c.beginPath();plump(c,x,y,2.2+r()*1.4,r()*.9-.45);c.fillStyle=k.C(FOLIAGE[k.se][1+(r()*5|0)]);c.fill()}}
/// Places under the boughs where a lantern can hang, in the order they light. Every one is on wood that shows in winter
/// and inside the leaves the rest of the year; the first are on the stronger branches, and any number of them is spread out.
const hang=(()=>{let m;return()=>{if(m)return m;const r=rng(77),f=WOOD(),all=[];
 CHAINS().forEach(l=>{if(l.root||l.limb===0)return;l.p.forEach((z,i)=>{const s=z[3]>0?1:-1,x=z[0]-z[4]*s*z[2]*.85,y=z[1]+z[3]*s*z[2]*.85;if(i<3||Math.abs(z[3])<(z[2]>1.5?.42:.3)||x<5||y>353||y<181||f.d[woodAt(f,x,y)]<-.7||x>78&&x<117&&y>326)return;// None hangs from the trunk itself.
  if(SEASONS.every(se=>CLUMPS(se).some(q=>N2((q.x-x)/1.05,(q.y-y)/.82)<q.R)||GAPS[se].some(g=>N2(g[0]-x,g[1]-y)<g[2]+2)||z[2]>1.6))all.push([x,y,z[2]])})});
 const strong=all.filter(z=>z[2]>.42),out=[];while(out.length<60){const from=out.length<150?strong:all;let best=null,far=-1;for(let i=0;i<30;i++){const z=from[r()*from.length|0];let d=99;for(const q of out)d=Math.min(d,N2(q[0]-z[0],q[1]-z[1]));if(d>far)far=d,best=z}out.push(best)}
 // The app hangs single days in the first 60 and a month's larger lantern in each one after (`BookLantern`), so those
 // keep as far as they can from every one before.
 const open=(from,n)=>{const free=from.map(z=>Math.min(...out.map(q=>N2(q[0]-z[0],(q[1]-z[1])*.65))));while(out.length<n){let i=0;free.forEach((d,j)=>{if(d>free[i])i=j});const q=from[i];out.push(q);from.forEach((z,j)=>{free[j]=Math.min(free[j],N2(q[0]-z[0],(q[1]-z[1])*.65))})}};open(all,380);
 return m=out}})();
