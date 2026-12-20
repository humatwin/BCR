-- Retrait de 22, sans CASCADE. Refusé dès qu'un jalon de rang existe : ces jalons ne se recalculent pas
-- (l'historique des rangs n'est pas conservé). Les divisions et les jalons tirés de la cote se recalculent.
-- Restaure l'actualisation de 17 et les contrats de 17 et 18 (profil de 16, position de 18).
lock table bcr_stats.milestones_v1 in access exclusive mode;
do $$ begin
  if exists(select from bcr_stats.milestones_v1 where version='rankings-v1')
  then raise exception 'Jalons de rang présents. Retrait refusé.' using errcode='55000'; end if;
end $$;

create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 return n;
end $$;
revoke all on function bcr_stats.refresh_v1() from public,anon,authenticated;

create or replace function bcr_app.ranking_item(r bcr_stats.rankings_v1)
returns jsonb language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'id_bcr',r.player,'name',(select nom from bcr_actif.registre where id_bcr=r.player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=r.player),
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week)
$$;

create or replace function public.bcr_profile_v1(p_player text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  r bcr_app.directory; holder uuid; self boolean; item text; info jsonb:='{}'; rev bigint:=0;
  adult boolean; current_ratings jsonb;
begin
  select * into r from bcr_app.directory where id_bcr=p_player;
  if not found then return bcr_app.profile_error('unavailable'); end if;
  holder:=bcr_app.profile_owner(p_player);
  self:=coalesce(holder=bcr_app.session_user_id(),false);
  if holder is not null then
    select age_band='adult' and blocked_at is null into adult from bcr_app.account_settings where user_id=holder;
    if self or adult then
      select fields,revision into info,rev from bcr_app.profile_details where id_bcr=p_player and author_id=holder;
      info:=coalesce(info,'{}');
      foreach item in array array['avatar','cover'] loop
        if info ? item and not exists(select from bcr_app.media_files f join bcr_app.media m using(media_id)
          where m.media_id=(info->>item)::uuid and m.author_id=holder and f.state='ready' and f.use_case=item
            and (self or f.published_at<=statement_timestamp())) then info:=info-item; end if;
      end loop;
    end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('pool',pool,'rating',round(rating::numeric,1),
    'uncertainty',round(rd::numeric,1),'matches',total,'version',version) order by pool),'[]') into current_ratings
    from bcr_app.ratings where id_bcr=p_player;
  return jsonb_build_object('ok',true,'id_bcr',r.id_bcr,'name',r.nom,
    'kind',case when r.cle_interne like 'amateur|%' then 'amateur' else 'competition' end,
    'fields',info,'ratings',current_ratings,'can_edit',self,
    'revision',case when self then coalesce(rev,0) end);
end $$;

create or replace function public.bcr_ranking_position_v1(p_player text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; positions jsonb; pools jsonb; pl bcr_stats.ranking_players_v1;
begin
  if p_player is null or length(p_player)>60 then return bcr_app.ranking_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.ranking_error('player_unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select * into st from bcr_stats.rankings_state_v1 where singleton;
  select * into pl from bcr_stats.ranking_players_v1 where player=p_player;
  select coalesce(jsonb_agg(jsonb_build_object('board',r.board,'scope',r.scope,'area',nullif(r.area,''),
      'age',nullif(r.age,''),'rank',r.rank,'previous_rank',r.previous_rank,
      'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
        when r.previous_rank<r.rank then 'down' else 'same' end,
      'of',(select count(*) from bcr_stats.rankings_v1 x where (x.board,x.scope,x.area,x.age)=(r.board,r.scope,r.area,r.age)))
      order by r.board,case r.scope when 'canada' then 1 else 2 end,r.age),'[]') into positions
    from bcr_stats.rankings_v1 r where r.player=p_player;
  select jsonb_agg(jsonb_build_object('pool',p.pool,'board',bcr_stats.ranking_board_v1(p.pool,pl.gender),
      'matches',c.total,'last_week',c.period_start,
      'state',case when c.total is null then 'no_rating'
        when exists(select from bcr_stats.rankings_v1 r where r.player=p_player and r.scope='canada' and r.age=''
          and r.board=bcr_stats.ranking_board_v1(p.pool,pl.gender)) then 'ranked'
        when c.total<15 then 'provisional'
        when not bcr_stats.ranking_active_v1(c.period_start,st.as_of) then 'inactive'
        when bcr_stats.ranking_board_v1(p.pool,pl.gender) is null then 'gender_unknown'
        else 'pending_refresh' end) order by p.n) into pools
    from (values ('singles',1),('doubles',2),('mixed',3)) p(pool,n)
    left join lateral (select total,period_start from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p.pool
      order by period_start desc limit 1) c on true;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'id_bcr',p_player,'province',pl.province,'positions',positions,'pools',pools,
    'national',bcr_app.national_positions(p_player));
end $$;

revoke all on function bcr_app.ranking_item(bcr_stats.rankings_v1),public.bcr_profile_v1(text),
  public.bcr_ranking_position_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_profile_v1(text),public.bcr_ranking_position_v1(text) to anon,authenticated;

drop function public.bcr_player_milestones_v1(text,text,int,int),public.bcr_divisions_v1(text),
  bcr_app.milestone_title(text,text,int,int),bcr_app.division_missing(int),
  bcr_app.division_card(text,text),bcr_app.division_name(text,int),
  bcr_stats.refresh_divisions_v1(),bcr_stats.board_pool_v1(text),bcr_stats.division_step_v1(int[],int,int,int);
drop table bcr_stats.milestones_v1,bcr_stats.divisions_v1,bcr_stats.division_tiers,bcr_stats.division_versions;
