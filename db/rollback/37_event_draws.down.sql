-- Retrait de 37 : retire les deux lectures publiques et leurs fonctions internes. Aucune table ni donnée.
drop function public.bcr_event_draw_v1(uuid,text),public.bcr_event_v1(uuid),bcr_app.event_info(uuid),
  bcr_app.event_draw_matches(uuid),bcr_app.round_info(text),bcr_app.event_page_error(text);
