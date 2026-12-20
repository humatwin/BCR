-- 33 • Photo JPEG de couverture des annonces de l'accueil (après 27).
-- Appliquée sur BCR-staging le 2026-12-18 (version 20261218164024, nom « bcr_announcement_photos »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 3bf389cc8391acaef821e7b2268c0500).
-- ---- SQL appliqué ----
-- Après 27. JPEG de couverture borné, écrit avec le texte et la même révision.
-- Les listes et le journal ne transportent que la référence opaque. Droits de 27 conservés.
alter table bcr_app.announcements
  add column photo_id uuid unique,
  add column photo_jpeg bytea,
  add constraint announcement_photo_valid check (
    (photo_id is null)=(photo_jpeg is null) and octet_length(photo_jpeg) between 64 and 300000
  );

create or replace function bcr_app.announcement_json(a bcr_app.announcements) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',a.announcement_id,'photo_id',a.photo_id,'state',a.state,'title_fr',a.title_fr,'title_en',a.title_en,
    'body_fr',a.body_fr,'body_en',a.body_en,'label_fr',a.label_fr,'label_en',a.label_en,
    'link_kind',a.link_kind,'link_target',a.link_target,'pin',a.pin,'starts_at',a.starts_at,'ends_at',a.ends_at,
    'revision',a.revision,'created_at',a.created_at,'updated_at',a.updated_at,'published_at',a.published_at,
    'live',a.state='published' and a.starts_at<=statement_timestamp()
      and (a.ends_at is null or a.ends_at>statement_timestamp()))
$$;

create or replace function bcr_app.announcement_save(actor uuid,p_id uuid,p_revision integer,p_fields jsonb) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare
  a bcr_app.announcements; k text; creating boolean:=p_id is null;
  allowed text[]:=array['title_fr','title_en','body_fr','body_en','label_fr','label_en','link_kind','link_target',
    'pin','starts_at','ends_at','photo_jpeg'];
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
        when 'photo_jpeg' then
          if octet_length(p_fields->>k)>400000 then return bcr_app.announcement_error('invalid_field',k); end if;
          a.photo_jpeg:=decode(p_fields->>k,'base64');
          if a.photo_jpeg is null then a.photo_id:=null;
          elsif octet_length(a.photo_jpeg) not between 64 and 300000
            or substring(a.photo_jpeg from 1 for 3)<>decode('ffd8ff','hex')
            or substring(a.photo_jpeg from octet_length(a.photo_jpeg)-1)<>decode('ffd9','hex')
          then return bcr_app.announcement_error('invalid_field',k);
          else a.photo_id:=gen_random_uuid(); end if;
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
        starts_at,ends_at,created_by,updated_by,photo_id,photo_jpeg)
      values(a.title_fr,a.title_en,a.body_fr,a.body_en,a.label_fr,a.label_en,a.link_kind,a.link_target,a.pin,
        a.starts_at,a.ends_at,actor,actor,a.photo_id,a.photo_jpeg)
      returning * into a;
  else
    update bcr_app.announcements set title_fr=a.title_fr,title_en=a.title_en,body_fr=a.body_fr,body_en=a.body_en,
        label_fr=a.label_fr,label_en=a.label_en,link_kind=a.link_kind,link_target=a.link_target,pin=a.pin,
        starts_at=a.starts_at,ends_at=a.ends_at,photo_id=a.photo_id,photo_jpeg=a.photo_jpeg,revision=revision+1,updated_by=actor,updated_at=clock_timestamp()
      where announcement_id=p_id returning * into a;
  end if;
  insert into bcr_app.announcement_log(announcement_id,actor,action,revision,snapshot)
    values(a.announcement_id,actor,case when creating then 'create' else 'update' end,a.revision,bcr_app.announcement_json(a));
  return jsonb_build_object('ok',true,'announcement',bcr_app.announcement_json(a));
end $$;

create or replace function public.bcr_home_announcements_v1(p_locale text default null) returns jsonb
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
  select coalesce(jsonb_agg(jsonb_build_object('id',x.announcement_id,'photo_id',x.photo_id,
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

-- La visibilité est vérifiée à chaque lecture. Pas de lien public permanent.
create function bcr_app.announcement_photo(p_photo uuid) returns jsonb
language sql stable security definer set search_path=pg_catalog as $$
  select coalesce((select jsonb_build_object('ok',true,'jpeg',replace(encode(photo_jpeg,'base64'),chr(10),''))
    from bcr_app.announcements where photo_id=p_photo and
      ((state='published' and starts_at<=statement_timestamp() and (ends_at is null or ends_at>statement_timestamp()))
       or (auth.uid() is not null and bcr_app.usage_admin() is true))),
    bcr_app.announcement_error('not_found'))
$$;
create function public.bcr_announcement_photo_v1(p_photo uuid) returns jsonb
language sql stable security invoker set search_path=pg_catalog begin atomic
  select bcr_app.announcement_photo(p_photo);
end;
revoke all on function bcr_app.announcement_photo(uuid),public.bcr_announcement_photo_v1(uuid)
  from public,anon,authenticated,service_role;
grant execute on function bcr_app.announcement_photo(uuid),public.bcr_announcement_photo_v1(uuid)
  to anon,authenticated;
