const fs=require('fs'),db=new(require('node:sqlite').DatabaseSync)('BCR.sqlite')
const ex=s=>db.exec(s),q=s=>db.prepare(s).all()
ex('begin')
for(let file of fs.readdirSync('work').filter(f=>f.endsWith('.csv'))){
let [head,...rows]=fs.readFileSync('work/'+file,'utf8').trimEnd().split('\n'),name=file.split('.')[0]
const split=l=>l.startsWith('"')?l.slice(1,-1).split('","').map(x=>x.replaceAll('""','"')):l.split(',')
let cols=split(head)
ex('create table '+name+'('+cols.map(c=>c+(['page','rang','tournois','points','ligne','taille','retenu','annonce','lu','fiches','etape'].includes(c)||/^(NT|Cote|Rg)/.test(c)?' INTEGER':' TEXT')).join(',')+')')
let stmt=db.prepare('insert into '+name+' values ('+cols.map(()=>'?').join(',')+')')
for(let l of rows)stmt.run(...split(l).map(x=>x||null))
}
ex(`create unique index ix_match on matchs(id_tournoi,date,ligne);
create unique index ix_abc on abc(membre,date_edition,classe);
create index ix_can on canada(discipline,rang);
create index ix_terrain on matchs(id_tournoi,date,terrain);
create index ix_point on contributions(id_classement,membre1,membre2);
create view resultats_a_valider as select * from matchs where controle is null and statut='résultat';
create view calendrier as select id_tournoi,nom from competitions where id_tournoi is not null union all select id,nom from circuit where id not in (select id_tournoi from competitions where id_tournoi is not null);
create table participants(id_tournoi text,date text,ligne integer,cote text,position integer,nom_affiche text,membre_candidat text,verification text);
create index ix_part on participants(membre_candidat,date);
create index ix_nom on participants(nom_affiche);
create index ix_m on participants(id_tournoi,date,ligne);`)
let map=new Map(),norm=s=>s.replace(/\s*\[[\d/]+\]$/,'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]/g,'')
for(let r of q('select t.id_tournoi,p.* from contributions p join competitions t on t.id=p.id_classement where t.id_tournoi is not null'))for(let j of [1,2])if(r['nom'+j]&&r['membre'+j]){let k=r.id_tournoi+norm(r['nom'+j]);if(!map.has(k))map.set(k,new Set);map.get(k).add(r['membre'+j])}
let stmt=db.prepare('insert into participants values(?,?,?,?,?,?,?,?)')
for(let r of q('select * from matchs where controle is null'))for(let c of ['A','B'])for(let [i,n] of r['cote_'+c].split(' / ').entries()){
let ids=map.get(r.id_tournoi+norm(n)),id=ids?.size===1?[...ids][0]:null
stmt.run(r.id_tournoi,r.date,r.ligne,c,i+1,n,id,id?'candidat à confirmer':ids?'ambigu':'non relié')}
ex(`create view couverture as select c.id_tournoi,c.nom,count(m.ligne) fiches,sum(case when m.controle is null and m.statut='résultat' then 1 else 0 end) resultats_coherents,min(m.date) premier_releve,max(m.date) dernier_releve from calendrier c left join matchs m on m.id_tournoi=c.id_tournoi group by c.id_tournoi,c.nom;
commit;`)
console.log(q('select verification,count(*) n from participants group by 1'),q('select count(*) n from couverture where fiches>0'),q('select count(*) n from abc where controle is not null'),q('pragma integrity_check'))
