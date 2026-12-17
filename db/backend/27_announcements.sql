-- 27 • Annonces « à la une » de l'accueil. Une transaction après 21 et 23.
-- Décision du propriétaire (2026-12-17) : les annonces sont gérées dans BCR par l'administrateur seulement.
-- Pas de publication par les utilisateurs (fil écarté à l'étape 15), pas de notification push à ce stade.
--  1. Une annonce a un titre et un texte en français (anglais facultatif, repli sur le français), une étiquette
--     courte facultative et un lien facultatif : page web https, fiche joueur ou tournoi.
--  2. États : brouillon, publiée, archivée. Une annonce publiée s'affiche de `starts_at` à `ends_at` (exclu) ;
--     on peut donc la programmer d'avance et la faire expirer seule.
--  3. L'accueil reçoit au plus 10 annonces : épinglées d'abord (rang croissant), puis les plus récentes.
--  4. Chaque modification est versionnée (`revision`) pour qu'un administrateur n'écrase pas celle d'un autre,
--     et journalisée avec son auteur.
--  5. Le propriétaire peut aussi publier depuis l'éditeur SQL de Supabase (rôle postgres), sans l'app :
--     fonctions internes bcr_app.announcement_* fermées aux clients.
-- Aucune modification des migrations précédentes. Aucun cron, fournisseur ni coût.
do $$ begin
  if to_regclass('bcr_app.notifications') is null or to_regclass('bcr_app.favorite_requests') is null
  then raise exception 'Les migrations 21 et 23 doivent être installées avant 27' using errcode='55000'; end if;
  if to_regclass('bcr_app.announcements') is not null
  then raise exception '27 est déjà installée' using errcode='55000'; end if;
end $$;

create table bcr_app.announcements (
  announcement_id uuid primary key default gen_random_uuid(),
  state text not null default 'draft' check (state in ('draft','published','archived')),
  title_fr text not null check (length(btrim(title_fr)) between 1 and 80),
  title_en text check (length(btrim(title_en)) between 1 and 80),
  body_fr text check (length(btrim(body_fr)) between 1 and 280),
  body_en text check (length(btrim(body_en)) between 1 and 280),
  label_fr text check (length(btrim(label_fr)) between 1 and 20),
  label_en text check (length(btrim(label_en)) between 1 and 20),
  link_kind text check (link_kind in ('url','player','event')),
  link_target text check (length(link_target) between 1 and 500),
  pin smallint check (pin between 1 and 99),
  starts_at timestamptz not null default statement_timestamp(),
  ends_at timestamptz,
  revision integer not null default 1,
  created_by uuid references bcr_app.users on delete set null,
  updated_by uuid references bcr_app.users on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  published_at timestamptz,
  check ((link_kind is null)=(link_target is null)),
  check (link_kind<>'url' or link_target ~ '^https://[^[:space:]]+$'),
  check (link_kind<>'event' or link_target ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'),
  check (ends_at is null or ends_at>starts_at),
  check (title_en is not null or (body_en is null and label_en is null))
);
-- Lecture de l'accueil : annonces publiées, filtrées sur la fenêtre de diffusion.
create index announcements_live on bcr_app.announcements(starts_at desc) where state='published';
create index announcements_admin on bcr_app.announcements(updated_at desc);

create table bcr_app.announcement_log (
  log_id bigint generated always as identity primary key,
  announcement_id uuid not null,
  actor uuid,
  action text not null check (action in ('create','update','publish','unpublish','archive','delete')),
  revision integer not null,
  snapshot jsonb not null,
  at timestamptz not null default clock_timestamp()
);
create index announcement_log_item on bcr_app.announcement_log(announcement_id,log_id desc);
alter table bcr_app.announcements enable row level security;
alter table bcr_app.announcement_log enable row level security;
revoke all on bcr_app.announcements,bcr_app.announcement_log from public,anon,authenticated,service_role;

create function bcr_app.announcement_limit() returns integer
language sql immutable set search_path=pg_catalog as $$ select 10 $$;

create function bcr_app.announcement_error(k text,field text default null) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('not_found','Annonce introuvable.','Announcement not found.'),
    ('conflict','L''annonce a été modifiée entre-temps. Recharge-la.','The announcement changed meanwhile. Reload it.'),
    ('invalid_field','Vérifie le champ indiqué.','Check the field indicated.'),
    ('link_unavailable','Le lien vise une fiche ou un tournoi introuvable.','The link targets an unknown profile or tournament.'),
    ('delete_denied','Seul un brouillon jamais publié peut être supprimé. Archive l''annonce.',
      'Only a never-published draft can be deleted. Archive it instead.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e))
    ||case when field is null then '{}'::jsonb else jsonb_build_object('field',field) end;
end $$;

-- Texte nettoyé : espaces de bord retirés, vide → null. Les caractères de contrôle sont refusés (sauf saut de ligne
-- dans le corps du texte).
create function bcr_app.announcement_text(v jsonb,multiline boolean default false) returns text
language plpgsql immutable set search_path=pg_catalog as $$
declare t text;
begin
  if v is null or jsonb_typeof(v)='null' then return null; end if;
  if jsonb_typeof(v)<>'string' then raise exception 'type' using errcode='22023'; end if;
  t:=nullif(btrim(v#>>'{}'),'');
  if t is not null and (case when multiline then replace(t,E'\n','') else t end)~'[[:cntrl:]]'
    then raise exception 'cntrl' using errcode='22023'; end if;
  return t;
end $$;

create function bcr_app.announcement_json(a bcr_app.announcements) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',a.announcement_id,'state',a.state,'title_fr',a.title_fr,'title_en',a.title_en,
    'body_fr',a.body_fr,'body_en',a.body_en,'label_fr',a.label_fr,'label_en',a.label_en,
    'link_kind',a.link_kind,'link_target',a.link_target,'pin',a.pin,'starts_at',a.starts_at,'ends_at',a.ends_at,
    'revision',a.revision,'created_at',a.created_at,'updated_at',a.updated_at,'published_at',a.published_at,
    'live',a.state='published' and a.starts_at<=statement_timestamp()
      and (a.ends_at is null or a.ends_at>statement_timestamp()))
$$;

create function bcr_app.announcement_link_ok(kind text,target text) returns boolean
language sql stable set search_path=pg_catalog as $$
  select case kind
    when 'player' then exists(select from bcr_app.directory where id_bcr=target)
    when 'event' then exists(select from bcr_sync.tournaments where tid=target::uuid)
    else true end
$$;

-- Créer (p_id nul) ou modifier une annonce. Les clés absentes de p_fields restent inchangées ; une clé à null
-- efface la valeur facultative. p_revision est exigée pour modifier.
create function bcr_app.announcement_save(actor uuid,p_id uuid,p_revision integer,p_fields jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare
  a bcr_app.announcements; k text; creating boolean:=p_id is null;
  allowed text[]:=array['title_fr','title_en','body_fr','body_en','label_fr','label_en','link_kind','link_target',
    'pin','starts_at','ends_at'];
begin
  if p_fields is null or jsonb_typeof(p_fields)<>'object' then return bcr_app.announcement_error('invalid_input'); end if;
  select key into k from jsonb_object_keys(p_fields) key where key<>all(allowed) limit 1;
  if found then return bcr_app.announcement_error('invalid_field',k); end if;
  if creating then
    a.state:='draft'; a.revision:=0; a.starts_at:=statement_timestamp();
  else
    select * into a from bcr_app.announcements where announcement_id=p_id for update;
    if not found then return bcr_app.announcement_error('not_found'); end if;
    if p_revision is distinct from a.revision then return bcr_app.announcement_error('conflict'); end if;
  end if;
  foreach k in array allowed loop
    continue when not p_fields ? k;
    begin
      case k
        when 'title_fr' then a.title_fr:=bcr_app.announcement_text(p_fields->k);
        when 'title_en' then a.title_en:=bcr_app.announcement_text(p_fields->k);
        when 'body_fr' then a.body_fr:=bcr_app.announcement_text(p_fields->k,true);
        when 'body_en' then a.body_en:=bcr_app.announcement_text(p_fields->k,true);
        when 'label_fr' then a.label_fr:=bcr_app.announcement_text(p_fields->k);
        when 'label_en' then a.label_en:=bcr_app.announcement_text(p_fields->k);
        when 'link_kind' then a.link_kind:=bcr_app.announcement_text(p_fields->k);
        when 'link_target' then a.link_target:=bcr_app.announcement_text(p_fields->k);
        when 'pin' then a.pin:=(p_fields->>k)::smallint;
        when 'starts_at' then a.starts_at:=coalesce((p_fields->>k)::timestamptz,statement_timestamp());
        when 'ends_at' then a.ends_at:=(p_fields->>k)::timestamptz;
      end case;
    exception when others then return bcr_app.announcement_error('invalid_field',k);
    end;
  end loop;
  -- Contrôles champ par champ, pour que l'app indique lequel corriger.
  if a.title_fr is null or length(a.title_fr)>80 then return bcr_app.announcement_error('invalid_field','title_fr'); end if;
  if length(a.title_en)>80 then return bcr_app.announcement_error('invalid_field','title_en'); end if;
  if length(a.body_fr)>280 then return bcr_app.announcement_error('invalid_field','body_fr'); end if;
  if length(a.body_en)>280 then return bcr_app.announcement_error('invalid_field','body_en'); end if;
  if length(a.label_fr)>20 then return bcr_app.announcement_error('invalid_field','label_fr'); end if;
  if length(a.label_en)>20 then return bcr_app.announcement_error('invalid_field','label_en'); end if;
  if a.title_en is null and (a.body_en is not null or a.label_en is not null)
    then return bcr_app.announcement_error('invalid_field','title_en'); end if;
  if a.link_kind is not null and a.link_kind not in ('url','player','event')
    then return bcr_app.announcement_error('invalid_field','link_kind'); end if;
  if (a.link_kind is null)<>(a.link_target is null)
    then return bcr_app.announcement_error('invalid_field',case when a.link_kind is null then 'link_kind' else 'link_target' end); end if;
  if a.link_target is not null and (length(a.link_target)>500
    or (a.link_kind='url' and a.link_target !~ '^https://[^[:space:]]+$')
    or (a.link_kind='event' and a.link_target !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'))
    then return bcr_app.announcement_error('invalid_field','link_target'); end if;
  if a.link_kind in ('player','event') and not bcr_app.announcement_link_ok(a.link_kind,a.link_target)
    then return bcr_app.announcement_error('link_unavailable','link_target'); end if;
  if a.pin is not null and a.pin not between 1 and 99 then return bcr_app.announcement_error('invalid_field','pin'); end if;
  if a.ends_at is not null and a.ends_at<=a.starts_at then return bcr_app.announcement_error('invalid_field','ends_at'); end if;
  if creating then
    insert into bcr_app.announcements(title_fr,title_en,body_fr,body_en,label_fr,label_en,link_kind,link_target,pin,
        starts_at,ends_at,created_by,updated_by)
      values(a.title_fr,a.title_en,a.body_fr,a.body_en,a.label_fr,a.label_en,a.link_kind,a.link_target,a.pin,
        a.starts_at,a.ends_at,actor,actor)
      returning * into a;
  else
    update bcr_app.announcements set title_fr=a.title_fr,title_en=a.title_en,body_fr=a.body_fr,body_en=a.body_en,
        label_fr=a.label_fr,label_en=a.label_en,link_kind=a.link_kind,link_target=a.link_target,pin=a.pin,
        starts_at=a.starts_at,ends_at=a.ends_at,revision=revision+1,updated_by=actor,updated_at=clock_timestamp()
      where announcement_id=p_id returning * into a;
  end if;
  insert into bcr_app.announcement_log(announcement_id,actor,action,revision,snapshot)
    values(a.announcement_id,actor,case when creating then 'create' else 'update' end,a.revision,bcr_app.announcement_json(a));
  return jsonb_build_object('ok',true,'announcement',bcr_app.announcement_json(a));
end $$;

-- Publier, repasser en brouillon, archiver ou supprimer (brouillon jamais publié seulement).
create function bcr_app.announcement_state(actor uuid,p_id uuid,p_revision integer,p_action text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare a bcr_app.announcements;
begin
  if p_id is null or p_action is null or p_action not in ('publish','unpublish','archive','delete')
    then return bcr_app.announcement_error('invalid_input'); end if;
  select * into a from bcr_app.announcements where announcement_id=p_id for update;
  if not found then return bcr_app.announcement_error('not_found'); end if;
  if p_revision is distinct from a.revision then return bcr_app.announcement_error('conflict'); end if;
  if p_action='delete' then
    if a.state<>'draft' or a.published_at is not null then return bcr_app.announcement_error('delete_denied'); end if;
    delete from bcr_app.announcements where announcement_id=p_id;
    insert into bcr_app.announcement_log(announcement_id,actor,action,revision,snapshot)
      values(p_id,actor,'delete',a.revision,bcr_app.announcement_json(a));
    return jsonb_build_object('ok',true,'deleted',p_id);
  end if;
  if p_action='publish' and a.link_kind in ('player','event') and not bcr_app.announcement_link_ok(a.link_kind,a.link_target)
    then return bcr_app.announcement_error('link_unavailable','link_target'); end if;
  if p_action='publish' and a.ends_at is not null and a.ends_at<=statement_timestamp()
    then return bcr_app.announcement_error('invalid_field','ends_at'); end if;
  update bcr_app.announcements set
      state=case p_action when 'publish' then 'published' when 'unpublish' then 'draft' else 'archived' end,
      published_at=case when p_action='publish' then coalesce(published_at,clock_timestamp()) else published_at end,
      revision=revision+1,updated_by=actor,updated_at=clock_timestamp()
    where announcement_id=p_id returning * into a;
  insert into bcr_app.announcement_log(announcement_id,actor,action,revision,snapshot)
    values(a.announcement_id,actor,p_action,a.revision,bcr_app.announcement_json(a));
  return jsonb_build_object('ok',true,'announcement',bcr_app.announcement_json(a));
end $$;

-- 1. Accueil : annonces en ligne, dans la langue demandée (repli sur le français). Ouverte aux invités.
-- Un lien vers une fiche devenue privée ou un tournoi disparu est retiré à la lecture, sans masquer l'annonce.
create function public.bcr_home_announcements_v1(p_locale text default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare lang text:=p_locale; account uuid; result jsonb;
begin
  if p_locale is not null and p_locale not in ('fr','en') then return bcr_app.announcement_error('invalid_input'); end if;
  if lang is null then
    if auth.uid() is not null then
      account:=bcr_app.session_user_id();
      select locale into lang from bcr_app.account_settings where user_id=account;
    end if;
    lang:=coalesce(lang,'fr');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',x.announcement_id,
      'title',case when lang='en' then coalesce(x.title_en,x.title_fr) else x.title_fr end,
      'body',case when lang='en' and x.title_en is not null then x.body_en else x.body_fr end,
      'label',case when lang='en' and x.title_en is not null then x.label_en else x.label_fr end,
      'locale',case when lang='en' and x.title_en is not null then 'en' else 'fr' end,
      'link',case when x.link_kind is not null and bcr_app.announcement_link_ok(x.link_kind,x.link_target)
        then jsonb_build_object('kind',x.link_kind,'target',x.link_target) end,
      'pinned',x.pin is not null,'starts_at',x.starts_at,'ends_at',x.ends_at)
      order by x.pin nulls last,x.starts_at desc,x.announcement_id),'[]') into result
  from (select * from bcr_app.announcements
    where state='published' and starts_at<=statement_timestamp()
      and (ends_at is null or ends_at>statement_timestamp())
    order by pin nulls last,starts_at desc,announcement_id limit bcr_app.announcement_limit()) x;
  return jsonb_build_object('ok',true,'locale',lang,'items',result,'as_of',statement_timestamp());
end $$;

-- 2. Administration (session administrateur). Liste avec filtre d'état facultatif.
create function public.bcr_admin_announcements_v1(p_state text default null,p_limit integer default 50,
  p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; n integer;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if (p_state is not null and p_state not in ('draft','published','archived','live'))
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.announcement_error('invalid_input'); end if;
  with s as (
    select a from bcr_app.announcements a
    where p_state is null
      or (p_state='live' and a.state='published' and a.starts_at<=statement_timestamp()
        and (a.ends_at is null or a.ends_at>statement_timestamp()))
      or a.state=p_state
  )
  select (select count(*) from s),
    coalesce((select jsonb_agg(bcr_app.announcement_json(p.a) order by (p.a).updated_at desc,(p.a).announcement_id)
      from (select a from s order by (a).updated_at desc,(a).announcement_id limit p_limit offset p_offset) p),'[]')
    into n,result;
  return jsonb_build_object('ok',true,'total',n,'items',result,'home_limit',bcr_app.announcement_limit());
end $$;

create function public.bcr_admin_announcement_save_v1(p_fields jsonb,p_id uuid default null,
  p_revision integer default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  return bcr_app.announcement_save(bcr_app.session_user_id(),p_id,p_revision,p_fields);
end $$;

create function public.bcr_admin_announcement_state_v1(p_id uuid,p_revision integer,p_action text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  return bcr_app.announcement_state(bcr_app.session_user_id(),p_id,p_revision,p_action);
end $$;

-- Historique d'une annonce (50 dernières actions).
create function public.bcr_admin_announcement_log_v1(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_id is null then return bcr_app.announcement_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',(select coalesce(jsonb_agg(jsonb_build_object('action',action,
      'revision',revision,'actor',actor,'at',at,'snapshot',snapshot) order by log_id desc),'[]')
    from (select * from bcr_app.announcement_log where announcement_id=p_id order by log_id desc limit 50) l));
end $$;

revoke all on function bcr_app.announcement_limit(),bcr_app.announcement_error(text,text),
  bcr_app.announcement_text(jsonb,boolean),bcr_app.announcement_json(bcr_app.announcements),
  bcr_app.announcement_link_ok(text,text),bcr_app.announcement_save(uuid,uuid,integer,jsonb),
  bcr_app.announcement_state(uuid,uuid,integer,text),
  public.bcr_home_announcements_v1(text),public.bcr_admin_announcements_v1(text,integer,integer),
  public.bcr_admin_announcement_save_v1(jsonb,uuid,integer),public.bcr_admin_announcement_state_v1(uuid,integer,text),
  public.bcr_admin_announcement_log_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.bcr_home_announcements_v1(text) to anon,authenticated;
grant execute on function public.bcr_admin_announcements_v1(text,integer,integer),
  public.bcr_admin_announcement_save_v1(jsonb,uuid,integer),public.bcr_admin_announcement_state_v1(uuid,integer,text),
  public.bcr_admin_announcement_log_v1(uuid) to authenticated;
