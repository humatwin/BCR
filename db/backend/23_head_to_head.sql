-- Migration 23 : face-à-face (H2H) d'un joueur en simple, ouvert aux invités comme les matchs.
-- Simple seulement (décision du propriétaire, 2026-12-16) : un match à un joueur par côté (roster de 2).
-- Le bilan de carrière renvoyé est aussi celui du simple, pour rester comparable à la cote de simple.
-- Lecture seule, aucune table nouvelle. Les chiffres viennent de bcr_stats.seats_v1, déjà publics
-- match par match (bcr_matches_v1, bcr_match_v1) : on ne publie rien de plus, seulement regroupé.
-- Une fiche absente du répertoire public (suspendue ou masquée) n'apparaît jamais comme adversaire.

-- Sans adversaire : la liste des adversaires rencontrés, du plus fréquent au plus ancien, paginée,
-- avec le bilan de carrière du joueur. Avec adversaire : bilan des deux joueurs, carrière de chacun
-- et matchs où ils se sont affrontés (noms des quatre joueurs en double), du plus récent au plus ancien.
create or replace function public.bcr_head_to_head_v1(p_player text,p_opponent text default null,
  p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; career jsonb; items jsonb; total int; summary jsonb; other jsonb;
begin
  if p_player is null or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000 or p_opponent=p_player
    then return bcr_app.profile_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player)
    or (p_opponent is not null and not exists(select from bcr_app.directory where id_bcr=p_opponent))
    then return bcr_app.profile_error('unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select jsonb_build_object('matches',count(*),'wins',count(*) filter(where won)) into career
    from bcr_stats.seats_v1 where player=p_player and jsonb_array_length(roster)=2;

  if p_opponent is null then
    with faced as (
      select o.id,count(*) matches,count(*) filter(where s.won) wins,
        count(*) filter(where not s.won) losses,max(s.jour) last_day
      from bcr_stats.seats_v1 s cross join lateral unnest(s.opponents) o(id)
      where s.player=p_player and jsonb_array_length(s.roster)=2 group by o.id
    ), shown as (
      select f.*,d.nom from faced f join bcr_app.directory d on d.id_bcr=f.id
    )
    select (select count(*) from shown),
      coalesce(jsonb_agg(jsonb_build_object('id_bcr',id,'name',nom,'matches',matches,'wins',wins,
        'losses',losses,'last_day',last_day) order by matches desc,last_day desc,id),'[]')
      into total,items
    from (select * from shown order by matches desc,last_day desc,id limit p_limit offset p_offset) page;
    return jsonb_build_object('ok',true,'snapshot',stamp,'id_bcr',p_player,'career',career,
      'opponents',items,'total',total,
      'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
  end if;

  select jsonb_build_object('matches',count(*),'wins',count(*) filter(where won)) into other
    from bcr_stats.seats_v1 where player=p_opponent and jsonb_array_length(roster)=2;
  with met as (
    select s.* from bcr_stats.seats_v1 s where s.player=p_player and p_opponent=any(s.opponents) and jsonb_array_length(s.roster)=2
  )
  select jsonb_build_object('matches',count(*),'wins',count(*) filter(where won),
      'losses',count(*) filter(where not won),
      'games_won',coalesce(sum(gf),0),'games_lost',coalesce(sum(ga),0),
      'points_won',coalesce(sum(pf),0),'points_lost',coalesce(sum(pa),0)),
    coalesce(jsonb_agg(jsonb_build_object('tournament',tournoi,'title',
        (select btrim(t.title) from bcr_sync.tournaments t where t.tid=met.tournoi order by t.batch desc limit 1),
        'day',jour,'match',rencontre,'discipline',discipline,'side',side,'won',won,'games',games,
        'sides',(select jsonb_object_agg(x.side,x.players) from (
          select case when i<=jsonb_array_length(met.roster)/2 then 'A' else 'B' end side,
            jsonb_agg(case when d.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
              else jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom) end order by i) players
          from jsonb_array_elements_text(met.roster) with ordinality r(id,i)
          left join bcr_app.directory d on d.id_bcr=r.id group by 1) x))
        ||(bcr_app.discipline_v1(discipline,jsonb_array_length(roster)/2)-'classified_by')
      order by jour desc,tournoi desc,rencontre desc),'[]')
    into summary,items
  from met;
  return jsonb_build_object('ok',true,'snapshot',stamp,'id_bcr',p_player,'opponent',p_opponent,
    'career',career,'opponent_career',other,'summary',summary,'matches',items);
end $$;

revoke all on function public.bcr_head_to_head_v1(text,text,integer,integer) from public,anon,authenticated;
grant execute on function public.bcr_head_to_head_v1(text,text,integer,integer) to anon,authenticated;
