-- 18 • Classement national Badminton Canada (étape 11). Une transaction après 17.
-- Collecte hebdomadaire du classement officiel publié sur badmintoncanada.tournamentsoftware.com
-- (permission d'accès automatisé confirmée par le propriétaire le 2026-12-15) et lecture publique pour l'app.
-- Même principe que les collecteurs existants : une version par lecture complète, l'ancienne version reste
-- publiée si une page manque ou si la structure change. Aucun cron n'est créé ici.
do $$ begin
  if to_regclass('bcr_stats.rankings_v1') is null
  then raise exception 'La migration 17 doit être installée avant 18' using errcode='55000'; end if;
  if to_regclass('bcr_sync.national') is not null
  then raise exception '18 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Collecte.
alter table bcr_sync.runs drop constraint runs_src_check,
  add constraint runs_src_check check(src in ('ca','qc','bc'));

-- Une ligne par entrée du classement : un joueur en simple, une paire en double (telle que publiée).
-- pos : ordre de la ligne dans la catégorie ; rank peut être égal pour deux entrées.
create table bcr_sync.national (
  batch bigint not null references bcr_sync.runs,
  edition int not null check(edition>0), week text not null check(week ~ '^[0-9]{1,2}-[0-9]{4}$'),
  board text not null check(board in ('MS','WS','MD','WD','XD')),
  pos int not null check(pos>0), rank int not null check(rank>0), previous_rank int check(previous_rank>0),
  names text[] not null check(cardinality(names) between 1 and 2),
  members text[] not null check(cardinality(members) between 0 and 2),
  points int not null check(points>=0), tournaments int not null check(tournaments>=0),
  clubs text[] not null,
  primary key(batch,board,pos)
);
alter table bcr_sync.national enable row level security;
revoke all on bcr_sync.national from public,anon,authenticated;

-- Lecture des lignes d'une page de catégorie. Structure attendue : 12 cellules, nom(s), numéro(s) de membre,
-- points, tournois, club(s). Une ligne d'une autre forme fait échouer la lecture (structure changée).
-- Expressions entièrement paresseuses : en PostgreSQL, le premier quantificateur fixe la gourmandise de tout le motif.
create function bcr_sync.national_rows(html text)
returns table(ord int,rank int,previous_rank int,names text[],members text[],points int,tournaments int,clubs text[])
language plpgsql immutable set search_path=pg_catalog,bcr_sync as $$
declare r text; c text[]; a text[]; i int:=0;
begin
  for r in select m[1] from regexp_matches(html,'<tr[^>]*?>(.*?)</tr>','gi') m loop
    continue when r !~ 'player\.aspx';
    select array_agg(x[2] order by o),array_agg(x[1] order by o) into c,a
      from regexp_matches(r,'<td([^>]*?)>(.*?)</td>','gi') with ordinality t(x,o);
    if cardinality(c)<>12 then raise exception 'BC row structure changed'; end if;
    i:=i+1; ord:=i;
    rank:=nullif(btrim(regexp_replace(c[4],'<[^>]*>','','g')),'')::int;
    previous_rank:=substring(a[5] from 'Previous rank: ([0-9]+)')::int;
    names:=array(select clean(m[1]) from regexp_matches(c[7],'player\.aspx[^"]*"[^>]*>([^<]*)</a>','g') with ordinality t(m,o) order by o);
    members:=array(select x from (select nullif(btrim(regexp_replace(s,'<[^>]*>','','g')),'') x,o
                  from regexp_split_to_table(c[9],'<br\s*/?>') with ordinality t(s,o)) y
                  where x is not null order by o);
    points:=btrim(regexp_replace(c[10],'<[^>]*>','','g'))::int;
    tournaments:=btrim(regexp_replace(c[11],'<[^>]*>','','g'))::int;
    clubs:=array(select clean(m[1]) from regexp_matches(c[12],'>([^<]+)</a>','g') with ordinality t(m,o) order by o);
    if rank is null or cardinality(names) not between 1 and 2 or cardinality(members)>2
      or exists(select from unnest(members) x where x !~ '^[A-Z]{2,3}[0-9]{1,12}$')
    then raise exception 'BC row content changed'; end if;
    return next;
  end loop;
end $$;

-- Point d'accès réseau unique (remplaçable dans les tests, jamais appelé par un client).
create function bcr_sync.national_get(url text) returns text language plpgsql
set search_path=pg_catalog,extensions as $$
declare rec extensions.http_response;
begin
  rec:=extensions.http_get(url);
  if rec.status is distinct from 200 or rec.content is null then raise exception 'BC HTTP %',rec.status; end if;
  return rec.content;
end $$;

-- Lecture complète de l'édition courante : page d'accueil du classement national (rid=22), puis les cinq
-- catégories, 100 lignes par page, une seconde entre deux pages. Même édition que la version publiée :
-- « unchanged » sans lire les catégories. Toute anomalie : « rejected », la version précédente reste publiée.
create function bcr_sync.refresh_national() returns bigint language plpgsql
set search_path=pg_catalog,bcr_sync as $$
declare
  base text:='https://badmintoncanada.tournamentsoftware.com/ranking/';
  html text; rid bigint; prev bigint; prev_ed int; old_n int; ed int; wk text; m text[];
  cat record; pg int; cap text[]; total int; got int; nr int;
begin
  if not pg_try_advisory_xact_lock(41567,hashtext('bc')) then raise exception 'already running'; end if;
  select version_id,n into prev,old_n from current_versions where src='bc';
  select edition into prev_ed from national where batch=prev limit 1;
  insert into runs(src,url) values('bc',base||'ranking.aspx?rid=22') returning id into rid;
  begin
    html:=national_get(base||'ranking.aspx?rid=22');
    m:=regexp_match(html,'dlPublication.*?<option selected="selected" value="([0-9]+)">([0-9]{1,2}-[0-9]{4})</option>','s');
    if m is null then raise exception 'BC edition absent'; end if;
    ed:=m[1]::int; wk:=m[2];
    if ed=prev_ed then raise sqlstate 'BCR01'; end if;
    if ed<prev_ed then raise exception 'BC edition older'; end if;
    for cat in select * from (values (151,'MS','Men''s singles'),(152,'WS','Women''s singles'),
        (153,'MD','Men''s doubles'),(154,'WD','Women''s doubles'),(155,'XD','Mixed doubles')) v(id,board,caption) loop
      pg:=1; total:=null;
      loop
        perform pg_sleep(1);
        html:=national_get(format('%scategory.aspx?id=%s&category=%s&C%sFOG=&p=%s&ps=100',base,ed,cat.id,cat.id,pg));
        if html !~ ('<caption>\s*'||cat.caption||'\s*</caption>') or html !~ 'Member ID' then
          raise exception 'BC header changed'; end if;
        cap:=regexp_match(html,'page_caption">Page ([0-9]+) of ([0-9]+) - ([0-9]+) results');
        if cap is null or cap[1]::int<>pg or cap[2]::int<>greatest(1,ceil(cap[3]::numeric/100))
          or (total is not null and total<>cap[3]::int) then raise exception 'BC pagination mismatch'; end if;
        total:=cap[3]::int;
        insert into national
        select rid,ed,wk,cat.board,(pg-1)*100+r.ord,r.rank,r.previous_rank,r.names,r.members,r.points,r.tournaments,r.clubs
        from national_rows(html) r;
        get diagnostics got=row_count;
        if got<>least(100,total-(pg-1)*100) then raise exception 'BC page incomplete'; end if;
        exit when pg=cap[2]::int;
        pg:=pg+1;
      end loop;
    end loop;
    select count(*) into nr from national where batch=rid;
    if nr=0 or nr<coalesce(old_n,0)*0.70 then raise exception 'BC incomplete feed'; end if;
    update runs set state='published',n=nr,version_id=rid where id=rid;
  exception when sqlstate 'BCR01' then
    update runs set state='unchanged',n=old_n,version_id=prev where id=rid;
  when others then
    -- Message d'origine conservé (erreur réseau ou de lecture) : aucune donnée personnelle n'y figure.
    update runs set state='rejected',reason=sqlstate||' '||left(sqlerrm,90) where id=rid;
  end;
  return rid;
end $$;
revoke all on all functions in schema bcr_sync from public,anon,authenticated;

-- 2. Lecture pour l'app. Liens vers les fiches BCR : numéro de membre identique ET même nom normalisé,
-- jamais le nom seul. Les numéros de membre ne sont jamais renvoyés.
create function bcr_app.national_current() returns bigint
language sql stable set search_path=pg_catalog as $$
  select version_id from bcr_sync.current_versions where src='bc'
$$;

create function bcr_app.national_players(n bcr_sync.national) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,
      'province',case when substring(mb from '^([A-Z]{2})') in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
        then substring(mb from '^([A-Z]{2})') end,
      'id_bcr',(select d.id_bcr from bcr_app.directory d where d.cle_interne='member|'||mb
        and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(x.name)))
    order by x.o),'[]')
  from unnest(n.names) with ordinality x(name,o)
  left join lateral (select n.members[x.o] mb) y on cardinality(n.members)=cardinality(n.names)
$$;

create function bcr_app.national_item(n bcr_sync.national) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('rank',n.rank,'previous_rank',n.previous_rank,
    'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
      when n.previous_rank<n.rank then 'down' else 'same' end,
    'points',n.points,'tournaments',n.tournaments,'clubs',to_jsonb(n.clubs),'players',bcr_app.national_players(n))
$$;

-- Fiches BCR présentes dans l'édition publiée, par liste (pour « Ma position »).
create function bcr_app.national_positions(p_player text) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select coalesce(jsonb_agg(jsonb_build_object('board',n.board,'rank',n.rank,'previous_rank',n.previous_rank,
      'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
        when n.previous_rank<n.rank then 'down' else 'same' end,
      'points',n.points,'week',n.week) order by n.board),'[]')
  from bcr_sync.national n
  join bcr_app.directory d on d.id_bcr=p_player
  where n.batch=bcr_app.national_current() and cardinality(n.members)=cardinality(n.names)
    and exists(select from unnest(n.members,n.names) u(mb,nm)
      where d.cle_interne='member|'||u.mb and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(u.nm))
$$;

-- Lecture publique (invités compris). p_province : entrées dont au moins un joueur porte un numéro de cette
-- province ; le rang reste le rang national publié.
create function public.bcr_national_rankings_v1(p_board text,p_province text default null,
  p_limit int default 50,p_offset int default 0,p_edition int default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare cur bigint:=bcr_app.national_current(); ed int; wk text; at timestamptz; total int; items jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD')
    or (p_province is not null and p_province not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT'))
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000
    or (p_offset>0 and p_edition is null) then return bcr_app.ranking_error('invalid_input'); end if;
  select edition,week into ed,wk from bcr_sync.national where batch=cur limit 1;
  select at_utc into at from bcr_sync.runs where id=cur;
  if p_edition is not null and p_edition is distinct from ed then return bcr_app.ranking_error('conflict'); end if;
  select count(*) into total from bcr_sync.national n where n.batch=cur and n.board=p_board
    and (p_province is null or exists(select from unnest(n.members) mb where mb like p_province||'%'));
  select coalesce(jsonb_agg(x.item order by x.pos),'[]') into items from (
    select bcr_app.national_item(n) item,n.pos from bcr_sync.national n
    where n.batch=cur and n.board=p_board
      and (p_province is null or exists(select from unnest(n.members) mb where mb like p_province||'%'))
    order by n.pos limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'source','Badminton Canada','edition',ed,'week',wk,'collected_at',at,
    'board',p_board,'province',p_province,'total',total,'items',items,
    'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
end $$;

-- « Ma position » : ajoute les rangs du classement national publié. Le reste est inchangé (17).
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

-- 3. Privilèges.
revoke all on function bcr_app.national_current(),bcr_app.national_players(bcr_sync.national),
  bcr_app.national_item(bcr_sync.national),bcr_app.national_positions(text),
  public.bcr_national_rankings_v1(text,text,int,int,int) from public,anon,authenticated,service_role;
grant execute on function public.bcr_national_rankings_v1(text,text,int,int,int) to anon,authenticated;
