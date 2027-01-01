// Everything that grows or stands on the hill, drawn as whole forms: one light from the upper left,
// limbs that taper and fuse, snow that settles unevenly, leaves shaped like leaves.
const N2=Math.hypot;
const smooth=p=>{let d=`M${p[0][0].toFixed(2)} ${p[0][1].toFixed(2)}`;for(let i=1;i<p.length-1;i++)d+=`Q${p[i][0].toFixed(2)} ${p[i][1].toFixed(2)} ${((p[i][0]+p[i+1][0])/2).toFixed(2)} ${((p[i][1]+p[i+1][1])/2).toFixed(2)}`;const l=p[p.length-1];return d+`L${l[0].toFixed(2)} ${l[1].toFixed(2)}`};
const band=(a,b)=>smooth(a)+'L'+smooth(b.slice().reverse()).slice(1)+'Z';
const leafAt=(c,x,y,l,a)=>{const s=Math.sin(a),k=Math.cos(a),q=l*.34;c.moveTo(x-k*l*.5,y-s*l*.5);c.quadraticCurveTo(x-s*q,y+k*q,x+k*l*.5,y+s*l*.5);c.quadraticCurveTo(x+s*q,y-k*q,x-k*l*.5,y-s*l*.5)};

const LIGHTS=[[3,-85,13,15],[-17,-45,20,24],[-68,-33,15,17],[-48,-33,15,17]];
/// The lamp by the door, on the wall between the door's frame and the corner: left, top, width, height.
const PORCH=[41.9,-26,3.6,5],porchLight=()=>[214+(PORCH[0]+PORCH[2]/2)*1.05,398+(PORCH[1]+PORCH[3]/2)*1.05];
function house(c,k,x,y,s,lit=[1,1,1,1,1]){const {C,se,cover,night}=k,r=rng(19);c.save();c.translate(x,y);c.scale(s,s);const warm=se==='spring'||se==='summer';
 for(const[p,q,a,b,o]of[[4,2,96,14,.42],[-46,1,46,9,.3]]){c.save();c.translate(p,q);c.scale(1,b/a);const g=c.createRadialGradient(0,0,0,0,0,a);[1,.86,.4,0].forEach((v,i)=>g.addColorStop(i/3,C(cover?'#5F78B4':'#2E4030',o*v)));c.fillStyle=g;c.fillRect(-a,0,a*2,a);c.restore()}
 if(!warm)for(let i=0;i<14;i++){const u=i/13,q=33+Math.sin(i*.62)*(2+u*7)+u*17,p=-119-u*66,g=c.createRadialGradient(q-1,p-1,0,q,p,3.6+u*9);const grey=o=>night?css([168,164,206],o*.62):C('#FFFFFF',o);g.addColorStop(0,grey(.55*(1-u)));g.addColorStop(1,grey(0));c.fillStyle=g;c.fillRect(q-14,p-14,28,28)}
 const boards=(clip,x0,x1,y0,y1,cols)=>{c.save();c.clip(new Path2D(clip));c.fillStyle=lg(c,x0,0,x1,0,cols.map(q=>C(q)));c.fillRect(x0,y0,x1-x0,y1-y0);for(let q=y1;q>y0;q-=3.4){line(c,`M${x0} ${q}H${x1}`,.55,C('#4E1F16',.42));line(c,`M${x0} ${q+.55}H${x1}`,.35,C('#F3B08E',.35));const a=x0+(x1-x0)*(.12+r()*.76);if(r()<.6)line(c,`M${a} ${q-3.1}v2.8`,.3,C('#4E1F16',.3));if(r()<.55)box(c,r()<.5?x0:a,q-3,(x1-x0)*.5,2.6,C(r()<.5?'#F0A483':'#7E3426',.09))}c.restore()};
 // chimney of bricks
 c.fillStyle=lg(c,27,0,39,0,[C('#C27A60'),C('#87483A')]);c.fillRect(27.5,-112,11,36);c.save();c.beginPath();c.rect(27.5,-112,11,36);c.clip();for(let q=0;q<11;q++){line(c,`M27.5 ${-109+q*3}h11`,.4,C('#E8C2AE',.6));for(let j=0;j<3;j++)line(c,`M${29+j*4+(q%2)*2} ${-109+q*3}v3`,.35,C('#E8C2AE',.5))}c.restore();box(c,26,-114,14,3,C('#7A4032'),.6);if(cover)c.fillStyle=C('#FFFFFF'),c.fill(new Path2D('M25.6 -114Q27 -118.500 33 -118.200T40.400 -114Z'));
 const rf=['#9AA0B4','#6C7289','#50566E'];
 // wing
 boards('M-72 1V-42H-27V1Z',-72,-27,-44,2,['#C9704F','#A85440']);c.fillStyle=lg(c,0,-41,0,-31,[C('#3A1812',.6),C('#3A1812',0)]);c.fillRect(-72,-41,45,10);
 const slope=(d,x0,x1,y0,y1)=>{c.save();c.clip(new Path2D(d));c.fillStyle=lg(c,0,y0,0,y1,rf.slice(0,2).map(q=>C(q)));c.fillRect(x0,y0,x1-x0,y1-y0);for(let q=y0+3;q<y1+2;q+=3){line(c,`M${x0} ${q}H${x1}`,.5,C(rf[2],.8));for(let j=x0+(q*7%5);j<x1;j+=4+r()*2)line(c,`M${j} ${q}v-3`,.4,C(rf[2],.6))}c.restore()};
 slope('M-78 -40L-67 -64H-25V-40Z',-80,-24,-64,-40);box(c,-78.5,-40.6,52,2.6,C('#F6E9DC'),.8);
 // main gable
 shape(c,'M-29 -58V-66L10 -104.5L49 -66V-58Z',lg(c,-30,0,50,0,['#D9835F','#BC6448','#9C4C3B'].map(q=>C(q)))); // siding behind the trim, so no sky shows through
 boards('M-29 1V-62L10 -100L49 -62V1Z',-30,50,-102,2,['#D9835F','#BC6448','#9C4C3B']);
 c.fillStyle=lg(c,-29,0,-20,0,[C('#3A1812',.35),C('#3A1812',0)]);c.fillRect(-29,-62,8,62);
 shape(c,'M-29 -62L10 -100.500L49 -62V-52L10 -90L-29 -52Z',C('#3A1812',.34));
 box(c,-29.5,-62,2.6,63,C('#F6E9DC'));box(c,47,-62,2.6,63,C('#E5D2C4'));box(c,-72.5,-40,2.2,41,C('#F6E9DC'));
 shape(c,'M-37 -55L10 -101.500L57 -55L60.500 -58.500L10 -109L-40.500 -58.500Z',C('#F6E9DC'));shape(c,'M10 -101.500L57 -55L60.500 -58.500L10 -109Z',C('#D9C4B8'));shape(c,'M-40.500 -58.500L10 -109L60.500 -58.500L62 -60.500L10 -113L-42 -60.500Z',C(rf[1]));
 line(c,'M10 -100.500V-93M4 -95.500H16',1.4,C('#F6E9DC'));
 // stone footing
 for(const[a,b]of[[-72.5,-29],[-29,21],[41,49.5]])for(let q=a;q<b;){let w=Math.min(b-q,3.5+r()*4);if(b-q-w<2)w=b-q;box(c,q,-2.8,w-.5,4.4,C(['#A79C9A','#8E8486','#BDB2AC'][r()*3|0]),1);q+=w}
 // door, porch, steps
 box(c,20.5,-37.5,20,39,C('#F6E9DC'),.6);c.fillStyle=lg(c,22.5,0,38.500,0,[C('#6D9079'),C('#4C6C5A')]);c.fillRect(22.5,-35.5,16,37);[[24.5,-16,5],[31.500,-16,5]].forEach(([a,b,w])=>{box(c,a,b,w,12,C('#456352'),.5);box(c,a+.7,b+.7,w-.7,11.300,C('#64886F'),.4)});box(c,24.5,-32.5,12,12.5,C('#3E5A4A'),1);c.fillStyle=night?lg(c,0,-32,0,-20,['#FFE7AE','#F0A24E']):lg(c,24,-32,36,-20,[C('#DCEAF0'),C('#8FB0C4')]);c.fillRect(25.3,-31.7,10.4,10.9);line(c,'M30.5 -31.700V-20.800M25.300 -26.300H35.700',.8,C('#3E5A4A'));oval(c,36.700,-15.500,.95,.95,C('#F3D48C'));
 if(se==='winter'){for(let i=0;i<26;i++){const a=i*.2417,l=3.9;c.beginPath();leafAt(c,30.5+Math.cos(a)*l,-26+Math.sin(a)*l,2.7,a+1.1+(i%2)*.8);c.fillStyle=C(['#3F7A55','#6BA77A','#2C5A40'][i%3]);c.fill()}oval(c,28.200,-22.800,.65,.65,C('#D9493F'));oval(c,33.500,-23.300,.65,.65,C('#D9493F'));c.beginPath();leafAt(c,29,-21.600,3.4,2.500);leafAt(c,32,-21.600,3.4,.6);c.fillStyle=C('#C9403A');c.fill()}
 shape(c,'M15.500 -38L30.500 -49L45.500 -38V-35.800H15.500Z',C('#F6E9DC'));shape(c,'M20.500 -38.300L30.500 -45.500L40.500 -38.300Z',C('#C88A72'));shape(c,'M14 -38.200L30.500 -50.600L47 -38.200L45.800 -36.800L30.500 -48L15.200 -36.800Z',C(rf[1]));
 softOval(c,33,8,22,3.2,C,cover?'#5F78B4':'#2E4030',.75);
 // Two steps of stone, each with its top in the light and its front in shade.
 for(const[l,t,w,d]of[[18,1,25,0],[15,4.2,31,.06]]){shape(c,`M${l} ${t+1.6}L${l+.9} ${t}H${l+w-.9}L${l+w} ${t+1.6}V${t+3.4}Q${l+w} ${t+3.9} ${l+w-.5} ${t+3.9}H${l+.5}Q${l} ${t+3.9} ${l} ${t+3.4}Z`,C(d?'#948779':'#9C8F83'));shape(c,`M${l} ${t+1.6}L${l+.9} ${t}H${l+w-.9}L${l+w} ${t+1.6}Z`,lg(c,l,0,l+w,0,[C('#EFE6DA'),C('#DACEC1')]));line(c,`M${l+.2} ${t+1.7}H${l+w-.2}`,.35,C('#F8F1E7',.9));if(!d){c.fillStyle=lg(c,0,t,0,t+.9,[C('#4E3A34',.4),C('#4E3A34',0)]);c.fillRect(l+1,t,w-2,.9)}}
 {const[a,b,w,h]=PORCH,m=a+w/2;box(c,m-.9,b-3.4,1.8,2,C('#33251F'),.4);line(c,`M${m} ${b-2.4}V${b-.4}`,.7,C('#33251F'));box(c,a,b,w,h,night&&lit[4]?'#FFE9B0':C('#EDE3C8'),.8);line(c,`M${a} ${b+h}h${w}M${m} ${b}v${h}`,.55,C('#33251F'));shape(c,`M${a-.7} ${b+.3}L${m-.8} ${b-1.4}H${m+.8}L${a+w+.7} ${b+.3}Z`,C('#33251F'))}
 LIGHTS.forEach(([a,b,w,h],i)=>{const on=night&&lit[i];box(c,a-2.6,b-2.8,w+5.2,h+5,C('#F6E9DC'),.7);box(c,a-3.2,b-4.2,w+6.4,2,C('#FFFFFF'),.5);c.fillStyle=on?lg(c,a,b,a,b+h,['#FFF2C6','#FFCF7E','#F09A4A']):lg(c,a,b,a+w,b+h,[C('#CFE0EC'),C('#86A6BE'),C('#5E7C98')]);c.fillRect(a,b,w,h);
  c.fillStyle=on?'rgba(206,108,58,.55)':C('#F3E4DC',.6);c.fill(new Path2D(`M${a} ${b}h${w*.36}Q${a+w*.26} ${b+h*.5} ${a+w*.1} ${b+h*.72}V${b+h}H${a}ZM${a+w} ${b}h${-w*.36}Q${a+w*.74} ${b+h*.5} ${a+w*.9} ${b+h*.72}V${b+h}H${a+w}Z`));if(!on)poly(c,C('#FFFFFF',.35),[a+w*.2,b+h],[a+w*.62,b],[a+w*.8,b],[a+w*.38,b+h]);
  const f=on?'#7A4334':C('#F6E9DC');box(c,a+w/2-.55,b,1.1,h,f);box(c,a,b+h*.46,w,1.1,f);line(c,`M${a} ${b+.4}H${a+w}`,.8,C('#3A1812',.4));box(c,a-3.6,b+h+1.8,w+7.2,1.8,C('#FFFFFF'),.5);
  if(i&&warm&&!cover){box(c,a-2.5,b+h+3.4,w+5,4,C('#7A4A32'),.6);c.beginPath();for(let j=0;j<22;j++)leafAt(c,a-2+r()*(w+4),b+h+3.2-r()*2.4,2.6,r()*6);c.fillStyle=C('#4F8F52');c.fill();for(let j=0;j<11;j++){const p=a-1.500+r()*(w+3),q=b+h+2-r()*2.6;c.beginPath();for(let z=0;z<5;z++)leafAt(c,p+Math.cos(z*1.26)*.7,q+Math.sin(z*1.26)*.7,1.3,z*1.26);c.fillStyle=C(se==='spring'?['#F6C64B','#F4A6BC'][j%2]:['#E8607C','#FFFFFF'][j%2]);c.fill()}}
  if(cover){c.fillStyle=C('#FFFFFF');c.fill(new Path2D(`M${a-3.8} ${b+h+2.2}Q${a+w*.2} ${b+h-1.200} ${a+w*.55} ${b+h+.3}T${a+w+3.8} ${b+h+2.2}Z`))}});
 if(cover){const S1=C('#FFFFFF'),S2=C('#C9D3EC');const lay=(d,e)=>{shape(c,d,S1);if(e)line(c,e,.9,S2)};
  c.save();c.beginPath();c.rect(-90,-90,61,60);c.clip();lay('M-80 -39.500C-79 -46 -72 -61 -67.500 -67.500C-60 -70 -40 -69 -25 -68.500V-40.500C-31 -37.500 -36 -41 -42 -38.800S-54 -38 -60 -39.500S-74 -36.500 -80 -39.500Z','M-78 -40.200C-72 -38 -66 -40.500 -60 -40.200S-48 -39.400 -42 -39.600S-31 -39 -26 -41');
  // The big roof shades the snow of the small one, and the wall beside it does too.
  c.fillStyle=C('#BECBE9');c.fill(new Path2D('M-38 -56.500L-29 -66V-51.500Q-33 -51 -38 -56.500Z'));c.fillStyle=lg(c,-35,0,-29,0,[C('#A9B9E0',0),C('#A9B9E0',.55)]);c.fillRect(-35,-68,6,28);c.restore();
  shape(c,'M-37 -55L-20 -71.800L-23.500 -75.200L-40.500 -58.500Z',C('#F6E9DC'));
  lay('M-43.500 -58.500C-41 -63 -8 -99 4 -111.500C8 -116.500 13 -116.500 17 -112C32 -97 60 -68 63.500 -60C62 -56.500 58 -57 56 -60C46 -70 24 -92 10 -105.500C-4 -92 -24 -72 -35 -60C-38 -56.500 -42 -55.500 -43.500 -58.500Z','M-41 -58.500C-32 -68 -6 -93 10 -106.500C26 -92 48 -69 59 -59');
  lay('M12.500 -37.500C16 -42 25 -49.500 30.500 -52.500C36 -49.500 45 -42 48.500 -37.500C47 -35.500 44 -37 42 -39C38 -42.500 34 -45.500 30.500 -47.500C27 -45.500 23 -42.500 19 -39C17 -37 14 -35.500 12.500 -37.500Z');
  c.fillStyle=C('#E6EEFA',.9);for(const[a,b,n]of[[-76,-38.800,13],[21.500,-36,5]])for(let i=0;i<n;i++){const q=a+i*3.5+r()*1.800,h=1.200+Math.pow(r(),2)*(a>0?1.6:5),w=.45+h*.09;c.beginPath();c.moveTo(q-w,b);c.quadraticCurveTo(q-w*.3,b+h*.4,q,b+h);c.quadraticCurveTo(q+w*.3,b+h*.4,q+w,b);c.fill()}
  shape(c,'M-82 5C-78 -3 -70 -5 -62 -3S-48 -1 -40 -2.500S-26 -6 -18 -2.500S2 -2 8 -1.500S16 1 17 5ZM45 5C47 0 52 -4 58 -2.500S70 1 76 5Z',lg(c,0,-6,0,5,[S1,S1,C('#F1F4FB'),C('#E6EBF7',0)]));drifts(c,k,[[0,19,8.4,4.4,3],[41.5,62,8.4,4.2,3]]);
  // Snow lies on each step as on a shelf: level, round at its lip, and trodden thinner in the middle.
  for(const[l,t,w]of[[17.4,.2,26.2],[14.2,3.6,33.6]]){const top=`M${l} ${t+2.5}Q${l-.5} ${t+.5} ${l+2} ${t+.2}Q${l+w*.3} ${t-.7} ${l+w*.48} ${t+.1}T${l+w-2} ${t-.1}Q${l+w+.5} ${t+.3} ${l+w} ${t+2.4}`;shape(c,top+`Q${l+w*.8} ${t+3.5} ${l+w*.6} ${t+2.8}T${l+w*.25} ${t+3.1}T${l} ${t+2.5}Z`,S2);shape(c,top+`Q${l+w*.8} ${t+2.7} ${l+w*.6} ${t+2}T${l+w*.25} ${t+2.3}T${l} ${t+2.5}Z`,S1)}}
 else{// Shrubs along the wall: a dark mass with its stems, then the leaves, which thin out to the top of each.
  const g=se==='winter'?['#5E4B4C','#7E6762','#AFA29E']:se==='autumn'?['#7E6A34','#A8853E','#C9A552']:['#3F7A44','#5C9A55','#83BC6C'],deep=se==='winter'?'#4A3A3E':se==='autumn'?'#55431F':'#274F30',plants=[];
  for(let i=0;i<34;i++){const a=-77+i*3.900+(i>23?29:0);if(a<62)plants.push([a,2.5+r()*2,4.6+r()*4.200])}
  for(const[a,w]of plants)softOval(c,a+1,2,w*1.9,1.5,C,'#2E4030',.45);
  for(const[a,w,h]of plants){for(let j=0;j<4;j++){const u=(j-1.5)/1.5,e=a+u*w*1.05;line(c,`M${a+u*.7} 1.8Q${a+u*w*.5} ${-h*.3} ${e} ${-h*(.66-.25*u*u)}`,.5,C('#4A372D'))}oval(c,a,1.4-h*.38,w*1.15,h*.42,C(deep,se==='winter'?.55:1))}
  for(const[a,w,h]of plants){for(let t=0;t<3;t++){c.beginPath();for(let j=0;j<11;j++){const u=r()*2-1,q=Math.sqrt(1-u*u*.8);leafAt(c,a+u*w*1.15-t*.4,1.200-r()*h*q*(t?1:.9)-t*.5,2.7-t*.35,-1.57+u*1.1+(r()-.5)*1.4)}c.fillStyle=C(g[t]);c.fill()}
   if(se==='winter')for(let j=0;j<2;j++){const p=a+(r()-.5)*w*1.8,q=-r()*h*.75;oval(c,p,q,.62,.66,C('#8E2230'));oval(c,p-.14,q-.18,.3,.28,C('#CF4A4C'))}}}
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
