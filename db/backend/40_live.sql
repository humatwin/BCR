-- 40 • Live YouTube et tableau de score, pilotés depuis le site web admin.
-- Demande du propriétaire (2026-12-20) : contrôler le live (noms des joueurs, score) depuis le site admin ; la vidéo
-- est diffusée sur la chaîne YouTube de BCR et retransmise dans l'app. Un seul live ouvert à la fois. Écriture
-- réservée à bcr_app.usage_admin() (session administrateur en 2FA depuis 38). Lecture publique du live ouvert par
-- bcr_live_v1, pour l'app et pour le tableau superposé à la vidéo. Aucun coût, aucun service externe appelé.
-- Appliquée sur BCR-staging le 2026-12-20 (nom « bcr_live_v1 ») : mêmes instructions, commentaires abrégés.
do $$ begin
  if to_regprocedure('public.bcr_admin_session_v1()') is null
  then raise exception '40 exige 38 (bcr_admin_session_v1)' using errcode='55000'; end if;
  if to_regclass('bcr_app.lives') is not null
  then raise exception '40 est déjà installée' using errcode='55000'; end if;
end $$;

create table bcr_app.lives (
  live_id uuid primary key default gen_random_uuid(),
  title text not null check (length(title) between 1 and 80 and title !~ '[[:cntrl:]]'),
  youtube_id text check (youtube_id ~ '^[A-Za-z0-9_-]{11}$'),
  status text not null default 'scheduled' check (status in ('scheduled','live','ended')),
  player_a text not null check (length(player_a) between 1 and 60 and player_a !~ '[[:cntrl:]]'),
  player_b text not null check (length(player_b) between 1 and 60 and player_b !~ '[[:cntrl:]]'),
  score_a smallint not null default 0 check (score_a between 0 and 30),
  score_b smallint not null default 0 check (score_b between 0 and 30),
  games_a smallint not null default 0 check (games_a between 0 and 3),
  games_b smallint not null default 0 check (games_b between 0 and 3),
  server text check (server in ('a','b')),
  board boolean not null default true,
  revision integer not null default 0,
  created_by uuid not null,
  updated_by uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  started_at timestamptz,
  ended_at timestamptz,
  check ((status='ended')=(ended_at is not null)),
  check (status='scheduled' or started_at is not null)
);
-- Un seul live programmé ou en cours à la fois.
create unique index lives_one_open on bcr_app.lives((true)) where status<>'ended';
create index lives_recent on bcr_app.lives(created_at desc);
alter table bcr_app.lives enable row level security;
revoke all on bcr_app.lives from public,anon,authenticated,service_role;

create function bcr_app.live_error(k text,field text default null) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('not_found','Live introuvable.','Live not found.'),
    ('conflict','Le live a été modifié entre-temps. Recharge-le.','The live changed meanwhile. Reload it.'),
    ('invalid_field','Vérifie le champ indiqué.','Check the field indicated.'),
    ('already_open','Un live est déjà programmé ou en cours. Termine-le d''abord.','A live is already scheduled or running. End it first.'),
    ('live_ended','Ce live est terminé.','This live has ended.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e))
    ||case when field is null then '{}'::jsonb else jsonb_build_object('field',field) end;
end $$;

-- Identifiant YouTube à partir d'un identifiant nu ou d'une adresse youtube.com / youtu.be. Null si non reconnu.
create function bcr_app.youtube_id(v text) returns text
language sql immutable set search_path=pg_catalog as $$
  select case
    when v ~ '^[A-Za-z0-9_-]{11}$' then v
    when v ~ '^https://(www\.|m\.)?youtube\.com/(watch\?(.*&)?v=|live/|embed/|shorts/)[A-Za-z0-9_-]{11}([?&#/].*)?$'
      then substring(v from '(?:v=|live/|embed/|shorts/)([A-Za-z0-9_-]{11})')
    when v ~ '^https://youtu\.be/[A-Za-z0-9_-]{11}([?&#/].*)?$' then substring(v from 'youtu\.be/([A-Za-z0-9_-]{11})')
  end
$$;

create function bcr_app.live_json(l bcr_app.lives) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',l.live_id,'title',l.title,'youtube_id',l.youtube_id,'status',l.status,
    'player_a',l.player_a,'player_b',l.player_b,'score_a',l.score_a,'score_b',l.score_b,
    'games_a',l.games_a,'games_b',l.games_b,'server',l.server,'board',l.board,'revision',l.revision,
    'started_at',l.started_at,'ended_at',l.ended_at,'updated_at',l.updated_at)
$$;

-- Lecture admin : live ouvert et 10 derniers lives terminés.
create function public.bcr_admin_lives_v1() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare cur jsonb; recent jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  select bcr_app.live_json(l) into cur from bcr_app.lives l where l.status<>'ended';
  select coalesce(jsonb_agg(bcr_app.live_json(x) order by x.created_at desc),'[]') into recent
    from (select * from bcr_app.lives where status='ended' order by created_at desc limit 10) x;
  return jsonb_build_object('ok',true,'current',cur,'recent',recent);
end $$;

-- Création (p_live null) ou modification avec la révision lue. Champs permis : title, youtube (adresse ou
-- identifiant, null pour retirer), player_a, player_b, status, score_a, score_b, games_a, games_b, server, board.
create function public.bcr_admin_live_save_v1(p_live uuid,p_revision integer,p_fields jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid; l bcr_app.lives; k text; creating boolean:=p_live is null; was text;
  allowed text[]:=array['title','youtube','player_a','player_b','status','score_a','score_b','games_a','games_b','server','board'];
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  actor:=bcr_app.session_user_id();
  if p_fields is null or jsonb_typeof(p_fields)<>'object' then return bcr_app.live_error('invalid_input'); end if;
  select key into k from jsonb_object_keys(p_fields) key where key<>all(allowed) limit 1;
  if found then return bcr_app.live_error('invalid_field',k); end if;
  if creating then
    if exists(select from bcr_app.lives where status<>'ended') then return bcr_app.live_error('already_open'); end if;
    l.status:='scheduled'; l.score_a:=0; l.score_b:=0; l.games_a:=0; l.games_b:=0; l.board:=true; l.revision:=0;
  else
    select * into l from bcr_app.lives where live_id=p_live for update;
    if not found then return bcr_app.live_error('not_found'); end if;
    if l.status='ended' then return bcr_app.live_error('live_ended'); end if;
    if p_revision is distinct from l.revision then return bcr_app.live_error('conflict'); end if;
  end if;
  was:=l.status;
  foreach k in array allowed loop
    continue when not p_fields ? k;
    begin
      case k
        when 'title' then l.title:=nullif(btrim(p_fields->>k),'');
        when 'youtube' then
          l.youtube_id:=bcr_app.youtube_id(nullif(btrim(p_fields->>k),''));
          if l.youtube_id is null and nullif(btrim(p_fields->>k),'') is not null
          then return bcr_app.live_error('invalid_field',k); end if;
        when 'player_a' then l.player_a:=nullif(btrim(p_fields->>k),'');
        when 'player_b' then l.player_b:=nullif(btrim(p_fields->>k),'');
        when 'status' then l.status:=p_fields->>k;
        when 'score_a' then l.score_a:=(p_fields->>k)::smallint;
        when 'score_b' then l.score_b:=(p_fields->>k)::smallint;
        when 'games_a' then l.games_a:=(p_fields->>k)::smallint;
        when 'games_b' then l.games_b:=(p_fields->>k)::smallint;
        when 'server' then l.server:=p_fields->>k;
        when 'board' then l.board:=(p_fields->>k)::boolean;
      end case;
    exception when others then return bcr_app.live_error('invalid_field',k);
    end;
  end loop;
  if l.title is null or length(l.title)>80 or l.title ~ '[[:cntrl:]]' then return bcr_app.live_error('invalid_field','title'); end if;
  if l.player_a is null or length(l.player_a)>60 or l.player_a ~ '[[:cntrl:]]' then return bcr_app.live_error('invalid_field','player_a'); end if;
  if l.player_b is null or length(l.player_b)>60 or l.player_b ~ '[[:cntrl:]]' then return bcr_app.live_error('invalid_field','player_b'); end if;
  if l.status is null or l.status not in ('scheduled','live','ended')
    or (was='live' and l.status='scheduled') or (creating and l.status='ended')
    then return bcr_app.live_error('invalid_field','status'); end if;
  if l.score_a is null or l.score_a not between 0 and 30 then return bcr_app.live_error('invalid_field','score_a'); end if;
  if l.score_b is null or l.score_b not between 0 and 30 then return bcr_app.live_error('invalid_field','score_b'); end if;
  if l.games_a is null or l.games_a not between 0 and 3 then return bcr_app.live_error('invalid_field','games_a'); end if;
  if l.games_b is null or l.games_b not between 0 and 3 then return bcr_app.live_error('invalid_field','games_b'); end if;
  if l.server is not null and l.server not in ('a','b') then return bcr_app.live_error('invalid_field','server'); end if;
  if l.board is null then return bcr_app.live_error('invalid_field','board'); end if;
  if l.status in ('live','ended') and l.started_at is null then l.started_at:=clock_timestamp(); end if;
  if l.status='ended' then l.ended_at:=clock_timestamp(); end if;
  if creating then
    insert into bcr_app.lives(title,youtube_id,status,player_a,player_b,score_a,score_b,games_a,games_b,server,board,
        created_by,updated_by,started_at)
      values(l.title,l.youtube_id,l.status,l.player_a,l.player_b,l.score_a,l.score_b,l.games_a,l.games_b,l.server,l.board,
        actor,actor,l.started_at)
      returning * into l;
  else
    update bcr_app.lives set title=l.title,youtube_id=l.youtube_id,status=l.status,player_a=l.player_a,player_b=l.player_b,
        score_a=l.score_a,score_b=l.score_b,games_a=l.games_a,games_b=l.games_b,server=l.server,board=l.board,
        started_at=l.started_at,ended_at=l.ended_at,revision=revision+1,updated_by=actor,updated_at=clock_timestamp()
      where live_id=p_live returning * into l;
  end if;
  return jsonb_build_object('ok',true,'live',bcr_app.live_json(l));
end $$;

-- Lecture publique (app et tableau superposé) : le live programmé ou en cours, sinon null.
create function public.bcr_live_v1() returns jsonb
language sql stable security definer set search_path=pg_catalog as $$
  select jsonb_build_object('ok',true,'live',(select bcr_app.live_json(l) from bcr_app.lives l where l.status<>'ended'))
$$;

revoke all on function bcr_app.live_error(text,text),bcr_app.youtube_id(text),bcr_app.live_json(bcr_app.lives)
  from public,anon,authenticated,service_role;
revoke all on function public.bcr_admin_lives_v1(),public.bcr_admin_live_save_v1(uuid,integer,jsonb),public.bcr_live_v1()
  from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_lives_v1(),public.bcr_admin_live_save_v1(uuid,integer,jsonb) to authenticated;
grant execute on function public.bcr_live_v1() to anon,authenticated;
