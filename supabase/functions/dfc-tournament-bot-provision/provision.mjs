// Server-side only; callers receive counts, never credentials or IDs.
export class ProvisionError extends Error {
  constructor(stage,source,message='Provisioning failed') {
    super(message);this.stage=stage;
    const code=source?.code;
    this.code=typeof code==='string'&&/^[a-zA-Z0-9_]{1,32}$/.test(code)?code:'unknown';
  }
}
export async function provisionTournamentBots(db, actor, request, count, randomPassword) {
  const rpc = async (name, args) => {
    const result = await db.rpc('dfc_service_tournament_bot_provision_' + name + '_candidate', args);
    if (result.error) throw new ProvisionError('rpc_'+name,result.error);
    return result.data;
  };
  const base = {p_actor:actor,p_request:request};
  await rpc('begin',{...base,p_count:count});
  let completed=0;
  for(let i=1;i<=count;i++){
    const args={...base,p_ordinal:i};
    let state=await rpc('lookup',args);
    if(state.complete){completed++;continue;}
    let id=state.user_id;
    if(!id){
      const created=await db.auth.admin.createUser({
        email:'tournament-bot-'+request+'-'+i+'@example.invalid',
        password:randomPassword(),email_confirm:true,
        app_metadata:{dfc_tournament_bot:true,provision_request:request,provision_ordinal:i},
        user_metadata:{first_name:'Bot de torneo',last_name:''}
      });
      // Even on duplicate email or a lost response, only trust the SQL
      // lookup which validates all trusted metadata, not a supplied user ID.
      state=await rpc('lookup',args);
      if(state.complete){completed++;continue;}
      id=state.user_id;
      if(!id)throw new ProvisionError('auth_create',created.error,'Auth identity unavailable');
      if(!created.error&&created.data?.user?.id!==id)throw new ProvisionError('auth_mismatch',null,'Auth identity mismatch');
    }
    const blocked=await db.auth.admin.updateUserById(id,{ban_duration:'876000h'});
    if(blocked.error)throw new ProvisionError('auth_ban',blocked.error,'Auth identity could not be blocked');
    if(await rpc('finalize',{...args,p_user:id})!==true)throw new ProvisionError('rpc_finalize_result',null,'Identity not finalized');
    completed++;
  }
  return {completed,requested:count};
}
