'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const root=path.join(__dirname,'..'),read=p=>fs.readFileSync(path.join(root,p),'utf8');
const source=read('script.js'),admin=read('z37-admin.js'),diamond=read('sql/drafts/diamond-pass-switch-20261223.sql'),timing=read('sql/drafts/hand-result-acknowledgement-20261223.sql');
const slice=(s,a,b)=>{const i=s.indexOf(a),j=s.indexOf(b,i+1);assert.ok(i>=0&&j>i);return s.slice(i,j)};
let checks=0;
function test(condition,message){assert.ok(condition,message);checks++;}
async function ack({spectator=false,seat=true,hidden=false,changed=false,animation=0,gift=0}={}){
  let now=100000,queue=[],calls=[];
  const state={me:'p',seats:seat?[{user_id:'p'}]:[]};
  const ctx={state,window:{dominoSpectatorMode:spectator},document:{get hidden(){return hidden},body:{hasAttribute:()=>now<100000+animation},querySelector:()=>null},
    stage:{hasAttribute:()=>false},stillCurrent:()=>!changed,Date:{now:()=>now},tableId:9,hand:{id:6},
    client:{rpc:async(name,args)=>{calls.push({name,args,now})}},giftPending:false,
    setTimeout(fn,ms){queue.push({fn,t:now+ms})}};
  vm.createContext(ctx);
  vm.runInContext(slice(source,'   const mayAcknowledge=','   function close(){')+'\nacknowledgeRenderedResult();',ctx);
  let steps=0;while(queue.length&&steps++<50){queue.sort((a,b)=>a.t-b.t);const step=queue.shift();now=step.t;ctx.giftPending=now<100000+gift;await step.fn();}
  return calls;
}
function mockElement(tag,attrs={},text=''){
  return {tag,attrs:{...attrs},textContent:text,children:[],value:'',isConnected:true,disabled:false,
    setAttribute(k,v){this.attrs[k]=v},append(...children){this.children.push(...children);if(this.tag==='select'&&!this.value)this.value=this.children[0]?.attrs.value||''},
    replaceChildren(...children){for(const x of this.children)x.isConnected=false;this.children=children},style:{}}}
const find=(el,fn)=>fn(el)?el:el.children?.map(c=>find(c,fn)).find(Boolean);
async function panel(){
  let calls=[],responses=[false,true];
  const host=mockElement('host'),rules=[{kind:'regular',config_key:'1',name:'Por gane uno',modality:'Por gane',editable:true,enabled:true},{kind:'tournament',config_key:'2',name:'Torneo activo',modality:'Torneo',editable:false,enabled:true}];
  const ctx={e:mockElement,rpc:async(name,args)=>{calls.push({name,args});if(name==='dfc_admin_diamond_pass_rules')return rules;if(responses.length)return responses.shift();throw Error('No se pudo conectar')}};
  vm.createContext(ctx);
  await vm.runInContext(slice(admin,' async function renderDiamondPasses(host){',' async function render(tab){')+'\nrenderDiamondPasses',ctx)(host);
  const get=(key)=>find(host,x=>x.attrs?.['aria-label']==='Pases de diamantes: '+key);
  test(get('Por gane uno').attrs['aria-checked']==='true','initial on');
  test(get('Torneo activo').disabled,'running tournament read-only');
  const first=get('Por gane uno');await first.onclick();
  test(get('Por gane uno').attrs['aria-checked']==='false','confirmed off');
  test(calls[1].args.p_enabled===false&&calls[1].args.p_key==='1','correct config');
  await get('Por gane uno').onclick();
  test(get('Por gane uno').attrs['aria-checked']==='true','confirmed on');
  await get('Por gane uno').onclick();
  test(get('Por gane uno').attrs['aria-checked']==='true','network failure preserves rule');
  test(calls.filter(c=>c.name==='dfc_admin_set_diamond_pass_rule').length===3,'only selected config writes');
}
(async()=>{
  let result=await ack();test(result.length===1&&result[0].now===108000,'ack after result');
  test(result[0].name==='dfc_acknowledge_domino_result'&&result[0].args.p_hand_id===6,'correct hand');
  test((await ack({spectator:true})).length===0,'spectator never acks');
  test((await ack({seat:false})).length===0,'no seat never acks');
  test((await ack({hidden:true})).length===0,'hidden browser no ack');
  test((await ack({changed:true})).length===0,'switched table no ack');
  result=await ack({animation:11000});test(result.length===1&&result[0].now===111000,'wait for animation');
  result=await ack({gift:11500});test(result.length===1&&result[0].now===111500,'wait for gift');
  test((await ack({animation:99999})).length===0,'fallback if animation stuck');
  await panel();
  test(/IF NOT dfc_private\.diamond_pass_for_hand\(NEW\.hand_id\) THEN RETURN NEW/i.test(diamond),'legacy pass guard');
  test(/if not dfc_private\.diamond_pass_for_hand\(new\.hand_id\) then return new/i.test(diamond),'tournament pass guard');
  test(/after insert on public\.rf_domino_hands/i.test(diamond),'rule snapshot');
  test(/on conflict\(hand_id\) do nothing/i.test(diamond),'snapshot immutable');
  test(/auth\.uid\(\) is null or not public\.dfc_z37_is_admin\(\)/i.test(diamond),'admin auth');
  test(/hp\.user_id=uid and h\.status='settled'/i.test(timing),'ack requires closed hand participation');
  test(/on conflict do nothing/i.test(timing),'idempotent receipt');
  test(/rebuy_deadline=v_now \+ interval '30 seconds'/i.test(timing),'rebuy preserved');
  test(/dfc_private\.points_panel_closures/i.test(timing),'points confirmation preserved');
  console.log(checks+' comprobaciones de interfaz y contrato OK');
})().catch(e=>{console.error(e);process.exitCode=1});
