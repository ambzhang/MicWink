'use strict';
const $=id=>document.getElementById(id),request=(op)=>window.webkit.messageHandlers.native.postMessage({op}),canvas=$('scene'),make=(w,h)=>{const c=document.createElement('canvas');c.width=w;c.height=h;return c},render=makeRenderer(make);
let epoch=performance.now()/1000,from=0,to=0,changed=epoch,started=epoch,last=0,level=0,target=0,stopped=0,timer;
const progress=n=>mix(from,to,ease((n-changed)/.68));
function state(active,elapsed=0){const n=performance.now()/1000;if(active!==!!to){from=progress(n);changed=n;to=active?1:0}if(active)started=n-elapsed;else stopped=n-started;$('start').hidden=active;$('done').hidden=!active}
function note(text,ms=2600){clearTimeout(timer);$('notice').textContent=text;if(ms)timer=setTimeout(()=>$('notice').textContent='',ms)}
function err(e){note('');const d=$('warning');d.querySelector('p').textContent=e.message||String(e);if(!d.open)d.showModal()}
$('warning').querySelector('button').onclick=()=>$('warning').close();
$('start').onclick=async()=>{const b=$('start');b.disabled=true;note('正在准备麦克风…',0);try{const r=await request('start');note('');state(r.active,r.elapsed)}catch(e){err(e)}finally{b.disabled=false}};
$('done').onclick=async()=>{const b=$('done');b.disabled=true;try{const r=await request('finish');state(false);note(r.saved?'已保存到会议历史':'请到会议历史检查录音')}catch(e){try{const r=await request('recordState');state(r.active,r.elapsed)}catch{}err(e)}finally{b.disabled=false}};
$('settings').onclick=()=>request('settings').catch(err);$('drag').onmousedown=()=>request('drag').catch(()=>{});
window.liveLevel=x=>target=x;window.recStopped=s=>{state(false);note(s)};
request('recordState').then(r=>state(r.active,r.elapsed)).catch(err);
const reduced=matchMedia('(prefers-reduced-motion: reduce)');
function frame(ms){if(ms-last>=32){last=ms;let n=ms*.001,sz=Math.max(1,Math.round(canvas.clientWidth*Math.min(2,devicePixelRatio||1)));if(canvas.width!==sz)canvas.width=canvas.height=sz;level+=(target-level)*.3;render(canvas,(n-epoch)*(reduced.matches?.13:1),progress(n),to?n-started:stopped,level)}requestAnimationFrame(frame)}requestAnimationFrame(frame);
