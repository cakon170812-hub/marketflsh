/* Z40.34 — identidad única para el motor de torneos; no autoriza asientos ni mueve fondos. */
(function(root){
 'use strict';
 const engineIds=Object.freeze([7,30000]);
 const hasId=value=>typeof value==='number'&&Number.isSafeInteger(value)&&value>0||typeof value==='string'&&value.trim()!==''&&!/^0+$/.test(value.trim());
 const isConfig=config=>engineIds.includes(Number(typeof config==='object'&&config!==null?config.id:config));
 const isTable=table=>!!table&&(isConfig(table.config_id)||hasId(table.tournament_id)||table.game_mode==='tournament');
 const isState=state=>!!state&&(isConfig(state.config)||isTable(state.table)||hasId(state.tournament?.id)||!!state.tournament_result||state.tournament_eliminated===true);
 const publicTables=lobby=>(Array.isArray(lobby?.tables)?lobby.tables:[]).filter(table=>!isTable(table)&&!isConfig((lobby?.configs||[]).find(c=>Number(c.id)===Number(table.config_id))));
 const assignedKey=(account,event,table)=>hasId(account)&&hasId(event)&&Number.isSafeInteger(Number(table))&&Number(table)>0?String(account)+':'+String(event)+':'+Number(table):'';
 const api=Object.freeze({isConfig,isTable,isState,publicTables,assignedKey});
 if(typeof module==='object'&&module.exports)module.exports=api;
 else if(root)root.dfcTournamentIdentity=api;
})(typeof window==='undefined'?null:window);
