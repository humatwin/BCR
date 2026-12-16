-- 10 • Profils BCR. Une transaction après 09. Aucun changement des résultats sportifs.
alter table bcr_app.player_claims
  drop constraint player_claims_status_check,
  add constraint player_claims_status_check check(status in
    ('pending','linked','withdrawn','approved','rejected','revoked')),
  add column email_hash bytea,
  add column member_key text,
  add constraint declared_link check(status<>'linked' or (email_hash is not null and member_key is not null));

-- Le lien suit le compte et son courriel confirmé. Une nouvelle adresse ne reprend pas le lien.
create function bcr_app.mail_key(account uuid) returns bytea
language sql stable set search_path=pg_catalog as $$
  select sha256(convert_to(lower(btrim(email)),'UTF8')) from auth.users
    where id=account and email_confirmed_at is not null and deleted_at is null
      and not coalesce(is_anonymous,false) and nullif(btrim(email),'') is not null
$$;
create function bcr_app.bind_claim() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
  if tg_op='INSERT' or (new.status in ('approved','linked') and old.status='pending') then
    new.email_hash:=bcr_app.mail_key(new.user_id);
    select cle_interne into new.member_key from bcr_actif.registre
      where id_bcr=new.id_bcr and cle_interne ~ '^member[|][A-Z]{2,3}[0-9]{1,12}$';
  end if;
  return new;
end $$;
create trigger claim_binding before insert or update of status on bcr_app.player_claims
  for each row execute function bcr_app.bind_claim();

-- Refuser de deviner l'adresse historique d'un compte déjà relié.
do $$ begin
  if exists(select from bcr_app.player_claims where status in ('approved','pending')) then
    raise exception 'Réconciliation des anciennes demandes requise';
  end if;
end $$;
drop index bcr_app.one_owner,bcr_app.one_competitive_profile;
create unique index one_owner on bcr_app.player_claims(id_bcr) where status in ('approved','linked');
create unique index one_competitive_profile on bcr_app.player_claims(user_id) where status in ('approved','linked');
create unique index one_competitive_email on bcr_app.player_claims(email_hash) where status in ('approved','linked');
create unique index one_competitive_member on bcr_app.player_claims(member_key) where status in ('approved','linked');
create index cases_by_date on bcr_app.player_claims(requested_at,claim_id) where status='pending';
create index player_names on bcr_actif.registre(lower(nom) text_pattern_ops);

create table bcr_app.profile_details (
  id_bcr text primary key references bcr_actif.registre,
  author_id uuid not null references bcr_app.users,
  fields jsonb not null default '{}' check(jsonb_typeof(fields)='object' and octet_length(fields::text)<=5000),
  revision bigint not null default 1 check(revision>0),
  updated_at timestamptz not null default clock_timestamp()
);
create index profile_author on bcr_app.profile_details(author_id);
create table bcr_app.profile_reviews (
  review_id uuid primary key default gen_random_uuid(),
  reviewer uuid not null references bcr_app.users,
  claim_id uuid not null references bcr_app.player_claims,
  decision text not null check(decision in ('approve','reject','detach')),
  evidence uuid not null,
  decided_at timestamptz not null default clock_timestamp(),
  unique(claim_id,decision)
);
create index reviews_by_admin on bcr_app.profile_reviews(reviewer,decided_at);
create table bcr_app.profile_limits (
  user_id uuid primary key references bcr_app.users,
  started timestamptz not null, attempts integer not null
);
alter table bcr_app.profile_details enable row level security;
alter table bcr_app.profile_reviews enable row level security;
alter table bcr_app.profile_limits enable row level security;
revoke all on bcr_app.profile_details,bcr_app.profile_reviews,bcr_app.profile_limits
  from public,anon,authenticated,service_role;

-- Le répertoire sportif est public y compris avant la revendication.
-- Une suspension explicite par l'opérateur reste prioritaire. Aucun bouton de confidentialité.
create view bcr_app.directory with (security_invoker=true) as
  select r.id_bcr,r.nom,r.cle_interne from bcr_actif.registre r
    left join bcr_app.player_settings s using(id_bcr)
    where s.is_public is distinct from false;
create view bcr_app.current_links with (security_invoker=true) as
  select c.user_id,c.id_bcr,c.status,c.claim_id from bcr_app.player_claims c
    join bcr_actif.registre r using(id_bcr)
    where c.status in ('linked','approved') and c.email_hash=bcr_app.mail_key(c.user_id)
      and (c.member_key is null or c.member_key=r.cle_interne);
revoke all on bcr_app.directory,bcr_app.current_links from public,anon,authenticated,service_role;

create function bcr_app.profile_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
begin
  if k='unavailable' then
    return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object(
      'fr','Association impossible. Vérifie tes informations ou demande un examen.',
      'en','Unable to link. Check your details or request a review.'));
  elsif k='conflict' then
    return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object(
      'fr','Les données ont changé. Actualise la page.','en','The data changed. Refresh and try again.'));
  end if;
  return bcr_app.auth_error(k);
end $$;

create function bcr_app.profile_rate(account uuid) returns boolean
language plpgsql set search_path=pg_catalog as $$
declare cutoff timestamptz:=clock_timestamp()-interval '1 minute';
begin
  insert into bcr_app.profile_limits as l values(account,clock_timestamp(),1)
    on conflict(user_id) do update set
      started=case when l.started<=cutoff then excluded.started else l.started end,
      attempts=case when l.started<=cutoff then 1 else l.attempts+1 end
      where l.started<=cutoff or l.attempts<20;
  return found;
end $$;

create function bcr_app.athlete() returns uuid
language sql stable set search_path=pg_catalog as $$
  select user_id from bcr_app.user_roles where user_id=bcr_app.session_user_id() and role='athlete'
$$;

create function public.bcr_amateur_create_v1(p_name text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.athlete(); target text;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if p_name is null or length(btrim(p_name)) not between 2 and 100 or p_name~'[[:cntrl:]<>]'
    then return bcr_app.profile_error('invalid_input'); end if;
  select id_bcr into target from bcr_app.amateur_profiles where user_id=account;
  if not found then
    if exists(select from bcr_app.player_claims where user_id=account and status in ('linked','approved'))
      then return bcr_app.profile_error('unavailable'); end if;
    target:='BCR-'||gen_random_uuid();
    insert into bcr_actif.registre(id_bcr,nom,cle_interne) values(target,btrim(p_name),'amateur|'||account);
    insert into bcr_app.amateur_profiles(user_id,id_bcr) values(account,target);
  end if;
  return jsonb_build_object('ok',true,'id_bcr',target,'status','amateur');
end $$;

create function public.bcr_claim_profile_v1(p_name text,p_member text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.athlete(); code text:=upper(btrim(p_member)); canonical text;
  target text; saved text; state text; denied jsonb:=bcr_app.profile_error('unavailable');
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if code is null or code !~ '^[A-Z]{2,3}[0-9]{1,12}$' or p_name is null
     or length(btrim(p_name)) not between 2 and 150 or p_name~'[[:cntrl:]<>]' then return denied; end if;
  canonical:=bcr_actif.nom_cle(p_name);
  select r.id_bcr,r.nom into target,saved from bcr_actif.registre r
    where r.cle_interne='member|'||code for update;
  if not found or nullif(canonical,'') is null or canonical is distinct from bcr_actif.nom_cle(saved)
    or not exists(select from bcr_app.directory where id_bcr=target) then return denied; end if;
  select status into state from bcr_app.current_links where user_id=account and id_bcr=target;
  if not found then
    -- Une dissociation ne réouvre jamais une course au premier inscrit.
    if exists(select from bcr_app.player_claims where id_bcr=target and status in ('withdrawn','revoked'))
       or exists(select from bcr_sync.current_abc where member_no=code
          and nullif(btrim(full_name),'') is not null and bcr_actif.nom_cle(full_name)<>canonical)
       or exists(select from bcr_actif.candidats where num=code and bcr_actif.nom_cle(nom)<>canonical)
       then return denied; end if;
    begin
      insert into bcr_app.player_claims(user_id,id_bcr,status) values(account,target,'linked');
      update bcr_app.player_claims set status='rejected' where user_id=account and id_bcr=target and status='pending';
      state:='linked';
    exception when unique_violation then return denied; end;
    raise log '%',jsonb_build_object('event','bcr.profile.linked');
  end if;
  return jsonb_build_object('ok',true,'id_bcr',target,'status',state);
end $$;

-- Même parcours pour numéro absent, collision, changement de courriel ou contestation.
create function public.bcr_request_profile_v1(p_player text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.athlete(); ticket uuid;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player and cle_interne not like 'amateur|%')
     or exists(select from bcr_app.current_links where user_id=account and id_bcr=p_player)
    then return bcr_app.profile_error('unavailable'); end if;
  select claim_id into ticket from bcr_app.player_claims where user_id=account and id_bcr=p_player and status='pending';
  if not found then
    if (select count(*) from bcr_app.player_claims where user_id=account and status='pending')>=3
      then return bcr_app.profile_error('rate_limited'); end if;
    insert into bcr_app.player_claims(user_id,id_bcr) values(account,p_player) returning claim_id into ticket;
  end if;
  return jsonb_build_object('ok',true,'case_id',ticket,'status','pending');
end $$;

create function public.bcr_admin_profile_cases_v1(p_player text default null,p_limit int default 25,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.profile_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000 then
    return bcr_app.profile_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by requested_at,case_id),'[]') into result from (
    select c.claim_id case_id,c.id_bcr,r.nom,c.status,c.requested_at,c.user_id applicant,
      a.claim_id active_case from bcr_app.player_claims c join bcr_actif.registre r using(id_bcr)
      left join bcr_app.player_claims a on a.id_bcr=c.id_bcr and a.status in ('linked','approved')
      where (p_player is null and c.status='pending') or
        (c.id_bcr=p_player and c.status in ('pending','linked','approved'))
      order by c.requested_at,c.claim_id limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_admin_review_profile_v1(
  p_case uuid,p_action text,p_evidence uuid,p_expected_owner uuid default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  reviewer_id uuid:=bcr_app.session_user_id(); target text; c bcr_app.player_claims;
  incumbent bcr_app.player_claims; proof uuid;
begin
  if not bcr_app.usage_admin() then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(reviewer_id) then return bcr_app.profile_error('rate_limited'); end if;
  if p_evidence is null or p_action is null or p_action not in ('approve','reject','detach') then
    return bcr_app.profile_error('invalid_input'); end if;
  select id_bcr into target from bcr_app.player_claims where claim_id=p_case;
  perform from bcr_actif.registre where id_bcr=target for update;
  select * into c from bcr_app.player_claims where claim_id=p_case for update;
  if not found or (p_action='detach' and c.status not in ('linked','approved'))
     or (p_action<>'detach' and c.status<>'pending') then return bcr_app.profile_error('conflict'); end if;
  select * into incumbent from bcr_app.player_claims where id_bcr=target and status in ('linked','approved') for update;
  if p_action='approve' then
    if c.user_id=reviewer_id then return bcr_app.profile_error('role_denied'); end if;
    if incumbent.claim_id is distinct from p_expected_owner or c.email_hash is null
      or c.email_hash is distinct from bcr_app.mail_key(c.user_id)
      or exists(select from bcr_app.account_settings where user_id=c.user_id and blocked_at is not null)
      then return bcr_app.profile_error('conflict'); end if;
  end if;
  -- En cas de collision, annuler ensemble le retrait et l'attribution.
  begin
    if p_action in ('detach','approve') and incumbent.claim_id is not null then
      update bcr_app.player_claims set status=case when status='linked' then 'withdrawn' else 'revoked' end
        where claim_id=incumbent.claim_id;
      delete from bcr_app.profile_details where id_bcr=target;
      insert into bcr_app.profile_reviews(reviewer,claim_id,decision,evidence)
        values(reviewer_id,incumbent.claim_id,'detach',p_evidence);
    end if;
    if p_action='approve' then
      insert into bcr_app.identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
        values(c.user_id,target,'athlete','manual',p_evidence::text,reviewer_id) returning verification_id into proof;
      update bcr_app.player_claims set status='approved',verification_id=proof where claim_id=p_case;
    elsif p_action='reject' then
      update bcr_app.player_claims set status='rejected' where claim_id=p_case;
    end if;
    if p_action<>'detach' then
      insert into bcr_app.profile_reviews(reviewer,claim_id,decision,evidence)
        values(reviewer_id,p_case,p_action,p_evidence);
    end if;
  exception when unique_violation then return bcr_app.profile_error('conflict'); end;
  raise log '%',jsonb_build_object('event','bcr.profile.review','decision',p_action);
  return jsonb_build_object('ok',true,'id_bcr',target,'action',p_action);
end $$;

-- Préférences déclarées. Le club affiché ne crée jamais de lien de gestion ou d'adhésion.
create function bcr_app.valid_profile_patch(patch jsonb) returns boolean
language plpgsql immutable set search_path=pg_catalog as $$
declare k text; v jsonb; s text;
begin
  if patch is null or jsonb_typeof(patch)<>'object' or patch='{}' or octet_length(patch::text)>5000 then return false; end if;
  for k,v in select * from jsonb_each(patch) loop
    if k not in ('avatar','cover','bio','city','province','club','hand','disciplines','racket_brand',
      'racket_model','sponsors','instagram','tiktok','youtube') then return false; end if;
    if v='null'::jsonb then continue; end if;
    if k in ('disciplines','sponsors') then
      if jsonb_typeof(v)<>'array' then return false; end if;
      if jsonb_array_length(v)>10 or jsonb_array_length(v)<>(select count(distinct value) from jsonb_array_elements(v))
         or exists(select from jsonb_array_elements(v) x where jsonb_typeof(x)<>'string'
           or length(btrim(x#>>'{}')) not between 1 and 80 or (x#>>'{}')~'[<>[:cntrl:]]'
           or (k='disciplines' and x#>>'{}' not in ('singles','doubles','mixed')))
         then return false; end if;
      continue;
    end if;
    if jsonb_typeof(v)<>'string' then return false; end if;
    s:=v#>>'{}';
    if s<>btrim(s) or s='' or s~'[<>[:cntrl:]]' or length(s)>(case when k='bio' then 500 else 120 end)
      or (k='province' and s not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT'))
      or (k='hand' and s not in ('left','right','both'))
      or (k in ('avatar','cover') and s !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
      or (k='instagram' and s !~ '^https://(www[.])?instagram[.]com/[a-zA-Z0-9_.]+/?$')
      or (k='tiktok' and s !~ '^https://(www[.])?tiktok[.]com/@[a-zA-Z0-9_.]+/?$')
      or (k='youtube' and s !~ '^https://(www[.])?youtube[.]com/(@|channel/)[a-zA-Z0-9_.-]+/?$')
    then return false; end if;
  end loop;
  return true;
end $$;

create function bcr_app.profile_owner(target text) returns uuid
language sql stable set search_path=pg_catalog as $$
 select user_id from bcr_app.current_links where id_bcr=target
 union all select user_id from bcr_app.amateur_profiles where id_bcr=target
$$;
create function public.bcr_update_profile_v1(p_player text,p_patch jsonb,p_revision bigint)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.athlete(); item text; before_edit bcr_app.profile_details; revised bigint;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if not bcr_app.valid_profile_patch(p_patch) then return bcr_app.profile_error('invalid_input'); end if;
  perform from bcr_actif.registre where id_bcr=p_player for update;
  if bcr_app.profile_owner(p_player) is distinct from account then return bcr_app.profile_error('role_denied'); end if;
  select * into before_edit from bcr_app.profile_details where id_bcr=p_player for update;
  if p_revision is distinct from coalesce(before_edit.revision,0) then return bcr_app.profile_error('conflict'); end if;
  foreach item in array array['avatar','cover'] loop
    if p_patch->>item is not null and not exists(
      select from bcr_app.media m join bcr_app.media_files f using(media_id)
      where m.author_id=account and m.media_id=(p_patch->>item)::uuid and m.author_role='athlete'
        and f.use_case=item and f.state='ready') then return bcr_app.profile_error('invalid_input'); end if;
  end loop;
  insert into bcr_app.profile_details as d(id_bcr,author_id,fields)
    values(p_player,account,jsonb_strip_nulls(p_patch))
  on conflict(id_bcr) do update set fields=jsonb_strip_nulls(d.fields||p_patch),
    revision=d.revision+1,updated_at=clock_timestamp() returning revision into revised;
  return jsonb_build_object('ok',true,'revision',revised);
end $$;

create function public.bcr_profile_v1(p_player text)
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

create function public.bcr_find_profiles_v1(p_query text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[];
begin
  if p_query is null or length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.profile_error('invalid_input'); end if;
  -- Chaque mot cherché doit commencer un mot du nom, dans n'importe quel ordre, accents, majuscules et traits
  -- d'union ignorés : « normandin », « normandin jean » et « Jean-Nicolas » trouvent « Jean-Nicolas Normandin ».
  -- Les noms qui commencent par la recherche passent en premier. (Correctif bcr_profiles_v1_search_words, 2026-12-16.)
  words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
  if cardinality(words)=0 then return bcr_app.profile_error('invalid_input'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind) order by first desc,lower(name),id_bcr),'[]') into result from (
    select id_bcr,nom as name,case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end as kind,
      starts_with(bcr_sync.norm(nom),array_to_string(words,' ')) first
    from bcr_app.directory d
    where not exists(select from unnest(words) w where position(' '||w in ' '||bcr_sync.norm(d.nom))=0)
    order by 4 desc,lower(nom),id_bcr limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Le flux utilise les sièges validés et les semaines Glicko-2, sans relire les résultats bruts.
create function public.bcr_profile_timeline_v1(
  p_player text,p_limit integer default 20,p_offset integer default 0,p_snapshot timestamptz default null
) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; entries jsonb;
begin
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000
    or (p_offset>0 and p_snapshot is null) then return bcr_app.profile_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.profile_error('unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  if p_snapshot is not null and p_snapshot is distinct from stamp then return bcr_app.profile_error('conflict'); end if;
  with feed as (
    select jour d, 'match' kind,tournoi::text ref,rencontre item,
      jsonb_build_object('type','match','day',jour,'tournament',tournoi,'discipline',discipline,
        'won',won,'side',side,'games',games) payload
    from bcr_stats.seats_v1 where player=p_player
    union all
    select period_start,'rating',pool,'',
      jsonb_build_object('type','rating','week',period_start,'pool',pool,
        'rating',round(rating::numeric,1),'uncertainty',round(rd::numeric,1),'played',played)
    from bcr_stats.ratings_v1 where player=p_player
  )
  select coalesce(jsonb_agg(payload order by d desc,kind,ref,item),'[]') into entries from
    (select * from feed order by d desc,kind,ref,item limit p_limit+1 offset p_offset) q;
  return jsonb_build_object('ok',true,'snapshot',stamp,'id_bcr',p_player,
    'items',case when jsonb_array_length(entries)>p_limit then entries-p_limit else entries end,
    'next_offset',case when jsonb_array_length(entries)>p_limit then p_offset+p_limit end);
end $$;

revoke all on function bcr_app.mail_key(uuid),
  bcr_app.bind_claim(),
  bcr_app.profile_error(text),
  bcr_app.profile_rate(uuid),
  bcr_app.athlete(),
  bcr_app.valid_profile_patch(jsonb),
  bcr_app.profile_owner(text),
  public.bcr_profile_v1(text),
  public.bcr_find_profiles_v1(text,integer,integer),
  public.bcr_profile_timeline_v1(text,integer,integer,timestamptz),
  public.bcr_amateur_create_v1(text),
  public.bcr_claim_profile_v1(text,text),
  public.bcr_request_profile_v1(text),
  public.bcr_update_profile_v1(text,jsonb,bigint),
  public.bcr_admin_profile_cases_v1(text,integer,integer),
  public.bcr_admin_review_profile_v1(uuid,text,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.bcr_profile_v1(text),
  public.bcr_find_profiles_v1(text,integer,integer),
  public.bcr_profile_timeline_v1(text,integer,integer,timestamptz) to anon,authenticated;
grant execute on function public.bcr_amateur_create_v1(text),
  public.bcr_claim_profile_v1(text,text),
  public.bcr_request_profile_v1(text),
  public.bcr_update_profile_v1(text,jsonb,bigint),
  public.bcr_admin_profile_cases_v1(text,integer,integer),
  public.bcr_admin_review_profile_v1(uuid,text,uuid,uuid) to authenticated;

-- Ajustements des contrats 07, 08 et 09. Conserver les signatures et privilèges.
alter table bcr_app.media_files drop constraint media_files_use_case_check,
  add constraint media_files_use_case_check check(use_case in ('avatar','cover','portfolio','player'));
create or replace function bcr_app.account_state(account uuid) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare
  prefs bcr_app.account_settings; roles text[]; official text; amateur text; link_state text;
begin
  select * into prefs from bcr_app.account_settings where user_id=account;
  if not found then
    return jsonb_build_object('ok',true,'state','onboarding','roles','[]'::jsonb);
  end if;
  roles:=bcr_app.enabled_roles(account);
  if 'athlete'=any(roles) then
    select id_bcr,status into official,link_state from bcr_app.current_links where user_id=account;
    select id_bcr into amateur from bcr_app.amateur_profiles where user_id=account;
  end if;
  return jsonb_build_object('ok',true,'state','ready','locale',prefs.locale,
    'roles',roles,'active_role',case when prefs.last_role=any(roles) then prefs.last_role end,
    'athlete_id',official,'association',link_state,'amateur_id',amateur,
    'has_guardianship','parent'=any(roles) and exists(
      select from bcr_app.guardians where user_id=account),
    'has_club','coach'=any(roles) and exists(
      select from bcr_app.club_coaches where user_id=account),
    'contract_accepted','photographer'=any(roles));
end $$;

create or replace function bcr_app.preview_key(id uuid, purpose text) returns text
language sql immutable strict set search_path=pg_catalog as $$
  select id::text||case when purpose in ('avatar','cover') then '/'||purpose else '/watermarked' end
$$;

create or replace function public.bcr_media_upload_v1(
  p_use text,p_mime text,p_bytes integer,p_player text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  limits bcr_app.storage_limits;
  required_role text;
  id uuid;
  until_at timestamptz;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_use is null or p_use not in ('avatar','cover','portfolio','player') or
     (p_use='player')<>(p_player is not null) or
     p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp')
     or p_bytes is null or p_bytes not between 1 and 20971520 then
    return bcr_app.auth_error('invalid_input');
  end if;
  required_role:=case when p_use in ('avatar','cover') then 'athlete' else 'photographer' end;
  if not required_role=any(bcr_app.enabled_roles(account)) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Une cible de joueur reste une proposition privée, sans publication ni attribution à un match.
  if p_use='player' and not exists(select from bcr_app.directory where id_bcr=p_player) then
    return bcr_app.auth_error('role_denied');
  end if;
  -- Verrou limité aux réservations. Le plafond global empêche le dépassement par deux auteurs.
  select * into strict limits from bcr_app.storage_limits where singleton for update;
  if (select count(*) from bcr_app.media_files)>=limits.max_files
    or (select count(*) from bcr_app.media m join bcr_app.media_files f using(media_id)
        where m.author_id=account and m.author_role=required_role and (required_role<>'athlete' or f.use_case=p_use))
       >=(case when required_role='athlete' then 1 else limits.photographer_files end) then
    return jsonb_build_object('ok',false,'code','storage_quota','message',
      jsonb_build_object('fr','Limite de photos atteinte.','en','Photo limit reached.'));
  end if;
  until_at:=clock_timestamp()+limits.reservation_ttl;
  insert into bcr_app.media(author_id,author_role,kind) values(account,required_role,'photo')
    returning media_id into id;
  insert into bcr_app.media_files(media_id,use_case,mime,bytes,expires_at)
    values(id,p_use,p_mime,p_bytes,until_at);
  if p_use='player' then
    insert into bcr_app.media_players(media_id,id_bcr) values(id,p_player);
  end if;
  raise log '%',jsonb_build_object('event','bcr.media.reserved','purpose',p_use);
  return jsonb_build_object('ok',true,'media_id',id,'bucket','bcr-originals',
    'path',bcr_app.original_key(id),'expires_at',until_at);
end $$;

create or replace function public.bcr_media_ready_v1(p_media uuid,p_variant text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare f bcr_app.media_files; info jsonb;
begin
  select * into f from bcr_app.media_files where media_id=p_media for update;
  if not found or f.state not in ('uploaded','ready') or
     p_variant is distinct from (case when f.use_case in ('avatar','cover') then f.use_case else 'watermarked' end)
    then return bcr_app.auth_error('invalid_input'); end if;
  info:=bcr_app.object_info('bcr-previews',bcr_app.preview_key(p_media,f.use_case));
  if info is null or not coalesce(info->>'mime' in ('image/jpeg','image/webp'),false)
     or not coalesce((info->>'bytes')::bigint between 1 and 5242880,false)
    then return bcr_app.auth_error('invalid_input'); end if;
  update bcr_app.media_files set state='ready' where media_id=p_media;
  return jsonb_build_object('ok',true,'state','ready');
end $$;

create or replace function public.bcr_media_access_v1(p_media uuid,p_download boolean default false)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); purpose text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  select f.use_case into purpose from bcr_app.media_files f join bcr_app.media m using(media_id)
    where f.media_id=p_media and f.state='ready' and
      (m.author_id=account or (f.published_at<=statement_timestamp()
        and (f.use_case<>'player' or exists(
          select from bcr_app.media_players t join bcr_app.directory s using(id_bcr)
            where t.media_id=f.media_id))));
  if not found or p_download is null or (p_download and purpose in ('avatar','cover'))
    then return bcr_app.auth_error('role_denied'); end if;
  return jsonb_build_object('ok',true,'path',bcr_app.preview_key(p_media,purpose),
    'ttl',(select signed_seconds from bcr_app.storage_limits where singleton),'download',p_download);
end $$;

create or replace function public.bcr_track_event_v1(
  p_event text, p_consent boolean default false, p_guest uuid default null,
  p_player text default null, p_province text default null,
  p_feature text default null, p_ms integer default null, p_failed boolean default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  stamp timestamptz:=bcr_app.usage_now();
  d date:=bcr_app.usage_day(stamp);
  jwt_role text:=coalesce(auth.jwt()->>'role','anon');
  is_guest boolean:=jwt_role='anon' and auth.uid() is null;
  account uuid; actor_key uuid; guest_key uuid; registered timestamptz;
  first_visit timestamptz; first_day date; age_days int;
  prior bcr_app.activity_days;
  features constant text[]:=array['rankings','stats','profile','matches','photos','tournaments','search'];
  success constant jsonb:='{"ok":true}'::jsonb;
  invalid constant jsonb:=bcr_app.auth_error('invalid_input');
begin
  if p_event='performance' then
    -- Mesure technique de confiance sans identité. Aucun échantillon individuel conservé.
    if jwt_role<>'service_role' then return bcr_app.auth_error('role_denied'); end if;
    if p_feature is null or not (p_feature=any(features||array['auth','media','api']))
      or p_ms is null or p_ms not between 0 and 300000 or p_failed is null
      or num_nonnulls(p_guest,p_player,p_province)<>0 then return invalid; end if;
    perform bcr_app.add_usage(d,'tech',p_feature,p_ms,p_failed);
    return success;
  end if;
  if p_consent is not true then return '{"ok":true,"tracked":false}'::jsonb; end if;
  if p_event is null or not (p_event=any(features||array['open','interaction','signup']))
    or num_nonnulls(p_feature,p_ms,p_failed)<>0
    or (p_event='profile')<>(p_player is not null)
    or (p_province is not null and (is_guest or p_event<>'open' or
        p_province not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')))
    or (p_guest is not null and p_guest::text !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]')
    or ((is_guest or p_event='signup')<>(p_guest is not null))
    or (is_guest and p_event='signup') then return invalid; end if;
  if p_player is not null and (length(p_player)>64 or not exists(
    select from bcr_app.directory where id_bcr=p_player))
    then return invalid; end if;

  guest_key:=bcr_app.usage_actor(p_guest,true);
  if is_guest then
    actor_key:=guest_key;
  else
    account:=bcr_app.session_user_id();
    if account is null then return bcr_app.auth_error('session_required'); end if;
    select u.created_at into registered from bcr_app.users u
      join bcr_app.account_settings a using(user_id) where u.user_id=account;
    if not found then return bcr_app.auth_error('onboarding_required'); end if;
    actor_key:=bcr_app.usage_actor(account,false);
    age_days:=d-bcr_app.usage_day(registered);
  end if;
  perform bcr_app.trim_usage(32);
  -- Sérialiser les signaux d'un même compte, même s'ils arrivent de deux appareils.
  perform pg_advisory_xact_lock(hashtextextended(actor_key::text,9));
  if p_event='signup' then
    -- Une attribution maximum par compte et par visiteur. Réponse uniforme, aucune paire stockée.
    if registered<stamp-interval '24 hours' or registered>stamp then return success; end if;
    perform pg_advisory_xact_lock(hashtextextended(guest_key::text,9));
    select min(day),min(first_seen) into first_day,first_visit from bcr_app.activity_days
      where activity_days.guest and actor=guest_key and day>=d-89;
    if first_visit is null or first_visit>registered or first_visit<registered-interval '168 hours'
      or exists(select from bcr_app.activity_days where actor in (actor_key,guest_key) and converted and day>=d-89)
      then return success; end if;
    update bcr_app.activity_days set converted=true where day=first_day and activity_days.guest and actor=guest_key;
    insert into bcr_app.activity_days(day,guest,actor,first_seen,converted)
      values(d,false,actor_key,stamp,true)
      on conflict on constraint activity_days_pkey do update set converted=true;
    perform bcr_app.add_usage(first_day,'daily','converted');
    return success;
  end if;

  select * into prior from bcr_app.activity_days a
    where a.day=d and a.guest=is_guest and a.actor=actor_key;
  if not found then
    if is_guest then
      -- Garde-fou de staging contre la rotation illimitée de jetons anonymes.
      insert into bcr_app.usage_totals as t(day,metric,dimension,n) values(d,'daily','guest_slots',1)
        on conflict(day,metric,dimension) do update set n=t.n+1 where t.n<2000;
      if not found then return bcr_app.auth_error('rate_limited'); end if;
      if not exists(select from bcr_app.activity_days a where a.guest and a.actor=actor_key and day>=d-89) then
        perform bcr_app.add_usage(d,'daily','new_guests');
      end if;
    end if;
    insert into bcr_app.activity_days(day,guest,actor,first_seen)
      values(d,is_guest,actor_key,stamp) returning * into prior;
  end if;
  if prior.calls>=300 then return bcr_app.auth_error('rate_limited'); end if;
  update bcr_app.activity_days a set opened=a.opened or p_event='open',
    engaged=a.engaged or p_event<>'open',province=coalesce(p_province,a.province),calls=a.calls+1
    where a.day=d and a.guest=is_guest and a.actor=actor_key;
  if (p_event='open' and not prior.opened) or (p_event<>'open' and not prior.engaged) then
    perform bcr_app.add_usage(d,'daily',(case when is_guest then 'guest_' else 'member_' end)||
      (case when p_event='open' then 'open' else 'engaged' end));
    if not is_guest and age_days in (1,7,30) then
      perform bcr_app.add_usage(d-age_days,'retention',
        (case when p_event='open' then 'open_' else 'engaged_' end)||age_days::text);
    end if;
  end if;
  if p_event=any(features) then perform bcr_app.add_usage(d,'feature',p_event); end if;
  if p_event='profile' then perform bcr_app.add_usage(d,'profile',p_player); end if;
  return success;
end $$;

create or replace function public.bcr_admin_metrics_v1(
  p_days integer default 30, p_limit integer default 10, p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  d date:=bcr_app.usage_day(bcr_app.usage_now());
  since date;
  eligible bigint; claimed bigint; guests bigint; conversions bigint;
  activity jsonb; features jsonb; top_profiles jsonb; tech jsonb; roles jsonb;
  provinces jsonb; clubs jsonb; registrations jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_days is null or p_days not between 1 and 90 or p_limit is null or p_limit not between 1 and 50
     or p_offset is null or p_offset not between 0 and 100000 then
    return bcr_app.auth_error('invalid_input');
  end if;
  since:=d-p_days+1;
  select count(*) into eligible from bcr_actif.registre where cle_interne not like 'amateur|%';
  select count(*) into claimed from bcr_app.current_links;
  select coalesce(sum(n) filter(where dimension='new_guests'),0),
         coalesce(sum(n) filter(where dimension='converted'),0) into guests,conversions
    from bcr_app.usage_totals where day between since and d and metric='daily';

  with by_actor as (
    select guest,actor,max(day) filter(where opened) last_open,max(day) filter(where engaged) last_action
    from bcr_app.activity_days where day between d-29 and d group by guest,actor
  ), windows as (
    select days,
      count(*) filter(where not guest and last_open>d-days) member_open,
      count(*) filter(where not guest and last_action>d-days) member_engaged,
      count(*) filter(where guest and last_open>d-days) guest_open,
      count(*) filter(where guest and last_action>d-days) guest_engaged
    from unnest(array[1,7,30]) days left join by_actor on true group by days
  )
  select jsonb_object_agg(days::text,to_jsonb(w)-'days') into activity from windows w;
  select jsonb_build_object('1',coalesce(sum(signups) filter(where day=d),0),
      '7',coalesce(sum(signups) filter(where day>=d-6),0),'30',coalesce(sum(signups),0))
      into registrations from bcr_app.registration_days(d-29,d);

  -- Un compte multirôle compte une fois dans chaque rôle, même s'il a changé de mode.
  select coalesce(jsonb_object_agg(role,n),'{}') into roles from (
    select r.role,count(*) n from bcr_app.user_roles r join bcr_app.account_settings a using(user_id)
    where a.blocked_at is null and (r.role<>'photographer' or
      (a.age_band='adult' and r.contract_version=(bcr_app.latest_contract()).version)) group by r.role
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by views desc,feature),'[]') into features from (
    select dimension feature,sum(n) views from bcr_app.usage_totals where metric='feature'
      and day between since and d group by dimension
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by views desc,id_bcr),'[]') into top_profiles from (
    select s.id_bcr,r.nom,sum(t.n) views from bcr_app.usage_totals t
    join bcr_app.directory s on s.id_bcr=t.dimension
    join bcr_actif.registre r on r.id_bcr=s.id_bcr
    where metric='profile' and day between since and d group by s.id_bcr,r.nom
    order by views desc,s.id_bcr limit p_limit offset p_offset
  ) q;
  select coalesce(jsonb_agg(to_jsonb(q) order by feature),'[]') into tech from (
    select dimension feature,sum(n) samples,sum(failed) errors,
      round(sum(elapsed_ms)/nullif(sum(n),0),1) mean_ms,
      round(100*sum(failed)/nullif(sum(n),0),2) error_pct
    from bcr_app.usage_totals where metric='tech' and day between since and d group by dimension
  ) q;
  -- Province facultative de la dernière ouverture renseignée, sans géolocalisation.
  select coalesce(jsonb_object_agg(province,n),'{}') into provinces from (
    select province,count(*) n from (
      select distinct on(actor) actor,province from bcr_app.activity_days
      where not guest and day between since and d and province is not null order by actor,day desc
    ) v group by province
  ) q;
  -- Appartenance connue, sans déduire le club d'un favori, d'un nom ou d'un numéro.
  with members as (
    select club_id,user_id from bcr_app.club_coaches
    union select c.club_id,p.user_id from bcr_app.club_members c join bcr_app.current_links p using(id_bcr)
    union select c.club_id,a.user_id from bcr_app.club_members c join bcr_app.amateur_profiles a using(id_bcr)
  )
  select coalesce(jsonb_agg(to_jsonb(q) order by accounts desc,club_id),'[]') into clubs from (
    select c.club_id,c.name,count(*) accounts from members m join bcr_app.clubs c using(club_id)
    where exists(select from bcr_app.activity_days a where not a.guest
      and a.actor=bcr_app.usage_actor(m.user_id,false) and a.day between since and d and (a.opened or a.engaged))
    group by c.club_id,c.name order by accounts desc,c.club_id limit p_limit offset p_offset
  ) q;
  return jsonb_build_object('ok',true,'through',d,'days',p_days,
    'accounts',(select count(*) from bcr_app.users),'signups',registrations,'activity',activity,
    'profiles',jsonb_build_object('eligible',eligible,'claimed',claimed,
       'claimed_pct',round(100.0*claimed/nullif(eligible,0),2)),
    'guest_cohort',jsonb_build_object('visitors',guests,'converted',conversions,
       'conversion_pct',round(100.0*conversions/nullif(guests,0),2)),
    'paid_subscribers',null,'roles',roles,'features',features,'top_profiles',top_profiles,
    'provinces',provinces,'clubs',clubs,'performance',tech,'limit',p_limit,'offset',p_offset);
end $$;
