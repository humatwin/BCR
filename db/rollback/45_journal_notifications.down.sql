-- Retrait de 45 : refusé dès qu'une notification du Journal existe (la catégorie disparaît avec lui).
do $$ begin
  if exists(select from bcr_app.notifications where category='journal')
    or exists(select from bcr_app.notification_prefs where category='journal')
  then raise exception 'Des notifications ou préférences « journal » existent : retrait refusé' using errcode='55000'; end if;
end $$;
select cron.unschedule('bcr-staging-journal');

create function pg_temp.patch(fn regprocedure,old text,new text) returns void language plpgsql as $$
declare d text:=pg_get_functiondef(fn);
begin
  if (length(d)-length(replace(d,old,'')))/length(old)<>1 then
    raise exception 'Passage introuvable ou ambigu dans %',fn using errcode='55000'; end if;
  execute replace(d,old,new);
end $$;
select pg_temp.patch('bcr_app.notification_category(text)'::regprocedure,
  $x$('account','Mon compte et ma fiche','My account and profile'),
    ('journal','Journal BCR','BCR Journal')$x$,
  $x$('account','Mon compte et ma fiche','My account and profile')$x$);
select pg_temp.patch('bcr_app.notification_text(text,jsonb)'::regprocedure,
  E'begin\n  if cat=''journal'' then\n    return bcr_app.journal_notification_text(data);\n  end if;\n  if cat=''photo'' then',
  E'begin\n  if cat=''photo'' then');
select pg_temp.patch('public.bcr_notification_settings_v1()'::regprocedure,
  $x$array['photo','highlight','rating','account','journal']$x$,$x$array['photo','highlight','rating','account']$x$);
select pg_temp.patch('public.bcr_notification_unsubscribe_v1(uuid,text)'::regprocedure,
  $x$array['photo','highlight','rating','account','journal']$x$,$x$array['photo','highlight','rating','account']$x$);

-- journal_admin_json de 44.
create or replace function bcr_app.journal_admin_json(e bcr_app.journal_editions) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',e.edition_id,'month',e.month,'month_name',bcr_app.journal_month_name(e.month),
    'state',e.state,'published',bcr_app.journal_published(e),'publish_at',e.publish_at,
    'title_fr',e.title_fr,'title_en',e.title_en,'intro_fr',e.intro_fr,'intro_en',e.intro_en,
    'cover',jsonb_build_object('player',e.cover_player,'player_name',bcr_app.journal_person(e.cover_player)->'name',
      'clip',e.cover_clip,'caption_fr',e.cover_caption_fr,'caption_en',e.cover_caption_en),
    'hidden',to_jsonb(e.hidden),'captions',e.captions,'generated_at',e.generated_at,'revision',e.revision,
    'updated_at',e.updated_at,'scheduled_at',e.scheduled_at,'withdrawn_at',e.withdrawn_at,
    'counts',jsonb_build_object('mentions',jsonb_array_length(coalesce(e.content->'mentions','[]')),
      'highlights',jsonb_array_length(coalesce(e.content->'highlights','[]')),'matches',e.content->'matches')) $$;

drop function bcr_app.journal_announce(),bcr_app.journal_featured(bcr_app.journal_editions),
  bcr_app.journal_notification_text(jsonb);
alter table bcr_app.journal_editions drop column announced_featured_at,drop column announced_all_at;
