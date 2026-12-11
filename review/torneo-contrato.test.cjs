// Pruebas de contrato offline, no conexión a Supabase ni dinero real.
// Reproduce las reglas visibles; mínimo inclusivo como supuesto de prueba.
// El helper SQL real tournament_balance_too_low debe contrastarse al reactivar.
const assert = (condition, label) => { if (!condition) throw new Error(label); console.log('OK '+label); };
function assign(n) {
  if(n<2)return [];
  const tables=Math.ceil(n/4);
  return Array.from({length:tables},(_,i)=>Math.floor(n/tables)+(i<n%tables?1:0));
}
function redistribute(groups, waiting=false) {
  const t=groups.slice(), total=t.reduce((a,b)=>a+b,0);
  if(waiting || t.length<2) return t;
  const order=t.map((n,i)=>({n,i})).filter(x=>x.n>0).sort((a,b)=>b.n-a.n||a.i-b.i);
  if(total<=4)return [total];
  const singleton=order.find(x=>x.n===1);
  if(singleton){
    const dest=order.find(x=>x.i!==singleton.i&&x.n<4);
    if(dest){t[dest.i]++;t[singleton.i]--;}
    else {t[order[0].i]--;t[singleton.i]++;}
  }else{
    for(const d of order.filter(x=>x.n===2||x.n===3)){
      const donor=order.filter(x=>x.i!==d.i&&x.n===3);
      const need=4-d.n;
      if(donor.length>=need){t[d.i]+=need;donor.slice(0,need).forEach(x=>t[x.i]--);break;}
    }
  }
  return t.filter(Boolean).sort((a,b)=>b-a);
}
const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
for(let n=2;n<=200;n++){
  const g=assign(n);
  if(g.reduce((a,b)=>a+b,0)!==n||g.some(x=>x<2||x>4)||Math.max(...g)-Math.min(...g)>1)throw Error('Asignación '+n);
}
assert(true,'Asignación balanceada 2–200 jugadores (199 casos)');
assert(same(assign(5),[3,2]),'5 jugadores: 3+2');
assert(same(assign(9),[3,3,3]),'9 jugadores: 3+3+3');
assert(same(redistribute([2,2]),[4]),'Mesa final: 2+2 se reúne');
assert(same(redistribute([4,1]),[3,2]),'Rescate de jugador solo');
assert(same(redistribute([3,3]),[4,2]),'Donante de 3 conserva 2');
assert(same(redistribute([2,2,2]),[2,2,2]),'No desarmar mesas de 2 si quedan más de 4');
assert(same(redistribute([4,3,1]),[4,4]),'Solucionar mesa solitaria');
assert(same(redistribute([3,3],true),[3,3]),'No redistribuir durante recompra');
const canResume=(balance,min,fee,maxNegative)=>balance>=min&&balance-fee>=-maxNegative;
function state(p, now) {
  if(!p.seat)return ['eliminated',null];
  if(canResume(p.balance,p.min,p.fee,p.maxNegative))return ['playing',null];
  if(p.used>=p.max)return ['eliminated',null];
  if(p.status==='playing')return ['rebuy_window',now+30];
  return now<p.deadline?['rebuy_window',p.deadline]:['eliminated',null];
}
const p={seat:true,balance:10,min:5,fee:20,maxNegative:5,used:0,max:2,status:'playing',deadline:null};
assert(!canResume(10,5,20,5),'Mínimo recuperado pero cuota no financiable');
assert(canResume(15,5,20,5),'Límite negativo exacto aceptado');
assert(!canResume(4,5,1,5),'Falta saldo mínimo aunque alcance cuota');
assert(same(state(p,100),['rebuy_window',130]),'Ventana inicial de 30 s');
assert(same(state({...p,status:'rebuy_window',deadline:130},120),['rebuy_window',130]),'Recompra parcial no reinicia plazo');
assert(same(state({...p,status:'rebuy_window',deadline:130,balance:15,used:2},120),['playing',null]),'Recompra suficiente incluso con último paquete');
assert(same(state({...p,status:'rebuy_window',deadline:130},130),['eliminated',null]),'Plazo vencido');
assert(same(state({...p,used:2},100),['eliminated',null]),'Sin paquetes: eliminación');
assert(same(state({...p,seat:false,balance:100},100),['eliminated',null]),'Asiento liberado: eliminación');
console.log('18 comprobaciones de contrato; no valida ejecución SQL, concurrencia ni transacciones reales.');
