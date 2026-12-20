'use strict';
const $ = id => document.getElementById(id);
const {runs, focus, reference} = JSON.parse($('data').textContent);
const number = (v, digits=1) => v.toFixed(digits);
const count = n => n.toLocaleString('en-US');
const text = (id, s) => { $(id).textContent = s; };
function element(parent, tag, value, cls) {
  const child = document.createElement(tag);
  if (value != null) child.textContent = value;
  if (cls) child.className = cls;
  parent.append(child);
  return child;
}
const median = values => {
  const s = values.slice().sort((a,b) => a-b);
  return (s[Math.floor(s.length/2)] + s[Math.floor((s.length-1)/2)]) / 2;
};
let current, frames, times, budget, start, end, maxY, width, height, full=false, pinned=null;
const canvas = $('canvas'), ctx = canvas.getContext('2d');
const left = 42, right = 12, topY = 11;
const x = ms => left+(ms-start)/(end-start)*(width-left-right);
const y = ms => height-27-Math.min(ms/maxY,1)*(height-27-topY);

const metrics = [
  ['Average FPS','fps',1,1], ['1% low','low1',1,1], ['0.1% low','low01',1,1],
  ['P99 frame · ms','p99',2,-1], ['Over 25 ms / min','longPerMin',1,-1]
];
const breakdown = [
  ['Frames','frames',0], ['Measured seconds','seconds',2], ...metrics,
  ['Slowest 1% throughput · FPS','slow1',1], ['Median frame · ms','p50',2],
  ['P95 frame · ms','p95',2], ['P99.9 frame · ms','p999',2], ['Worst frame · ms','worst',2],
  ['Mean GPU · ms','gpuMean',2], ['P99 GPU · ms','gpuP99',2], ['Peak HUD memory · GiB','peakGiB',2],
  ['Over 25 ms','over25',0], ['Over 50 ms','over50',0], ['Over 100 ms','over100',0]
];

function compare() {
  const other = runs[Number($('compare').value)];
  const a=current.metrics, b=other?.metrics;
  $('metrics').replaceChildren();
  for (const [title,key,digits,sign] of metrics) {
    const tile=element($('metrics'),'div',null,'metric');
    element(tile,'strong',title);
    element(tile,'div',number(a[key],digits));
    if (other) {
      const diff=Number((a[key]-b[key]).toFixed(digits));
      element(tile,'span',(diff>0?'+':'')+number(diff,digits)+' vs '+number(b[key],digits),
        diff===0?'muted':diff*sign>0?'up':'down');
    }
  }
  const differences = [];
  if (other) {
    if (current.scene !== other.scene || current.scene === 'Unverified scene') differences.push('scene unverified or different');
    for (const field of ['Mode','Chip','Video profiles','Game binary','Warmup','Fullscreen space']) {
      if (current.info[field] !== other.info[field]) differences.push(field.toLowerCase());
    }
    if (Math.abs(a.seconds-b.seconds)>2) differences.push('sample length');
  }
  $('warning').hidden = !differences.length;
  text('warning','Check before comparing · '+differences.join(' · '));
  text('current',current.name);
  text('reference',other?.name || '');
  $('breakdown').replaceChildren();
  for (const [title,key,digits] of breakdown) {
    const row=element($('breakdown'),'tr');
    for (const value of [title,number(a[key],digits),other?number(b[key],digits):'']) element(row,'td',value);
  }
  $('details').replaceChildren();
  for (const [key,value] of Object.entries({Measured:current.date.replace('T',' '),...current.info})) {
    element($('details'),'dt',key);
    element($('details'),'dd',other && other.info[key] && other.info[key]!==value ?
      value+'  ·  '+other.name+'  '+other.info[key] : value);
  }
}

function distribution() {
  budget = 1000 / parseInt($('target').value,10);
  text('budget',number(budget,2)+' ms');
  const bins = [0,0,0,0,0], labels=['≤ 8.33 ms','8.33–16.67','16.67–25','25–50','> 50 ms'];
  let within=0;
  for (const [ms] of frames) {
    bins[ms<=8.33?0:ms<=16.67?1:ms<=25?2:ms<=50?3:4]++;
    if (ms<=Number(budget.toFixed(2))) within++;
  }
  $('hist').replaceChildren();
  bins.forEach((n,i) => {
    const row=element($('hist'),'div',null,'bar');
    element(row,'span',labels[i]);
    element(element(row,'div',null,'track'),'div',null,'fill').style.width=n/frames.length*100+'%';
    element(row,'span',count(n));
    row.title=number(n/frames.length*100,2)+'%';
  });
  text('within',number(100*within/frames.length)+'% within budget');
  const m=current.metrics;
  text('context',m.over25 ? count(m.shortGPU)+' of '+count(m.over25)+' frames over 25 ms had GPU times at or below 16.67 ms.' : 'No frames exceeded 25 ms.');
}

function nearby(i) {
  return current.events.filter(e=>e.at<=frames[i][3]+1000 && e.at+1999>=frames[i][3])
    .map(e=>e.loops?'Present wait · '+e.loops+' loops':
      (e.group? e.group+' · '+number(e.exclusive,2)+' ms ('+number(e.share)+'%)': 'Frame spike · '+number(e.ms,2)+' ms'));
}
function stalls() {
  $('stalls').replaceChildren();
  const sorted=frames.map((_,i)=>i).sort((a,b)=>frames[b][0]-frames[a][0]).slice(0,5);
  for (const i of sorted) {
    const button=element($('stalls'),'button',null,'stall');
    element(button,'span',number(times[i]/1000,1)+'s');
    element(button,'b',number(frames[i][0],2)+' ms');
    element(button,'span','GPU '+number(frames[i][1],2));
    button.onclick=()=>{
      start=Math.max(0,times[i]-1000);
      end=Math.min(times.at(-1),times[i]+1000);
      pinned=i;
      draw();
      inspect(i);
      for (const b of $('stalls').children) b.classList.toggle('active',b===button);
      $('graph').scrollIntoView({block:'nearest'});
    };
  }
  showEvent(sorted[0]);
}
function showEvent(i) {
  const events=nearby(i);
  text('event',events.length ? 'Near '+number(times[i]/1000,2)+'s  ·  '+events.join('  /  '):
    current.events.length ? 'No console event near this frame.' : 'No matching console diagnostics in this window.');
}

function selectRun(index) {
  current=runs[index];
  $('choose').value=index;
  if ($('compare').value===String(index)) $('compare').value='-1';
  for (const option of $('compare').options) option.disabled=option.value===String(index);
  frames=current.frames;
  let sum=0;
  times=frames.map(f=>sum+=f[0]);
  text('scene',current.scene+'  ·  '+current.date.slice(0,10));
  text('graphInfo',count(frames.length)+' frames  ·  '+number(sum/1000)+' s  ·  '+number(current.metrics.gpuMean,2)+' ms mean GPU');
  Array.from($('all').children).forEach((tr,i)=>tr.classList.toggle('selected',i===index));
  compare();
  distribution();
  reset();
}
function table() {
  const groups=new Map();
  runs.forEach((r,i)=>{
    for (const id of ['choose','compare']) $(id).add(new Option(r.name,i));
    const m=r.metrics, tr=element($('all'),'tr');
    element(element(tr,'td'),'button',r.name);
    tr.onclick=()=>{selectRun(i);$('choose').scrollIntoView({block:'nearest'});};
    for (const value of [number(m.seconds),number(m.fps),number(m.low1),number(m.low01),number(m.p99,2),
      number(m.gpuMean,2),m.over25,m.over50,m.over100,number(m.peakGiB,2)]) element(tr,'td',value);
    if (r.series) {
      if (!groups.has(r.series)) groups.set(r.series,[]);
      groups.get(r.series).push(m);
    }
  });
  for (const [name, group] of groups) {
    if (group.length<2) continue;
    $('groups').hidden=false;
    const row=element($('medians'),'tr');
    const med=(key,d=1)=>number(median(group.map(m=>m[key])),d);
    const lows=group.map(m=>m.low1);
    for (const value of [name,group.length,med('fps'),med('low1'),
      number(Math.min(...lows))+'–'+number(Math.max(...lows)),med('p99',2),med('longPerMin')]) element(row,'td',value);
  }
  text('totals',runs.length+' measured  ·  '+count(runs.reduce((s,r)=>s+r.frames.length,0))+' frames');
}

function first(ms) {
  let lo=0,hi=times.length;
  while(lo<hi) {
    const mid=(lo+hi)>>1;
    if(times[mid]<ms) lo=mid+1;
    else hi=mid;
  }
  return Math.min(times.length-1,lo);
}
function draw() {
  const ratio=window.devicePixelRatio||1;
  width=canvas.clientWidth;
  height=canvas.clientHeight;
  canvas.width=width*ratio;
  canvas.height=height*ratio;
  ctx.scale(ratio,ratio);
  const lo=first(start),hi=first(end);
  let peak=0;
  for(let i=lo;i<=hi;i++) peak=Math.max(peak,frames[i][0],frames[i][1]);
  maxY=full?Math.max(40,Math.ceil(peak/20)*20):40;
  $('scale').hidden=peak<=40;
  text('scale',full?'Compact':'Full height');
  $('reset').hidden=start===0 && end===times.at(-1);
  const tick=(ms,color)=>{
    ctx.strokeStyle=color;
    ctx.beginPath();
    ctx.moveTo(left,y(ms));ctx.lineTo(width-right,y(ms));ctx.stroke();
  };
  ctx.font='11px ui-monospace, monospace';
  ctx.fillStyle='#6b716a';
  ctx.textAlign='right';
  for (let i=0;i<=4;i++) {
    const ms=maxY*i/4;
    tick(ms,'#e9ebe6');
    ctx.fillText(ms+(i===4?' ms':''),left-7,y(ms)+4);
  }
  const ticks=width<540?4:8;
  for(let i=0;i<=ticks;i++) {
    const ms=start+(end-start)*i/ticks;
    ctx.textAlign=i===ticks?'right':i===0?'left':'center';
    ctx.fillText(number(ms/1000,end-start<5000?2:1)+'s',x(ms),height-5);
  }
  ctx.setLineDash([4,4]);tick(budget,'#8a8f85');ctx.setLineDash([]);
  ctx.save();
  ctx.beginPath();ctx.rect(left,0,width-left-right,height-25);ctx.clip();
  for (let j=0;j<2;j++) {
    ctx.beginPath();ctx.strokeStyle=j?'#197364':'#242920';
    ctx.lineWidth=j?1.15:1;
    ctx.globalAlpha=j?.9:.78;
    for(let i=lo;i<=hi;i++) ctx.lineTo(x(times[i]),y(frames[i][j]));
    ctx.stroke();
  }
  ctx.globalAlpha=1;ctx.fillStyle='#ba502d';
  for(let i=lo;i<=hi;i++) {
    const ms=frames[i][0];
    if(ms<=25) continue;
    const px=x(times[i]),py=y(ms);
    ctx.beginPath();
    if(ms>maxY) {ctx.moveTo(px,py-5);ctx.lineTo(px-3,py+1);ctx.lineTo(px+3,py+1);}
    else ctx.arc(px,py,2.25,0,Math.PI*2);
    ctx.fill();
  }
  ctx.restore();
  if(pinned!=null) inspect(pinned);
}
function inspect(i) {
  const px=x(times[i]);
  const tip=$('tip');
  tip.hidden=$('mark').hidden=false;
  $('mark').style.left=px+'px';
  tip.replaceChildren();
  element(tip,'b',number(times[i]/1000,3)+' s · #'+(i+1));
  element(tip,'div','Frame  '+number(frames[i][0],2)+' ms');
  element(tip,'div','GPU    '+number(frames[i][1],2)+' ms');
  tip.style.left=Math.max(0,px+tip.offsetWidth+12>width?px-tip.offsetWidth-10:px+10)+'px';
  showEvent(i);
}
function hideTip() { $('tip').hidden=$('mark').hidden=true; }
function reset() {
  pinned=null;start=0;end=times.at(-1);full=false;
  hideTip();draw();stalls();
}
const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
const point=e=>clamp(e.clientX-canvas.getBoundingClientRect().left,left,width-right);
const timeAt=px=>start+(px-left)/(width-left-right)*(end-start);
let drag=null;
canvas.onpointerdown=e=>{
  drag=point(e);
  canvas.setPointerCapture(e.pointerId);
};
canvas.onpointermove=e=>{
  const px=point(e);
  if(drag!=null){
    draw();hideTip();
    ctx.fillStyle='#23776126';
    ctx.fillRect(drag,topY,px-drag,height-topY-27);
  } else {
    let i=first(timeAt(px-2)), hi=first(timeAt(px+2));
    for(let j=i+1;j<=hi;j++) if(frames[j][0]>frames[i][0]) i=j;
    inspect(i);
  }
};
canvas.onpointerup=e=>{
  const px=point(e);
  if(drag!=null && Math.abs(px-drag)>8 && Math.abs(timeAt(px)-timeAt(drag))>=100) {
    [start,end]=[timeAt(Math.min(px,drag)),timeAt(Math.max(px,drag))];
    pinned=null;
    hideTip();draw();
  } else {
    pinned=first(timeAt(px));draw();
  }
  drag=null;
};
canvas.onpointercancel=()=>{drag=null;draw();};
canvas.onpointerleave=()=>{
  if(pinned==null) hideTip();
  else inspect(pinned);
};
canvas.onkeydown=e=>{
  if(e.key==='Escape') reset();
  if(e.key!=='ArrowLeft' && e.key!=='ArrowRight') return;
  e.preventDefault();
  pinned=clamp((pinned??first(start))+(e.key==='ArrowLeft'?-1:1),first(start),first(end));
  inspect(pinned);
};
$('choose').onchange=e=>selectRun(Number(e.target.value));
$('compare').onchange=compare;
$('reset').onclick=reset;
$('scale').onclick=()=>{full=!full;draw();};
$('target').onchange=()=>{distribution();draw();};
$('download').onclick=()=>{
  const csv=['frame,elapsed_ms,interval_ms,gpu_ms,hud_memory_mb,approx_unix_ms',
    ...frames.map((f,i)=>[i+1,number(times[i],3),...f].join(','))].join('\n');
  const link=document.createElement('a');
  link.href=URL.createObjectURL(new Blob([csv],{type:'text/csv'}));
  link.download='deadlock-'+current.name.replace(/[^\w.-]+/g,'-')+'.csv';
  link.click();
  setTimeout(()=>URL.revokeObjectURL(link.href),1000);
};
table();
$('compare').value=reference??-1;
selectRun(focus??0);
new ResizeObserver(draw).observe(canvas);
