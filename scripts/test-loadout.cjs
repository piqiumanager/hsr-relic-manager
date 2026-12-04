const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
globalThis.HSRData=require(path.join(root,'source/data.json'));
for(const module of ['fribbels-core','engine','upgrade-flow','loadout-flow','live-flow']){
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
 assert.equal(LoadoutFlow.recommendations({baseline,enhanced:[]}).length,0);
 assert.equal(LoadoutFlow.recommendations({baseline:{...baseline,relics:[{...old,set_id:'117'}]},enhanced:[high.at(-1)]}).length,0);
 console.log('Loadout checkpoints, low-score stop, set preservation, equipped protection and new +15 recommendations passed. Game input: 0.');
})().catch(error=>{console.error(error);process.exitCode=1});
