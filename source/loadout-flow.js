globalThis.LoadoutFlow=(()=>{
 'use strict';
 const E=RelicEngine;
 const rolesId=profileId=>String(profileId).replace(/b1$/,'');
 function prepare(baseline){
  const bag=E.parse({relics:baseline.relics});
  const context={
   capturedAt:baseline.capturedAt,
   roles:baseline.characters.map(({id,name})=>{
    const profile=E.optimizationProfile(id);
    if(!profile)throw Error('配装记录中的角色缺少评分资料。');
    const meta=E.metadata(profile);
    const worn=bag.relics.filter(relic=>relic.owner===rolesId(id));
    const slots=new Map();
    for(const relic of worn){
     if(slots.has(relic.part)){slots.set(relic.part,null);continue;}
     if(relic.scoringIssues.length){slots.set(relic.part,null);continue;}
     const score=E.evaluate(relic,profile,meta);
     slots.set(relic.part,score?{relic,score:score.current}:null);
    }
    return {id,name,profile,meta,worn,slots,spareScores:new Map()};
   }),
  };
  const spares=E.parse({relics:baseline.spares??[]}).relics;
  for(const match of allocate(spares,context))match.role.spareScores.set(match.relic.part,match.score);
  return context;
 }
 function totalStat(relic,stat){
  const main=relic.main.stat===stat?relic.main.value:0;
  const sub=relic.substats.find(s=>s.stat===stat)?.value??0;
  return main+sub;
 }
 function preservesSpeed(relic,old,meta){
  if(meta.stats.SPD<0.5&&old.main.stat!=='SPD')return true;
  const required=totalStat(old,'SPD');
  let possible=totalStat(relic,'SPD');
  const spdHigh=HSRCore.SubStatValues.SPD[5].high;
  if(relic.enhance<15&&relic.main.stat!=='SPD'){
   const rolls=Math.ceil((15-relic.enhance)/3)-(4-relic.substats.length);
   if(possible>0)possible+=Math.max(0,rolls)*spdHigh;
   else if(relic.substats.length===3)possible+=(1+Math.max(0,rolls))*spdHigh;
  }
  return possible+1e-6>=required;
 }
 function options(relic,context,compareSpares=relic.enhance<15){
  if(relic.owner!==''||relic.discarded!==false||relic.scoringIssues.length||relic.issues.includes('遗器 ID 重复'))return [];
  const opportunities=[];
  for(const role of context.roles){
   const old=role.slots.get(relic.part);
   if(!old||old.relic.setId!==relic.setId)continue;
   const oldMain=old.relic.main.stat;
   if(['SPD','Energy Regeneration Rate','Effect Hit Rate','Outgoing Healing Boost'].includes(oldMain)&&relic.main.stat!==oldMain)continue;
   if(!preservesSpeed(relic,old.relic,role.meta))continue;
   const score=E.evaluate(relic,role.profile,role.meta);
   if(!score||(relic.main.stat!==oldMain&&!score.mainRecommended))continue;
   const estimate=relic.enhance===15?score.current:score.average;
   const gain=estimate-old.score;
   const floor=compareSpares?(role.spareScores.get(relic.part)??old.score):old.score;
   if(estimate>=80&&estimate-floor>0.05)opportunities.push({role,old,relic,score:estimate,gain});
  }
  return opportunities;
 }
 function adjust(answer,lowerRelic,context){
  if(answer.action!=='enhance')return answer;
  const matches=options(lowerRelic,context);
  if(!matches.length){
   answer.action='keep';
   answer.unlockFirst=false;
   answer.reason='高分备用，暂无保套装且优于现役的部位';
   answer.row.status='keep';
   answer.row.reasons=[answer.reason];
   answer.raw={...answer.raw,loadoutReserve:true};
   return answer;
  }
  const match=matches[0];
  answer.targetCharacterId=match.role.id;
  answer.row.loadoutTarget=match.role.name;
  answer.reason=match.role.name+' '+E.PARTS[lowerRelic.part]+' · 预计 '+match.score.toFixed(1)+' 分，现役 '+match.old.score.toFixed(1)+' 分';
  return answer;
 }
 function lowerBound(observation){
  const raw={
   ...observation,
   substats:observation.substats.map(s=>({...s,value:UpgradeFlow.possibleValues(s.key,s.value,15).low})),
  };
  return E.parse({relics:[raw]}).relics[0];
 }
 function recommendations(run){
  const context=prepare(run.baseline);
  const candidates=new Map();
  run.enhanced.forEach((r,index)=>{
   if(r.rarity===5&&r.level===15&&r.location===''&&r.discard===false)candidates.set(lowerBound(r),index);
  });
  return allocate([...candidates.keys()],context,true).map(match=>({...match,enhancedIndex:candidates.get(match.relic)}));
 }
 function allocate(relics,context,compareSpares){
  const candidates=relics.map((relic,index)=>({index,matches:options(relic,context,compareSpares)}));
  const used=new Set(),recommendations=[];
  for(const role of context.roles){
   for(const part of role.slots.keys()){
    let best;
    for(const candidate of candidates){
     if(used.has(candidate.index))continue;
     const match=candidate.matches.find(entry=>entry.role===role&&entry.relic.part===part);
     if(match&&(!best||match.gain>best.match.gain))best={candidate,match};
    }
    if(!best)continue;
    used.add(best.candidate.index);
    recommendations.push(best.match);
   }
  }
  return recommendations;
 }
 function plan(baseline,bag){
  const context=prepare({...baseline,spares:[]});
  const spare=allocate(bag.relics.filter(r=>r.enhance===15),context);
  for(const match of spare)match.role.spareScores.set(match.relic.part,match.score);
  const train=allocate(bag.relics.filter(r=>r.enhance<15),context,true);
  return {spare,train};
 }
 return {prepare,options,adjust,recommendations,plan};
})();
