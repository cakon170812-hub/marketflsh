/* Fit played dominoes to the real felt in the current artwork. Presentation only. */
(()=>{'use strict';
const stage=document.getElementById('dominoStage'), live=document.getElementById('dominoBoard'), hand=document.getElementById('dominoHand');
if(!stage||!live||!hand)return;
stage.setAttribute('data-dfc-felt-fit','');
let frame=0;
const panel=document.getElementById("dominoTablePanel");
const android=document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
const mainArtwork=new Image(),fallbackArtwork=new Image();
for(const img of [mainArtwork,fallbackArtwork]){img.addEventListener('load',schedule,{once:true});img.addEventListener('error',schedule,{once:true});}
mainArtwork.src='./images2/mesa-azul-salon-puntos.webp';fallbackArtwork.src='./images2/mesa-azul-salon.webp';
const css=(el,k,v)=>{if(el.style.getPropertyValue(k)!==v||el.style.getPropertyPriority(k)!=='important')el.style.setProperty(k,v,'important');};
// Safe, padded inscribed rectangles of the actual unmasked felt, measured on each artwork.
const bounds={
 'clasica-1':[.19,.27,.81,.65],'clasica-2':[.19,.25,.81,.66], 'clasica-3':[.21,.25,.79,.65], 'clasica-4':[.21,.25,.79,.64],
 'clasica-5':[.23,.29,.77,.65], 'clasica-6':[.23,.27,.77,.65], 'clasica-7':[.24,.28,.76,.64], 'clasica-8':[.24,.28,.76,.64],
 'moderna-1':[.18,.25,.82,.64], 'moderna-2':[.18,.25,.82,.64], 'moderna-3':[.18,.26,.82,.65], 'moderna-4':[.18,.27,.82,.64],
 'moderna-5':[.23,.27,.77,.64], 'moderna-6':[.19,.26,.81,.64]};
function felt(){
 const sw=stage.clientWidth,sh=stage.clientHeight;if(!(sw>1&&sh>1))return null;
 let x=0,y=0,w=sw,h=sh,edge;
 if(stage.hasAttribute('data-gallery-room')&&bounds[stage.dataset.tableStyle]){
   const scene=stage.querySelector('.dfc-table-scene');
   if(scene?.offsetWidth&&scene?.offsetHeight){w=scene.offsetWidth;h=scene.offsetHeight;x=(sw-w)/2;y=(sh-h)/2;const art=bounds[stage.dataset.tableStyle];edge=[Math.max(.20,art[0]),art[1],Math.min(.80,art[2]),art[3]];}
 }
 if(!edge){
   // Actual background of the original and image-loading fallback: 1774x887,
   // background-size:cover, background-position:center 30%. Not the viewport image box.
   if(mainArtwork.complete&&mainArtwork.naturalWidth){
     const a=mainArtwork.naturalWidth/mainArtwork.naturalHeight;w=Math.max(sw,sh*a);h=w/a;x=(sw-w)/2;y=(sh-h)*.30;edge=[.19,.22,.81,.59];
   }else if(fallbackArtwork.complete&&fallbackArtwork.naturalWidth){
     const a=fallbackArtwork.naturalWidth/fallbackArtwork.naturalHeight;w=Math.max(sw,sh*a);h=w/a;x=(sw-w)/2;y=(sh-h)/2;edge=[.25,.25,.75,.53];
   }else edge=[.24,.27,.76,.53];
 }
 const p=Math.min(8,Math.max(3,Math.min(w,h)*.018));
 let left=Math.max(0,x+w*edge[0])+p,right=Math.min(sw,x+w*edge[2])-p,top=Math.max(0,y+h*edge[1])+p,bottom=Math.min(sh,y+h*edge[3])-p;
 // Reserve actual profile/cup footprints, not static percentages. The safe felt is
 // still the outer bound; four visible cup readouts cannot cover even a 28-tile chain.
 const sr=stage.getBoundingClientRect(),sx=sr.width/sw,sy=sr.height/sh;
 if(sx>0&&sy>0){
   const profiles=[...stage.querySelectorAll('#dominoSeats :is(.domino-avatar,.dfc-seat-cup)')];
   for(const el of profiles){
     const c=getComputedStyle(el),r=el.getBoundingClientRect(),seat=el.closest('.domino-seat');
     if(!seat||c.display==='none'||c.visibility==='hidden'||!r.width||!r.height)continue;
     const a={left:(r.left-sr.left)/sx,right:(r.right-sr.left)/sx,top:(r.top-sr.top)/sy,bottom:(r.bottom-sr.top)/sy};
     const gap=4;
     if(a.right<=left||a.left>=right||a.bottom<=top||a.top>=bottom)continue;
     if(seat.classList.contains('s3'))top=Math.max(top,a.bottom+gap);
     else if(seat.classList.contains('s1'))bottom=Math.min(bottom,a.top-gap);
     else if(seat.classList.contains('s4'))left=Math.max(left,a.right+gap);
     else if(seat.classList.contains('s2'))right=Math.min(right,a.left-gap);
   }
 }
 if(!(right>left&&bottom>top))return null;
 return {left,top,right,bottom,width:right-left,height:bottom-top};
}
// Z83: cache only scheduled duplicate geometry; explicit placement always measures.
let boardFits=new WeakMap();
 const z92=android&&!!window.dfcZ92Optimized;let epoch=0,safeCache=null,verified=null;
 function invalidate(){epoch++;safeCache=null;verified=null;}
 const geometryKey=()=>[epoch,window.innerWidth,window.innerHeight,window.scrollX,window.scrollY,window.visualViewport?.offsetLeft,window.visualViewport?.offsetTop,window.visualViewport?.scale,stage.dataset.tableStyle,stage.hasAttribute('data-gallery-room'),panel?.classList.contains('active'),typeof dominoCurrentTableId==='undefined'?'':dominoCurrentTableId].join('|');
 if(z92)window.dfcZ92GeometryKey=geometryKey;
 const px=v=>/^[-+]?\d+(?:\.\d+)?px$/.test(v)?parseFloat(v):NaN;
 function planned(path,items){
   const W=px(path.style.getPropertyValue('--domino-board-tile-w')),H=px(path.style.getPropertyValue('--domino-board-tile-h')),pw=px(path.style.width),ph=px(path.style.height);
   if(!((W===40&&H===24)||(W===48&&H===28))||!Number.isFinite(pw)||!Number.isFinite(ph)||items.length>28||items.length!==path.children.length)return null;
   const coords=items.map(t=>{const v=t.classList.contains('domino-double')||t.classList.contains('domino-path-vertical');return {x:px(t.style.left),y:px(t.style.top),w:v?H:W,h:v?W:H,kind:v?'v':'h'}});
   if(coords.some(c=>!Number.isFinite(c.x)||!Number.isFinite(c.y)))return null;
   return {pw,ph,coords,shape:W+'x'+H};
 }
 function validatedPlan(plan,path,items,key){
   if(!plan)return false;
   if(!verified||verified.key!==key||verified.shape!==plan.shape)verified={key,shape:plan.shape,kinds:new Set(),bad:false};
   if(Math.abs(path.offsetWidth-plan.pw)>0.5||Math.abs(path.offsetHeight-plan.ph)>0.5)verified.bad=true;
   for(let i=0;i<items.length;i++){const t=items[i],c=plan.coords[i];if(Math.abs(t.offsetLeft-c.x)>0.5||Math.abs(t.offsetTop-c.y)>0.5||Math.abs(t.offsetWidth-c.w)>0.5||Math.abs(t.offsetHeight-c.h)>0.5)verified.bad=true;else verified.kinds.add(c.kind);}
   return !verified.bad;
 }
let handFitKey='',handFitStyle='';
const safeKey=s=>s?[s.left,s.top,s.right,s.bottom].join(','):'';
const pathKey=(path,items,safe)=>safeKey(safe)+'|'+(z92?geometryKey():stage.clientWidth+'x'+stage.clientHeight)+'|'+
 ['width','height','--domino-board-tile-w','--domino-board-tile-h'].map(k=>path.style.getPropertyValue(k)).join(',')+'|'+
 items.map(t=>t.className+':'+t.style.getPropertyValue('left')+','+t.style.getPropertyValue('top')).join(';');
function fit(root=live,sharedSafe=undefined,scheduled=false){
 if(android&&!root?.isConnected)return;
 const gkey=z92?geometryKey():null;const fastSafe=z92&&root===live&&!scheduled&&safeCache?.key===gkey;
 const safe=android&&sharedSafe!==undefined?sharedSafe:fastSafe?safeCache.safe:felt();if(!safe||!root?.isConnected)return;
 if(z92&&root===live&&!fastSafe)safeCache={key:gkey,safe};
 const path=root.querySelector('.domino-board-path');
 css(root,'left',`${(safe.left+safe.right)/2}px`);css(root,'top',`${(safe.top+safe.bottom)/2}px`);
 css(root,'right','auto');css(root,'bottom','auto');css(root,'width',`${safe.width}px`);css(root,'height',`${safe.height}px`);
 css(root,'min-width','0');css(root,'max-width','none');css(root,'min-height','0');css(root,'max-height','none');css(root,'transform','translate(-50%,-50%)');
 if(!path)return;
 const items=[...path.querySelectorAll('.board-piece')];if(!items.length){boardFits.delete(root);return;}
 const key=android?pathKey(path,items,safe):'',previous=boardFits.get(root);
 if(android&&scheduled&&previous?.path===path&&previous.key===key&&previous.transform===path.style.getPropertyValue('transform')&&previous.left===path.style.getPropertyValue('left')&&previous.top===path.style.getPropertyValue('top')){
   window.dfcZ62Perf?.note('fitBoardCached');return;
 }
 const plan=z92&&root===live?planned(path,items):null;
 const fast=!!(fastSafe&&plan&&verified?.key===gkey&&verified.shape===plan.shape&&!verified.bad&&plan.coords.every(c=>verified.kinds.has(c.kind)));
 if(android)window.dfcZ62Perf?.note(fast?'fitFast':'fitBoardMeasured');
 if(z92&&!fast&&root===live)window.dfcZ62Perf?.note('fitFallback');
 // Exact inline path coordinates are safe only after actual dimensions agree.
 let left=Infinity,top=Infinity,right=-Infinity,bottom=-Infinity;
 if(fast){for(const c of plan.coords){left=Math.min(left,c.x);top=Math.min(top,c.y);right=Math.max(right,c.x+c.w);bottom=Math.max(bottom,c.y+c.h);}}
 else{for(const tile of items){const xx=tile.offsetLeft,yy=tile.offsetTop;left=Math.min(left,xx);top=Math.min(top,yy);right=Math.max(right,xx+tile.offsetWidth);bottom=Math.max(bottom,yy+tile.offsetHeight);}if(z92&&root===live)validatedPlan(plan,path,items,gkey);}
 if(!(right>left&&bottom>top))return;
 const width=right-left,height=bottom-top,scale=Math.min(1,safe.width/(width+8),safe.height/(height+8));
 const pathWidth=fast?plan.pw:path.offsetWidth,pathHeight=fast?plan.ph:path.offsetHeight;
 css(path,'position','absolute');css(path,'left',`calc(50% + ${(pathWidth/2-(left+right)/2)*scale}px)`);css(path,'top',`calc(50% + ${(pathHeight/2-(top+bottom)/2)*scale}px)`);
 css(path,'translate','-50% -50%');css(path,'scale','1');css(path,'rotate','none');css(path,'transform-origin','center center');css(path,'transform',`scale(${scale})`);
 if(!android||!path.hasAttribute('data-dfc-fitted'))path.setAttribute('data-dfc-fitted','');
 if(android&&!fast)boardFits.set(root,{path,key,transform:path.style.getPropertyValue('transform'),left:path.style.getPropertyValue('left'),top:path.style.getPropertyValue('top')});
}
function fitHand(sharedSafe=undefined){
 if(typeof dominoDragState!=='undefined'&&dominoDragState?.active)return;
 const sw=stage.clientWidth,sh=stage.clientHeight;if(!(sw>1&&sh>1))return;
 const vals=getComputedStyle(hand),w=Number.parseFloat(vals.getPropertyValue('--domino-board-tile-h'))||28,h=Number.parseFloat(vals.getPropertyValue('--domino-board-tile-w'))||48;
 const gap=Math.max(2,Math.min(8,sw*.0048));
 const limit=Math.min(1.12,(sw*.76-6*gap)/(7*w),sh*.19/h);
 if(!(limit>0))return;
 const sr=stage.getBoundingClientRect(),sx=sr.width/sw,sy=sr.height/sh;
 if(!(sx>0&&sy>0))return;
 const rect=e=>{const r=e.getBoundingClientRect();return {left:(r.left-sr.left)/sx,right:(r.right-sr.left)/sx,top:(r.top-sr.top)/sy,bottom:(r.bottom-sr.top)/sy};};
 const visible=e=>{const c=getComputedStyle(e),r=e.getBoundingClientRect();return c.display!=='none'&&c.visibility!=='hidden'&&r.width>0&&r.height>0;};
 const candidatesEls=[...stage.querySelectorAll(':is(#dominoChatBtn,#dominoEmojiBtn,#dfcLuxMesasBtn,.domino-live-top-controls,#dominoSeats .domino-avatar,#dominoSeats .dfc-seat-cup,.domino-inside-pot)')];
 const obstacles=android?candidatesEls.flatMap(e=>{const c=getComputedStyle(e),r=rect(e);return c.display!=='none'&&c.visibility!=='hidden'&&r.right>r.left&&r.bottom>r.top?[r]:[];}):candidatesEls.filter(visible).map(rect);
 const safe=android&&sharedSafe!==undefined?sharedSafe:felt();if(safe)obstacles.push(safe);
 const reserve=3;
 const rackStyle=()=>['--dfc-hand-short','--dfc-hand-long','--dfc-hand-gap','translate'].map(k=>hand.style.getPropertyValue(k)).join('|');
 // Include rack footprint; never reuse after an external style/layout change.
 const rk=android?JSON.stringify([sw,sh,w,h,gap,limit,obstacles,rect(hand)]):'';
 if(android&&rk===handFitKey&&rackStyle()===handFitStyle){window.dfcZ62Perf?.note('fitHandCached');return;}
 if(android){handFitKey='';window.dfcZ62Perf?.note('fitHandMeasured');}
 for(let scale=limit;scale>=Math.min(.55,limit);scale*=.90){
   css(hand,'--dfc-hand-short',`${w*scale}px`);css(hand,'--dfc-hand-long',`${h*scale}px`);css(hand,'--dfc-hand-gap',`${gap}px`);
   css(hand,'translate','none');
   // Measure the reserved seven-tile rack, not the remaining/animated tiles.
   // This keeps the fitting envelope identical after each move and turn refresh.
   const r=rect(hand);if(!(r.right>r.left&&r.bottom>r.top))return;
   const relevant=obstacles.filter(o=>r.left<o.right+reserve&&r.right>o.left-reserve);
   const candidates=[0,...relevant.flatMap(o=>[o.top-r.bottom-reserve,o.bottom-r.top+reserve])].sort((a,b)=>Math.abs(a)-Math.abs(b));
   const shift=candidates.find(d=>r.top+d>=reserve&&r.bottom+d<=sh-reserve&&!relevant.some(o=>r.top+d<o.bottom+reserve&&r.bottom+d>o.top-reserve));
   if(shift!==undefined&&r.left>=0&&r.right<=sw){css(hand,'translate',`0px ${shift}px`);if(android){handFitKey=JSON.stringify([sw,sh,w,h,gap,limit,obstacles,rect(hand)]);handFitStyle=rackStyle();}return;}
 }
}
function run(){
 frame=0;
 if(window.dfcZ90IsolatedEnabled&&android&&panel&&!panel.classList.contains("active"))return;
 if(!android){fit(live);fit(stage.querySelector('#dfcClosingBoard'));fitHand();return;}
 // Z77: all three surfaces use the same measured felt in a single frame.
 const stamp=window.dfcDeviceDiag?.recording()?performance.now():null;const safe=felt();if(z92&&safe)safeCache={key:geometryKey(),safe};fit(live,safe,true);fit(stage.querySelector('#dfcClosingBoard'),safe,true);fitHand(safe);if(stamp!==null)window.dfcDeviceDiag.note('fitPass',performance.now()-stamp);
}
function schedule(){if(window.dfcZ90IsolatedEnabled&&android&&panel&&!panel.classList.contains("active"))return;if(!frame)frame=requestAnimationFrame(run);}
// Synchronous entry point for the closing/saved snapshot, which can have a different length than live.
window.dfcFitBoardPath=function(...args){const stamp=window.dfcDeviceDiag?.recording()?performance.now():null;const result=fit(...args);if(stamp!==null)window.dfcDeviceDiag.note('boardFitExplicit',performance.now()-stamp);return result;};
window.dfcBoardFeltBounds=felt;
window.dfcScheduleBoardFit=schedule;
function clockTextOnly(r){
 // The fixed turn label is not a felt obstacle; avoid fitting every numerical tick.
 if(r.type!=='childList'||!r.target.matches?.('.domino-turn-seconds')||r.addedNodes.length!==1||r.removedNodes.length!==1)return false;
 const a=r.addedNodes[0],b=r.removedNodes[0];
 // Retain entry/exit and a digit-width change as possible layout changes.
 return a.nodeType===3&&b.nodeType===3&&/^\d+$/.test(a.nodeValue||'')&&/^\d+$/.test(b.nodeValue||'')&&a.nodeValue.length===b.nodeValue.length;
}
// Numeric changes inside seats are not a new board layout. Actual footprint changes
// are caught by ResizeObserver; structural changes still schedule a complete fit.
const footprintSelector='.domino-seat,.domino-seat-heading,.domino-avatar,.dfc-seat-cup,.domino-live-top-controls,.domino-inside-pot,.dfc-table-scene,#dominoChatBtn,#dominoEmojiBtn,#dfcLuxMesasBtn';
const observed=new Set();const z91=!!window.dfcZ91Optimized;
let resizeWatch=null;
function observeFootprints(){if(!resizeWatch)return;const next=new Set(stage.querySelectorAll(footprintSelector));next.add(stage);if(z91)next.add(hand);
 for(const e of observed)if(!next.has(e)){resizeWatch.unobserve(e);observed.delete(e);}
 for(const e of next)if(!observed.has(e)){resizeWatch.observe(e);observed.add(e);}
}
function textOnly(r){return r.type==='childList'&&r.target.closest?.('#dominoSeats')&&[...r.addedNodes,...r.removedNodes].every(n=>n.nodeType===3);}
const watch=new MutationObserver(records=>{
 if(android&&resizeWatch&&records.some(r=>[...r.addedNodes,...r.removedNodes].some(n=>n.nodeType===1&&(n.matches?.(footprintSelector)||n.querySelector?.(footprintSelector)))))observeFootprints();
 if(z91&&resizeWatch&&handFitKey&&records.every(r=>r.type==='childList'&&(r.target===hand||r.target?.closest?.('.domino-tile-count')))){window.dfcZ62Perf?.note('fitTextIgnored');return;}
 if(android&&records.some(r=>r.type==='attributes')){boardFits=new WeakMap();handFitKey='';if(z92)invalidate();}
 if(z92&&records.some(r=>r.target.closest?.('#dominoSeats')&&!textOnly(r)&&!clockTextOnly(r)&&[...r.addedNodes,...r.removedNodes].some(n=>n.nodeType===1&&(n.matches?.(footprintSelector)||n.querySelector?.(footprintSelector)))))invalidate();
 if(records.some(r=>!(android&&(clockTextOnly(r)||(resizeWatch&&textOnly(r))))&&(r.type==='attributes'||r.target===live||r.target===hand||r.target.closest?.('#dominoSeats')||r.target.id==='dfcClosingBoard'||[...r.addedNodes].some(n=>n.nodeType===1&&n.id==='dfcClosingBoard'))))schedule();
 else if(android)window.dfcZ62Perf?.note('fitTextIgnored');
});
watch.observe(stage,{childList:true,attributes:true,attributeFilter:['data-gallery-room','data-table-style'],subtree:false});
watch.observe(live,{childList:true});
watch.observe(hand,{childList:true});
const seats=stage.querySelector('#dominoSeats');if(seats)watch.observe(seats,{childList:true,subtree:true});
if(typeof ResizeObserver!=='undefined'){if(android){resizeWatch=new ResizeObserver(()=>{handFitKey='';boardFits=new WeakMap();if(z92)invalidate();schedule();});observeFootprints();}else new ResizeObserver(schedule).observe(stage);}
if(window.dfcZ90IsolatedEnabled&&android&&panel)new MutationObserver(()=>{if(z92)invalidate();if(panel.classList.contains("active"))schedule()}).observe(panel,{attributes:true,attributeFilter:["class"]});
stage.addEventListener('pointerup',schedule,{passive:true});stage.addEventListener('pointercancel',schedule,{passive:true});
if(z92){for(const event of ['resize','orientationchange'])window.addEventListener(event,invalidate,{passive:true});window.visualViewport?.addEventListener('resize',invalidate,{passive:true});for(const img of [mainArtwork,fallbackArtwork]){img.addEventListener('load',invalidate,{once:true});img.addEventListener('error',invalidate,{once:true});}}
window.addEventListener('resize',schedule,{passive:true});window.addEventListener('orientationchange',schedule,{passive:true});window.visualViewport?.addEventListener('resize',schedule,{passive:true});
schedule();
})();
