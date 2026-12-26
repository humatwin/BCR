-- Suite 59 : joueurs Élite d'une liste. Transaction annulée. Demande des divisions déjà calculées.
begin;
set local statement_timeout='50s';
do $$ begin
  if not has_function_privilege('anon','public.bcr_elite_players_v1(text[])','execute')
    or not has_function_privilege('authenticated','public.bcr_elite_players_v1(text[])','execute')
    then raise exception 'droits'; end if;
end $$;

-- Même réponse que la fiche (bcr_app.division_card) pour chaque joueur qui a une division, par lots de 100.
create temporary table t59 on commit drop as
  select player,(row_number() over(order by player)-1)/100 lot from
    (select distinct s.player from bcr_stats.divisions_v1 s join bcr_app.directory d on d.id_bcr=s.player) x;
create temporary table t59_new on commit drop as
  select jsonb_array_elements_text(public.bcr_elite_players_v1(ids)->'items') player
  from (select array_agg(player) ids from t59 group by lot) l;
create temporary table t59_old on commit drop as
  select distinct r.id_bcr player from bcr_app.ratings r join t59 on t59.player=r.id_bcr
  where (bcr_app.division_card(r.id_bcr,r.pool)->>'tier')::int=6;
do $$ begin
  if not exists(select from t59_old) then raise exception 'aucun joueur Élite pour le test'; end if;
  if exists(select from t59_old full join t59_new using(player) where t59_old.player is null or t59_new.player is null)
    then raise exception 'réponse différente de la fiche'; end if;
end $$;
select set_config('t.elite',(select min(player) from t59_old),true);

set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $$ declare e text:=current_setting('t.elite'); begin
  if public.bcr_elite_players_v1(null)->>'code'<>'invalid_input'
    or public.bcr_elite_players_v1(array_fill('x'::text,array[101]))->>'code'<>'invalid_input' then raise exception 'limites'; end if;
  if public.bcr_elite_players_v1('{}')<>'{"ok":true,"items":[]}'::jsonb
    or public.bcr_elite_players_v1(array['inconnu',null])->'items'<>'[]'::jsonb then raise exception 'liste vide ou inconnue'; end if;
  if public.bcr_elite_players_v1(array[e,e,'inconnu'])->'items'<>jsonb_build_array(e) then raise exception 'doublons'; end if;
end $$;
reset role;

-- Fiche masquée : jamais renvoyée.
insert into bcr_app.player_settings(id_bcr,is_public) values(current_setting('t.elite'),false)
  on conflict(id_bcr) do update set is_public=false;
do $$ begin
  if public.bcr_elite_players_v1(array[current_setting('t.elite')])->'items'<>'[]'::jsonb then raise exception 'fiche masquée'; end if;
end $$;
select 'suite 59 réussie' as result,(select count(*) from t59) joueurs,(select count(*) from t59_old) elites;
rollback;
