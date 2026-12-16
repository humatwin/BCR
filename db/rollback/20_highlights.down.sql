-- Retrait de 20 à vide uniquement, sans CASCADE. Refusé dès qu'un moment fort existe.
-- Les extraits de l'étape 12 ne sont pas touchés.
lock table bcr_app.highlights,bcr_app.highlight_players,bcr_app.highlight_tag_blocks,bcr_app.highlight_log
  in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.highlights) or exists(select from bcr_app.highlight_log)
    then raise exception 'Moments forts présents. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_highlight_submit_v1(uuid,text,text,numeric),
  public.bcr_admin_highlight_edit_v1(uuid,text,text,date,text,text[]),
  public.bcr_admin_highlight_review_v1(uuid,text,text),
  public.bcr_highlight_untag_v1(uuid,text),
  public.bcr_admin_highlights_v1(text,integer,integer),
  public.bcr_highlights_v1(text,uuid,date,text,integer,timestamptz,uuid),
  public.bcr_highlight_v1(uuid),
  public.bcr_highlight_access_v1(uuid,text),
  bcr_app.highlight_card(uuid),
  bcr_app.highlight_auto_players(uuid),
  bcr_app.log_highlight(uuid,uuid,text,text,jsonb),
  bcr_app.highlight_caption(text),
  bcr_app.highlight_error(text),
  bcr_app.highlight_visible(uuid),
  bcr_app.highlight_consented(uuid);
drop table bcr_app.highlight_log;
drop table bcr_app.highlight_tag_blocks;
drop table bcr_app.highlight_players;
drop table bcr_app.highlights;
drop function bcr_app.highlight_kind(text);
