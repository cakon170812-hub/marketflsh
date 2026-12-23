'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const root=path.resolve(__dirname,'..');
// In the repository use the actual integrated scripts; in a scratch copy
// use the exact fetched candidate source paths.
const ui=fs.readFileSync(process.env.DFC_NOTICE_SOURCE||path.join(root,'z39-visual.js'),'utf8');
const cup=fs.readFileSync(process.env.DFC_CUP_SOURCE||path.join(root,'cup-vip.js'),'utf8');
new vm.Script(ui);new vm.Script(cup);
function between(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i);assert.ok(i>=0&&j>i);return s.slice(i,j)}
const ctx={};
vm.runInNewContext(between(ui,'  const noticeKey =','  const noticeDb =')+between(ui,'  const validOwner =','  async function clearRewardNotification')+between(ui,'  const signedPoints=','  function openTournamentNoticeDetail')+between(ui,'  function collectNoticeCards(sources){','  // Reconciliación entre teléfonos')+'\nthis.collect=collectNoticeCards;this.key=noticeKey;this.valid=validRewardKey;this.signed=signedPoints;',ctx);
const id='12345678-1234-1234-1234-123456789012';
const f=value=>({status:'fulfilled',value});
const sources=[f([{gift_id:id,amount:5}]),f([]),f([]),f([]),f([{id,currency:'diamonds',amount:'15'}]),f([{revision_id:id,proposed_terms:{name:'T'} }]),f([{tournament_id:id,net_points:'-10'},{tournament_id:'invalid',net_points:'5'},{tournament_id:id,net_points:'0'}])];
const cards=ctx.collect(sources);
assert.equal(cards.length,4);
assert.equal(cards.find(c=>c.kind==='copa').net_points,'-10');
assert.ok(cards.some(c=>c.kind==='terms'));
assert.ok(cards.some(c=>c.kind==='refund'&&c.currency==='diamonds'));
assert.equal(new Set(cards.map(ctx.key)).size,4);
assert.ok(cards.every(c=>ctx.valid(ctx.key(c))));
assert.equal(ctx.signed('-10'),'-10 pts');assert.equal(ctx.signed('12'),'+12 pts');
assert.equal(ctx.collect([f([]),f([]),f([]),f([]),f([]),f([]),f([])]).length,0);
const anim=between(cup,'async function showCopaReceiptSphere','async function animatePoints');
assert.match(anim,/5000-\(performance.now\(\)-begin\)/);
assert.match(anim,/await sleep\(50\)/);
assert.match(anim,/dfc_web_copa_visual_seen_candidate/);
assert.doesNotMatch(anim,/dfc_web_copa_notice_open_candidate|dfc_z9_diamond_transfer|dfc_web_claim_tournament_refund_candidate/);
assert.match(anim,/epoch===scoreEpoch&&cupUid===uid/);
assert.match(ui,/dfc_web_confirm_tournament_terms_candidate/);
assert.match(ui,/dfc_web_claim_tournament_refund_candidate/);
assert.match(ui,/dfc_web_copa_notice_open_candidate/);
console.log('PASS: sintaxis, 4 tipos de avisos deduplicados, deuda visible, 5s/50ms, ACK no económico, autenticación y rutas. No es prueba de navegador ni SQL.');
