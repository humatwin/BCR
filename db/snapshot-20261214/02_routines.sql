-- Schema archive 2026-12-14. Already deployed. Never replay on production.
BEGIN;

CREATE OR REPLACE FUNCTION bcr_actif.au(j date)
 RETURNS TABLE(id_bcr text, nom text, matchs bigint, tournois bigint, premier date, dernier date)
 LANGUAGE sql
 STABLE
AS $function$ select r.id_bcr,r.nom,count(*),count(distinct p.tournoi),min(p.jour),max(p.jour) from bcr_actif.registre r join bcr_actif.participations p using(id_bcr) where p.jour>(j-interval '1 year')::date and p.jour<=j group by r.id_bcr $function$
;

CREATE OR REPLACE FUNCTION bcr_actif.collecter()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_actif', 'extensions'
AS $function$
declare z journees; r extensions.http_response; l timestamp:=now() at time zone 'America/Toronto'; jour date:=l::date; attendu text; hash text; nb int; prochain interval; begin
if not pg_try_advisory_xact_lock(63982571) then return 'occupé';end if;
insert into journees(tid,j) select tid,starts_on+i from bcr_sync.current_tournaments cross join lateral generate_series(0,least(ends_on-starts_on,7)) i where ends_on-starts_on between 0 and 7 and starts_on+i between jour-7 and jour+1 and title !~* 'cancelled|annulé' on conflict do nothing;
if exists(select from journees where etat in ('HTTP 429','HTTP 403','HTTP 401') and lu>now()-interval '24 hours') then return 'pause source';end if;
select * into z from journees where prochaine<=now() and j>=jour-8 and erreurs<5 order by prochaine,j desc,tid limit 1 for update skip locked;
if not found then return 'repos';end if;
begin
attendu:='https://badmintoncanada.tournamentsoftware.com/tournament/'||z.tid||'/matches/'||to_char(z.j,'YYYYMMDD');
r:=extensions.http_get(attendu);
if r.status<>200 then raise exception 'HTTP %',r.status;end if;
if position(lower(z.tid::text) in lower(r.content))=0 or position(to_char(z.j,'FMMonth FMDD, YYYY') in r.content)=0 then raise exception 'page ou date non confirmée';end if;
hash:=md5(r.content);if z.empreinte=hash then nb:=z.n;else nb:=publier(z.tid,z.j,r.content); end if;
if nb=0 or nb<z.n*0.7 then raise exception 'page vide ou partielle';end if;
prochain:=case when z.j=jour and l::time between '07:00' and '23:00' then interval '55 seconds' when z.j>jour then interval '1 hour' when z.j=jour then interval '2 hours' when z.j>=jour-1 then interval '12 hours' else interval '10 days' end;
update journees set lu=now(),empreinte=hash,n=nb,etat='ok',erreurs=0,prochaine=now()+prochain where tid=z.tid and j=z.j;return z.tid||' '||z.j||' '||nb;
exception when others then update journees set lu=now(),etat=left(sqlerrm,180),erreurs=erreurs+1,prochaine=now()+interval '30 minutes'*power(2,erreurs) where tid=z.tid and j=z.j;return sqlerrm;end;end $function$
;

CREATE OR REPLACE FUNCTION bcr_actif.integrer()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_actif'
AS $function$
declare r resultats; m jsonb; a int:=0;b int:=0; x int;y int; n int; p int:=0; u text; begin
begin
if trim(new.source)='' or trim(new.ref)='' or trim(new.discipline)='' then raise exception 'référence incomplète';end if;
perform pg_advisory_xact_lock(hashtextextended(new.tournoi::text,0));
select * into r from resultats where tournoi=new.tournoi and ref=new.ref;
if found then if (r.jour,r.discipline,r.joueurs,r.manches)=(new.jour,new.discipline,new.joueurs,new.manches) then new.etat:='doublon';new.motif:=null;return new;end if;raise exception 'correction à valider';end if;
if new.jour>(now() at time zone 'America/Toronto')::date or not exists(select from bcr_sync.tournaments where tid=new.tournoi and new.jour between starts_on and ends_on) then raise exception 'date ou tournoi à vérifier';end if;
if exists(select from participations where tournoi=new.tournoi and jour=new.jour and rencontre like 'lot1-%') then raise exception 'recoupement historique';end if;
n:=jsonb_array_length(new.joueurs);if n not in(2,4) or (select count(distinct value) from jsonb_array_elements_text(new.joueurs))<>n then raise exception 'participants invalides';end if;
if exists(select from resultats where tournoi=new.tournoi and jour=new.jour and discipline=new.discipline and joueurs @> new.joueurs and new.joueurs @> joueurs) then raise exception 'revanche ou doublon à vérifier';end if;
for m in select value from jsonb_array_elements(new.manches) loop
if a=2 or b=2 or jsonb_typeof(m)<>'array' or jsonb_array_length(m)<>2 or m->>0 is null or m->>1 is null then raise exception 'manche invalide';end if;
x:=(m->>0)::int;y:=(m->>1)::int;if least(x,y)<0 or greatest(x,y) not between 15 and 30 or x=y then raise exception 'score à vérifier';end if;
if x>y then a:=a+1;else b:=b+1;end if;end loop;
if greatest(a,b)<>2 then raise exception 'résultat incomplet';end if;
insert into resultats values(new.tournoi,new.ref,new.jour,new.discipline,new.joueurs,new.manches,case when a=2 then 'A' else 'B' end,new.id);
for u in select value from jsonb_array_elements_text(new.joueurs) loop
insert into participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,methode,nature) select new.tournoi,new.jour,'off-'||new.ref,case when p<n/2 then 'A' else 'B' end,p%(n/2)+1,id_bcr,nom,new.tournoi::text||'|'||id_bcr,'référence BCR fournie','résultat' from registre where id_bcr=u;
if not found then raise exception 'identité inconnue';end if;p:=p+1;end loop;
new.etat:='intégré';new.motif:=null;
exception when others then new.etat:='à vérifier';new.motif:=sqlerrm;end;return new;end $function$
;

CREATE OR REPLACE FUNCTION bcr_actif.lire_matchs(h text)
 RETURNS TABLE(bloc text, tableau text, tour text, lieu text, noms text[], membres text[], score jsonb, gagnant text, special boolean)
 LANGUAGE sql
AS $function$
with groupes as (select unnest(string_to_array(h,'match-group__header">')) g), fiches as (select trim(split_part(g,'<',1),E' \r\n\t') horaire,f from groupes cross join lateral unnest(string_to_array(g,'<div class="match match--list')) with ordinality z(f,i) where i>1),m as (select horaire,split_part(f,'match__body',1) entete,split_part(split_part(f,'match__body',2),'match__result',1) corps,split_part(f,'match__footer',1) v from fiches)
select left(horaire,100),bcr_sync.clean(substring(entete from 'nav-link__value">([^<]+)')),substring(entete from '<span title="([^"]+)" class="nav-link"'),substring(entete from 'title="Duration: ([^"]+)"'),array(select bcr_sync.clean(a[1]) from regexp_matches(corps,'data-player-id="[0-9]+"[^>]*><span class="nav-link__value">([^<]+)','g') a),array(select a[1] from regexp_matches(v,'T[12]P[12]MemberID=([A-Za-z0-9_-]+)','g') a), (select jsonb_agg(jsonb_build_array(a[1]::int,a[2]::int)) from regexp_matches(v,'<ul class="points">[[:space:]]*<li[^>]*>[[:space:]]*([0-9]+)[[:space:]]*</li>[[:space:]]*<li[^>]*>[[:space:]]*([0-9]+)','g') a),case when corps like '%match__row has-won%' then case when split_part(corps,'match__row has-won',1) like '%data-player-id%' then 'B' else 'A' end end, v ~* '(walkover|retired|cancelled|>Bye<)' from m $function$
;

CREATE OR REPLACE FUNCTION bcr_actif.nom_cle(n text)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$select replace(bcr_sync.norm(regexp_replace(n,' *\[[0-9/]+\]$','')),' ','')$function$
;

CREATE OR REPLACE FUNCTION bcr_actif.publier(t uuid, d date, h text)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_actif'
AS $function$
declare m record; k text; v text; n int:=0; ids jsonb; et text; winner int; cnt int; begin
for m in select * from lire_matchs(h) loop
n:=n+1;cnt:=cardinality(m.membres);
k:='ts-'||md5(jsonb_build_array(d,m.tableau,m.tour,array(select u from unnest(m.membres) u order by u),case when cnt<2 then m.noms end)::text);v:=md5(to_jsonb(m)::text);
if exists(select from observations where tid=t and j=d and ref=k and version=v) then continue;end if;
et:='à vérifier';
if m.special then et:='statut spécial';elsif m.gagnant is null then et:='sans gagnant';elsif cnt in (2,4) and cnt=cardinality(m.noms) and (select count(distinct u) from unnest(m.membres) u)=cnt and m.tableau is not null and m.tour is not null and jsonb_array_length(m.score) in(2,3) then
select sum(sign((s->>0)::int-(s->>1)::int)) into winner from jsonb_array_elements(m.score) s;
select jsonb_agg(r.id_bcr order by a.i) into ids from unnest(m.membres) with ordinality a(num,i) join registre r on r.cle_interne='member|'||num where replace(bcr_sync.norm(r.nom),' ','')=replace(bcr_sync.norm(regexp_replace(m.noms[a.i],' *\[[0-9/]+\]$','')),' ','');
if winner=0 or (winner>0)<>(m.gagnant='A') then et:='score incohérent';elsif coalesce(jsonb_array_length(ids),0)<>cnt then et:='identités à rapprocher';elsif exists(select from participations where tournoi=t and jour=d and rencontre like 'lot1-%') then et:='historique';else
insert into reception(source,tournoi,jour,ref,discipline,joueurs,manches) values('Tournamentsoftware',t,d,k,m.tableau,ids,m.score) returning etat into et;end if;end if;
insert into observations(tid,j,ref,version,detail,etat) values(t,d,k,v,to_jsonb(m),et) on conflict do nothing;
end loop;return n;end $function$
;

CREATE OR REPLACE FUNCTION bcr_actif.rapprocher()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_actif'
AS $function$
declare m record; p record; u text; ids jsonb; e text; created int:=0; n int:=0; k int; rejected int:=0; begin
if not pg_try_advisory_xact_lock(63982571) then return jsonb_build_object('busy',true);end if;
if not exists(select from observations where etat='identités à rapprocher' and j>=current_date-14) then return '{}'::jsonb;end if;
create temporary table if not exists bcr_choices_01 on commit drop as
with c as materialized (select * from candidats),r as materialized (select cle_interne,id_bcr,nom_cle(nom) cle from registre),ab as materialized (select member_no,nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%')
select distinct x.num,x.cle,min(x.nom) nom from c x where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]' and not exists(select from c b where (b.num=x.num and b.cle<>x.cle) or (b.cle=x.cle and b.num<>x.num)) and not exists(select from r where (r.cle=x.cle and r.cle_interne<>'member|'||x.num) or (r.cle_interne='member|'||x.num and r.cle<>x.cle)) and not exists(select from ab where (ab.member_no=x.num and ab.cle<>x.cle) or (ab.cle=x.cle and ab.member_no<>x.num)) group by x.num,x.cle;
for m in select o.* from observations o where o.etat='identités à rapprocher' and o.j>=current_date-14 and not exists(select from observations b where b.tid=o.tid and b.j=o.j and b.ref=o.ref and b.version<>o.version) and not exists(select from participations a where a.tournoi=o.tid and a.jour=o.j and a.rencontre like 'lot1-%') order by o.j desc,o.tid,o.ref loop
ids:='[]';k:=0;
begin
for p in select c.num,t.nom from candidats c join pg_temp.bcr_choices_01 t using(num,cle) where c.tid=m.tid and c.j=m.j and c.ref=m.ref and c.version=m.version order by i loop
select id_bcr into u from registre where cle_interne='member|'||p.num;
if u is null then insert into registre(nom,cle_interne) values(p.nom,'member|'||p.num) returning id_bcr into u;k:=k+1;end if;ids:=ids||jsonb_build_array(u);end loop;
if jsonb_array_length(ids)<>jsonb_array_length(m.detail->'membres') then raise exception using errcode='BCR01';end if;
insert into reception(source,tournoi,jour,ref,discipline,joueurs,manches) values('Tournamentsoftware',m.tid,m.j,m.ref,m.detail->>'tableau',ids,m.detail->'score') returning etat into e;
if e not in ('intégré','doublon') then raise exception using errcode='BCR01';end if;
update observations set etat=e where tid=m.tid and j=m.j and ref=m.ref and version=m.version;created:=created+k;n:=n+1;
exception when sqlstate 'BCR01' then rejected:=rejected+1;end;
end loop;return jsonb_build_object('profils',created,'traites',n,'en_attente',rejected);end $function$
;

CREATE OR REPLACE VIEW bcr_actif.candidats WITH (security_invoker=true) AS  SELECT o.tid,
    o.j,
    o.ref,
    o.version,
    p.i,
    p.num,
    TRIM(BOTH FROM regexp_replace((o.detail -> 'noms'::text) ->> (p.i::integer - 1), ' *\[[0-9/]+\]$'::text, ''::text)) AS nom,
    bcr_actif.nom_cle((o.detail -> 'noms'::text) ->> (p.i::integer - 1)) AS cle
   FROM bcr_actif.observations o
     CROSS JOIN LATERAL jsonb_array_elements_text(o.detail -> 'membres'::text) WITH ORDINALITY p(num, i)
  WHERE o.etat = 'identités à rapprocher'::text;

CREATE OR REPLACE VIEW bcr_actif.joueurs_actifs WITH (security_invoker=true) AS  SELECT id_bcr,
    nom,
    matchs,
    tournois,
    premier,
    dernier
   FROM bcr_actif.au((now() AT TIME ZONE 'America/Toronto'::text)::date) au(id_bcr, nom, matchs, tournois, premier, dernier);

CREATE OR REPLACE VIEW bcr_actif.matchs_lies WITH (security_invoker=true) AS  WITH sources AS MATERIALIZED (
         SELECT scores_lot1.tournoi,
            scores_lot1.jour,
            scores_lot1.rencontre,
            scores_lot1.fiche ->> 'event'::text AS discipline,
            scores_lot1.fiche ->> 'round'::text AS tour,
            scores_lot1.fiche -> 'ids'::text AS joueurs,
            scores_lot1.fiche -> 'g'::text AS manches,
            scores_lot1.fiche ->> 'w'::text AS vainqueur,
            'historique'::text AS origine
           FROM bcr_actif.scores_lot1
          WHERE (scores_lot1.fiche ->> 'state'::text) = 'ok'::text
        UNION ALL
         SELECT resultats.tournoi,
            resultats.jour,
            'off-'::text || resultats.ref,
            resultats.discipline,
            NULL::text,
            resultats.joueurs,
            resultats.manches,
            resultats.vainqueur,
            'collecte'::text
           FROM bcr_actif.resultats
        ), places AS MATERIALIZED (
         SELECT participations.tournoi,
            participations.jour,
            participations.rencontre,
            jsonb_agg(participations.id_bcr ORDER BY participations.cote, participations.place) AS ids,
            count(DISTINCT participations.id_bcr) AS n,
            count(*) FILTER (WHERE participations.cote = 'A'::text) AS a
           FROM bcr_actif.participations
          WHERE participations.nature = 'résultat'::text
          GROUP BY participations.tournoi, participations.jour, participations.rencontre
        ), checked AS MATERIALIZED (
         SELECT s_1.tournoi,
            s_1.jour,
            s_1.rencontre,
            s_1.discipline,
            s_1.tour,
            s_1.joueurs,
            s_1.manches,
            s_1.vainqueur,
            s_1.origine,
            v.wa,
            v.wb,
            v.ok
           FROM sources s_1
             CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE games.x > games.y) AS wa,
                    count(*) FILTER (WHERE games.y > games.x) AS wb,
                    bool_and(LEAST(games.x, games.y) >= 0 AND GREATEST(games.x, games.y) >= 15 AND GREATEST(games.x, games.y) <= 30 AND games.x <> games.y) AS ok
                   FROM ( SELECT (g.value ->> 0)::integer AS x,
                            (g.value ->> 1)::integer AS y
                           FROM jsonb_array_elements(s_1.manches) g(value)) games) v
        )
 SELECT s.tournoi,
    s.jour,
    s.rencontre,
    s.discipline,
    s.tour,
    s.joueurs,
    s.manches,
    s.vainqueur,
    s.origine
   FROM checked s
     JOIN places p USING (tournoi, jour, rencontre)
  WHERE p.ids = s.joueurs AND (p.n = ANY (ARRAY[2::bigint, 4::bigint])) AND (p.a * 2) = p.n AND p.n = jsonb_array_length(s.joueurs) AND s.ok AND (jsonb_array_length(s.manches) = ANY (ARRAY[2, 3])) AND (s.vainqueur = 'A'::text AND s.wa = 2 AND (((s.manches -> '-1'::integer) ->> 0)::integer) > (((s.manches -> '-1'::integer) ->> 1)::integer) OR s.vainqueur = 'B'::text AND s.wb = 2 AND (((s.manches -> '-1'::integer) ->> 1)::integer) > (((s.manches -> '-1'::integer) ->> 0)::integer));

CREATE OR REPLACE VIEW bcr_actif.suivi WITH (security_invoker=true) AS  SELECT t.tid,
    t.title,
    t.starts_on,
    t.ends_on,
        CASE
            WHEN t.starts_on > d.j THEN 'à venir'::text
            WHEN t.ends_on < d.j THEN 'terminé'::text
            WHEN t.ends_on IS NULL OR t.starts_on IS NULL THEN 'dates à vérifier'::text
            ELSE 'dates en cours'::text
        END AS phase,
    COALESCE(a.n, 0::bigint) AS matchs_observes
   FROM bcr_sync.current_tournaments t
     CROSS JOIN ( SELECT (now() AT TIME ZONE 'America/Toronto'::text)::date AS j) d
     LEFT JOIN ( SELECT participations.tournoi,
            count(DISTINCT ROW(participations.jour, participations.rencontre)) AS n
           FROM bcr_actif.participations
          GROUP BY participations.tournoi) a ON a.tournoi = t.tid;

CREATE OR REPLACE VIEW bcr_actif.matchs_joueurs WITH (security_invoker=true) AS  WITH matches AS MATERIALIZED (
         SELECT matchs_lies.tournoi,
            matchs_lies.jour,
            matchs_lies.rencontre,
            matchs_lies.discipline,
            matchs_lies.tour,
            matchs_lies.joueurs,
            matchs_lies.manches,
            matchs_lies.vainqueur,
            matchs_lies.origine
           FROM bcr_actif.matchs_lies
        )
 SELECT p.id_bcr,
    m.tournoi,
    m.jour,
    m.rencontre,
    m.discipline,
    m.tour,
    p.cote,
    p.place,
    m.vainqueur = p.cote AS victoire,
    m.manches,
    m.joueurs,
    m.origine
   FROM matches m
     JOIN bcr_actif.participations p USING (tournoi, jour, rencontre);

CREATE TRIGGER traitement BEFORE INSERT ON bcr_actif.reception FOR EACH ROW EXECUTE FUNCTION bcr_actif.integrer();

CREATE OR REPLACE FUNCTION bcr_actif.actualiser()
 RETURNS void
 LANGUAGE sql
AS $function$ insert into bcr_actif.bilan select (now() at time zone 'America/Toronto')::date,now(),count(*),coalesce(sum(matchs),0),max(dernier) from bcr_actif.joueurs_actifs on conflict(jour) do update set lecture=excluded.lecture,profils=excluded.profils,participations=excluded.participations,dernier_match=excluded.dernier_match $function$
;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bcr_actif FROM PUBLIC,anon,authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA bcr_actif FROM PUBLIC,anon,authenticated;
COMMIT;
