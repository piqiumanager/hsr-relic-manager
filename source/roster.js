globalThis.AccountRoster=(()=>{
 'use strict';
 function catalog(){
  return Object.entries(HSRData.charNames)
   .filter(([id,c])=>/^\d+$/.test(id)&&c.rarity===5&&HSRData.profiles[id])
   .map(([id,c])=>({id,name:c.name}))
   .sort((a,b)=>a.name.localeCompare(b.name,'zh-CN'));
 }
 function optimizationCatalog(){
  return Object.values({...HSRData.profiles,...HSRData.optimizationProfiles})
   .map(({id,name})=>({id,name}))
   .sort((a,b)=>a.name.localeCompare(b.name,'zh-CN'));
 }
 function valid(r){
  if(r?.state!=='complete'||r.complete!==true||r.source!=='manual'||!Array.isArray(r.characters)||!r.characters.length)return null;
  const ids=r.characters.map(c=>String(c.id));
  if(new Set(ids).size!==ids.length||ids.some(id=>!/^\d+$/.test(id)||HSRData.charNames[id]?.rarity!==5||!HSRData.profiles[id]))return null;
  return r;
 }
 function discardCharacters(roster){
  const characters=roster?.characters??[];
  if(!Array.isArray(roster?.discardIds))return characters;
  const selected=new Set(roster.discardIds);
  return characters.filter(c=>selected.has(String(c.id)));
 }
 function bind(imported,roster,{discard=false}={}){
  const saved=valid(roster);
  if(!saved)throw Error('请先在“账号角色”勾选五星角色。');
  const characters=discard?discardCharacters(saved):saved.characters;
  const bound=RelicEngine.parse({...imported.root,characters,metadata:{...imported.root.metadata,rosterDigest:saved.digest}});
  return {...bound,captureId:imported.captureId};
 }
 function settings(saved={}, {protectEquipped=false}={}){return RelicEngine.cleanupSettings({...saved,scope:'owned',selected:[]},{includeEquipped:!protectEquipped});}
 return {catalog,optimizationCatalog,valid,discardCharacters,bind,settings};
})();
