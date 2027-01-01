// A first light snow, for a day when it falls on a land that isn't the snowy one: on the roofs, the steps, the pines and
// the crests of the hills, and nothing else. One clear picture that the app lays over any season (`BookDusting`).
const DUST=['#FFFFFF','#FFFDF8','#FFF7EE','#DCE4F5','#EEF2FB'];
function dusting(cam){const o=cv(W*Q,H*Q),c=o.getContext('2d'),[x,y,z]=CAM[cam],r=rng(88),white=(v=1)=>`rgba(255,255,255,${v})`;c.lineCap=c.lineJoin='round';
 const world=g=>{g.setTransform(Q*z,0,0,Q*z,-x*Q*z,-y*Q*z);g.lineCap=g.lineJoin='round'},page=g=>{g.setTransform(Q,0,0,Q,0,0);g.lineCap=g.lineJoin='round'};
 const day=(h,a=1)=>css(hex(h),a),only=(h,a=1)=>DUST.includes(h)?css(hex(h),a):white(0),k={se:'summer',cover:false,night:false,C:day,G:day},snowy={se:'winter',cover:true,night:false,C:only,G:only};
 // What stands in front of a crest hides it.
 const hide=(at,paint)=>{const t=cv(W*Q,H*Q),g=t.getContext('2d');at(g);paint(g);c.save();c.setTransform(1,0,0,1,0,0);c.globalCompositeOperation='destination-out';c.drawImage(t,0,0);c.restore()};
 const crest=(at,d,deep,o)=>{hide(at,g=>g.fill(new Path2D(d)));at(c);c.save();c.clip(new Path2D(d));const e=d.split('V')[0],s=c.getTransform().a;
  for(const[w,b,v]of[[deep*4.6,deep*1,.5],[deep*1.9,deep*.45,.5]]){c.filter=`blur(${b*s}px)`;line(c,e,w,white(v*o))}c.filter='none';line(c,e,1.5,white(.8*o));c.restore()};
 // Only the snow of a snowy pine: what is pale in it, so that a bough still hides what lies behind it.
 const pines=(at,list)=>{hide(at,g=>{for(const p of list)pine(g,k,...p)});const t=cv(W*Q,H*Q),g=t.getContext('2d',{willReadFrequently:true});at(g);for(const p of list)pine(g,{...k,se:'winter',cover:true},...p);const d=g.getImageData(0,0,t.width,t.height),v=d.data;for(let i=0;i<v.length;i+=4)if(v[i+3])v[i+3]*=.82*sm((Math.min(v[i],v[i+1])-150)/55);g.putImageData(d,0,0);c.save();c.setTransform(1,0,0,1,0,0);c.drawImage(t,0,0);c.restore()};
 world(c);crest(world,FAR,7,.8);hide(world,g=>village(g,k));village(c,snowy);
 if(cam==='far'){const left=g=>{world(g);g.translate(-420,0)};crest(left,LEFT[0],7,.8);pines(left,[[96,342,26,11],[112,344,34,12],[131,345,24,13],[262,372,20,14],[274,375,27,15]])}
 crest(world,MID,8,.9);
 if(cam==='far'){const left=g=>{world(g);g.translate(-420,0)};crest(left,LEFT[1],8,.9);pines(left,[[40,404,74,16],[66,408,52,17]])}
 const trees=[[304,398,58,5],[338,404,112,2],[368,414,78,3]];
 hide(world,g=>{tree(g,k);for(const p of trees)pine(g,k,...p);if(cam!=='yard')house(g,k,214,398,1.05)});
 pines(world,trees);world(c);
 if(cam!=='yard'){c.save();c.translate(214,398);c.scale(1.05,1.05);const lay=(d,clip,y0,y1,a,b)=>{c.save();c.clip(new Path2D(clip));c.fillStyle=lg(c,0,y0,0,y1,[white(a),white(b)]);c.fill(new Path2D(d));c.restore()};
  lay('M-80 -66H-24V-39H-80Z','M-78 -40L-67 -64H-37L-41 -59L-34.5 -52.5V-40Z',-64,-40,.88,.4);for(let q=-61;q<-40;q+=3)line(c,`M${-77+(-40-q)*.45} ${q}H-36`,.5,css(hex('#8FA0C4'),.28));
  for(const[d,w]of[['M-41.5 -60.6L10 -112.6L61.5 -60.6',2.6],['M14.6 -38.7L30.5 -50.5L46.4 -38.7',2],['M27 -114.4H39',1.8]])line(c,d,w,white(.96));
  for(const[a,b,w,h]of LIGHTS)line(c,`M${a-3} ${b+h+1.8}H${a+w+3}`,1.1,white(.95));
  for(const[l,t,w]of[[18.6,1.8,23.8],[15.8,5,29.4]])line(c,`M${l} ${t-.3}Q${l+w*.4} ${t-.9} ${l+w} ${t-.2}`,1.5,white(.94));
  for(const[a,b]of[[-74,14],[46,61]])for(let i=a;i<b;i+=2.2+r()*2)oval(c,i,-4.2-r()*2.6,1.5+r()*1.2,.6+r()*.3,white(.85));
  c.restore()}
 const near=cam==='far'?NEAR.replace('V640','V900'):NEAR;crest(world,near,9,.85);if(cam==='far'){const left=g=>{world(g);g.translate(-420,0)};crest(left,LEFT[2],9,.85)}
 hide(world,g=>pine(g,k,14,496,96,7));pines(world,[[14,496,96,7]]);
 if(cam==='far'){FRONT.forEach(([d],n)=>{crest(page,d,9,.85);hide(page,g=>{if(n){wall(g,k);shrub(g,k,42,392,23,8)}else{fence(g,k);shrub(g,k,344,247,17,7)}})})}
 // The path is trodden bare, and it stops short of the words.
 hide(g=>cam==='far'?page(g):world(g),g=>{if(cam!=='yard')pathway(g,{...k,se:'summer'},cam==='far'?206:399,cam==='far'?580:640,cam==='far'?FRONTLINE:PATHLINE)});
 return o}
