/* Node.js 24. Relancer sur la même base pour conserver le registre. */
const {DatabaseSync}=require('node:sqlite'),{randomUUID}=require('node:crypto'),fs=require('node:fs'),assert=require('node:assert/strict')
process.chdir(__dirname)
const end=process.argv[2]||'2026-12-13'
assert(/^\d{4}-\d\d-\d\d$/.test(end)&&new Date(end).toISOString().slice(0,10)===end)
const db=new DatabaseSync('BCR-actifs.sqlite',{open:true}),q=(s,...p)=>db.prepare(s).all(...p),ex=s=>db.exec(s)
ex(`pragma foreign_keys=on;begin immediate;
create table if not exists registre_bcr(id_bcr text primary key,cle_interne text unique not null);
create table if not exists affectations(cle_locale text primary key,id_bcr text not null references registre_bcr);
create table if not exists arbitrages(cle_locale text primary key,id_bcr text not null references registre_bcr, justification text not null);
drop view if exists activite_annuelle;
drop view if exists joueurs_actifs;
drop table if exists liens_actifs;
drop table if exists fenetre;
create table fenetre(debut text,fin text);
create table liens_actifs(id_tournoi text,date text,ligne integer,cote text,position integer,nom text,cle_locale text,id_bcr text references registre_bcr,membre_propose text,methode text,nature text,primary key(id_tournoi,date,ligne,cote,position));
create index ix_activite on liens_actifs(id_bcr,date);
create index ix_nom_actif on liens_actifs(nom collate nocase);
create index ix_membre_actif on liens_actifs(membre_propose);
create view joueurs_actifs as select id_bcr, min(nom) nom_exemple, count(*) matchs_observes,count(distinct id_tournoi) tournois_observes,min(date) premiere_date,max(date) derniere_date,group_concat(distinct methode) methodes,group_concat(distinct membre_propose) membres_proposes from liens_actifs,fenetre where id_bcr is not null and date between debut and fin group by id_bcr;
create view activite_annuelle as select id_bcr,substr(date,1,4) annee,count(*) matchs_observes from liens_actifs where id_bcr is not null group by 1,2;`)
db.prepare("insert into fenetre select date(?,'-1 year','floor','+1 day'),?").run(end,end)
const clean=s=>s.replace(/^Image:\s*[A-Z]{2,3}\s+/,'').replace(/\s*\[[0-9/]+\]\s*$/,'').replace(/\s+/g,' ').trim()
const norm=s=>clean(s).normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().replace(/[^\p{L}\p{N}]/gu,'')
const names=new Map(),local=new Map(),qc=new Map(),reg=new Map(q('select * from registre_bcr').map(r=>[r.cle_interne,r.id_bcr])),review=new Map(q('select * from arbitrages').map(r=>[r.cle_locale,r.id_bcr]))
function add(m,k,v){if(!m.has(k))m.set(k,new Set);m.get(k).add(v)}
function addName(n,id,t,isQC=false){if(!n||!id)return;let key=norm(n);if(!key)return;add(names,key,id);if(t)add(local,t+'|'+key,id);if(isQC)add(qc,key,id)}
for(let r of q('select * from abc where date_edition in (?,?,?)','2025-05-20','2026-04-28','2026-11-02'))if(r.nom)addName(r.nom.split(',').reverse().join(' '),r.membre,null,true)
for(let r of q('select nom1,membre1,nom2,membre2,null id_tournoi from canada union all select p.nom1,p.membre1,p.nom2,p.membre2,t.id_tournoi from contributions p join competitions t on t.id=p.id_classement'))for(let i of [1,2])addName(r['nom'+i],r['membre'+i],r.id_tournoi)
let abc=new Set(q("select id_tournoi from calendrier where nom like 'ABC %'").map(r=>r.id_tournoi))
let ins=db.prepare('insert into registre_bcr values(?,?)'),link=db.prepare('insert into liens_actifs values(?,?,?,?,?,?,?,?,?,?,?)')
function get(k){if(!reg.has(k)){let id='BCR-'+randomUUID();ins.run(id,k);reg.set(k,id)}return reg.get(k)}
let slots=[],seen=new Set(),collisions=new Set()
for(let m of q("select * from matchs where (statut in ('résultat','abandon') and controle is null or statut='résultat' and controle='score') and points_alternes is not null and cote_A is not null and cote_B is not null order by date,id_tournoi,ligne")){
let score=m.points_alternes.split(' ').map(Number)
if(!score.some(x=>x>0))continue
if(m.controle&&(score.length!==2||score[0]===score[1]||Math.max(...score)<15||m.gagnant!==(score[0]>score[1]?'A':'B')))continue
let mk=[m.id_tournoi,m.date,m.ligne].join('|')
for(let side of ['A','B'])for(let [i,s] of m['cote_'+side].split(' / ').entries()){
let nom=clean(s),key=norm(nom),lk=m.id_tournoi+'|'+key,l=local.get(lk),g=names.get(key)
assert(key)
if(seen.has(mk+'|'+key))collisions.add(lk)
seen.add(mk+'|'+key)
let id=null,method='local sans numéro'
if(l?.size===1&&g?.size===1){id=[...l][0];method='candidat tournoi'}
else if(l?.size>1||g?.size>1)method='homonymie possible'
else if(abc.has(m.id_tournoi)&&qc.get(key)?.size===1&&g?.size===1){id=[...g][0];method='candidat ABC'}
else if(g?.size===1)method='piste hors tournoi'
slots.push({m,side,i,nom,lk,id,method,hint:g?.size===1?[...g][0]:null})
}}
const old=new Map(q('select * from affectations').map(r=>[r.cle_locale,r.id_bcr])),record=db.prepare('insert or ignore into affectations values(?,?)')
for(let {m,side,i,nom,lk,id,method,hint} of slots){
let bcr
if(collisions.has(lk)){bcr=null;method='collision';id=hint=null}
else if(review.has(lk)){bcr=review.get(lk);method='arbitrage manuel';id=hint=null}
else if(method==='homonymie possible'){bcr=null;id=hint=null}
else {const key=id?'member|'+id:'local|'+lk
if(old.has(lk)&&reg.get(key)!==old.get(lk)){bcr=null;method='révision requise'}
else{bcr=get(key);record.run(lk,bcr)}}
link.run(m.id_tournoi,m.date,m.ligne,side,i+1,nom,lk,bcr,id||hint,method,m.controle?'manche unique à revoir':m.statut)
}
assert.equal(q('select 1 from liens_actifs where id_bcr is not null group by id_tournoi,date,ligne,id_bcr having count(*)>1').length,0)
assert.equal(q("select 1 from liens_actifs join matchs using(id_tournoi,date,ligne) where statut not in ('résultat','abandon')").length,0)
assert.equal(q("select count(*) n from liens_actifs where methode in ('collision','homonymie possible') and id_bcr is not null")[0].n,0)
assert.equal(q("select count(*) n from joueurs_actifs where matchs_observes < 1")[0].n,0)
assert.equal(q('pragma foreign_key_check').length,0)
assert.equal(q('pragma integrity_check')[0].integrity_check,'ok')
ex('commit')
for(let [file,sql] of Object.entries({actifs:'select * from joueurs_actifs order by matchs_observes desc,id_bcr',a_revoir:"select cle_locale,nom,id_bcr,methode,membre_propose,count(*) n from liens_actifs,fenetre where date between debut and fin and methode not in ('candidat tournoi','arbitrage manuel') group by 1,2,3,4,5 order by n desc,cle_locale"})){
let a=q(sql),csv=[Object.keys(a[0]||{}),...a.map(r=>Object.values(r))].map(row=>row.map(s=>'"'+String(s??'').replaceAll('"','""')+'"').join(',')).join('\n')
fs.writeFileSync(file+'.csv',csv+'\n')}
for(let sql of ['select * from fenetre','select methode,count(*) n,count(distinct id_bcr) profils from liens_actifs,fenetre where date between debut and fin group by 1','select count(*) n,sum(matchs_observes) participations,sum(tournois_observes>1) multi from joueurs_actifs','select nature,count(*) n from (select distinct nature,id_tournoi,date,ligne from liens_actifs,fenetre where date between debut and fin) group by 1'])console.log(q(sql))
db.close()
