-- 44 • Le Journal BCR mensuel (groupe E de TASKS.md), version 1. Une transaction après 11, 13, 29, 37 et 38.
-- Demande du propriétaire (2026-12-17, puis 2026-12-20 : « faisons le journal et pouvoir l'éditer sur le site admin »).
--  1. Une édition par mois. Elle paraît par défaut le 1er du mois suivant à 19 h (heure de Montréal).
--  2. Le contenu est généré à partir des données validées, puis figé dans l'édition : classements (élite Canada,
--     meneurs par province et par catégorie d'âge), mentions (joueur le plus actif, plus longue série de victoires,
--     match le plus serré, plus grande progression de cote, retour du mois, premières victoires, premiers titres,
--     titres du mois) et moments forts publiés du mois.
--  3. L'administrateur (session 2FA) relit et édite : titre, introduction, couverture (joueur et moment fort),
--     légendes, éléments masqués, date de parution. Chaque modification est versionnée et journalisée.
--  4. États : brouillon, programmée, retirée. Une édition programmée paraît seule à l'heure prévue (aucun cron).
--  5. Lectures publiques : accueil (compte à rebours et dernière parution), édition, archive, éditions où un joueur
--     paraît (trophée du profil), « Ton mois en chiffres » pour chaque joueur, même absent du journal public.
-- Pas encore : notifications de parution et « Tu es dans le Journal » (nouvelle catégorie et tâche planifiée à
-- valider), votes du public, commandites, cartes Story (dessinées par l'app).
-- Aucun cron, fournisseur ni coût.
-- Staging : installée le 2026-12-20 en deux temps, `bcr_journal_v1` puis `bcr_journal_v1_rankings` (classements en une
-- requête : 8,3 s → 0,36 s, contenu identique). Ce fichier est l'état final, en une transaction.
do $$ begin
  if to_regprocedure('public.bcr_rankings_v1(text,text,text,text,integer,integer,timestamp with time zone)') is null
     or to_regprocedure('bcr_app.highlight_visible(uuid)') is null or to_regprocedure('bcr_app.highlight_card(uuid)') is null
     or to_regprocedure('bcr_app.ranking_headline(jsonb,jsonb)') is null or to_regprocedure('bcr_app.round_info(text)') is null or to_regprocedure('bcr_app.usage_admin()') is null
     or to_regclass('bcr_stats.ratings_v2') is null or to_regclass('bcr_stats.rankings_v1') is null
  then raise exception 'Les migrations 11, 13, 29, 37 et 38 doivent être installées avant 44' using errcode='55000'; end if;
  if to_regclass('bcr_app.journal_editions') is not null
  then raise exception '44 est déjà installée' using errcode='55000'; end if;
end $$;

create table bcr_app.journal_editions (
  edition_id uuid primary key default gen_random_uuid(),
  month date not null unique check (month=date_trunc('month',month)::date and month>='2025-01-01'),
  state text not null default 'draft' check (state in ('draft','scheduled','withdrawn')),
  publish_at timestamptz not null,
  title_fr text not null check (length(btrim(title_fr)) between 1 and 80),
  title_en text check (length(btrim(title_en)) between 1 and 80),
  intro_fr text check (length(btrim(intro_fr)) between 1 and 600),
  intro_en text check (length(btrim(intro_en)) between 1 and 600),
  cover_player text,
  cover_clip uuid,
  cover_caption_fr text check (length(btrim(cover_caption_fr)) between 1 and 160),
  cover_caption_en text check (length(btrim(cover_caption_en)) between 1 and 160),
  content jsonb not null default '{}' check (jsonb_typeof(content)='object'),
  hidden text[] not null default '{}' check (cardinality(hidden)<=500),
  captions jsonb not null default '{}' check (jsonb_typeof(captions)='object'),
  generated_at timestamptz,
  revision integer not null default 1 check (revision>0),
  created_by uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  updated_by uuid not null,
  updated_at timestamptz not null default statement_timestamp(),
  scheduled_at timestamptz,
  withdrawn_at timestamptz,
  check (state<>'scheduled' or scheduled_at is not null),
  check (state<>'withdrawn' or withdrawn_at is not null)
);
create index journal_live on bcr_app.journal_editions(publish_at) where state='scheduled';
alter table bcr_app.journal_editions enable row level security;

create table bcr_app.journal_log (
  entry_id bigint generated always as identity primary key,
  edition_id uuid not null references bcr_app.journal_editions on delete cascade,
  actor_id uuid not null,
  action text not null check (action in ('generate','regenerate','save','schedule','unschedule','withdraw','restore')),
  revision integer not null,
  detail jsonb not null default '{}',
  at timestamptz not null default statement_timestamp()
);
create index journal_log_edition on bcr_app.journal_log(edition_id,entry_id desc);
alter table bcr_app.journal_log enable row level security;
revoke all on bcr_app.journal_editions,bcr_app.journal_log from public,anon,authenticated,service_role;

create function bcr_app.journal_error(k text,field text default null) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('not_found','Édition introuvable ou pas encore parue.','Edition not found or not yet published.'),
    ('conflict','L''édition a été modifiée entre-temps. Recharge-la.','The edition changed meanwhile. Reload it.'),
    ('invalid_field','Vérifie le champ indiqué.','Check the field indicated.'),
    ('state_denied','Cette action n''est pas possible dans l''état actuel de l''édition.','This action is not possible in the edition''s current state.'),
    ('month_open','Le mois n''est pas terminé : programme la parution après sa fin.','The month is not over: schedule publication after it ends.'),
    ('empty_edition','Génère le contenu avant de programmer l''édition.','Generate the content before scheduling the edition.'),
    ('player_unavailable','Fiche introuvable ou masquée.','Profile not found or hidden.'),
    ('clip_unavailable','Moment fort introuvable ou non publié.','Highlight not found or not published.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e))
    ||case when field is null then '{}'::jsonb else jsonb_build_object('field',field) end;
end $$;

-- Heure de parution par défaut : le 1er du mois suivant, 19 h à Montréal.
create function bcr_app.journal_default_publish(p_month date) returns timestamptz
language sql stable set search_path=pg_catalog as $$
  select ((p_month+interval '1 month')::date+time '19:00') at time zone 'America/Toronto' $$;

create function bcr_app.journal_month_name(p_month date) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select jsonb_build_object(
    'fr',(array['janvier','février','mars','avril','mai','juin','juillet','août','septembre','octobre','novembre','décembre'])
      [extract(month from p_month)::int]||' '||extract(year from p_month)::int,
    'en',(array['January','February','March','April','May','June','July','August','September','October','November','December'])
      [extract(month from p_month)::int]||' '||extract(year from p_month)::int) $$;

-- Une édition est parue quand elle est programmée et que son heure est passée.
create function bcr_app.journal_published(e bcr_app.journal_editions) returns boolean
language sql stable set search_path=pg_catalog as $$
  select e.state='scheduled' and e.publish_at<=statement_timestamp() $$;

create function bcr_app.journal_person(p_player text) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom) from bcr_app.directory d where d.id_bcr=p_player $$;

-- Rencontres validées du mois (dates de Montréal), avec l'ordre du tour pour départager une même journée.
create function bcr_app.journal_month_matches(p_month date) returns table(
  tournoi uuid,jour date,rencontre text,draw text,round_label text,round_order int,games jsonb,roster jsonb,a_won boolean)
language sql stable set search_path=pg_catalog as $$
  with m as materialized (
    select s.tournoi,s.jour,s.rencontre,min(s.discipline) draw,min(s.games::text)::jsonb games,
      min(s.roster::text)::jsonb roster,bool_or(s.won) filter (where s.side='A') a_won
    from bcr_stats.seats_v1 s
    where s.jour>=p_month and s.jour<(p_month+interval '1 month')::date
    group by s.tournoi,s.jour,s.rencontre),
  o as (
    select distinct on (o.tid,o.j,o.ref) o.tid,o.j,'off-'||o.ref rencontre,o.detail->>'tour' tour
    from bcr_actif.observations o
    where o.j>=p_month and o.j<(p_month+interval '1 month')::date
    order by o.tid,o.j,o.ref,o.recu desc)
  select m.tournoi,m.jour,m.rencontre,m.draw,o.tour,coalesce((bcr_app.round_info(o.tour)->>'order')::int,900),
    m.games,m.roster,m.a_won
  from m left join o on o.tid=m.tournoi and o.j=m.jour and o.rencontre=m.rencontre $$;

-- Classements figés pour le journal, en une seule requête (même contenu que bcr_rankings_v1, sans la carte de
-- division) : élite Canada (10 premiers), meneurs par province et par catégorie d'âge (3 premiers).
create function bcr_app.journal_rankings() returns jsonb
language sql stable set search_path=pg_catalog as $$
  with boards(b,o) as (values ('MS',1),('WS',2),('MD',3),('WD',4),('XD',5)),
  wanted(b,o,scope,area,age,lim) as (
    select b,o,'canada','','',10 from boards
    union all select b,o,'province',p,'',3 from boards,
      (select distinct province p from bcr_stats.ranking_players_v1 where province ~ '^[A-Z]{2}$') pr
    union all select b,o,'canada','',a,3 from boards,(values ('U13'),('U15'),('U17'),('U19')) g(a)),
  top as (
    select w.b,w.o,w.scope,w.area,w.age,r.rank,r.previous_rank,r.player,r.partner,
      (select jsonb_agg(jsonb_build_object('id_bcr',x.p,'name',g.nom) order by g.nom collate "C",x.p collate "C")
         from unnest(array[r.player,r.partner]) x(p) left join bcr_actif.registre g on g.id_bcr=x.p where x.p is not null) players,
      (select province from bcr_stats.ranking_players_v1 where player=r.player) prov1,
      (select province from bcr_stats.ranking_players_v1 where player=r.partner) prov2
    from wanted w join bcr_stats.rankings_v1 r on r.board=w.b and r.scope=w.scope and r.area=w.area and r.age=w.age and r.rank<=w.lim),
  tot as (select r.board,r.scope,r.area,r.age,count(*) total from bcr_stats.rankings_v1 r
    join wanted w on r.board=w.b and r.scope=w.scope and r.area=w.area and r.age=w.age group by 1,2,3,4),
  lists as (
    select t.b,t.o,t.scope,t.area,t.age,jsonb_build_object(
      'id','ranking:'||t.scope||':'||coalesce(nullif(t.area,''),'-')||':'||coalesce(nullif(t.age,''),'all')||':'||t.b,
      'board',t.b,'scope',t.scope,'area',nullif(t.area,''),'age',nullif(t.age,''),
      'as_of',(select as_of from bcr_stats.rankings_state_v1 where singleton),
      'total',(select total from tot where tot.board=t.b and tot.scope=t.scope and tot.area=t.area and tot.age=t.age),
      'board_name',bcr_app.ranking_board_name(t.b),'place',bcr_app.ranking_place(nullif(t.area,'')),
      'items',jsonb_agg(jsonb_build_object('rank',t.rank,
        'name',case when t.partner is null then t.players->0->>'name' else (t.players->0->>'name')||' / '||(t.players->1->>'name') end,
        'id_bcr',case when t.partner is null then t.player else t.players->0->>'id_bcr' end,'players',t.players,
        'province',case when t.partner is null then t.prov1 when t.prov1=t.prov2 then t.prov1 end,
        'movement',case when t.previous_rank is null then 'new' when t.previous_rank>t.rank then 'up'
          when t.previous_rank<t.rank then 'down' else 'same' end,
        'previous_rank',t.previous_rank) order by t.rank)) l
    from top t group by t.b,t.o,t.scope,t.area,t.age)
  select jsonb_build_object(
    'elite',coalesce((select jsonb_agg(l order by o) from lists where scope='canada' and age=''),'[]'),
    'provinces',coalesce((select jsonb_agg(jsonb_build_object('area',area,'place',bcr_app.ranking_place(area),'lists',ls) order by area)
       from (select area,jsonb_agg(l order by o) ls from lists where scope='province' group by area) q),'[]'),
    'ages',coalesce((select jsonb_agg(jsonb_build_object('age',age,'lists',ls) order by age)
       from (select age,jsonb_agg(l order by o) ls from lists where scope='canada' and age<>'' group by age) q),'[]')) $$;

-- Mentions du mois, calculées sur les matchs validés et les cotes publiées. Joueurs du répertoire public seulement.
create function bcr_app.journal_mentions(p_month date) returns jsonb
language plpgsql volatile set search_path=pg_catalog as $$
declare month_end date:=(p_month+interval '1 month')::date; result jsonb:='[]';
begin
  create temporary table if not exists journal_mm(tournoi uuid,jour date,rencontre text,draw text,round_label text,
    round_order int,games jsonb,roster jsonb,a_won boolean) on commit drop;
  truncate journal_mm;
  insert into journal_mm select * from bcr_app.journal_month_matches(p_month);
  create temporary table if not exists journal_seat(player text,tournoi uuid,jour date,rencontre text,draw text,
    round_label text,round_order int,won boolean) on commit drop;
  truncate journal_seat;
  insert into journal_seat
    select r.id,m.tournoi,m.jour,m.rencontre,m.draw,m.round_label,m.round_order,
      (r.i<=jsonb_array_length(m.roster)/2)=m.a_won
    from journal_mm m cross join lateral jsonb_array_elements_text(m.roster) with ordinality r(id,i)
    where exists(select from bcr_app.directory d where d.id_bcr=r.id);

  -- 1. Joueur le plus actif.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:most_active:'||n,'type','most_active',
      'title',jsonb_build_object('fr','Joueur le plus actif','en','Most active player'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',c,
      'detail',jsonb_build_object('fr',c||' matchs, '||w||' victoires','en',c||' matches, '||w||' wins')) order by n)
    from (select player,count(*) c,count(*) filter (where won) w,row_number() over (order by count(*) desc,
        count(*) filter (where won) desc,player) n from journal_seat group by player) x where n<=3),'[]');

  -- 2. Plus longue série de victoires dans le mois (ordre : jour, tour, rencontre).
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:win_streak:'||n,'type','win_streak',
      'title',jsonb_build_object('fr','Plus longue série de victoires','en','Longest winning streak'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',len,
      'detail',jsonb_build_object('fr',len||' victoires de suite','en',len||' wins in a row')) order by n)
    from (select player,len,row_number() over (order by len desc,player) n from (
      select player,max(len) len from (
        select player,count(*) len from (
          select player,won,sum(case when won then 0 else 1 end) over (partition by player order by jour,round_order,rencontre) grp
          from journal_seat) s where won group by player,grp) t group by player) u where len>=3) x where n<=3),'[]');

  -- 3. Match le plus serré : trois manches, plus petit écart total de points.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:closest_match:'||n,'type','closest_match',
      'title',jsonb_build_object('fr','Match le plus serré','en','Closest match'),'rank',n,
      'players',players,'value',gap,'games',games,'winner',winner,
      'match',jsonb_build_object('event',tournoi,'day',jour,'match',rencontre,'draw',draw,
        'event_title',bcr_app.event_title(tournoi)),
      'detail',jsonb_build_object('fr',(select string_agg((g->>0)||'-'||(g->>1),', ') from jsonb_array_elements(games) g)||' · '||draw,
        'en',(select string_agg((g->>0)||'-'||(g->>1),', ') from jsonb_array_elements(games) g)||' · '||draw)) order by n)
    from (select m.*,case when a_won then 'A' else 'B' end winner,
        (select sum(abs((g->>0)::int-(g->>1)::int)) from jsonb_array_elements(m.games) g) gap,
        (select jsonb_agg(bcr_app.journal_person(r) order by i) from jsonb_array_elements_text(m.roster) with ordinality q(r,i)) players,
        row_number() over (order by (select sum(abs((g->>0)::int-(g->>1)::int)) from jsonb_array_elements(m.games) g),
          (select sum((g->>0)::int+(g->>1)::int) from jsonb_array_elements(m.games) g) desc,m.jour,m.rencontre) n
      from journal_mm m where jsonb_array_length(m.games)=3
        and not exists(select from jsonb_array_elements_text(m.roster) r
          where not exists(select from bcr_app.directory d where d.id_bcr=r))) x where n<=1),'[]');

  -- 4. Plus grande progression de cote (fin du mois contre fin du mois précédent, cote non provisoire).
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:rating_gain:'||n,'type','rating_gain',
      'title',jsonb_build_object('fr','Plus grande progression','en','Biggest progress'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',round(gain),'pool',pool,
      'detail',jsonb_build_object('fr','+'||round(gain)||' ('||case pool when 'singles' then 'simple' when 'doubles' then 'double' else 'mixte' end||', '||round(after_r)||')',
        'en','+'||round(gain)||' ('||pool||', '||round(after_r)||')')) order by n)
    from (select player,pool,after_r,after_r-before_r gain,row_number() over (order by after_r-before_r desc,player) n from (
      select a.player,a.pool,a.rating after_r,
        (select b.rating from bcr_stats.ratings_v2 b where b.player=a.player and b.pool=a.pool and b.period_start<p_month
          order by b.period_start desc limit 1) before_r
      from (select distinct on (player,pool) player,pool,rating,total from bcr_stats.ratings_v2
            where period_start<month_end order by player,pool,period_start desc) a
      where a.total>=15 and exists(select from bcr_app.directory d where d.id_bcr=a.player)
        and exists(select from journal_seat s where s.player=a.player)) t
      where before_r is not null and after_r>before_r) x where n<=3),'[]');

  -- 5. Retour du mois : une victoire ce mois après au moins 180 jours sans match.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:comeback:'||n,'type','comeback',
      'title',jsonb_build_object('fr','Retour du mois','en','Comeback of the month'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',gap_days,
      'detail',jsonb_build_object('fr','De retour après '||gap_days||' jours','en','Back after '||gap_days||' days')) order by n)
    from (select player,gap_days,row_number() over (order by gap_days desc,player) n from (
      select f.player,f.first_day-(select max(s.jour) from bcr_stats.seats_v1 s where s.player=f.player and s.jour<p_month) gap_days
      from (select player,min(jour) first_day from journal_seat group by player having bool_or(won)) f) t
      where gap_days>=180) x where n<=5),'[]');

  -- 6. Premières victoires : première victoire validée de toute la carrière BCR.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:first_win:'||n,'type','first_win',
      'title',jsonb_build_object('fr','Première victoire','en','First win'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',null,
      'detail',jsonb_build_object('fr','Le '||to_char(d,'YYYY-MM-DD'),'en','On '||to_char(d,'YYYY-MM-DD'))) order by n)
    from (select player,d,row_number() over (order by d,player) n from (
      select s.player,min(s.jour) d from journal_seat s where s.won
        and not exists(select from bcr_stats.seats_v1 o where o.player=s.player and o.won and o.jour<p_month)
      group by s.player) t) x where n<=12),'[]');

  -- 7. Premier titre : finale du tableau principal gagnée, jamais auparavant.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:first_title:'||n,'type','first_title',
      'title',jsonb_build_object('fr','Premier titre','en','First title'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',null,
      'detail',jsonb_build_object('fr',draw||' · '||coalesce(bcr_app.event_title(tournoi),''),'en',draw||' · '||coalesce(bcr_app.event_title(tournoi),''))) order by n)
    from (select distinct on (s.player) s.player,s.draw,s.tournoi,s.jour,row_number() over (order by s.jour,s.player) n
      from journal_seat s where s.won and lower(btrim(coalesce(s.round_label,'')))='final'
        and not exists(select from bcr_stats.seats_v1 o
          join bcr_actif.observations ob on ob.tid=o.tournoi and ob.j=o.jour and ob.ref=substr(o.rencontre,5)
          where o.player=s.player and o.won and o.jour<p_month and lower(btrim(coalesce(ob.detail->>'tour','')))='final')
      order by s.player,s.jour) x where n<=12),'[]');

  -- 8. Titres du mois : le plus de finales gagnées.
  result:=result||coalesce((select jsonb_agg(jsonb_build_object('id','mention:most_titles:'||n,'type','most_titles',
      'title',jsonb_build_object('fr','Le plus de titres','en','Most titles'),'rank',n,
      'players',jsonb_build_array(bcr_app.journal_person(player)),'value',c,
      'detail',jsonb_build_object('fr',c||' titres','en',c||' titles')) order by n)
    from (select player,count(*) c,row_number() over (order by count(*) desc,player) n from journal_seat
      where won and lower(btrim(coalesce(round_label,'')))='final' group by player having count(*)>=2) x where n<=3),'[]');
  return result;
end $$;

-- Moments forts publiés du mois.
create function bcr_app.journal_highlights(p_month date) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select coalesce(jsonb_agg(jsonb_build_object('id','highlight:'||h.clip_id,'clip',bcr_app.highlight_card(h.clip_id))
    order by h.approved_at desc nulls last,h.clip_id),'[]')
  from (select clip_id,approved_at from bcr_app.highlights
        where match_day>=p_month and match_day<(p_month+interval '1 month')::date and bcr_app.highlight_visible(clip_id)
        order by approved_at desc nulls last limit 12) h $$;

create function bcr_app.journal_generate_content(p_month date) returns jsonb
language sql volatile set search_path=pg_catalog as $$
  select jsonb_build_object('month',p_month,'generated_at',statement_timestamp(),
    'matches',(select count(distinct (tournoi,jour,rencontre)) from bcr_stats.seats_v1
      where jour>=p_month and jour<(p_month+interval '1 month')::date),
    'rankings',bcr_app.journal_rankings(),
    'mentions',bcr_app.journal_mentions(p_month),
    'highlights',bcr_app.journal_highlights(p_month)) $$;

-- Retire du contenu les éléments masqués et applique les légendes de l'administrateur.
create function bcr_app.journal_visible(e bcr_app.journal_editions) returns jsonb
language sql stable set search_path=pg_catalog as $$
  with c as (select e.content c)
  select jsonb_build_object(
    'month',e.month,'month_name',bcr_app.journal_month_name(e.month),
    'title',jsonb_build_object('fr',e.title_fr,'en',coalesce(e.title_en,e.title_fr)),
    'intro',case when e.intro_fr is null then null else jsonb_build_object('fr',e.intro_fr,'en',coalesce(e.intro_en,e.intro_fr)) end,
    'publish_at',e.publish_at,'matches',c->'matches',
    'cover',case when e.cover_player is null and e.cover_clip is null then null else jsonb_build_object(
      'player',bcr_app.journal_person(e.cover_player),
      'clip',case when e.cover_clip is not null and bcr_app.highlight_visible(e.cover_clip) then bcr_app.highlight_card(e.cover_clip) end,
      'caption',case when e.cover_caption_fr is null then null
        else jsonb_build_object('fr',e.cover_caption_fr,'en',coalesce(e.cover_caption_en,e.cover_caption_fr)) end) end,
    'rankings',jsonb_build_object(
      'elite',coalesce((select jsonb_agg(l order by o) from jsonb_array_elements(c->'rankings'->'elite') with ordinality x(l,o)
        where not (l->>'id')=any(e.hidden)),'[]'),
      'provinces',coalesce((select jsonb_agg(p||jsonb_build_object('lists',ls) order by o) from jsonb_array_elements(c->'rankings'->'provinces') with ordinality x(p,o),
        lateral (select jsonb_agg(l order by k) ls from jsonb_array_elements(p->'lists') with ordinality y(l,k) where not (l->>'id')=any(e.hidden)) z
        where ls is not null),'[]'),
      'ages',coalesce((select jsonb_agg(p||jsonb_build_object('lists',ls) order by o) from jsonb_array_elements(c->'rankings'->'ages') with ordinality x(p,o),
        lateral (select jsonb_agg(l order by k) ls from jsonb_array_elements(p->'lists') with ordinality y(l,k) where not (l->>'id')=any(e.hidden)) z
        where ls is not null),'[]')),
    'mentions',coalesce((select jsonb_agg(m||case when e.captions ? (m->>'id') then jsonb_build_object('caption',e.captions->(m->>'id')) else '{}' end order by o)
      from jsonb_array_elements(c->'mentions') with ordinality x(m,o)
      where not (m->>'id')=any(e.hidden)
        and not exists(select from jsonb_array_elements(m->'players') p where p='null'::jsonb
          or not exists(select from bcr_app.directory d where d.id_bcr=p->>'id_bcr'))),'[]'),
    'highlights',coalesce((select jsonb_agg(h||case when e.captions ? (h->>'id') then jsonb_build_object('caption',e.captions->(h->>'id')) else '{}' end order by o)
      from jsonb_array_elements(c->'highlights') with ordinality x(h,o)
      where not (h->>'id')=any(e.hidden) and bcr_app.highlight_visible(substr(h->>'id',11)::uuid)),'[]'))
  from c $$;

create function bcr_app.journal_admin_json(e bcr_app.journal_editions) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',e.edition_id,'month',e.month,'month_name',bcr_app.journal_month_name(e.month),
    'state',e.state,'published',bcr_app.journal_published(e),'publish_at',e.publish_at,
    'title_fr',e.title_fr,'title_en',e.title_en,'intro_fr',e.intro_fr,'intro_en',e.intro_en,
    'cover',jsonb_build_object('player',e.cover_player,'player_name',bcr_app.journal_person(e.cover_player)->'name',
      'clip',e.cover_clip,'caption_fr',e.cover_caption_fr,'caption_en',e.cover_caption_en),
    'hidden',to_jsonb(e.hidden),'captions',e.captions,'generated_at',e.generated_at,'revision',e.revision,
    'updated_at',e.updated_at,'scheduled_at',e.scheduled_at,'withdrawn_at',e.withdrawn_at,
    'counts',jsonb_build_object('mentions',jsonb_array_length(coalesce(e.content->'mentions','[]')),
      'highlights',jsonb_array_length(coalesce(e.content->'highlights','[]')),'matches',e.content->'matches')) $$;

create function bcr_app.journal_log_write(p_edition uuid,p_actor uuid,p_action text,p_revision int,p_detail jsonb default '{}')
returns void language sql set search_path=pg_catalog as $$
  insert into bcr_app.journal_log(edition_id,actor_id,action,revision,detail) values(p_edition,p_actor,p_action,p_revision,p_detail) $$;

-- ===== Administration (session 2FA) =====

create function public.bcr_admin_journal_v1(p_limit integer default 24,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.journal_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'total',(select count(*) from bcr_app.journal_editions),
    'items',coalesce((select jsonb_agg(bcr_app.journal_admin_json(e) order by e.month desc)
      from (select * from bcr_app.journal_editions order by month desc limit p_limit offset p_offset) e),'[]'),
    'suggested_month',(select m from (select (date_trunc('month',statement_timestamp() at time zone 'America/Toronto')
        -interval '1 month')::date m) x where not exists(select from bcr_app.journal_editions j where j.month=x.m)));
end $$;

-- Crée le brouillon d'un mois, ou régénère le contenu d'un brouillon (titre, couverture et légendes conservés).
create function public.bcr_admin_journal_generate_v1(p_month date,p_revision integer default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; e bcr_app.journal_editions; today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  fresh jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  actor:=bcr_app.session_user_id();
  if p_month is null or p_month<>date_trunc('month',p_month)::date or p_month<'2025-01-01' or p_month>today
    then return bcr_app.journal_error('invalid_field','month'); end if;
  perform pg_advisory_xact_lock(hashtext('bcr-journal'),extract(epoch from p_month)::int);
  select * into e from bcr_app.journal_editions where month=p_month for update;
  if found then
    if p_revision is distinct from e.revision then return bcr_app.journal_error('conflict'); end if;
    if e.state<>'draft' then return bcr_app.journal_error('state_denied'); end if;
  end if;
  fresh:=bcr_app.journal_generate_content(p_month);
  if e.edition_id is null then
    insert into bcr_app.journal_editions(month,publish_at,title_fr,title_en,content,generated_at,created_by,updated_by)
    values(p_month,bcr_app.journal_default_publish(p_month),
      'Le Journal BCR · '||(bcr_app.journal_month_name(p_month)->>'fr'),
      'The BCR Journal · '||(bcr_app.journal_month_name(p_month)->>'en'),fresh,statement_timestamp(),actor,actor)
    returning * into e;
    perform bcr_app.journal_log_write(e.edition_id,actor,'generate',e.revision);
  else
    update bcr_app.journal_editions set content=fresh,generated_at=statement_timestamp(),revision=revision+1,
      updated_by=actor,updated_at=statement_timestamp() where edition_id=e.edition_id returning * into e;
    perform bcr_app.journal_log_write(e.edition_id,actor,'regenerate',e.revision);
  end if;
  return jsonb_build_object('ok',true,'edition',bcr_app.journal_admin_json(e));
end $$;

-- Lecture complète pour l'éditeur : contenu brut (avec ses identifiants) et aperçu tel que les lecteurs le verront.
create function public.bcr_admin_journal_get_v1(p_edition uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare e bcr_app.journal_editions;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  select * into e from bcr_app.journal_editions where edition_id=p_edition;
  if not found then return bcr_app.journal_error('not_found'); end if;
  return jsonb_build_object('ok',true,'edition',bcr_app.journal_admin_json(e),'content',e.content,
    'preview',bcr_app.journal_visible(e));
end $$;

-- Modification partielle : seules les clés présentes changent. Une édition parue ne se modifie plus (la retirer).
create function public.bcr_admin_journal_save_v1(p_edition uuid,p_revision integer,p_patch jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; e bcr_app.journal_editions; k text; v jsonb; t text; ids text[]; pub timestamptz;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  actor:=bcr_app.session_user_id();
  if p_edition is null or p_revision is null or p_patch is null or jsonb_typeof(p_patch)<>'object'
    or length(p_patch::text)>20000 then return bcr_app.journal_error('invalid_input'); end if;
  select * into e from bcr_app.journal_editions where edition_id=p_edition for update;
  if not found then return bcr_app.journal_error('not_found'); end if;
  if e.revision<>p_revision then return bcr_app.journal_error('conflict'); end if;
  if e.state='withdrawn' or bcr_app.journal_published(e) then return bcr_app.journal_error('state_denied'); end if;
  for k,v in select * from jsonb_each(p_patch) loop
    if k in ('title_fr','title_en','intro_fr','intro_en','cover_caption_fr','cover_caption_en') then
      if jsonb_typeof(v) not in ('string','null') then return bcr_app.journal_error('invalid_field',k); end if;
      t:=nullif(btrim(v#>>'{}'),'');
      if t ~ '[[:cntrl:]]' and k not like 'intro%' then return bcr_app.journal_error('invalid_field',k); end if;
      if k='title_fr' and t is null then return bcr_app.journal_error('invalid_field',k); end if;
      if t is not null and length(t)>(case when k like 'intro%' then 600 when k like 'title%' then 80 else 160 end)
        then return bcr_app.journal_error('invalid_field',k); end if;
      case k when 'title_fr' then e.title_fr:=t; when 'title_en' then e.title_en:=t; when 'intro_fr' then e.intro_fr:=t;
        when 'intro_en' then e.intro_en:=t; when 'cover_caption_fr' then e.cover_caption_fr:=t; else e.cover_caption_en:=t; end case;
    elsif k='cover_player' then
      if jsonb_typeof(v)='null' then e.cover_player:=null;
      elsif jsonb_typeof(v)<>'string' or bcr_app.journal_person(v#>>'{}') is null then return bcr_app.journal_error('player_unavailable',k);
      else e.cover_player:=v#>>'{}'; end if;
    elsif k='cover_clip' then
      if jsonb_typeof(v)='null' then e.cover_clip:=null;
      elsif jsonb_typeof(v)<>'string' or (v#>>'{}')!~'^[0-9a-f-]{36}$' or not bcr_app.highlight_visible((v#>>'{}')::uuid)
        then return bcr_app.journal_error('clip_unavailable',k);
      else e.cover_clip:=(v#>>'{}')::uuid; end if;
    elsif k='publish_at' then
      begin pub:=(v#>>'{}')::timestamptz; exception when others then return bcr_app.journal_error('invalid_field',k); end;
      if pub is null or pub<((e.month+interval '1 month')::date::timestamp at time zone 'America/Toronto')
        or pub>statement_timestamp()+interval '400 days' then return bcr_app.journal_error('invalid_field',k); end if;
      e.publish_at:=pub;
    elsif k='hidden' then
      if jsonb_typeof(v)<>'array' or jsonb_array_length(v)>500
        or exists(select from jsonb_array_elements(v) x where jsonb_typeof(x)<>'string' or length(x#>>'{}') not between 1 and 120)
        then return bcr_app.journal_error('invalid_field',k); end if;
      select coalesce(array_agg(distinct x),'{}') into ids from jsonb_array_elements_text(v) x;
      e.hidden:=ids;
    elsif k='captions' then
      if jsonb_typeof(v)<>'object' or (select count(*) from jsonb_object_keys(v))>200
        or exists(select from jsonb_each(v) c where length(c.key) not between 1 and 120 or jsonb_typeof(c.value)<>'object'
          or exists(select from jsonb_each(c.value) l where l.key not in ('fr','en') or jsonb_typeof(l.value)<>'string'
            or length(btrim(l.value#>>'{}')) not between 1 and 280 or (l.value#>>'{}') ~ '[[:cntrl:]]')
          or not c.value ? 'fr')
        then return bcr_app.journal_error('invalid_field',k); end if;
      e.captions:=v;
    else return bcr_app.journal_error('invalid_field',k);
    end if;
  end loop;
  update bcr_app.journal_editions set title_fr=e.title_fr,title_en=e.title_en,intro_fr=e.intro_fr,intro_en=e.intro_en,
    cover_player=e.cover_player,cover_clip=e.cover_clip,cover_caption_fr=e.cover_caption_fr,cover_caption_en=e.cover_caption_en,
    publish_at=e.publish_at,hidden=e.hidden,captions=e.captions,revision=revision+1,updated_by=actor,updated_at=statement_timestamp()
    where edition_id=e.edition_id returning * into e;
  perform bcr_app.journal_log_write(e.edition_id,actor,'save',e.revision,jsonb_build_object('fields',
    (select jsonb_agg(k2 order by k2) from jsonb_object_keys(p_patch) k2)));
  return jsonb_build_object('ok',true,'edition',bcr_app.journal_admin_json(e));
end $$;

-- schedule (brouillon → programmée), unschedule (avant parution), withdraw (programmée ou parue), restore (→ brouillon).
create function public.bcr_admin_journal_state_v1(p_edition uuid,p_revision integer,p_action text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; e bcr_app.journal_editions;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  actor:=bcr_app.session_user_id();
  if p_edition is null or p_revision is null or p_action not in ('schedule','unschedule','withdraw','restore')
    then return bcr_app.journal_error('invalid_input'); end if;
  select * into e from bcr_app.journal_editions where edition_id=p_edition for update;
  if not found then return bcr_app.journal_error('not_found'); end if;
  if e.revision<>p_revision then return bcr_app.journal_error('conflict'); end if;
  if p_action='schedule' then
    if e.state<>'draft' then return bcr_app.journal_error('state_denied'); end if;
    if e.generated_at is null then return bcr_app.journal_error('empty_edition'); end if;
    if e.publish_at<((e.month+interval '1 month')::date::timestamp at time zone 'America/Toronto')
      then return bcr_app.journal_error('month_open'); end if;
    update bcr_app.journal_editions set state='scheduled',scheduled_at=statement_timestamp(),revision=revision+1,
      updated_by=actor,updated_at=statement_timestamp() where edition_id=e.edition_id returning * into e;
  elsif p_action='unschedule' then
    if e.state<>'scheduled' or bcr_app.journal_published(e) then return bcr_app.journal_error('state_denied'); end if;
    update bcr_app.journal_editions set state='draft',scheduled_at=null,revision=revision+1,
      updated_by=actor,updated_at=statement_timestamp() where edition_id=e.edition_id returning * into e;
  elsif p_action='withdraw' then
    if e.state<>'scheduled' then return bcr_app.journal_error('state_denied'); end if;
    update bcr_app.journal_editions set state='withdrawn',withdrawn_at=statement_timestamp(),revision=revision+1,
      updated_by=actor,updated_at=statement_timestamp() where edition_id=e.edition_id returning * into e;
  else
    if e.state<>'withdrawn' then return bcr_app.journal_error('state_denied'); end if;
    update bcr_app.journal_editions set state='draft',scheduled_at=null,withdrawn_at=null,revision=revision+1,
      updated_by=actor,updated_at=statement_timestamp() where edition_id=e.edition_id returning * into e;
  end if;
  perform bcr_app.journal_log_write(e.edition_id,actor,p_action,e.revision);
  return jsonb_build_object('ok',true,'edition',bcr_app.journal_admin_json(e));
end $$;

create function public.bcr_admin_journal_log_v1(p_edition uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_edition is null then return bcr_app.journal_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((select jsonb_agg(jsonb_build_object('action',l.action,
      'revision',l.revision,'detail',l.detail,'at',l.at,'actor',l.actor_id) order by l.entry_id desc)
    from bcr_app.journal_log l where l.edition_id=p_edition),'[]'));
end $$;

-- ===== Lectures publiques (invités et sessions) =====

-- Accueil : compte à rebours de la prochaine édition et dernière édition parue (« fresh » pendant 48 h :
-- l'app s'ouvre alors sur la couverture).
create function public.bcr_journal_home_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare nxt bcr_app.journal_editions; lst bcr_app.journal_editions; today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  days int;
begin
  select * into nxt from bcr_app.journal_editions where state='scheduled' and publish_at>statement_timestamp()
    order by publish_at limit 1;
  select * into lst from bcr_app.journal_editions where state='scheduled' and publish_at<=statement_timestamp()
    order by publish_at desc limit 1;
  if nxt.edition_id is not null then days:=(nxt.publish_at at time zone 'America/Toronto')::date-today; end if;
  return jsonb_build_object('ok',true,
    'next',case when nxt.edition_id is null then null else jsonb_build_object('month',nxt.month,
      'month_name',bcr_app.journal_month_name(nxt.month),'publish_at',nxt.publish_at,'days_left',days,
      'countdown',jsonb_build_object(
        'fr','Le Journal de '||split_part(bcr_app.journal_month_name(nxt.month)->>'fr',' ',1)||' paraît '||case when days<=0 then 'ce soir à '||to_char(nxt.publish_at at time zone 'America/Toronto','HH24" h "MI')
          when days=1 then 'demain' else 'dans '||days||' jours' end,
        'en','The '||split_part(bcr_app.journal_month_name(nxt.month)->>'en',' ',1)||' Journal comes out '||case when days<=0 then 'tonight at '||to_char(nxt.publish_at at time zone 'America/Toronto','HH24:MI')
          when days=1 then 'tomorrow' else 'in '||days||' days' end)) end,
    'latest',case when lst.edition_id is null then null else jsonb_build_object('month',lst.month,
      'month_name',bcr_app.journal_month_name(lst.month),'title',jsonb_build_object('fr',lst.title_fr,'en',coalesce(lst.title_en,lst.title_fr)),
      'published_at',lst.publish_at,'fresh',lst.publish_at>statement_timestamp()-interval '48 hours',
      'cover',(bcr_app.journal_visible(lst))->'cover') end);
end $$;

create function public.bcr_journal_edition_v1(p_month date) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare e bcr_app.journal_editions;
begin
  if p_month is null or p_month<>date_trunc('month',p_month)::date then return bcr_app.journal_error('invalid_input'); end if;
  select * into e from bcr_app.journal_editions where month=p_month;
  if not found or not bcr_app.journal_published(e) then return bcr_app.journal_error('not_found'); end if;
  return jsonb_build_object('ok',true,'edition',bcr_app.journal_visible(e));
end $$;

create function public.bcr_journal_archive_v1(p_limit integer default 24,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_limit is null or p_limit not between 1 and 60 or p_offset is null or p_offset not between 0 and 1000
    then return bcr_app.journal_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((select jsonb_agg(jsonb_build_object('month',e.month,
      'month_name',bcr_app.journal_month_name(e.month),'title',jsonb_build_object('fr',e.title_fr,'en',coalesce(e.title_en,e.title_fr)),
      'published_at',e.publish_at,'cover',(bcr_app.journal_visible(e))->'cover') order by e.month desc)
    from (select * from bcr_app.journal_editions where state='scheduled' and publish_at<=statement_timestamp()
      order by month desc limit p_limit offset p_offset) e),'[]'));
end $$;

-- Trophée du profil : éditions parues où la fiche figure (couverture, mention ou classement).
create function public.bcr_journal_player_v1(p_player text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_player is null or length(p_player) not between 1 and 60 then return bcr_app.journal_error('invalid_input'); end if;
  if bcr_app.journal_person(p_player) is null then return bcr_app.journal_error('player_unavailable'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((select jsonb_agg(jsonb_build_object('month',x.month,
      'month_name',bcr_app.journal_month_name(x.month),'cover',x.on_cover,'mentions',x.mentions,'rankings',x.rankings,
      'badge',jsonb_build_object('fr','Dans le Journal de '||(bcr_app.journal_month_name(x.month)->>'fr'),
        'en','In the '||(bcr_app.journal_month_name(x.month)->>'en')||' Journal')) order by x.month desc)
    from (select e.month,e.cover_player=p_player on_cover,
        (select coalesce(jsonb_agg(m->'title'),'[]') from jsonb_array_elements(v->'mentions') m
          where exists(select from jsonb_array_elements(m->'players') p where p->>'id_bcr'=p_player)) mentions,
        (select count(*) from (select l from jsonb_array_elements(v->'rankings'->'elite') l
            union all select l from jsonb_array_elements(v->'rankings'->'provinces') g, jsonb_array_elements(g->'lists') l
            union all select l from jsonb_array_elements(v->'rankings'->'ages') g, jsonb_array_elements(g->'lists') l) q,
          jsonb_array_elements(q.l->'items') i, jsonb_array_elements(i->'players') p where p->>'id_bcr'=p_player) rankings
      from bcr_app.journal_editions e, lateral (select bcr_app.journal_visible(e) v) z
      where e.state='scheduled' and e.publish_at<=statement_timestamp()) x
    where x.on_cover or jsonb_array_length(x.mentions)>0 or x.rankings>0),'[]'));
end $$;

-- « Ton mois en chiffres » : pour toute fiche publique, une fois l'édition du mois parue.
create function public.bcr_journal_personal_v1(p_month date,p_player text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare e bcr_app.journal_editions; month_end date; stats jsonb; ratings jsonb; best jsonb; pos jsonb;
begin
  if p_month is null or p_month<>date_trunc('month',p_month)::date or p_player is null or length(p_player) not between 1 and 60
    then return bcr_app.journal_error('invalid_input'); end if;
  select * into e from bcr_app.journal_editions where month=p_month;
  if not found or not bcr_app.journal_published(e) then return bcr_app.journal_error('not_found'); end if;
  if bcr_app.journal_person(p_player) is null then return bcr_app.journal_error('player_unavailable'); end if;
  month_end:=(p_month+interval '1 month')::date;
  select jsonb_build_object('matches',count(*),'wins',count(*) filter (where won),'losses',count(*) filter (where not won),
      'tournaments',count(distinct tournoi),'games_won',coalesce(sum(gf),0),'games_lost',coalesce(sum(ga),0))
    into stats from bcr_stats.seats_v1 where player=p_player and jour>=p_month and jour<month_end;
  select coalesce(jsonb_agg(jsonb_build_object('pool',a.pool,'rating',round(a.rating),
      'change',case when b.rating is null then null else round(a.rating-b.rating) end,'provisional',a.total<15) order by a.pool),'[]')
    into ratings
    from (select distinct on (pool) pool,rating,total from bcr_stats.ratings_v2 where player=p_player and period_start<month_end
          order by pool,period_start desc) a
    left join lateral (select rating from bcr_stats.ratings_v2 r where r.player=p_player and r.pool=a.pool and r.period_start<p_month
          order by period_start desc limit 1) b on true;
  select bcr_app.highlight_card(h.clip_id) into best from bcr_app.highlights h
    join bcr_app.highlight_players hp on hp.clip_id=h.clip_id and hp.id_bcr=p_player
    where h.match_day>=p_month and h.match_day<month_end and bcr_app.highlight_visible(h.clip_id)
    order by h.approved_at desc nulls last limit 1;
  pos:=public.bcr_ranking_position_v1(p_player);
  return jsonb_build_object('ok',true,'month',p_month,'month_name',bcr_app.journal_month_name(p_month),
    'player',bcr_app.journal_person(p_player),'stats',stats,'ratings',ratings,'best_highlight',best,
    'headline',bcr_app.ranking_headline(pos->'positions',pos->'national'),
    'in_journal',(public.bcr_journal_player_v1(p_player)->'items') @> jsonb_build_array(jsonb_build_object('month',p_month)));
end $$;

revoke all on function bcr_app.journal_error(text,text),bcr_app.journal_default_publish(date),bcr_app.journal_month_name(date),
  bcr_app.journal_published(bcr_app.journal_editions),bcr_app.journal_person(text),bcr_app.journal_month_matches(date),
  bcr_app.journal_rankings(),bcr_app.journal_mentions(date),
  bcr_app.journal_highlights(date),bcr_app.journal_generate_content(date),bcr_app.journal_visible(bcr_app.journal_editions),
  bcr_app.journal_admin_json(bcr_app.journal_editions),bcr_app.journal_log_write(uuid,uuid,text,int,jsonb),
  public.bcr_admin_journal_v1(integer,integer),public.bcr_admin_journal_generate_v1(date,integer),
  public.bcr_admin_journal_get_v1(uuid),public.bcr_admin_journal_save_v1(uuid,integer,jsonb),
  public.bcr_admin_journal_state_v1(uuid,integer,text),public.bcr_admin_journal_log_v1(uuid),
  public.bcr_journal_home_v1(),public.bcr_journal_edition_v1(date),public.bcr_journal_archive_v1(integer,integer),
  public.bcr_journal_player_v1(text),public.bcr_journal_personal_v1(date,text)
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_journal_v1(integer,integer),public.bcr_admin_journal_generate_v1(date,integer),
  public.bcr_admin_journal_get_v1(uuid),public.bcr_admin_journal_save_v1(uuid,integer,jsonb),
  public.bcr_admin_journal_state_v1(uuid,integer,text),public.bcr_admin_journal_log_v1(uuid) to authenticated;
grant execute on function public.bcr_journal_home_v1(),public.bcr_journal_edition_v1(date),public.bcr_journal_archive_v1(integer,integer),
  public.bcr_journal_player_v1(text),public.bcr_journal_personal_v1(date,text) to anon,authenticated;
