const fs=require('fs'),{DatabaseSync}=require('node:sqlite')
const days={},audit=[],stats={},files=fs.readdirSync('raw').filter(x=>x.endsWith('.json'))
function csv(name,a){let fields=Object.keys(a[0]);fs.writeFileSync('work/'+name+'.csv',[fields,...a.map(r=>fields.map(k=>r[k]))].map(row=>row.map(x=>'"'+String(x??'').replaceAll('"','""')+'"').join(',')).join('\n')+'\n')}
for(let f of files)for(let {rows,n,url} of [JSON.parse(fs.readFileSync('raw/'+f))].flat()){
let id=url.match(/[\da-f-]{36}/i)?.[0]?.toLowerCase()
let a=rows.map(s=>s.replace(/【\d+†Image:[^】]+】/g,'').replace(/【\d+†([^】]*)】/g,'$1').trim().replace(/^(?:\* +)+(?=\d+\. +)/,''))
let ds=a.find(l=>/Matches - [A-Za-z]+ \d+, 20|Match schedule +[A-Za-z]+ \d+, 20/.test(l))?.match(/[A-Za-z]+ \d+, 20\d\d/)?.[0],date=ds?new Date(ds+' UTC').toISOString().slice(0,10):''
let heading='',arr=[],match
for(let [i,s] of a.entries()){if(!s)continue;if(/^\d+\. #####/.test(s)){heading=s.split('#####')[1].trim();match=null;continue}if(/^\d+\. +/.test(s)&&heading){match={i,heading,lines:[]};arr.push(match);s=s.replace(/^\d+\. +/,'')}if(match)match.lines.push(s.replace(/^\* +/,'').trim())}
let v={id_tournoi:id,date,url,annonce:n,lu:rows.length,fiches:arr.length,retenu:0}
audit.push(v)
if(!arr.length)continue
if(!id||!date||n!==rows.length){console.log('page',v);continue}
let key=id+date
if(days[key]&&days[key].v.fiches>=arr.length)continue
days[key]={v,arr}
}
let games=[]
for(let {v,arr} of Object.values(days)){v.retenu=1;for(let {i,heading,lines} of arr){
let b=lines.filter(x=>x!=='Statistics'),order=/^\d+\. /.test(b[0])?b.shift():'',tableau=b.shift(),tour=b.shift(),w=b.filter(x=>!['Cancelled','Walkover','Retired'].includes(x)).indexOf('W'),wo=b.includes('Walkover'),ret=b.includes('Retired'),cancel=b.includes('Cancelled'),h=b.indexOf('H2H'),loc=h>=0?(b[h+1]||''):(b.at(-1)||''),court=loc.match(/ - (\d+[A-Za-z]?)$/)?.[1]||'',score=b.filter(s=>/^\d+$/.test(s)),players=b.slice(0,h<0?-1:h).filter(s=>!/^(\d+|Cancelled|Walkover|Retired|W)$/.test(s)),winner=w<0?'':w===players.length?'B':w===players.length/2?'A':'?',result=w>=0,check=[]
let valid=h>=0&&[2,4].includes(players.length)&&!(/^(XD|MD|WD|BD|GD|MX|DM|DD)/.test(tableau)&&players.length!==4)
if(!valid||winner==='?')check.push('participants')
if(players.includes('Bye'))check.push('exemption');if(cancel)check.push('annulation')
if(result&&!ret&&!wo&&!cancel){let net=0;for(let z=0;z<score.length;z+=2)net+=Math.sign(score[z]-score[z+1]);if(![4,6].includes(score.length)||Math.sign(net)!==(winner==='A'?1:-1))check.push('score')}
if(!result&&v.date<'2026-12-13'&&!cancel)check.push('résultat')
let split=players.length/2
games.push({id_tournoi:v.id_tournoi,date:v.date,ligne:i,bloc:heading,ordre:order,tableau,tour,site_terrain:loc,terrain:court,cote_A:valid?players.slice(0,split).join(' / '):'',cote_B:valid?players.slice(split).join(' / '):'',gagnant:valid&&!cancel&&winner!=='?'?winner:'',statut:players.includes('Bye')?'exemption':cancel?'annulation signalée':wo?'forfait':ret?'abandon':result?'résultat':v.date>'2026-12-13'?'prévu':'inconnu',points_alternes:score.join(' '),controle:check.join(', '),detail_si_incomplet:check.length?lines.join(' | '):''})
}}
let seen=new Map
for(let g of games.filter(g=>g.cote_A&&g.cote_B)){
let k=[g.id_tournoi,g.date,g.tableau,g.tour,...[g.cote_A,g.cote_B].sort()].join('|')
if(seen.has(k)){for(let x of [g,seen.get(k)])x.controle+=' doublon possible'}seen.set(k,g)}
csv('matchs',games);csv('lectures',audit)
console.log(files.length,audit.length,games.length,Object.keys(days).length,new Set(games.map(r=>r.id_tournoi)).size)
for(let g of games){let k=g.statut+(g.controle?' ?':'');stats[k]=(stats[k]||0)+1}console.log(stats)
console.log(games.filter(g=>g.detail_si_incomplet.includes('     *')).length,games.filter(g=>g.controle.includes('doublon')).length)
