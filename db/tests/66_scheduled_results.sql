-- Suite 66 : un résultat précédé de son horaire est publié. Transaction annulée, tournoi et joueurs fictifs.
-- S'exécute après 66, sur staging, avec ses données. Une vraie page HTML réduite passe par publier().
begin;
set local statement_timeout='100s';
select pg_advisory_xact_lock(63982571);
create function pg_temp.ok(v boolean,cas text) returns void language plpgsql as $$
begin if v is not true then raise exception 'Échec : %',cas; end if; end $$;
create function pg_temp.ev() returns uuid language sql immutable as $$ select md5('t66')::uuid $$;
create function pg_temp.hier() returns date language sql stable as $$ select (now() at time zone 'America/Toronto')::date-1 $$;
insert into bcr_sync.runs(id,src,url) overriding system value values(-66,'ca','fixture-66');
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
  values(-66,pg_temp.ev(),'Tournoi 66','test',pg_temp.hier()-1,pg_temp.hier()+1);
-- Joueurs ZZ66001 à ZZ66008 déjà au registre ; ZZ66011 et plus, inconnus.
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select 'BCR-'||md5('p66-'||i)::uuid,'Essai'||chr(96+i)||' Soixantesix','member|ZZ6600'||i from generate_series(1,8) i;
-- Une fiche de match comme sur tournamentsoftware. `noms` : les joueurs affichés, équipe A puis équipe B.
create function pg_temp.fiche(tableau text,tour text,a int[],b int[],score jsonb,gagnant text,duree text default null) returns text
language sql as $$
  select '<div class="match match--list"><span title="'||tour||'" class="nav-link"></span><span class="nav-link__value">'||tableau||'</span>'
    ||coalesce('<i title="Duration: '||duree||'"></i>','')||'<div class="match__body">'
    ||(select string_agg('<div class="match__row'||case when gagnant=c then ' has-won' else '' end||'">'
      ||coalesce((select string_agg('<a data-player-id="'||p||'" href="#"><span class="nav-link__value">Essai'||chr(96+p)||' Soixantesix</span></a>','' order by n)
         from unnest(case when c='A' then a else b end) with ordinality u(p,n)),'')||'</div>','' order by c) from unnest(array['A','B']) c)
    ||'<div class="match__result">'||coalesce((select string_agg('<ul class="points"><li>'||(g->>0)||'</li><li>'||(g->>1)||'</li></ul>','' order by n)
         from jsonb_array_elements(score) with ordinality s(g,n)),'')||'</div></div>'
    ||coalesce((select string_agg('T'||case when p=any(a) then 1 else 2 end||'P1MemberID=ZZ660'||lpad(p::text,2,'0')||'&','' order by n) from unnest(a||b) with ordinality u(p,n)),'')
    ||'<div class="match__footer"></div></div>'
$$;
create function pg_temp.page(variadic f text[]) returns text language sql as $$
  select 'x<h5 class="match-group__header">9:00 AM</h5>'||array_to_string(f,'') $$;
-- Une lecture de la page. `recu` recule : dans une transaction, now() ne bouge pas.
create function pg_temp.lire(html text,il_y_a interval) returns void language plpgsql as $$
begin
  create temporary table if not exists vus66 on commit drop as select ref,version from bcr_actif.observations limit 0;
  perform bcr_actif.publier(pg_temp.ev(),pg_temp.hier(),html);
  update bcr_actif.observations o set recu=now()-il_y_a where tid=pg_temp.ev()
    and not exists(select from vus66 v where (v.ref,v.version)=(o.ref,o.version));
  insert into vus66 select ref,version from bcr_actif.observations o where tid=pg_temp.ev()
    and not exists(select from vus66 v where (v.ref,v.version)=(o.ref,o.version));
end $$;
-- Matchs retenus pour les statistiques, par tableau.
create function pg_temp.retenus() returns text language sql as $$
  select coalesce(string_agg(discipline,',' order by discipline collate "C"),'') from bcr_stats.eligible_v1 where tournoi=pg_temp.ev() $$;

-- La page fictive est bien lue comme une vraie.
select pg_temp.ok((select (tableau,tour,cardinality(noms),cardinality(membres),score,gagnant,special)=('SMA','Round 1',2,2,'[[21,10],[21,12]]'::jsonb,'A',false)
  from bcr_actif.lire_matchs(pg_temp.page(pg_temp.fiche('SMA','Round 1',array[1],array[2],'[[21,10],[21,12]]','A')))),'page fictive');

-- 1. L'horaire, la veille.
select pg_temp.lire(pg_temp.page(
  pg_temp.fiche('SMA','Round 1',array[1],array[2],null,null),
  pg_temp.fiche('DMA','Final',array[1,2],array[3,4],null,null),
  pg_temp.fiche('SMB','Round 1',array[3],array[4],null,null),
  pg_temp.fiche('SMC','Round 1',array[5],array[6],null,null),
  pg_temp.fiche('SMD','Round 1',array[7],array[8],null,null),
  pg_temp.fiche('SME','Round 1',array[11],array[12],null,null),
  pg_temp.fiche('SMA','Final','{}','{}',null,null),
  pg_temp.fiche('DDA','Final',array[5,6],'{}',null,null)),'9 hours');
select pg_temp.ok((select count(*)=8 and bool_and(etat='sans gagnant') from bcr_actif.observations where tid=pg_temp.ev()),'horaire sans gagnant');
select pg_temp.ok(pg_temp.retenus()='','horaire jamais publié');

-- 2. Les résultats. SMB : corrigé ensuite. SMC : résultat retiré ensuite. SMD : forfait. SME : joueurs inconnus.
-- DDA : le score apparaît avant la deuxième équipe, puis l'équipe complète.
select pg_temp.lire(pg_temp.page(
  pg_temp.fiche('SMA','Round 1',array[1],array[2],'[[15,10],[12,15],[15,8]]','A'),
  pg_temp.fiche('DMA','Final',array[1,2],array[3,4],'[[18,21],[19,21]]','B'),
  pg_temp.fiche('SMB','Round 1',array[3],array[4],'[[15,5],[15,13]]','A'),
  pg_temp.fiche('SMC','Round 1',array[5],array[6],'[[15,5],[15,13]]','A'),
  replace(pg_temp.fiche('SMD','Round 1',array[7],array[8],null,'A'),'<div class="match__footer','Walkover<div class="match__footer'),
  pg_temp.fiche('SME','Round 1',array[11],array[12],'[[15,5],[15,13]]','A'),
  pg_temp.fiche('DDA','Final',array[5,6],'{}','[[15,7],[15,9]]','A')),'5 hours');
select pg_temp.ok((select etat from bcr_actif.observations where tid=pg_temp.ev() and detail->>'tableau'='DDA' and detail->>'gagnant'='A')='à vérifier','deux coéquipiers ne sont pas un simple');
select pg_temp.ok(pg_temp.retenus()='DMA,SMA,SMB,SMC','résultats publiés malgré l''horaire : '||pg_temp.retenus());
select pg_temp.lire(pg_temp.page(
  pg_temp.fiche('SMA','Round 1',array[1],array[2],'[[15,10],[12,15],[15,8]]','A','31m'),
  pg_temp.fiche('SMB','Round 1',array[3],array[4],'[[15,6],[15,13]]','A'),
  pg_temp.fiche('SMC','Round 1',array[5],array[6],null,null,'9m'),
  pg_temp.fiche('SME','Round 1',array[11],array[12],'[[15,5],[15,13]]','A','25m'),
  pg_temp.fiche('DDA','Final',array[5,6],array[7,8],'[[15,7],[15,9]]','A')),'3 hours');
select pg_temp.ok(pg_temp.retenus()='DDA,DMA,SMA','durée ajoutée publiée ; score corrigé et résultat retiré bloqués : '||pg_temp.retenus());

-- 3. Rapprochement : l'horaire et la durée ne bloquent plus ; joueurs créés une seule fois.
select pg_temp.ok((select count(*)=2 from bcr_actif.observations where tid=pg_temp.ev() and etat='identités à rapprocher'),'SME en attente, deux versions');
delete from bcr_actif.rapprochement_etat;
select bcr_actif.rapprocher();
select pg_temp.ok((select string_agg(etat,',' order by etat)='doublon,intégré,sans gagnant' from bcr_actif.observations
  where tid=pg_temp.ev() and detail->>'tableau'='SME'),'SME rapproché');
select pg_temp.ok((select count(*)=2 from bcr_actif.registre where cle_interne in ('member|ZZ66011','member|ZZ66012')),'deux fiches');
select pg_temp.ok(pg_temp.retenus()='DDA,DMA,SMA,SME','SME publié');
-- Deux scores différents ou un forfait : toujours en attente. Même règle dans rapprocher_historique().
insert into bcr_actif.observations(tid,j,ref,version,detail,etat,recu)
  select pg_temp.ev(),pg_temp.hier(),r,v,jsonb_build_object('tableau','SMF','tour','Round 1','special',false,'gagnant','A','score',s::jsonb,
    'noms',jsonb_build_array('Essaiz'||n||' Soixantesix','Essaiy'||n||' Soixantesix'),'membres',jsonb_build_array('ZZ6602'||n,'ZZ6603'||n)),e,now()-h::interval
  from (values ('t66-a','1','a','[[15,5],[15,13]]','identités à rapprocher','2 hours'),('t66-a','2','a','[[15,6],[15,13]]','identités à rapprocher','1 hour'),
    ('t66-b','1','b','[[15,5],[15,13]]','identités à rapprocher','2 hours'),('t66-b','2','b','null','statut spécial','3 hours'),
    ('t66-c','1','c','[[15,5],[15,13]]','identités à rapprocher','2 hours'),('t66-c','2','c','null','sans gagnant','1 hour'),
    ('t66-d','1','d','[[15,5],[15,13]]','identités à rapprocher','2 hours'),('t66-d','2','d','null','sans gagnant','3 hours')) x(r,v,k,s,e,h)
  cross join lateral (select translate(k,'abcd','1234') n) y;
update bcr_actif.observations set detail=jsonb_set(detail,'{noms}',(select jsonb_agg(translate(x,'1234','abcd')) from jsonb_array_elements_text(detail->'noms') x))
  where tid=pg_temp.ev() and ref like 't66-%';
drop table if exists pg_temp.bcr_choices_01;
do $$ declare r text; begin
  perform bcr_actif.rapprocher();
  select string_agg(ref,',' order by ref) into r from bcr_actif.observations where tid=pg_temp.ev() and ref like 't66-%' and etat='intégré';
  raise exception using errcode='ZZ066',message=coalesce(r,'');
exception when sqlstate 'ZZ066' then perform pg_temp.ok(sqlerrm='t66-d','seul l''horaire antérieur est ignoré : '||sqlerrm); end $$;
select bcr_actif.rapprocher_historique(pg_temp.hier());
select pg_temp.ok((select string_agg(ref,',' order by ref)='t66-d' from bcr_actif.observations where tid=pg_temp.ev() and ref like 't66-%' and etat='intégré'),'même règle, historique');
delete from bcr_actif.observations where tid=pg_temp.ev() and ref like 't66-%' and etat<>'intégré' and ref<>'t66-d';

-- 4. Deux coéquipiers intégrés avant 66 restent hors des statistiques, même dans un tableau au nom inconnu.
insert into bcr_actif.reception(source,tournoi,jour,ref,discipline,joueurs,manches) select 'Tournamentsoftware',pg_temp.ev(),pg_temp.hier(),r,d,
  (select jsonb_agg('BCR-'||md5('p66-'||i)::uuid order by n) from unnest(p) with ordinality u(i,n)),'[[15,1],[15,2]]'
  from (values ('t66-x','DMB',array[1,2]),('t66-y','D - A Flight',array[1,2]),('t66-z','D - A Flight',array[1,2,3,4]),('t66-s','S - A Flight',array[1,2])) v(r,d,p);
insert into bcr_actif.observations(tid,j,ref,version,detail,etat,recu)
  select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'tour','Final','score',manches,'gagnant',vainqueur,'special',false,
    'membres',(select jsonb_agg(split_part(g.cle_interne,'|',2) order by pos) from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join bcr_actif.registre g on g.id_bcr=id)),
    'intégré',now()-interval '2 hours' from bcr_actif.resultats where tournoi=pg_temp.ev() and ref in ('t66-x','t66-y','t66-z','t66-s');
select pg_temp.ok(pg_temp.retenus()='D - A Flight,DDA,DMA,S - A Flight,SMA,SME,SMF','coéquipiers écartés : '||pg_temp.retenus());
select pg_temp.ok((select jsonb_array_length(joueurs)=4 from bcr_stats.eligible_v1 where tournoi=pg_temp.ev() and discipline='D - A Flight'),'le vrai double reste');

-- 5. Actualisation complète, puis ce que l'app lit : plus de case d'horaire dans une journée passée.
select bcr_stats.refresh_v1();
set local role anon;
select pg_temp.ok((select jsonb_object_agg(x->>'discipline',x->>'status')=
  '{"SMA":"validated","DMA":"validated","DDA":"validated","SME":"validated","SMF":"validated","D - A Flight":"validated","S - A Flight":"validated",
    "SMB":"correction_pending","SMC":"correction_pending","SMD":"special"}'::jsonb and count(*)=10
  from jsonb_array_elements(public.bcr_event_day_v1(pg_temp.ev(),pg_temp.hier(),null,100)->'items') x),'journée passée dans l''app : '||(select string_agg(concat_ws('=',x->>'discipline',x->>'status',x->>'round',x->>'match'),' ; ') from jsonb_array_elements(public.bcr_event_day_v1(pg_temp.ev(),pg_temp.hier(),null,100)->'items') x));
reset role;
-- Aujourd'hui, l'horaire reste affiché « pas encore de résultat ».
insert into bcr_actif.observations(tid,j,ref,version,detail,etat) values(pg_temp.ev(),pg_temp.hier()+1,'t66-j','1',
  '{"tableau":"SMA","tour":"Final","bloc":"9:00 AM","membres":[],"noms":[]}','sans gagnant');
select pg_temp.ok((select count(*)=1 and min(status)='no_result' from bcr_app.day_items(pg_temp.ev(),pg_temp.hier()+1)),'horaire du jour conservé');
select pg_temp.ok(not has_function_privilege('anon','bcr_actif.version_contraire(bcr_actif.observations,bcr_actif.observations)','execute')
  and not has_function_privilege('authenticated','bcr_actif.equipe_seule(uuid,text,integer)','execute'),'droits');
select 'suite 66 réussie' result;
rollback;
