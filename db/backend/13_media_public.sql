-- 13 • Vue invité des photos publiées et nom de crédit facultatif.
-- Une transaction après 12. Décisions du propriétaire (2026-12-15) :
--   1. les visiteurs sans compte voient les photos publiées, sans pouvoir les télécharger ;
--   2. pas de badge nominatif : seul le logo BCR, blanc et transparent, marque les photos.
-- Le nom de crédit n'est donc plus exigé au dépôt. La table et bcr_photographer_credit_v1 restent
-- en place (rien n'est supprimé), pour un affichage éventuel plus tard.
do $$ begin
  if to_regclass('bcr_app.photographer_credits') is null
    or to_regprocedure('public.bcr_media_public_v1(uuid,text)') is not null
  then raise exception 'Installer 13 une seule fois, après 12' using errcode='55000'; end if;
end $$;

-- Lecture invitée : mêmes photos que voit un membre qui n'en est pas l'auteur (prêtes et publiées,
-- joueur identifié présent dans l'annuaire), jamais l'original et jamais en téléchargement.
-- Aucune session, donc aucun quota par compte : le service média plafonne les appels invités
-- (BCR_GUEST_URLS_PER_MINUTE) et la passerelle doit limiter par adresse IP.
create function public.bcr_media_public_v1(p_media uuid,p_size text default 'large')
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare purpose text;
begin
  if p_media is null or p_size is null or p_size not in ('thumb','large') then
    return bcr_app.auth_error('invalid_input');
  end if;
  select f.use_case into purpose from bcr_app.media_files f
    where f.media_id=p_media and f.state='ready' and f.published_at<=statement_timestamp()
      and (f.use_case<>'player' or exists(
        select from bcr_app.media_players t join bcr_app.directory s using(id_bcr)
          where t.media_id=f.media_id));
  if not found or (p_size='thumb' and purpose in ('avatar','cover')) then
    return bcr_app.auth_error('role_denied');
  end if;
  return jsonb_build_object('ok',true,
    'path',case when p_size='thumb' then bcr_app.thumb_key(p_media) else bcr_app.preview_key(p_media,purpose) end,
    'ttl',(select signed_seconds from bcr_app.storage_limits where singleton),'download',false);
end $$;
revoke all on function public.bcr_media_public_v1(uuid,text) from public;
grant execute on function public.bcr_media_public_v1(uuid,text) to anon,authenticated,service_role;

-- 12 : même contrat, sans exiger de nom de crédit (le badge nominatif est abandonné).
create or replace function public.bcr_media_upload_v1(
  p_use text,p_mime text,p_bytes integer,p_player text default null,p_sha256 text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id();
  limits bcr_app.storage_limits;
  required_role text;
  id uuid;
  until_at timestamptz;
  digest bytea;
  previous bcr_app.media_files;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_use is null or p_use not in ('avatar','cover','portfolio','player') or
     (p_use='player')<>(p_player is not null) or
     p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp')
     or p_bytes is null or p_bytes not between 1 and 20971520
     or (p_sha256 is not null and p_sha256!~'^[0-9a-f]{64}$') then
    return bcr_app.auth_error('invalid_input');
  end if;
  required_role:=case when p_use in ('avatar','cover') then 'athlete' else 'photographer' end;
  if not required_role=any(bcr_app.enabled_roles(account)) then
    return bcr_app.auth_error('role_denied');
  end if;
  if p_use='player' and not exists(select from bcr_app.directory where id_bcr=p_player) then
    return bcr_app.auth_error('role_denied');
  end if;
  digest:=decode(p_sha256,'hex');
  -- Verrou limité aux réservations. Le plafond global empêche le dépassement par deux auteurs.
  select * into strict limits from bcr_app.storage_limits where singleton for update;
  if digest is not null then
    select f.* into previous from bcr_app.media_hashes h join bcr_app.media_files f using(media_id)
      where h.author_id=account and h.sha256=digest for update of f;
    if found then
      -- Une réservation expirée et jamais confirmée libère l'empreinte. Le nettoyage reste au serveur.
      if previous.state='pending' and previous.expires_at<=clock_timestamp() then
        update bcr_app.media_files set state='deleting',published_at=null,publish_requested_at=null
          where media_id=previous.media_id;
        delete from bcr_app.media_hashes where media_id=previous.media_id;
      else
        return bcr_app.media_error('duplicate_photo')||jsonb_build_object('media_id',previous.media_id);
      end if;
    end if;
  end if;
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
  if digest is not null then
    insert into bcr_app.media_hashes(author_id,sha256,media_id) values(account,digest,id);
  end if;
  if p_use='player' then
    insert into bcr_app.media_players(media_id,id_bcr) values(id,p_player);
    perform bcr_app.log_media(id,account,'author','attribute',jsonb_build_object('players',jsonb_build_array(p_player)));
  end if;
  raise log '%',jsonb_build_object('event','bcr.media.reserved','purpose',p_use);
  return jsonb_build_object('ok',true,'media_id',id,'bucket','bcr-originals',
    'path',bcr_app.original_key(id),'expires_at',until_at);
end $$;

