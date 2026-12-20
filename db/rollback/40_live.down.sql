-- Retrait de 40 : supprime les lives enregistrés (titres, joueurs, scores saisis par l'administrateur).
drop function public.bcr_live_v1();
drop function public.bcr_admin_live_save_v1(uuid,integer,jsonb);
drop function public.bcr_admin_lives_v1();
drop function bcr_app.live_json(bcr_app.lives);
drop function bcr_app.youtube_id(text);
drop function bcr_app.live_error(text,text);
drop table bcr_app.lives;
