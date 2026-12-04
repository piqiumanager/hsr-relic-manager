// Optional developer command: node repack.mjs. Normal use requires no Node.js.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const base=path.dirname(fileURLToPath(import.meta.url));
const read=name=>fs.readFileSync(path.join(base,name),'utf8');
const safe=s=>s.replace(/<\/script/gi,'<\\/script');
const backgrounds=JSON.parse(read('backgrounds/credits.json')).images.map(a=>({id:a.id,name:a.name,src:'source/backgrounds/'+a.id+'.webp'}));
const data=read('data.json'),catalog=JSON.parse(data);
const {columns,rows,images}=JSON.parse(read('avatars/credits.json'));
const positions=Object.fromEntries(images.map(({id},index)=>[id,`${100*(index%columns)/(columns-1)}% ${100*Math.floor(index/columns)/(rows-1)}%`]));
const rosterIds=Object.entries(catalog.charNames).filter(([id,c])=>/^\d+$/.test(id)&&c.rarity===5&&catalog.profiles[id]).map(([id])=>id);
if(Object.keys(positions).length!==rosterIds.length||rosterIds.some(id=>!positions[id]))throw Error('五星角色头像与名单不一致');
const portraits={size:`${columns*100}% ${rows*100}%`,positions};
let html=read('index.template.html').replace('/*STYLE*/',read('style.css')).replace('/*DATA*/','globalThis.HSRData='+data+';globalThis.HSRBackgroundData='+JSON.stringify(backgrounds)+';globalThis.HSRRosterPortraits='+JSON.stringify(portraits)+';').replace('/*CORE*/',safe(read('fribbels-core.js'))).replace('/*ENGINE*/',safe(read('engine.js'))).replace('/*APP*/',safe(read('background.js')+'\n'+read('roster.js')+'\n'+read('upgrade-flow.js')+'\n'+read('numeric-ocr.js')+'\n'+read('loadout-flow.js')+'\n'+read('march7-loadout.js')+'\n'+read('live-flow.js')+'\n'+read('app.js')));
fs.writeFileSync(path.join(base,'../星铁遗器整理助手.html'),html);
console.log('已重新生成界面文件。');
