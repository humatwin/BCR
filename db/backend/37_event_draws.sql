-- 37 • Fiche de tournoi et tableaux (draws). Une transaction après 14, 15 et 23.
-- Demande du propriétaire (2026-12-17, groupe A de TASKS.md) :
--  - dans les matchs de la fiche joueur, chaque tournoi est cliquable et ouvre ses tableaux et ses infos ;
--  - l'onglet Tournois montre les tableaux, ou à défaut un lien vers le site de Badminton Canada.
-- 1. bcr_event_v1(p_event) : infos du tournoi (titre, dates, organisateur, ville, état), liens vers
--    tournamentsoftware, et la liste des tableaux connus avec leurs tours et leurs vainqueurs.
-- 2. bcr_event_draw_v1(p_event,p_draw) : les rencontres validées d'un tableau, regroupées par tour, dans l'ordre
--    de la compétition (poules, qualifications, tableau principal, 3e place, consolante).
-- Source : seulement les matchs validés (bcr_stats.seats_v1), comme les autres lectures publiques. Le tour vient de
-- la dernière observation de la rencontre. Une fiche absente du répertoire public apparaît masquée.
-- Les infos viennent du calendrier tournamentsoftware déjà lu (bcr_sync.tournaments), sans nouvel appel réseau.
-- Aucune table, aucun cron, fournisseur ni coût.
do $$ begin
  if to_regprocedure('bcr_app.discipline_v1(text,integer)') is null or to_regprocedure('bcr_app.event_title(uuid)') is null
     or to_regclass('bcr_app.directory') is null
  then raise exception 'Les migrations 14, 15 et 23 doivent être installées avant 37' using errcode='55000'; end if;
  if to_regprocedure('public.bcr_event_v1(uuid)') is not null
  then raise exception '37 est déjà installée' using errcode='55000'; end if;
end $$;

create function bcr_app.event_page_error(k text) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select jsonb_build_object('ok',false,'code',k,'message',case k
    when 'event_unavailable' then '{"fr":"Tournoi introuvable.","en":"Tournament not found."}'::jsonb
    when 'draw_unavailable' then '{"fr":"Tableau introuvable ou sans match validé.","en":"Draw not found or without validated matches."}'::jsonb
    else '{"fr":"Vérifie les renseignements fournis.","en":"Check the information provided."}'::jsonb end) $$;

-- Tour tel que publié par tournamentsoftware : ordre de jeu et libellés.
-- Étapes : 1 poules (« Round N »), 2 qualifications, 3 tableau principal, 4 consolante, 9 inconnu.
create function bcr_app.round_info(p_round text) returns jsonb
language plpgsql immutable set search_path=pg_catalog as $$
declare r text:=lower(btrim(coalesce(p_round,''))); stage int; base text; step int; n text; fr text; en text;
begin
  if r ~ '^round [0-9]{1,2}$' then
    n:=substring(r from '[0-9]+');
    return jsonb_build_object('round',p_round,'stage','group','order',100+n::int,
      'label',jsonb_build_object('fr','Tour '||n,'en','Round '||n));
  end if;
  if r='3rd/4th place' then
    return jsonb_build_object('round',p_round,'stage','main','order',380,
      'label','{"fr":"Match pour la 3e place","en":"3rd place match"}'::jsonb);
  end if;
  stage:=case when r like 'qualification %' then 2 when r like 'consolation %' then 4 else 3 end;
  base:=regexp_replace(r,'^(qualification|consolation) ','');
  step:=case base when 'round of 128' then 1 when 'round of 64' then 2 when 'round of 32' then 3
    when 'round of 16' then 4 when 'quarter final' then 5 when 'semi final' then 6 when 'final' then 7 end;
  if step is null then
    return jsonb_build_object('round',p_round,'stage','other','order',900,
      'label',jsonb_build_object('fr',coalesce(nullif(btrim(p_round),''),'Tour inconnu'),
                                 'en',coalesce(nullif(btrim(p_round),''),'Unknown round')));
  end if;
  fr:=(array['64es de finale','32es de finale','16es de finale','8es de finale','Quarts de finale','Demi-finales','Finale'])[step];
  en:=(array['Round of 128','Round of 64','Round of 32','Round of 16','Quarter-finals','Semi-finals','Final'])[step];
  if stage=2 then fr:='Qualifications · '||lower(fr); en:='Qualifying · '||lower(en); end if;
  if stage=4 then fr:='Consolante · '||lower(fr); en:='Consolation · '||lower(en); end if;
  return jsonb_build_object('round',p_round,'stage',case stage when 2 then 'qualification' when 4 then 'consolation' else 'main' end,
    'order',stage*100+step*10,'label',jsonb_build_object('fr',fr,'en',en));
end $$;

-- Rencontres validées d'un tournoi avec leur tableau, leur tour, leurs manches et leurs joueurs.
-- Requête ensembliste : une seule lecture des places, des observations et du répertoire par tournoi.
create function bcr_app.event_draw_matches(p_event uuid) returns table(
  draw text, jour date, rencontre text, per_side int, round_label text, games jsonb, winner text, sides jsonb)
language sql stable set search_path=pg_catalog as $$
  with m as materialized (
    select s.jour,s.rencontre,min(s.discipline) draw,min(s.roster::text)::jsonb roster,min(s.games::text)::jsonb games,
      bool_or(s.won) filter (where s.side='A') a_won
    from bcr_stats.seats_v1 s where s.tournoi=p_event group by s.jour,s.rencontre),
  seat as materialized (
    select m.jour,m.rencontre,r.i,r.id,case when r.i<=jsonb_array_length(m.roster)/2 then 'A' else 'B' end side
    from m cross join lateral jsonb_array_elements_text(m.roster) with ordinality r(id,i)),
  names as materialized (
    select d.id_bcr,d.nom from bcr_app.directory d where d.id_bcr in (select distinct id from seat)),
  side as (
    select x.jour,x.rencontre,jsonb_object_agg(x.side,x.players) sides from (
      select s.jour,s.rencontre,s.side,
        jsonb_agg(case when n.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
          else jsonb_build_object('id_bcr',n.id_bcr,'name',n.nom) end order by s.i) players
      from seat s left join names n on n.id_bcr=s.id group by s.jour,s.rencontre,s.side) x
    group by x.jour,x.rencontre),
  obs as (
    select distinct on (o.j,o.ref) o.j,'off-'||o.ref rencontre,o.detail->>'tour' tour
    from bcr_actif.observations o where o.tid=p_event order by o.j,o.ref,o.recu desc)
  select m.draw,m.jour,m.rencontre,jsonb_array_length(m.roster)/2,o.tour,m.games,
    case when m.a_won then 'A' else 'B' end,sd.sides
  from m join side sd using(jour,rencontre)
  left join obs o on o.j=m.jour and o.rencontre=m.rencontre $$;

create function bcr_app.event_info(p_event uuid) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',t.tid,'title',btrim(t.title),'starts_on',t.starts_on,'ends_on',t.ends_on,
    'organizer',nullif(btrim(t.organizer),''),'city',nullif(btrim(t.city),''),
    'state',case when t.starts_on is null then null
      when t.starts_on>(statement_timestamp() at time zone 'America/Toronto')::date then 'upcoming'
      when coalesce(t.ends_on,t.starts_on)<(statement_timestamp() at time zone 'America/Toronto')::date then 'finished'
      else 'ongoing' end,
    'links',jsonb_build_object(
      'tournament','https://badmintoncanada.tournamentsoftware.com/sport/tournament.aspx?id='||t.tid,
      'draws','https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id='||t.tid))
  from bcr_sync.tournaments t where t.tid=p_event order by t.batch desc limit 1 $$;

-- 1. Fiche du tournoi. Ouverte aux invités.
create function public.bcr_event_v1(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare info jsonb; draws jsonb;
begin
  if p_event is null then return bcr_app.event_page_error('invalid_input'); end if;
  info:=bcr_app.event_info(p_event);
  if info is null then return bcr_app.event_page_error('event_unavailable'); end if;
  -- Une seule lecture des rencontres du tournoi (le plus gros tournoi du staging : environ 600 rencontres).
  with m as materialized (select * from bcr_app.event_draw_matches(p_event)),
  r as (
    select q.draw,jsonb_agg(bcr_app.round_info(q.round_label) order by (bcr_app.round_info(q.round_label)->>'order')::int) rounds
    from (select distinct draw,round_label from m) q group by q.draw),
  c as (
    select distinct on (draw) draw,sides->winner champions from m
    where lower(btrim(coalesce(round_label,'')))='final' order by draw,jour desc,rencontre),
  g as (
    select draw,count(*) n,max(per_side) per,jsonb_agg(distinct jour order by jour) days from m group by draw)
  select coalesce(jsonb_agg(
      jsonb_build_object('draw',g.draw,'event_label',btrim(split_part(g.draw,' - ',1)),'matches',g.n,'days',g.days,
        'rounds',r.rounds,'champions',c.champions)
      ||(bcr_app.discipline_v1(g.draw,g.per)-'classified_by')
      order by btrim(split_part(g.draw,' - ',1)),g.draw),'[]') into draws
  from g join r using(draw) left join c using(draw);
  return jsonb_build_object('ok',true,'event',info,'has_draws',jsonb_array_length(draws)>0,'draws',draws,
    'snapshot',(select refreshed_at from bcr_stats.snapshot_v1 where singleton));
end $$;

-- 2. Un tableau, tour par tour. Ouverte aux invités.
create function public.bcr_event_draw_v1(p_event uuid, p_draw text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare info jsonb; rounds jsonb; per int;
begin
  if p_event is null or p_draw is null or length(p_draw) not between 1 and 200 or p_draw~'[[:cntrl:]]'
    then return bcr_app.event_page_error('invalid_input'); end if;
  info:=bcr_app.event_info(p_event);
  if info is null then return bcr_app.event_page_error('event_unavailable'); end if;
  select coalesce(jsonb_agg(x.r||jsonb_build_object('matches',x.items) order by (x.r->>'order')::int),'[]'), max(x.per)
    into rounds, per from (
    select bcr_app.round_info(m.round_label) r, max(m.per_side) per,
      jsonb_agg(jsonb_build_object('day',m.jour,'match',m.rencontre,'winner',m.winner,'games',m.games,'sides',m.sides)
        order by m.jour,m.rencontre) items
    from bcr_app.event_draw_matches(p_event) m where m.draw=p_draw group by m.round_label) x;
  if jsonb_array_length(rounds)=0 then return bcr_app.event_page_error('draw_unavailable'); end if;
  return jsonb_build_object('ok',true,'event',info,'draw',p_draw,'event_label',btrim(split_part(p_draw,' - ',1)))
    ||(bcr_app.discipline_v1(p_draw,per)-'classified_by')
    ||jsonb_build_object('rounds',rounds,'snapshot',(select refreshed_at from bcr_stats.snapshot_v1 where singleton));
end $$;

revoke all on function bcr_app.event_page_error(text),bcr_app.round_info(text),bcr_app.event_draw_matches(uuid),
  bcr_app.event_info(uuid),public.bcr_event_v1(uuid),public.bcr_event_draw_v1(uuid,text)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_event_v1(uuid),public.bcr_event_draw_v1(uuid,text) to anon,authenticated;
