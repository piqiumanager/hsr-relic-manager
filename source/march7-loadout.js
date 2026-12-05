globalThis.March7Loadout=(()=>{
 'use strict';
 const E=RelicEngine;
 const stats={
  hp:'HP',atk:'ATK',def:'DEF',spd:'SPD',crit_rate:'CRIT Rate',crit_dmg:'CRIT DMG',
  effect_res:'Effect RES',effect_hit_rate:'Effect Hit Rate',break_effect:'Break Effect',
  energy_regen:'Energy Regeneration Rate',outgoing_healing:'Outgoing Healing Boost',
  physical_dmg:'Physical DMG Boost',fire_dmg:'Fire DMG Boost',ice_dmg:'Ice DMG Boost',
  lightning_dmg:'Lightning DMG Boost',wind_dmg:'Wind DMG Boost',
  quantum_dmg:'Quantum DMG Boost',imaginary_dmg:'Imaginary DMG Boost',
 };
 const normalizeName=name=>String(name??'').normalize('NFKC').replace(/[\s·•.]/g,'').toLowerCase();
 const trailblazerPath={'8001':'毁灭','8002':'毁灭','8003':'存护','8004':'存护','8005':'同谐','8006':'同谐','8007':'记忆','8008':'记忆','8009':'欢愉','8010':'欢愉'};
 const isExport=doc=>doc?.schema_version===1&&Array.isArray(doc.characters);
 function readStat(entry){
  const key=stats[entry?.stat];
  if(!key||typeof entry.percent!=='boolean'||typeof entry.value!=='number'||!Number.isFinite(entry.value)||entry.value<=0)return null;
  return {key:entry.percent&&['HP','ATK','DEF'].includes(key)?key+'%':key,value:entry.value};
 }
 function validateExport(doc){
  if(!isExport(doc)||!doc.characters.length||doc.characters.length>300)throw Error('请选择三月七导出的 characters.json。');
  if(!Number.isFinite(Date.parse(doc.exported_at)))throw Error('三月七文件缺少有效的导出时间。');
 }
 function parse(doc,ids){
  validateExport(doc);
  if(!ids.length)throw Error('请先选择配队角色。');
  const baseline={capturedAt:doc.exported_at,characters:[],relics:[],issues:[]};
  for(const profileId of ids){
   const id=String(profileId).replace(/b1$/,'');
   const name=HSRData.charNames[id]?.name;
   if(!name||!E.optimizationProfile(profileId))throw Error('配队角色缺少评分资料。');
   baseline.characters.push({id:profileId,name});
   const matches=doc.characters.filter(c=>trailblazerPath[id]?
    c?.is_trailblazer===true&&c.path===trailblazerPath[id]:
    c?.is_trailblazer!==true&&normalizeName(c?.name)===normalizeName(name));
   if(matches.length!==1||!Array.isArray(matches[0].relics?.pieces)){
    baseline.issues.push(name+'缺少唯一的穿戴记录');
    continue;
   }
   const pieces=matches[0].relics.pieces;
   for(const slot of Object.values(E.PARTS)){
    const found=pieces.filter(piece=>piece.slot===slot);
    if(found.length!==1){baseline.issues.push(name+' · '+slot+'缺少唯一记录');continue;}
    const item=found[0],main=readStat(item.main_stat);
    const substats=Array.isArray(item.sub_stats)?item.sub_stats.map(readStat):[];
    const set=Object.values(HSRData.sets).find(set=>set.name===item.set);
    if(!main||!set||substats.some(s=>!s)){baseline.issues.push(name+' · '+slot+'词条不完整');continue;}
    const raw={_uid:'march7-'+id+'-'+slot,rarity:item.rarity??5,level:item.level,set_id:set.id,slot,mainstat:main.key,mainstat_value:main.value,substats,location:id};
    const row=E.parse({relics:[raw]}).relics[0];
    if(!row||row.scoringIssues.length){baseline.issues.push(name+' · '+slot+'属性待核对');continue;}
    baseline.relics.push(raw);
   }
  }
  return baseline;
 }
 function visible({stat,value}){
  const scale=['HP','ATK','DEF','SPD'].includes(stat)?1:10;
  return [stat,Math.floor(value*scale+1e-5)];
 }
 const fingerprint=relic=>JSON.stringify([relic.setId,relic.part,relic.enhance,visible(relic.main),relic.substats.map(visible).sort(([a],[b])=>a.localeCompare(b))]);
 function compare(imported,trusted){
  const expected=E.parse({relics:imported.relics}).relics;
  const exact=E.parse({relics:trusted.relics}).relics;
  const bySlot=new Map();
  for(const relic of exact){
   const key=relic.owner+':'+relic.part;
   bySlot.set(key,bySlot.has(key)?null:relic);
  }
  const mismatches=expected.filter(relic=>{
   const archived=bySlot.get(relic.owner+':'+relic.part);
   return !archived||fingerprint(relic)!==fingerprint(archived);
  });
  return {matches:expected.length-mismatches.length,mismatches};
 }
 return {isExport,validateExport,parse,compare};
})();
