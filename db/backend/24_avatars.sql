-- Migration 24 : photo de profil des athlètes, visible par tous (décision du propriétaire, 2026-12-16).
-- L'iPhone recadre la photo en 512×512 (JPEG, moins de 1 Mio) et la dépose lui-même dans un compartiment
-- public : pas de service photo à héberger, aucun coût. L'avatar n'a ni filigrane ni original à protéger.
-- Seul le titulaire d'une fiche (compte athlète associé) écrit sous `<id_bcr>/`. Les invités lisent.
-- Les photos de photographes gardent le circuit privé des étapes 3 et 7, inchangé.

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('bcr-avatars','bcr-avatars',true,1048576,array['image/jpeg'])
on conflict(id) do update set public=true,file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

create table if not exists bcr_app.profile_avatars (
  id_bcr text primary key,
  user_id uuid not null,
  version bigint not null,
  updated_at timestamptz not null default clock_timestamp()
);
alter table bcr_app.profile_avatars enable row level security;
revoke all on bcr_app.profile_avatars from public,anon,authenticated;

-- Écriture permise sur `<id_bcr>/avatar.jpg` seulement, et seulement au titulaire athlète de la fiche.
create or replace function public.bcr_avatar_can_write_v1(p_name text) returns boolean
language plpgsql stable security definer set search_path=pg_catalog as $$
declare target text:=split_part(p_name,'/',1);
begin
  return p_name is not null and p_name=target||'/avatar.jpg'
    and bcr_app.athlete() is not null
    and bcr_app.profile_owner(target)=bcr_app.athlete();
end $$;
revoke all on function public.bcr_avatar_can_write_v1(text) from public,anon,authenticated;
grant execute on function public.bcr_avatar_can_write_v1(text) to authenticated;

drop policy if exists bcr_avatars_select on storage.objects;
drop policy if exists bcr_avatars_insert on storage.objects;
drop policy if exists bcr_avatars_update on storage.objects;
drop policy if exists bcr_avatars_delete on storage.objects;
-- Lecture par l'API pour le titulaire : nécessaire au remplacement (upsert). Les autres lisent l'URL publique.
create policy bcr_avatars_select on storage.objects for select to authenticated
  using (bucket_id='bcr-avatars' and public.bcr_avatar_can_write_v1(name));
create policy bcr_avatars_insert on storage.objects for insert to authenticated
  with check (bucket_id='bcr-avatars' and public.bcr_avatar_can_write_v1(name));
create policy bcr_avatars_update on storage.objects for update to authenticated
  using (bucket_id='bcr-avatars' and public.bcr_avatar_can_write_v1(name))
  with check (bucket_id='bcr-avatars' and public.bcr_avatar_can_write_v1(name));
create policy bcr_avatars_delete on storage.objects for delete to authenticated
  using (bucket_id='bcr-avatars' and public.bcr_avatar_can_write_v1(name));

-- Après le dépôt : publie la photo (version = horodatage, pour que les caches la rafraîchissent).
-- p_remove=true retire la photo de la fiche ; l'app efface ensuite le fichier.
create or replace function public.bcr_set_avatar_v1(p_player text,p_remove boolean default false)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.athlete(); stamp bigint;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if p_player is null or p_remove is null then return bcr_app.profile_error('invalid_input'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if bcr_app.profile_owner(p_player) is distinct from account then return bcr_app.profile_error('role_denied'); end if;
  if p_remove then
    delete from bcr_app.profile_avatars where id_bcr=p_player;
    return jsonb_build_object('ok',true,'id_bcr',p_player,'avatar_url',null);
  end if;
  if not exists(select from storage.objects where bucket_id='bcr-avatars' and name=p_player||'/avatar.jpg')
    then return bcr_app.profile_error('invalid_input'); end if;
  stamp:=(extract(epoch from clock_timestamp())*1000)::bigint;
  insert into bcr_app.profile_avatars(id_bcr,user_id,version) values(p_player,account,stamp)
    on conflict(id_bcr) do update set user_id=excluded.user_id,version=excluded.version,updated_at=clock_timestamp();
  return jsonb_build_object('ok',true,'id_bcr',p_player,
    'avatar_url','storage/v1/object/public/bcr-avatars/'||p_player||'/avatar.jpg?v='||stamp);
end $$;
revoke all on function public.bcr_set_avatar_v1(text,boolean) from public,anon,authenticated;
grant execute on function public.bcr_set_avatar_v1(text,boolean) to authenticated;

-- Lecture pour tous : chemins des photos d'une liste de fiches (une page de classement, une fiche,
-- un face-à-face). 100 fiches au plus. Une fiche absente de l'annuaire public n'a pas de photo.
create or replace function public.bcr_avatars_v1(p_players text[])
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_players is null or cardinality(p_players)>100 then return bcr_app.profile_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'items',coalesce((
    select jsonb_agg(jsonb_build_object('id_bcr',a.id_bcr,
      'avatar_url','storage/v1/object/public/bcr-avatars/'||a.id_bcr||'/avatar.jpg?v='||a.version))
    from bcr_app.profile_avatars a join bcr_app.directory d on d.id_bcr=a.id_bcr
    where a.id_bcr=any(p_players)),'[]'));
end $$;
revoke all on function public.bcr_avatars_v1(text[]) from public,anon,authenticated;
grant execute on function public.bcr_avatars_v1(text[]) to anon,authenticated;
