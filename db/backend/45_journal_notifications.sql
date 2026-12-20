-- 45 • Notifications du Journal BCR (groupe E1 de TASKS.md). Une transaction après 21, 28 et 44.
-- Accord du propriétaire le 2026-12-20 (« oui » aux notifications « Tu es dans le Journal », tâche planifiée comprise).
--  1. Nouvelle catégorie « journal » (push actif par défaut, courriel inactif, comme les autres), réglable dans l'app.
--  2. À la parution : d'abord les titulaires des fiches présentes dans l'édition (couverture, mention ou classement),
--     « Tu es dans le Journal de novembre » ; 15 minutes plus tard, tous les autres comptes, « Le Journal est paru ».
--  3. Une seule notification par compte et par édition (clé journal:AAAA-MM), même si l'édition est retirée puis
--     reprogrammée. Rien n'est envoyé pour une édition parue depuis plus de 3 jours (pas de rattrapage massif).
--  4. Plage de silence de 21 respectée (22 h à 8 h) : l'envoi push attend le matin si besoin.
--  5. Textes sans nom de tiers, de tournoi ni de lieu (règle de 21).
-- Tâche pg_cron `bcr-staging-journal` toutes les 5 minutes, staging seulement (comme 36 et 43). Aucun fournisseur ni coût :
-- les envois passent par la file de 21 et le service existant.
-- Les fonctions de 21 et 28 qui listent les catégories sont modifiées par remplacement exact de leur liste, après
-- contrôle : la migration refuse de s'installer si leur texte a changé.
do $$ begin
  if to_regclass('bcr_app.journal_editions') is null or to_regprocedure('bcr_app.notify(uuid,text,jsonb,text)') is null
  then raise exception 'Les migrations 21 et 44 doivent être installées avant 45' using errcode='55000'; end if;
  if bcr_app.notification_category('journal') is not null then raise exception '45 est déjà installée' using errcode='55000'; end if;
  if to_regnamespace('cron') is null then raise exception 'pg_cron requis (migration 36)' using errcode='55000'; end if;
  if (select md5(prosrc) from pg_proc where oid='bcr_app.notification_category(text)'::regprocedure)<>'f65aa2b18c5e9dc4e077fff4cc3e0d72'
    or (select md5(prosrc) from pg_proc where oid='bcr_app.notification_text(text,jsonb)'::regprocedure)<>'5d4e0cdf801306f36a9fb9fc5e642d99'
  then raise exception 'Les textes de notification ont changé depuis 28 : reprendre 45' using errcode='55000'; end if;
end $$;

-- Remplacement exact d'un passage dans une fonction existante (droits et propriétaire conservés).
create function pg_temp.patch(fn regprocedure,old text,new text) returns void language plpgsql as $$
declare d text:=pg_get_functiondef(fn);
begin
  if (length(d)-length(replace(d,old,'')))/length(old)<>1 then
    raise exception 'Passage introuvable ou ambigu dans %',fn using errcode='55000'; end if;
  execute replace(d,old,new);
end $$;

select pg_temp.patch('bcr_app.notification_category(text)'::regprocedure,
  $x$('account','Mon compte et ma fiche','My account and profile')$x$,
  $x$('account','Mon compte et ma fiche','My account and profile'),
    ('journal','Journal BCR','BCR Journal')$x$);
select pg_temp.patch('bcr_app.notification_text(text,jsonb)'::regprocedure,
  E'begin\n  if cat=''photo'' then',
  E'begin\n  if cat=''journal'' then\n    return bcr_app.journal_notification_text(data);\n  end if;\n  if cat=''photo'' then');
select pg_temp.patch('public.bcr_notification_settings_v1()'::regprocedure,
  $x$array['photo','highlight','rating','account']$x$,$x$array['photo','highlight','rating','account','journal']$x$);
select pg_temp.patch('public.bcr_notification_unsubscribe_v1(uuid,text)'::regprocedure,
  $x$array['photo','highlight','rating','account']$x$,$x$array['photo','highlight','rating','account','journal']$x$);

-- Textes : data = {month, in_journal}. Le mois seul, sans nom.
create function bcr_app.journal_notification_text(data jsonb) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select case when (data->>'in_journal')::boolean then jsonb_build_object(
      'title',jsonb_build_object('fr','Tu es dans le Journal','en','You''re in the Journal'),
      'body',jsonb_build_object('fr','Tu figures dans le Journal BCR de '||split_part(m->>'fr',' ',1)||'. Découvre-le avant tout le monde !',
        'en','You''re featured in the '||split_part(m->>'en',' ',1)||' BCR Journal. See it before everyone else!'))
    else jsonb_build_object(
      'title',jsonb_build_object('fr','Le Journal BCR est paru','en','The BCR Journal is out'),
      'body',jsonb_build_object('fr','Le Journal de '||split_part(m->>'fr',' ',1)||' est en ligne : classements, mentions et moments forts.',
        'en','The '||split_part(m->>'en',' ',1)||' Journal is live: rankings, mentions and highlights.')) end
  from (select bcr_app.journal_month_name((data->>'month')::date) m) x $$;

-- Suivi des envois par édition.
alter table bcr_app.journal_editions
  add column announced_featured_at timestamptz,
  add column announced_all_at timestamptz;

-- Fiches présentes dans la version publique d'une édition.
create function bcr_app.journal_featured(e bcr_app.journal_editions) returns setof text
language sql stable set search_path=pg_catalog as $$
  with v as (select bcr_app.journal_visible(e) v)
  select distinct id from (
    select e.cover_player id where bcr_app.journal_person(e.cover_player) is not null
    union all select p->>'id_bcr' from v, jsonb_array_elements(v->'mentions') m, jsonb_array_elements(m->'players') p
    union all select p->>'id_bcr' from v, lateral (select l from jsonb_array_elements(v->'rankings'->'elite') l
        union all select l from jsonb_array_elements(v->'rankings'->'provinces') g, jsonb_array_elements(g->'lists') l
        union all select l from jsonb_array_elements(v->'rankings'->'ages') g, jsonb_array_elements(g->'lists') l) q,
      jsonb_array_elements(q.l->'items') i, jsonb_array_elements(i->'players') p) x
  where id is not null $$;

-- Tâche planifiée. Renvoie le nombre de notifications créées par phase.
create function bcr_app.journal_announce() returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare e bcr_app.journal_editions; featured int:=0; others int:=0; key text; data jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('bcr-journal-announce')) then return jsonb_build_object('skipped','locked'); end if;
  for e in select * from bcr_app.journal_editions
      where state='scheduled' and publish_at<=statement_timestamp() and publish_at>statement_timestamp()-interval '3 days'
        and announced_all_at is null order by publish_at for update skip locked loop
    key:='journal:'||to_char(e.month,'YYYY-MM');
    if e.announced_featured_at is null then
      data:=jsonb_build_object('month',e.month,'in_journal',true);
      select count(bcr_app.notify(a,'journal',data,key)) into featured
        from (select distinct o a from bcr_app.journal_featured(e) f(id), lateral bcr_app.notification_owners(f.id) o) x;
      update bcr_app.journal_editions set announced_featured_at=statement_timestamp() where edition_id=e.edition_id;
    elsif e.announced_featured_at<=statement_timestamp()-interval '15 minutes' then
      data:=jsonb_build_object('month',e.month,'in_journal',false);
      select count(bcr_app.notify(s.user_id,'journal',data,key)) into others
        from bcr_app.account_settings s where s.blocked_at is null;
      update bcr_app.journal_editions set announced_all_at=statement_timestamp() where edition_id=e.edition_id;
    end if;
  end loop;
  if featured+others>0 then
    raise log '%',jsonb_build_object('event','bcr.journal.announced','featured',featured,'others',others);
  end if;
  return jsonb_build_object('featured',featured,'others',others);
end $$;

-- Le site admin voit l'état des envois.
create or replace function bcr_app.journal_admin_json(e bcr_app.journal_editions) returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('id',e.edition_id,'month',e.month,'month_name',bcr_app.journal_month_name(e.month),
    'state',e.state,'published',bcr_app.journal_published(e),'publish_at',e.publish_at,
    'title_fr',e.title_fr,'title_en',e.title_en,'intro_fr',e.intro_fr,'intro_en',e.intro_en,
    'cover',jsonb_build_object('player',e.cover_player,'player_name',bcr_app.journal_person(e.cover_player)->'name',
      'clip',e.cover_clip,'caption_fr',e.cover_caption_fr,'caption_en',e.cover_caption_en),
    'hidden',to_jsonb(e.hidden),'captions',e.captions,'generated_at',e.generated_at,'revision',e.revision,
    'updated_at',e.updated_at,'scheduled_at',e.scheduled_at,'withdrawn_at',e.withdrawn_at,
    'announced',jsonb_build_object('featured_at',e.announced_featured_at,'all_at',e.announced_all_at),
    'counts',jsonb_build_object('mentions',jsonb_array_length(coalesce(e.content->'mentions','[]')),
      'highlights',jsonb_array_length(coalesce(e.content->'highlights','[]')),'matches',e.content->'matches')) $$;

revoke all on function bcr_app.journal_notification_text(jsonb),bcr_app.journal_featured(bcr_app.journal_editions),
  bcr_app.journal_announce(),bcr_app.journal_admin_json(bcr_app.journal_editions) from public,anon,authenticated,service_role;

select cron.schedule('bcr-staging-journal','*/5 * * * *','select bcr_app.journal_announce();');
