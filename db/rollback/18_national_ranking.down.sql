-- Retrait de 18, à vide uniquement (aucune lecture Badminton Canada enregistrée), sans CASCADE.
-- Restaure « Ma position » de 17 et la contrainte des sources ('ca','qc').
lock table bcr_sync.runs,bcr_sync.national in access exclusive mode;
do $$ begin
  if exists(select from bcr_sync.national) or exists(select from bcr_sync.runs where src='bc')
  then raise exception 'Lectures Badminton Canada présentes. Retrait refusé.' using errcode='55000'; end if;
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
    'id_bcr',p_player,'province',pl.province,'positions',positions,'pools',pools);
end $$;

drop function public.bcr_national_rankings_v1(text,text,int,int,int),
  bcr_app.national_positions(text),bcr_app.national_item(bcr_sync.national),
  bcr_app.national_players(bcr_sync.national),bcr_app.national_current(),
  bcr_sync.refresh_national(),bcr_sync.national_get(text),bcr_sync.national_rows(text);
drop table bcr_sync.national;
alter table bcr_sync.runs drop constraint runs_src_check,
  add constraint runs_src_check check(src in ('ca','qc'));
