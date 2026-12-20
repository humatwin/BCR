-- 35 • Modification par un administrateur du type et du texte d'un moment fort.
-- Appliquée sur BCR-staging le 2026-12-18 (version 20261218170019, nom « bcr_highlight_update »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 e2492213399660467923a8446779c853).
-- ---- SQL appliqué ----
-- Modification limitée au texte et au type. Conserver la rencontre, les joueurs et les droits.
create function public.bcr_admin_highlight_update_v1(p_clip uuid,p_kind text,p_caption text,
 p_previous_kind text,p_previous_caption text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=bcr_app.session_user_id(); h bcr_app.highlights;
 clean text:=bcr_app.highlight_caption(p_caption);
begin
 if actor is null or bcr_app.usage_admin() is not true then return bcr_app.auth_error('role_denied'); end if;
 if not bcr_app.media_rate(actor) then return bcr_app.auth_error('rate_limited'); end if;
 if bcr_app.highlight_kind(p_kind) is null or clean='' then return bcr_app.highlight_error('invalid_input'); end if;
 select h1.* into h from bcr_app.highlights h1 join bcr_app.video_clips c using(clip_id)
 where h1.clip_id=p_clip and c.state<>'deleting' for update of h1;
 if not found then return bcr_app.highlight_error('highlight_unavailable'); end if;
 if (h.kind,h.caption) is distinct from (p_previous_kind,p_previous_caption) then
  return jsonb_build_object('ok',false,'code','highlight_changed','message',jsonb_build_object(
   'fr','Ce moment fort a changé. Ferme puis rouvre l’éditeur.','en','This highlight changed. Close and reopen the editor.'));
 end if;
 update bcr_app.highlights set kind=p_kind,caption=clean where clip_id=p_clip;
 perform bcr_app.log_highlight(p_clip,actor,'admin','edit',jsonb_build_object('kind',p_kind));
 return jsonb_build_object('ok',true,'state',h.state);
end $$;
revoke all on function public.bcr_admin_highlight_update_v1(uuid,text,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_highlight_update_v1(uuid,text,text,text,text) to authenticated;
