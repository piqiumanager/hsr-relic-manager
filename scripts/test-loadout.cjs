const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
globalThis.HSRData=require(path.join(root,'source/data.json'));
for(const module of ['fribbels-core','engine','upgrade-flow','loadout-flow','march7-loadout','live-flow']){
 require(path.join(root,'source',module+'.js'));
}
const fixtures=JSON.parse(fs.readFileSync(path.join(root,'work/live-pipeline-fixtures.json'),'utf8'));
const {high,low}=fixtures.chosen;
const characters=[{id:'1501',name:'火花'}];
const old={...fixtures.junk,_uid:'worn',location:'1501',set_id:high[0].set_id,slot:high[0].slot};
const baseline={characters,relics:[old],capturedAt:'2026-12-01T00:00:00.000Z'};
const context=LoadoutFlow.prepare(baseline);
const score=(raw,loadout=context)=>LiveFlow.score({optimize:true,upgrade:true,loadout:true,characters,relicId:'live',observation:raw},RelicEngine.cleanupSettings(),{loadout});
(async()=>{
 for(const [index,observation] of high.entries()){
  const answer=await score(observation);
  assert.equal(answer.action,index===5?'keep':'enhance');
  if(index<5)assert.ok(answer.reason.includes('现役'));
 }
 assert.equal((await score(low[0])).action,'enhance');
 assert.equal((await score(low.at(-1))).action,'markDiscard');
 assert.equal((await score({...high[0],location:'live-equipped'})).action,'skip');
 const otherSet=LoadoutFlow.prepare({...baseline,relics:[{...old,set_id:'117'}]});
 const backup=await score(high[0],otherSet);
 assert.equal(backup.action,'keep');
 assert.equal(backup.unlockFirst,false);
 assert.equal(backup.raw.loadoutReserve,true);
 const result=LoadoutFlow.recommendations({baseline,enhanced:[high.at(-1),high.at(-1),{...high.at(-1),discard:true}]});
 assert.equal(result.length,1);
 assert.equal(result[0].old.relic.id,'worn');
 assert.equal(result[0].role.id,'1501');
 assert.ok(result[0].score>=80&&result[0].gain>0);
 assert.equal(result[0].enhancedIndex,0);
 assert.equal(LoadoutFlow.recommendations({baseline,enhanced:[{...high.at(-1),discard:true},high.at(-1)]})[0].enhancedIndex,1);
 assert.equal(LoadoutFlow.recommendations({baseline,enhanced:[]}).length,0);
 assert.equal(LoadoutFlow.recommendations({baseline:{...baseline,relics:[{...old,set_id:'117'}]},enhanced:[high.at(-1)]}).length,0);
 const final=high.at(-1);
 const lock=raw=>LiveFlow.score({requestId:'maxed',optimize:true,loadout:true,characters,relicId:'live',observation:raw,allowLockHighMaxed:true},RelicEngine.cleanupSettings(),{loadout:context});
 const highMaxed=await lock(final);
 assert.equal(highMaxed.action,'lockMaxed');
 assert.ok(highMaxed.currentLower>80);
 assert.equal(highMaxed.targetCharacterId,'1501');
 assert.equal((await lock({...final,location:'live-equipped'})).action,'lockMaxed');
 for(const change of [{lock:true},{lock:null},{discard:true},{location:'live-protected-footer'}])assert.notEqual((await lock({...final,...change})).action,'lockMaxed');
 assert.notEqual((await lock({...old,location:''})).action,'lockMaxed');
 const exactSpare={...final,substats:final.substats.map(s=>({...s,value:UpgradeFlow.possibleValues(s.key,s.value,15).low}))};
 const withSpare={...baseline,spares:[exactSpare]};
 const liveWithSpare=await score(high[0],LoadoutFlow.prepare(withSpare));
 assert.equal(liveWithSpare.action,'keep','An equipped upgrade candidate must beat an already better unused +15');
 assert.equal(LoadoutFlow.recommendations({baseline:withSpare,enhanced:[high.at(-1)]}).length,0);
 const plan=LoadoutFlow.plan(baseline,RelicEngine.parse({relics:[{...high[0],_uid:'train'}, {...exactSpare,_uid:'used'}, {...exactSpare,_uid:'flagged',discard:true}]}));
 assert.equal(plan.spare[0].relic.id,'used');
 assert.equal(plan.train.length,0);
 const marchPiece={slot:'头部',level:15,set:HSRData.sets['117'].name,main_stat:{stat:'hp',value:705,percent:false},sub_stats:[
  {stat:'atk',value:55,percent:false},{stat:'spd',value:6,percent:false},{stat:'crit_dmg',value:5.1,percent:true},{stat:'def',value:16,percent:false},
 ]};
 const exported={schema_version:1,exported_at:'2026-12-04T23:57:37+08:00',characters:[
  {name:'丹恒·腾荒',is_trailblazer:false,path:'存护',relics:{pieces:[marchPiece]}},
  {name:'测试昵称',is_trailblazer:true,path:'欢愉',relics:{pieces:[marchPiece]}},
 ]};
 const march=March7Loadout.parse(exported,['1414','8010']);
 assert.deepEqual(march.relics.map(r=>r.location),['1414','8010']);
 assert.equal(march.issues.length,10,'Missing slots cannot silently pass the wearing check');
 assert.equal(March7Loadout.compare(march,{relics:[...march.relics].reverse()}).matches,2);
 assert.equal(March7Loadout.compare(march,{relics:[...march.relics,march.relics[0]]}).matches,1);
 const changed=structuredClone(march);changed.relics[1].substats[1].value++;
 assert.equal(March7Loadout.compare(changed,march).matches,1);
 console.log('Loadout checkpoints, low-score stop, set preservation, equipped protection and new +15 recommendations passed. Game input: 0.');
})().catch(error=>{console.error(error);process.exitCode=1});
