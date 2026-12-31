-- 75 • Les matchs de l'archive comptent dans les statistiques et la cote. Une transaction après 73 et 74.
-- Demande de JN (2026-12-31) : une cote juste pour tout le monde, sans frais. La cote n'est juste entre provinces que si les
-- matchs de toutes les fédérations comptent (67). Par le circuit actuel (observations, reception, resultats, participations),
-- chacun prend environ 6 500 octets avant même ses places. Depuis l'archive, il n'en prend que 21, plus ses places.
--
-- Règles : celles du circuit actuel, sans exception.
--  • Tournoi reconnu (rating_event_v2), du 1er septembre 2025 à aujourd'hui, jamais un jour repris du premier import (lot1).
--  • Deux ou quatre joueurs différents, tous avec un numéro de membre et une fiche. Score complet et valide, gagnant
--    cohérent, aucun statut spécial (publier, integrer, eligible_v1). Une équipe seule n'est pas un simple.
--  • Fiche existante : même numéro ET même nom (publier). Nouvelle fiche : règles de rapprocher_historique. Le reste attend.
--    Un seul assouplissement, avec le même numéro provincial : un second prénom en plus ou l'ordre des mots (same_name).
--  • Un résultat déjà intégré par le circuit actuel n'est jamais repris de l'archive, même retiré pour contradiction.
-- Un match dont le jour n'est pas publié (72) compte au premier jour de son tournoi.
-- Par tournoi : relu seulement si une de ses journées a changé, si un joueur en attente a maintenant une fiche, ou si le
-- circuit actuel y a ajouté un résultat. Les places gardent la forme et la clé actuelles (« off- » et la référence).
-- Retrait : db/rollback/75_archive_seats.down.sql, puis select bcr_stats.refresh_v1();
set local search_path=pg_catalog;
do $$ begin
  if to_regclass('bcr_stats.rating_weeks_v2') is null or to_regprocedure('bcr_archive.person_cards(int[])') is null
  then raise exception '73 et 74 doivent être installées avant 75' using errcode='55000'; end if;
  if to_regclass('bcr_archive.seated') is not null then raise exception '75 est déjà installée' using errcode='55000'; end if;
  if (select md5(prosrc) from pg_proc where oid='bcr_stats.refresh_seats_v1()'::regprocedure)<>'dbacd602e716b6b67763c22a0d1126c3'
    or (select md5(prosrc) from pg_proc where oid='bcr_stats.refresh_if_new_v1()'::regprocedure)<>'0ea430f594a30ff45427720e5bf362ab'
  then raise exception 'Une fonction d''actualisation a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

-- Premier jour compté dans les statistiques : celui de la collecte actuelle (rapprocher_historique).
create function bcr_archive.stats_since() returns date language sql immutable parallel safe set search_path=pg_catalog as $$ select date '2025-09-01' $$;

-- État du dernier passage par tournoi. waiting : personnes sans fiche qui retiennent au moins un match.
create table bcr_archive.seated (
  tid uuid primary key, read_at timestamptz not null, seated_at timestamptz not null default clock_timestamp(),
  matches int not null check(matches>=0), held int not null check(held>=0), waiting int[] not null
);
alter table bcr_archive.seated enable row level security;
revoke all on bcr_archive.seated from public,anon,authenticated,service_role;

-- Matchs valides d'un tournoi, avec les personnes de l'archive. Même refus que publier, integrer et eligible_v1.
create function bcr_archive.valid_matches(p_tids uuid[])
returns table(tid uuid,day date,ref text,discipline text,people int[],manches jsonb,vainqueur text)
language sql stable set search_path=pg_catalog as $$
 with a as materialized (
  select d.tid,d.day,m.ref,m.detail,array(select v::int from jsonb_array_elements(z.p) with ordinality u(v,n) order by n) people
  from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) m
  join lateral bcr_archive.day_rows(d.data::jsonb) z on z.i=m.i
  where d.tid=any(p_tids) and d.day between bcr_archive.stats_since() and (now() at time zone 'America/Toronto')::date),
 names as materialized (
  select x.tableau,bcr_app.discipline_rule(x.tableau)->>'kind' kind from (select distinct a.detail->>'tableau' tableau from a) x),
 quads as materialized (select distinct a.tid,a.detail->>'tableau' tableau from a where jsonb_array_length(a.detail->'membres')=4),
 ok as (
  select a.*,a.detail->>'tableau' tableau,array(select u from jsonb_array_elements_text(a.detail->'membres') u order by u) roster from a
  where a.detail->'special'='false'::jsonb and a.detail->>'gagnant' in ('A','B') and btrim(a.detail->>'tableau')<>'' and a.detail->>'tour' is not null
   and jsonb_array_length(a.detail->'membres') in (2,4) and cardinality(a.people)=jsonb_array_length(a.detail->'membres')
   and not exists(select from jsonb_array_elements_text(a.detail->'membres') u where u !~ '^[A-Z]{2,3}[0-9]{1,12}$')
   and (select count(distinct u) from jsonb_array_elements_text(a.detail->'membres') u)=jsonb_array_length(a.detail->'membres')
   and bcr_actif.score_ok(nullif(a.detail->'score','null'::jsonb),a.detail->>'gagnant')
   and (select bool_and((hi=21 and lo<=19) or (hi between 22 and 30 and hi-lo=2) or (hi=30 and lo=29))
      or bool_and((hi=15 and lo<=13) or (hi between 16 and 21 and hi-lo=2) or (hi=21 and lo=20))
     from jsonb_array_elements(case when jsonb_typeof(a.detail->'score')='array' then a.detail->'score' end) game
     cross join lateral (select greatest((game->>0)::int,(game->>1)::int) hi,least((game->>0)::int,(game->>1)::int) lo) pts)),
 one as (select ok.*,count(*) over(partition by ok.tid,ok.day,ok.tableau,ok.roster,ok.detail->>'tour') copies from ok)
 select o.tid,o.day,o.ref,o.tableau,o.people,o.detail->'score',o.detail->>'gagnant'
 from one o join names n on n.tableau=o.tableau
 where o.copies=1 and (cardinality(o.people)=4 or (coalesce(n.kind,'singles')='singles'
   and not exists(select from quads q where q.tid=o.tid and q.tableau=o.tableau)))
$$;

-- Deux écritures d'un nom sont la même personne si l'une contient tous les mots de l'autre (deux au moins) : second prénom,
-- ordre des mots, chiffre ajouté. À n'utiliser qu'avec le même numéro provincial, jamais sur le nom seul.
create function bcr_archive.same_name(a text[],b text[]) returns boolean language sql immutable parallel safe set search_path=pg_catalog as $$
 select least(cardinality(a),cardinality(b))>=2 and (a<@b or b<@a)
$$;
create function bcr_archive.same_member(num text,a text,b text) returns boolean language sql stable set search_path=pg_catalog as $$
 select num ~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$' and bcr_archive.same_name(
  string_to_array(bcr_sync.norm(regexp_replace(a,'( *\[[^]]*\])+$','')),' '),string_to_array(bcr_sync.norm(regexp_replace(b,'( *\[[^]]*\])+$','')),' '))
$$;

-- Personne de l'archive → fiche : même numéro et même nom, comme publier. Avec un numéro provincial, un second prénom de plus
-- ou de moins ne bloque pas : surtout en Alberta et dans les Maritimes, la même carte est inscrite des deux façons.
create function bcr_archive.linked(p_people int[]) returns table(person int,id_bcr text)
language sql stable set search_path=pg_catalog as $$
 select o.id,r.id_bcr from bcr_archive.people o join bcr_actif.registre r on r.cle_interne='member|'||o.num
 where o.id=any(p_people) and o.num<>'' and (bcr_actif.nom_cle(o.nom)=bcr_actif.nom_cle(r.nom)
  or bcr_archive.same_member(o.num,o.nom,r.nom))
$$;

-- Même règle pour l'historique et les face-à-face (71 et 73) : la fiche retrouve ses matchs écrits de l'autre façon.
do $$
declare x record; def text;
begin
 for x in select * from (values
  ('bcr_archive.profile_people(text)',$o$replace(bcr_sync.norm(o.nom),' ','')=replace(bcr_sync.norm(r.nom),' ','')$o$,
   $o$(replace(bcr_sync.norm(o.nom),' ','')=replace(bcr_sync.norm(r.nom),' ','') or bcr_archive.same_member(o.num,o.nom,r.nom))$o$),
  ('bcr_archive.person_cards(int[])',$o$replace(bcr_sync.norm(d.nom),' ','')=n.k$o$,$o$(replace(bcr_sync.norm(d.nom),' ','')=n.k or bcr_archive.same_member(o.num,o.nom,d.nom))$o$)) v(f,o,n) loop
  def:=pg_get_functiondef(x.f::regprocedure);
  if length(def)-length(replace(def,x.o,''))<>length(x.o) then raise exception 'Repère introuvable ou répété dans %.',x.f using errcode='55000'; end if;
  execute replace(def,x.o,x.n);
 end loop;
end $$;

-- Crée les fiches permises par les règles de rapprocher_historique, jugées sur toutes les personnes vues depuis stats_since().
-- p_people : personnes qui jouent un match valide à compter. Renvoie le nombre de fiches créées.
-- Sans boucle imbriquée : PostgreSQL ne sait pas estimer ces listes, et une boucle prenait plusieurs minutes pour 53 000 personnes.
create function bcr_archive.create_profiles(p_people int[]) returns int
language plpgsql set search_path=pg_catalog set enable_nestloop=off as $$
declare c int;
begin
 perform pg_advisory_xact_lock(63982571);
 with days as materialized (select d.id from bcr_archive.days d where d.day>=bcr_archive.stats_since()),
 attended as materialized (select s.person,unnest(s.days) id from bcr_archive.presence s),
 c as materialized (
  select o.id,o.num,o.nom,bcr_actif.nom_cle(o.nom) cle,string_to_array(bcr_sync.norm(o.nom),' ') mots from bcr_archive.people o
  where o.id in (select unnest(p_people) union select a.person from attended a join days using(id))),
 r as materialized (select x.cle_interne,bcr_actif.nom_cle(x.nom) cle from bcr_actif.registre x),
 ab as materialized (select member_no,bcr_actif.nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%'),
 k as materialized (select num,cle,num ~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$' off,min(mots) mots from c where num<>'' group by num,cle),
 -- Deux noms pour un numéro : refusé, sauf écritures compatibles d'un numéro provincial (same_name).
 bad_num as materialized (select a.num from k a join k b on b.num=a.num where b.cle>a.cle and not (a.off and bcr_archive.same_name(a.mots,b.mots)) group by a.num),
 bad_cle as materialized (select cle,off from k group by cle,off having count(distinct num)>1),
 official as materialized (select cle from k where off union select cle from r where cle_interne ~ '^member[|](AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$'
   union select cle from ab),
 often as materialized (select a.person,count(*) n from attended a join days using(id) group by a.person),
 fit as materialized (
  select x.id,x.num,x.nom,x.cle from c x join k on k.num=x.num and k.cle=x.cle
  where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]'
   and not exists(select from bad_num z where z.num=x.num) and not exists(select from bad_cle z where z.cle=x.cle and z.off=k.off)
   and not exists(select from official o where o.cle=x.cle and not k.off)
   and not exists(select from r where r.cle=x.cle and r.cle_interne<>'member|'||x.num
                  and (not k.off or r.cle_interne ~ '^member[|](AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$'))
   and not exists(select from r where r.cle_interne='member|'||x.num)
   and not exists(select from ab where ab.member_no=x.num and ab.cle<>x.cle)
   and not exists(select from ab where ab.cle=x.cle and ab.member_no<>x.num))
 -- Toutes les écritures du numéro doivent passer. La plus fréquente nomme la fiche.
 insert into bcr_actif.registre(nom,cle_interne)
 select distinct on(x.num) x.nom,'member|'||x.num from fit x left join often o on o.person=x.id
 where exists(select from fit y where y.num=x.num and y.id=any(p_people)) and not exists(select from k where k.num=x.num and not exists(select from fit y where y.num=k.num and y.cle=k.cle))
 order by x.num,o.n desc nulls last,x.nom collate "C";
 get diagnostics c=row_count; return c;
end $$;

-- Ajoute à seat_matches (temporaire, refresh_seats_v1) les matchs des tournois à relire, au plus p_max tournois par passage.
-- seat_tids reçoit ces tournois et ceux à retirer. Renvoie le nombre de tournois encore à lire.
create function bcr_archive.add_seat_matches(p_max int default 100) returns int
language plpgsql set search_path=pg_catalog as $$
declare left_over int; batch bigint; tids uuid[]; ids int[];
begin
 create temporary table if not exists seat_tids(tid uuid primary key,read_at timestamptz,gone boolean not null) on commit drop;
 truncate pg_temp.seat_tids;
 -- Un tournoi reconnu lu par l'archive seulement doit avoir son titre dans la liste des tournois.
 if exists(select from bcr_archive.tournaments t where t.ends_on>=bcr_archive.stats_since() and bcr_app.rating_body_rule(t.title,t.organizer) is not null
   and exists(select from bcr_archive.days d where d.tid=t.tid) and not exists(select from bcr_sync.tournaments s where s.tid=t.tid)) then
  select max(id) into batch from bcr_sync.runs where src='ts';
  if batch is null then insert into bcr_sync.runs(src,url,state) values('ts','https://badmintoncanada.tournamentsoftware.com/find/tournament','pending') returning id into batch; end if;
  insert into bcr_sync.tournaments(batch,tid,title,organizer,city,date_raw,starts_on,ends_on,search_key)
   select batch,t.tid,t.title,t.organizer,t.city,t.date_raw,t.starts_on,t.ends_on,bcr_sync.norm(concat_ws(' ',t.title,t.organizer,t.city)) from bcr_archive.tournaments t
   where t.ends_on>=bcr_archive.stats_since() and bcr_app.rating_body_rule(t.title,t.organizer) is not null
    and exists(select from bcr_archive.days d where d.tid=t.tid) and not exists(select from bcr_sync.tournaments s where s.tid=t.tid) on conflict do nothing;
 end if;
 with seen as materialized (
  select d.tid,max(d.read_at) read_at from bcr_archive.days d where d.day>=bcr_archive.stats_since() group by d.tid),
 kept as materialized (select s.*,e.included from seen s cross join lateral bcr_app.rating_event_v2(s.tid) e),
 found as materialized (select l.person from bcr_archive.linked((select array_agg(distinct w) from bcr_archive.seated s cross join lateral unnest(s.waiting) w)) l)
 insert into pg_temp.seat_tids
 select k.tid,k.read_at,false from kept k left join bcr_archive.seated s using(tid) where k.included and (s.tid is null or s.read_at<>k.read_at
   or exists(select from found f where f.person=any(s.waiting))
   or exists(select from bcr_actif.reception r where r.tournoi=k.tid and r.etat='intégré' and r.recu>s.seated_at))
 union all select s.tid,s.read_at,true from bcr_archive.seated s where not exists(select from kept k where k.tid=s.tid and k.included);
 select greatest(count(*) filter(where not gone)-p_max,0) into left_over from pg_temp.seat_tids;
 delete from pg_temp.seat_tids where not gone and tid not in (select tid from pg_temp.seat_tids where not gone order by read_at,tid limit p_max);
 delete from bcr_archive.seated where tid in (select tid from pg_temp.seat_tids where gone);
 select array_agg(tid) into tids from pg_temp.seat_tids where not gone;
 if tids is null then return left_over; end if;
 create temporary table if not exists seat_archive(tid uuid,day date,ref text,discipline text,people int[],manches jsonb,vainqueur text) on commit drop;
 truncate pg_temp.seat_archive;
 insert into pg_temp.seat_archive select v.* from bcr_archive.valid_matches(tids) v
  where not exists(select from bcr_actif.resultats r where r.tournoi=v.tid and r.ref=v.ref)
   and not exists(select from bcr_actif.participations a where a.tournoi=v.tid and a.jour=v.day and a.rencontre like 'lot1-%');
 select array_agg(distinct u) into ids from pg_temp.seat_archive x cross join lateral unnest(x.people) u;
 perform bcr_archive.create_profiles(ids);
 create temporary table if not exists seat_people(person int primary key,id_bcr text not null) on commit drop;
 truncate pg_temp.seat_people;
 insert into pg_temp.seat_people select * from bcr_archive.linked(ids);
 analyze pg_temp.seat_people;
 with m as materialized (
  select x.*,(select jsonb_agg(p.id_bcr order by u.n) from unnest(x.people) with ordinality u(v,n) join pg_temp.seat_people p on p.person=u.v) joueurs from pg_temp.seat_archive x),
 -- Même match déjà intégré sous une autre référence (tour renommé depuis) : l'archive ne le compte pas une seconde fois.
 twice as materialized (select m.tid,m.ref from m join bcr_actif.resultats r on r.tournoi=m.tid and r.jour=m.day and r.discipline=m.discipline and r.joueurs @> m.joueurs and m.joueurs @> r.joueurs
  where not exists(select from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) o where d.tid=m.tid and d.day=m.day and o.ref=r.ref)),
 sent as (
  insert into pg_temp.seat_matches(tournoi,jour,rencontre,discipline,origine,joueurs,manches,vainqueur)
  select m.tid,m.day,'off-'||m.ref,m.discipline,'collecte',m.joueurs,m.manches,m.vainqueur from m
  where jsonb_array_length(m.joueurs)=cardinality(m.people) and (select count(distinct v) from jsonb_array_elements(m.joueurs) v)=cardinality(m.people)
   and not exists(select from twice t where t.tid=m.tid and t.ref=m.ref)
  returning tournoi),
 held as (select m.tid,count(*) n from m where coalesce(jsonb_array_length(m.joueurs),0)<cardinality(m.people) group by m.tid),
 waits as (select m.tid,array_agg(distinct u) w from m cross join lateral unnest(m.people) u where not exists(select from pg_temp.seat_people p where p.person=u) group by m.tid)
 insert into bcr_archive.seated(tid,read_at,matches,held,waiting)
 select t.tid,t.read_at,(select count(*) from sent where sent.tournoi=t.tid),coalesce(h.n,0),coalesce(w.w,'{}')
 from pg_temp.seat_tids t left join held h using(tid) left join waits w using(tid) where not t.gone
 on conflict(tid) do update set read_at=excluded.read_at,seated_at=clock_timestamp(),matches=excluded.matches,held=excluded.held,waiting=excluded.waiting;
 return left_over;
end $$;

-- 74, avec les places venues de l'archive. Celles d'un tournoi non relu restent, sauf si le circuit actuel a repris le match.
create or replace function bcr_stats.refresh_seats_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint; gone bigint; added bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists seat_matches(tournoi uuid,jour date,rencontre text,discipline text,origine text,
  joueurs jsonb,manches jsonb,vainqueur text) on commit drop;
 truncate seat_matches;
 insert into seat_matches select tournoi,jour,rencontre,discipline,origine,joueurs,manches,vainqueur from eligible_v1;
 perform bcr_archive.add_seat_matches();
 analyze seat_matches;
 delete from seats_v1 s where not exists(select from seat_matches m
  where m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre and m.discipline=s.discipline
   and m.origine=s.origine and m.joueurs=s.roster and m.manches=s.games and (m.vainqueur='A')=(s.won=(s.side='A')))
  and not (s.origine='collecte' and s.tournoi in (select tid from bcr_archive.seated) and s.tournoi not in (select tid from pg_temp.seat_tids)
   and not exists(select from bcr_actif.resultats r where r.tournoi=s.tournoi and r.jour=s.jour and 'off-'||r.ref=s.rencontre));
 get diagnostics gone=row_count;
 with matches as materialized (
  select m.*,jsonb_array_length(joueurs)/2 k,
    array(select value from jsonb_array_elements_text(joueurs) with ordinality j(value,pos) order by pos) ids,
    s.* from seat_matches m
    cross join lateral (
     select sum(x)::int px,sum(y)::int py,count(*) filter(where x>y)::int gx,count(*) filter(where y>x)::int gy
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(manches) g) games
    ) s
  where not exists(select from seats_v1 e where e.tournoi=m.tournoi and e.jour=m.jour and e.rencontre=m.rencontre)
 )
 insert into seats_v1
 select ids[i],tournoi,jour,rencontre,discipline,origine,
   case when k=2 then ids[case when i%2=1 then i+1 else i-1 end] end,
   case when i<=k then ids[k+1:2*k] else ids[1:k] end,
   (i<=k)=(vainqueur='A'),
   case when i<=k then px else py end,case when i<=k then py else px end,
   case when i<=k then gx else gy end,case when i<=k then gy else gx end,
   joueurs,manches,case when i<=k then 'A' else 'B' end,(i-1)%k+1
 from matches cross join lateral generate_series(1,k*2) i;
 get diagnostics added=row_count;
 if (select count(*) from seats_v1 s join seat_matches m on m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre)
  <>(select coalesce(sum(jsonb_array_length(joueurs)),0) from seat_matches)
 then raise exception 'incomplete seats'; end if;
 -- Les petits changements sont suivis par l'analyse automatique de PostgreSQL.
 if (gone+added)*10>(select count(*) from seats_v1) then analyze seats_v1; end if;
 select count(*) into n from seats_v1 where side='A' and position_in_side=1;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $$;

-- Une journée d'archive ajoutée ou corrigée, ou un tournoi laissé pour le passage suivant, relance aussi l'actualisation.
create or replace function bcr_stats.refresh_if_new_v1() returns jsonb language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare since timestamptz; n bigint;
begin
  if not pg_try_advisory_xact_lock(63982572) then return jsonb_build_object('busy',true); end if;
  select refreshed_at into since from snapshot_v1 where singleton;
  if since is not null and not exists(select from bcr_actif.reception where etat='intégré' and recu>since)
    and not exists(select from bcr_archive.days d where d.day>=bcr_archive.stats_since() and (d.read_at>since
      or not exists(select from bcr_archive.seated s where s.tid=d.tid and s.read_at>=d.read_at)) and exists(select from bcr_app.rating_event_v2(d.tid) e where e.included)) then
    return jsonb_build_object('unchanged',true,'snapshot',since);
  end if;
  n:=refresh_v1();
  return jsonb_build_object('refreshed',true,'matches',n);
end $$;

-- Un match publié depuis l'archive peut avoir une observation jamais intégrée faute de fiche : il est validé, pas en correction.
create or replace function bcr_app.source_status(published boolean, ever_integrated boolean, latest text) returns text
language sql immutable set search_path=pg_catalog as $$
  select case
    when published then case when latest is null or latest in ('intégré','doublon') or (not ever_integrated and latest='identités à rapprocher') then 'validated' else 'correction_pending' end
    when latest is null then 'unknown'
    when ever_integrated and latest not in ('intégré','doublon') then 'correction_pending'
    when latest='sans gagnant' then 'no_result'
    when latest='statut spécial' then 'special'
    else 'pending' end
$$;
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
revoke all on function bcr_stats.refresh_seats_v1(),bcr_stats.refresh_if_new_v1() from public,anon,authenticated,service_role;
