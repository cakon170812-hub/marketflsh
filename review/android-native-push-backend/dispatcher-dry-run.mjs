import { canonicalFcmData } from './functions/dfc-native-push-devices/handler.mjs';

const ticketPattern=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const fingerprintPattern=/^[a-f0-9]{64}$/;
const parseRetryAfter=(value,now)=>{
  const n=typeof value==='string'&&/^\d{1,6}$/.test(value)?Number(value):
    typeof value==='number'?value:Math.ceil((Date.parse(value)-now)/1000);
  return Number.isFinite(n)?Math.min(1800,Math.max(0,Math.ceil(n))):0;
};

export function classifyMockFcm(response,{attempt=1,now=Date.now(),random=Math.random}={}){
  const status=response?.status;
  if(Number.isInteger(status)&&status>=200&&status<300) return {result:'accepted',retrySeconds:0};
  if(status===404&&response?.fcmCode==='UNREGISTERED') return {result:'unregistered',retrySeconds:20};
  // Auth/project errors need operator attention; never interpret as a bad token.
  if(status===401||status===403||status===408||status===429||status===500||
     status===502||status===503||status===504||status==null){
    const base=Math.min(900,15*2**Math.max(0,Math.min(6,attempt-1)));
    const retrySeconds=Math.max(base+Math.floor(base*.25*Math.max(0,Math.min(1,random()))),
      parseRetryAfter(response?.retryAfter,now), status===401||status===403 ? 300:0);
    return {result:'retry',retrySeconds};
  }
  return {result:'failed',retrySeconds:0};
}

// Only permanent configuration for this runnable candidate is a mock. For tests
// the scripted outcomes are data, never a callback or network transport.
export async function runMockDispatch({repository,scriptedResponses,limit=4,now,random}={}){
  if(!repository||!Array.isArray(scriptedResponses))throw new TypeError('synthetic adapter required');
  if(!Number.isInteger(limit)||limit<1||limit>12)throw new RangeError('invalid batch size');
  const report={leased:0,accepted:0,skipped:0,unregistered:0,failed:0,retry:0,rejectedLease:0,syntheticCalls:0};
  const rows=await repository.lease(limit);
  if(!Array.isArray(rows)||rows.length>limit)throw new Error('invalid synthetic lease batch');
  report.leased=rows.length;
  for(const row of rows){
    const id=String(row.outbox_id??'');
    if(!/^[1-9]\d{0,18}$/.test(id)||!ticketPattern.test(row.ticket)||!Number.isInteger(row.attempt)||row.attempt<1||row.attempt>6){
      report.rejectedLease++;continue;
    }
    const current=await repository.preflight(id,row.ticket);
    const data=canonicalFcmData(current?.owner,current?.reward_key);
    let fingerprint=null, outcome={result:'skipped',retrySeconds:0};
    if(data&&typeof current.registration_token==='string'&&current.registration_token.length&&
       fingerprintPattern.test(current.fingerprint)&&Number.isInteger(current.ttl_seconds)&&current.ttl_seconds>0){
      // This assembly mirrors the future FCM shape but is never sent or returned.
      // The Android tag remains stable across a replay of the same outbox item.
      const mockEnvelope={
        token:current.registration_token, data,
        notification:{title:'Dominó Flash Coin',body:'Tienes una notificación en la aplicación.'},
        android:{ttl:Math.min(300,current.ttl_seconds)+'s',notification:{tag:'dfc-native-push-'+id}},
      };
      if(mockEnvelope.token&&Object.keys(mockEnvelope.data).length===4){
        outcome=classifyMockFcm(scriptedResponses[report.syntheticCalls++],{attempt:row.attempt,now,random});
        if(outcome.result==='unregistered') fingerprint=current.fingerprint;
      }
    }
    const finished=await repository.finish(id,row.ticket,outcome.result,outcome.retrySeconds,fingerprint);
    if(finished) report[outcome.result]++;
    else report.rejectedLease++;
  }
  return report;
}
