
const tau=2*Math.PI, mix=(a,b,p)=>a+(b-a)*p, clamp=x=>Math.min(1,Math.max(0,x));
const ease=x=>{x=clamp(x);return x*x*(3-2*x)};
function waveBackground(make){
 const k=112, map=make(k,k), c=map.getContext('2d'), pix=c.createImageData(k,k), data=pix.data;
 // Spatially warped colour bands and reflected light share one uninterrupted phase.
 let last=-1;
 return (ctx,t)=>{
  const key=Math.floor(t*25);
  if(key!==last){
   last=key; const a=t*tau/9, ca=Math.cos(a),sa=Math.sin(a),ca2=Math.cos(a*2),sa2=Math.sin(a*2);
   for(let y=0,i=0;y<k;y++)for(let x=0;x<k;x++,i+=4){
    const u=x/(k-1),v=y/(k-1);
    const g=v+.24*Math.sin(4.3*u+1.45*v+ca*.78)+.10*Math.sin(6.1*v-2.0*u+sa*.94);
    const q=u+.19*Math.sin(3.6*v+.6*ca2)+.09*Math.cos(v*7+u*2+sa*.65);
    const turquoise=ease((g-.46)/.59)*ease((1.05-q)/.83);
    const lilac=ease((q-.32)/.66)*(.54+.46*ease((g-.15)/.71));
    const pink=ease((q-.62)/.46)*ease((g-.24)/.66);
    const periwinkle=ease((.50-v)/.60)*(.35+.65*ease(q+.25));
    const ribbon1=Math.exp(-((g-.24-.04*sa)**2)/.009);
    const ribbon2=Math.exp(-((g-.73+.035*ca)**2)/.0045);
    const w1=v-(.28-.21*u+.12*Math.sin(4.55*u+.85*sa)+.08*ca);
    const w2=v-(.68-.14*u+.115*Math.sin(5.5*u-.8*ca+.55)+.09*sa);
    const reflection=22*Math.exp(-((w1+.014)**2)/.0018)-12*Math.exp(-((w1-.052)**2)/.0047)
     +18*Math.exp(-((w2+.012)**2)/.0028)-8*Math.exp(-((w2-.068)**2)/.0052);
    const glow=reflection+10*ribbon1+7*ribbon2+4*Math.sin(q*4.8+ca+.4*v);
    data[i]=104+glow-49*turquoise+48*lilac+54*pink+19*periwinkle;
    data[i+1]=119+glow+78*turquoise+5*lilac+15*pink+21*periwinkle;
    data[i+2]=217+glow+8*turquoise+12*lilac-15*pink+10*periwinkle;
    data[i+3]=255;
   }
   c.putImageData(pix,0,0);
  }
  ctx.imageSmoothingEnabled=true;ctx.imageSmoothingQuality='high';ctx.drawImage(map,0,0,400,400);
 };
}
function rounded(c,x,y,w,h,r){c.beginPath();c.roundRect(x,y,w,h,r)}
function capsule(c,x,y,w,h){rounded(c,x,y,w,h,w/2)}
function glassBody(c){
 const g=c.createLinearGradient(160,70,237,197);
 g.addColorStop(0,'rgba(255,255,255,.97)');g.addColorStop(.42,'rgba(246,250,255,.91)');g.addColorStop(1,'rgba(230,241,255,.77)');return g;
}
function bracket(c,p){
 const a=1-ease(p/.84);if(a<=0)return;
 c.save();c.globalAlpha=a;c.translate(200,163);c.scale(1-.61*(1-a),1-.84*(1-a));c.translate(-200,-163);
 c.strokeStyle='rgba(250,253,255,.95)';c.lineWidth=10;c.lineCap='round';c.lineJoin='round';
 c.beginPath();c.moveTo(145,150);c.lineTo(145,157);c.bezierCurveTo(145,188,170,210,200,210);c.bezierCurveTo(230,210,255,188,255,157);c.lineTo(255,150);c.stroke();
 c.beginPath();c.moveTo(200,210);c.lineTo(200,235);c.moveTo(173,236);c.lineTo(227,236);c.stroke();c.restore();
}
function symbol(c,p,ts,amplitude){
 bracket(c,p);
 const head=glassBody(c);
 if(p<.003){
  capsule(c,161,62,78,127);c.fillStyle=head;c.fill();
  c.strokeStyle='rgba(255,255,255,.74)';c.lineWidth=1.1;c.stroke();return;
 }
 const ph=tau*(ts/4),w=ph+tau*.075;
 const speech=.5+.5*Math.tanh(1.05*Math.sin(3*w+.15)+.67*Math.sin(5*w-.75)+.33*Math.cos(8*w+.5));
 const e=amplitude; const peak=44+140*e, wing=14+10*e;
 const light=ease((p-.04)/.78);
 for(let n=-7;n<=7;n++){
  const order=n/7, spread=(.43+.048*Math.sin(2*ph-.2))*(1+(n<0?.07:-.07)*Math.sin(3*ph+.2));
  const profile=Math.exp(-.5*Math.pow(Math.abs(order)/spread,1.58));
  const h=wing+(peak-wing)*profile, split=.53+.037*Math.sin(2*ph+.3), yT=168-h*split,yB=yT+h;
  const r=6.85, xc=200+n*16.5, xL0=(n-.5)*78/15,xR0=(n+.5)*78/15;
  const left=mix(200+xL0,xc-r,p),right=mix(200+xR0,xc+r,p);
  // Top and bottom edges of each original slice morph continuously into one rounded bar.
  const coords=(v,bot)=>{
    const off=mix(xL0,xR0,v), root=Math.sqrt(Math.max(0,39*39-off*off));
    const src=bot?150+root:101-root;
    const z=(2*v-1)*r, cap=Math.sqrt(Math.max(0,r*r-z*z));
    return [mix(left,right,v),mix(src,bot?yB-r+cap:yT+r-cap,p)];
  };
  c.beginPath();
  for(let j=0;j<=16;j++){const pt=coords((1-Math.cos(j*Math.PI/16))/2,false);if(j===0)c.moveTo(...pt);else c.lineTo(...pt);}
  for(let j=16;j>=0;j--)c.lineTo(...coords((1-Math.cos(j*Math.PI/16))/2,true));
  c.closePath();c.save();
  c.shadowBlur=4*light;c.shadowColor='rgba(38,52,118,'+.24*light+')';c.shadowOffsetY=2*light;
  const g=c.createLinearGradient(left,0,right,0);
  const op=(a)=>mix(.92,a,light).toFixed(3);
  g.addColorStop(0,'rgba(255,255,255,'+op(.85)+')');g.addColorStop(.20,'rgba(248,250,255,'+op(.66)+')');
  g.addColorStop(.62,'rgba(239,244,255,'+op(.37)+')');g.addColorStop(1,'rgba(250,248,255,'+op(.72)+')');
  c.fillStyle=g;c.fill();c.restore();
  c.lineWidth=mix(.7,1.25,p);c.strokeStyle='rgba(255,255,255,'+(.27+.52*light)+')';c.stroke();
 }
}
function gear(c){
 c.save();c.translate(365,33);c.strokeStyle='rgba(255,255,255,.87)';c.lineJoin='round';c.lineWidth=2;c.beginPath();
 let count=0;for(let j=0;j<8;j++)for(const [a,r] of [[-.5,8],[-.31,8],[-.20,10.4],[.17,10.4],[.30,8]]){
  const theta=(j+a)*tau/8,x=Math.cos(theta)*r,y=Math.sin(theta)*r;
  if(count++===0)c.moveTo(x,y);else c.lineTo(x,y);
 }c.closePath();c.stroke();c.beginPath();c.arc(0,0,3.4,0,tau);c.stroke();c.restore();
}
function label(c,s,x,y,size,weight,fill){
 c.font=weight+' '+size+'px "PingFang SC", "Microsoft YaHei", "Hiragino Sans GB", sans-serif';
 c.fillStyle=fill;c.textAlign='center';c.textBaseline='middle';c.fillText(s,x,y);
}
function clockLabel(t){const sec=Math.max(0,Math.floor(t));return String(Math.floor(sec/60)).padStart(2,'0')+':'+String(sec%60).padStart(2,'0')}
function makeRenderer(make){
 const bg=waveBackground(make);
 return (canvas,t,p,run,amp=1)=>{
  const c=canvas.getContext('2d');c.setTransform(canvas.width/400,0,0,canvas.height/400,0,0);c.clearRect(0,0,400,400);
  c.save();rounded(c,.5,.5,399,399,24);c.clip();bg(c,t);
  const veil=c.createLinearGradient(0,0,160,400);veil.addColorStop(0,'rgba(255,255,255,.09)');veil.addColorStop(.63,'rgba(255,255,255,0)');veil.addColorStop(1,'rgba(35,59,139,.10)');c.fillStyle=veil;c.fillRect(0,0,400,400);
  gear(c);symbol(c,p,run,amp);
  const idle=1-ease(p/.67), on=ease((p-.28)/.72);
  if(idle>0){c.save();c.globalAlpha=idle;
   label(c,'点击记录会议纪要',200,290-5*p,22,550,'white');c.restore();}
  if(on>0){c.save();c.globalAlpha=on;c.translate(0,(1-on)*6);
   c.beginPath();c.arc(124,273,4.5,0,tau);c.fillStyle='#ff7985';c.fill();
   label(c,'会议记录中',182,273,18,550,'white');label(c,clockLabel(run),258,273,18,550,'white');
   rounded(c,136,315,128,40,20);const btn=c.createLinearGradient(0,315,0,355);btn.addColorStop(0,'rgba(255,255,255,.33)');btn.addColorStop(1,'rgba(250,251,255,.15)');c.fillStyle=btn;c.fill();c.strokeStyle='rgba(255,255,255,.77)';c.lineWidth=1;c.stroke();
   label(c,'完成',200,335,18,550,'white');c.restore();}
  c.restore();rounded(c,1,1,398,398,24);c.strokeStyle='rgba(255,255,255,.8)';c.lineWidth=1.35;c.stroke();
 };
}
