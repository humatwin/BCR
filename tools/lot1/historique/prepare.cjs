const fs=require('fs'),db=new(require('node:sqlite').DatabaseSync)('actifs/BCR-actifs.sqlite',{readOnly:true}),assert=require('node:assert/strict')
let a=db.prepare('select * from resultats_a_valider order by id_tournoi,date,ligne').all(),p=db.prepare('select cote,position,id_bcr,nom from liens_actifs where id_tournoi=? and date=? and ligne=? order by cote,position'),stats={},rows=['tournoi,jour,rencontre,fiche'],seen=new Set
for(let m of a){
let players=p.all(m.id_tournoi,m.date,m.ligne),scores=m.points_alternes.split(' ').map(Number),games=[],wins=[0,0],reason=[]
for(let i=0;i<scores.length;i+=2){let x=scores[i],y=scores[i+1];if(Math.max(...wins)>=2||x===y||Math.min(x,y)<0||Math.max(x,y)<15||Math.max(x,y)>30)reason.push('score');wins[+(y>x)]++;games.push([x,y])}
if(wins[+(m.gagnant==='B')]!==2)reason.push('winner')
if(![2,4].includes(players.length)||players.some(x=>!x.id_bcr))reason.push('identity')
for(let c of ['A','B']){let names=m['cote_'+c].split(' / ').map(s=>s.replace(/^Image:\s*[A-Z]{2,3}\s+/,'').replace(/\s*\[[0-9/]+\]\s*$/,'').replace(/\s+/g,' ').trim());assert.deepEqual(names,players.filter(r=>r.cote===c).map(r=>r.nom));assert.equal(names.length,players.length/2)}
let k=[m.id_tournoi,m.date,'lot1-'+m.ligne];assert(!seen.has(k.join()));seen.add(k.join())
let state=[...new Set(reason)].join('+')||'ok';stats[state]=(stats[state]||0)+1
let obj={event:m.tableau,round:m.tour,w:m.gagnant,g:games,ids:players.map(r=>r.id_bcr),state}
rows.push(k.join(',')+',"'+JSON.stringify(obj).replace(/[^\x20-\x7e]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')).replaceAll('"','""')+'"')}
console.log(stats);fs.writeFileSync('historique/scores.csv',rows.join('\n')+'\n')
