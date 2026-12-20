-- 34 • Publication d'un moment fort par un administrateur qui atteste les droits (remplace highlight_consented de 20).
-- Appliquée sur BCR-staging le 2026-12-18 (version 20261218165521, nom « bcr_highlight_publish »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 ad139aa1e1e582b42a60fe035dd9cd21).
-- ---- SQL appliqué ----
-- BCR-staging uniquement. Une attestation explicite par extrait et par approbation.
do $$ begin
 if trim((select prosrc from pg_proc where oid='bcr_app.highlight_consented(uuid)'::regprocedure)) is distinct from 'select false'
 then raise exception 'Contrôle de consentement déjà modifié'; end if;
end $$;

alter table bcr_app.highlights
 add column rights_verified_by uuid references bcr_app.users,
 add column rights_verified_at timestamptz,
 add check ((rights_verified_by is null)=(rights_verified_at is null));

create or replace function bcr_app.highlight_consented(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select from bcr_app.highlights where clip_id=target
  and rights_verified_by is not null and rights_verified_at>=approved_at)
$$;

create function public.bcr_admin_highlight_publish_v1(p_clip uuid,p_rights_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=bcr_app.session_user_id(); stamp timestamptz;
begin
 if actor is null or not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
 if p_rights_confirmed is not true then return bcr_app.highlight_error('invalid_input'); end if;
 if not bcr_app.media_rate(actor) then return bcr_app.auth_error('rate_limited'); end if;
 perform from bcr_app.highlights h join bcr_app.video_clips c using(clip_id)
 where h.clip_id=p_clip and h.state='approved' and h.suspended_at is null and c.state='ready'
 for update of h,c;
 if not found then return bcr_app.highlight_error('highlight_unavailable'); end if;
 if not bcr_app.highlight_consented(p_clip) then
  stamp:=clock_timestamp();
  update bcr_app.highlights set rights_verified_by=actor,rights_verified_at=stamp,approved_at=stamp where clip_id=p_clip;
  perform bcr_app.log_highlight(p_clip,actor,'admin','approve',jsonb_build_object('public_rights_verified',true));
 end if;
 return jsonb_build_object('ok',true,'visible',bcr_app.highlight_visible(p_clip));
end $$;

revoke all on function public.bcr_admin_highlight_publish_v1(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_highlight_publish_v1(uuid,boolean) to authenticated;
