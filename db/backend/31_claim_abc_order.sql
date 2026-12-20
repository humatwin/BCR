-- 31 • Liaison d'une fiche : accepte l'ordre ABC « Nom, Prénom ». Requiert 30 (PR 23) installée avant.
-- Appliquée sur BCR-staging le 2026-12-17 (version 20261217033506, nom « bcr_claim_abc_order_v1 »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 84ad9a112c29ed534db51486a584354b).
-- ---- SQL appliqué ----
-- Après bcr_admins_v1. Conserve la signature, les droits, les verrous et les contrôles d'identité.
do $$ begin
 if md5(pg_get_functiondef('public.bcr_claim_profile_v1(text,text)'::regprocedure)) <> '9b271275d06bdd1ad04cb65d7b135fb6'
 then raise exception 'La fonction de liaison a changé. Vérifier la version avant migration.'; end if;
end $$;
CREATE OR REPLACE FUNCTION public.bcr_claim_profile_v1(p_name text, p_member text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  account uuid:=bcr_app.athlete(); code text:=upper(btrim(p_member)); canonical text;
  target text; saved text; state text; denied jsonb:=bcr_app.profile_error('unavailable'); until timestamptz;
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if code is null or code !~ '^[A-Z]{2,3}[0-9]{1,12}$' or p_name is null
     or length(btrim(p_name)) not between 2 and 150 or p_name~'[[:cntrl:]<>]' then return denied; end if;
  -- Verrou du compte : le décompte des échecs reste exact sous concurrence. Le blocage vaut aussi pour une bonne réponse.
  perform from bcr_app.users where user_id=account for update;
  until:=bcr_app.claim_locked_until(account);
  if until is not null then
    return bcr_app.safety_error('claim_locked')||jsonb_build_object('retry_after',until);
  end if;
  canonical:=bcr_actif.nom_cle(p_name);
  select r.id_bcr,r.nom into target,saved from bcr_actif.registre r
    where r.cle_interne='member|'||code for update;
  if not found then return bcr_app.claim_denied(account,null,'no_match'); end if;
  if nullif(canonical,'') is null or canonical is distinct from bcr_actif.nom_cle(saved)
    or not exists(select from bcr_app.directory where id_bcr=target)
    then return bcr_app.claim_denied(account,target,'no_match'); end if;
  select status into state from bcr_app.current_links where user_id=account and id_bcr=target;
  if not found then
    -- Une dissociation ne réouvre jamais une course au premier inscrit.
    if exists(select from bcr_app.player_claims where id_bcr=target and status in ('withdrawn','revoked'))
      then return bcr_app.claim_denied(account,target,'closed'); end if;
    if exists(select from bcr_sync.current_abc where member_no=code
          and nullif(btrim(full_name),'') is not null
          -- ABC publie « Nom, Prénom ». Le registre attend « Prénom Nom ».
          -- Une seule virgule et deux parties non vides, sans tri approximatif des mots.
          and case
            when strpos(full_name, ',') = 0 then bcr_actif.nom_cle(full_name) is distinct from canonical
            when full_name ~ '^[^,]+,[^,]+$'
              and nullif(bcr_actif.nom_cle(split_part(full_name, ',', 1)), '') is not null
              and nullif(bcr_actif.nom_cle(split_part(full_name, ',', 2)), '') is not null
            then bcr_actif.nom_cle(split_part(full_name, ',', 2) || ' ' || split_part(full_name, ',', 1)) is distinct from canonical
            else true
          end)
       or exists(select from bcr_actif.candidats where num=code and bcr_actif.nom_cle(nom)<>canonical)
      then return bcr_app.claim_denied(account,target,'name_conflict'); end if;
    begin
      insert into bcr_app.player_claims(user_id,id_bcr,status) values(account,target,'linked');
      update bcr_app.player_claims set status='rejected' where user_id=account and id_bcr=target and status='pending';
      state:='linked';
    exception when unique_violation then
      -- Fiche détenue par un autre compte, avec nom et numéro exacts : usurpation ou contestation à examiner.
      -- Sinon le compte détient déjà une fiche ou son courriel en couvre une autre (own_limit).
      return bcr_app.claim_denied(account,target,case when exists(select from bcr_app.player_claims
        where id_bcr=target and status in ('linked','approved') and user_id<>account) then 'held' else 'own_limit' end);
    end;
    raise log '%',jsonb_build_object('event','bcr.profile.linked');
  end if;
  return jsonb_build_object('ok',true,'id_bcr',target,'status',state);
end $function$;