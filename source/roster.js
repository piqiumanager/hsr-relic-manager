globalThis.AccountRoster=(()=>{
 'use strict';
 function catalog(){
  return Object.entries(HSRData.charNames)
   .filter(([id,c])=>/^\d+$/.test(id)&&c.rarity===5&&HSRData.profiles[id])
   .map(([id,c])=>({id,name:c.name}))
   .sort((a,b)=>a.name.localeCompare(b.name,'zh-CN'));
 }
 function valid(r){
  if(r?.state!=='complete'||r.complete!==true||r.source!=='manual'||!Array.isArray(r.characters)||!r.characters.length)return null;
  const ids=r.characters.map(c=>String(c.id));
  if(new Set(ids).size!==ids.length||ids.some(id=>!/^\d+$/.test(id)||HSRData.charNames[id]?.rarity!==5||!HSRData.profiles[id]))return null;
  return r;
 }
 function bind(imported,roster){
  const saved=valid(roster);
  if(!saved)throw Error('请先在“账号角色”勾选五星角色。');
  return RelicEngine.parse({...imported.root,characters:saved.characters,metadata:{...imported.root.metadata,rosterDigest:saved.digest}});
 }
 function settings(saved={}){return RelicEngine.cleanupSettings({...saved,scope:'owned',selected:[]},{includeEquipped:true});}
 return {catalog,valid,bind,settings};
})();
