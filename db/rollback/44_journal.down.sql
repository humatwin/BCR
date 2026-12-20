-- Retrait de 44 : refusé dès qu'une édition existe (le contenu publié et son historique ne se perdent pas par accident).
do $$ begin
  if exists(select from bcr_app.journal_editions) then
    raise exception 'Des éditions du Journal existent : les exporter et les supprimer volontairement avant de retirer 44'
      using errcode='55000';
  end if;
end $$;
drop function public.bcr_journal_personal_v1(date,text),public.bcr_journal_player_v1(text),
  public.bcr_journal_archive_v1(integer,integer),public.bcr_journal_edition_v1(date),public.bcr_journal_home_v1(),
  public.bcr_admin_journal_log_v1(uuid),public.bcr_admin_journal_state_v1(uuid,integer,text),
  public.bcr_admin_journal_save_v1(uuid,integer,jsonb),public.bcr_admin_journal_get_v1(uuid),
  public.bcr_admin_journal_generate_v1(date,integer),public.bcr_admin_journal_v1(integer,integer),
  bcr_app.journal_log_write(uuid,uuid,text,int,jsonb),bcr_app.journal_admin_json(bcr_app.journal_editions),
  bcr_app.journal_visible(bcr_app.journal_editions),bcr_app.journal_generate_content(date),
  bcr_app.journal_highlights(date),bcr_app.journal_mentions(date),bcr_app.journal_rankings(),
  bcr_app.journal_month_matches(date),bcr_app.journal_person(text),bcr_app.journal_published(bcr_app.journal_editions),
  bcr_app.journal_month_name(date),bcr_app.journal_default_publish(date),bcr_app.journal_error(text,text);
drop table bcr_app.journal_log,bcr_app.journal_editions;
