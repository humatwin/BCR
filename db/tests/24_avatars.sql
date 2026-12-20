-- Suite 24 : photo de profil. Transaction annulée : comptes, session et fichier fictifs ne restent pas.
begin;
set local statement_timeout='10s';
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-24-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
    'session_id',pg_temp.u(i+100))::text,true);
end $$;
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr24-'||i||'@example.invalid',now(),false from generate_series(1,2) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,2) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,2) i;
insert into bcr_app.user_roles(user_id,role) select pg_temp.u(i),'athlete' from generate_series(1,2) i;
-- Le compte 1 crée sa fiche amateur (titulaire au sens de profile_owner) ; t.other est une autre fiche.
set local role authenticated;
select pg_temp.login(1);
select set_config('t.player',public.bcr_amateur_create_v1('Test Avatar')->>'id_bcr',true);
reset role;
select set_config('t.other',(select id_bcr from bcr_app.directory where id_bcr<>current_setting('t.player') order by id_bcr limit 1),true);
-- Dépôt simulé (l'API Storage l'écrirait après avoir appliqué les mêmes politiques).
insert into storage.objects(bucket_id,name,owner) values('bcr-avatars',current_setting('t.player')||'/avatar.jpg',pg_temp.u(1));

do $$
begin
  if not (select public from storage.buckets where id='bcr-avatars')
    or (select file_size_limit from storage.buckets where id='bcr-avatars')<>1048576
    or (select allowed_mime_types from storage.buckets where id='bcr-avatars')<>array['image/jpeg']
    then raise exception 'compartiment'; end if;
  if has_function_privilege('anon','public.bcr_set_avatar_v1(text,boolean)','execute')
    or has_function_privilege('anon','public.bcr_avatar_can_write_v1(text)','execute')
    or not has_function_privilege('anon','public.bcr_avatars_v1(text[])','execute')
    or has_table_privilege('authenticated','bcr_app.profile_avatars','select')
    then raise exception 'droits'; end if;
end $$;

-- Invité : lecture seulement, aucune photo encore.
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $$ begin
  if public.bcr_avatars_v1(array[current_setting('t.player')])->'items'<>'[]'::jsonb
    or public.bcr_avatars_v1(array_fill('x'::text,array[101]))->>'code'<>'invalid_input'
    then raise exception 'lecture invité avant dépôt'; end if;
end $$;

-- Compte 2 : athlète, mais pas titulaire de la fiche.
set local role authenticated;
select pg_temp.login(2);
do $$ begin
  if public.bcr_avatar_can_write_v1(current_setting('t.player')||'/avatar.jpg')
    or public.bcr_set_avatar_v1(current_setting('t.player'))->>'code'<>'role_denied'
    then raise exception 'un autre compte écrit la photo'; end if;
end $$;

-- Compte 1 : titulaire. Seul le chemin exact est permis ; publication puis retrait.
select pg_temp.login(1);
do $$ declare r jsonb; begin
  if not public.bcr_avatar_can_write_v1(current_setting('t.player')||'/avatar.jpg')
    or public.bcr_avatar_can_write_v1(current_setting('t.player')||'/autre.jpg')
    or public.bcr_avatar_can_write_v1(current_setting('t.player')||'/x/avatar.jpg')
    or public.bcr_avatar_can_write_v1(current_setting('t.other')||'/avatar.jpg')
    then raise exception 'chemins permis'; end if;
  if public.bcr_set_avatar_v1(current_setting('t.other'))->>'code'<>'role_denied'
    then raise exception 'fiche d''un autre'; end if;
  r:=public.bcr_set_avatar_v1(current_setting('t.player'));
  if r->>'ok'<>'true' or r->>'avatar_url' not like 'storage/v1/object/public/bcr-avatars/'||current_setting('t.player')||'/avatar.jpg?v=%'
    then raise exception 'publication %',r; end if;
  if public.bcr_avatars_v1(array[current_setting('t.player'),current_setting('t.other')])#>>'{items,0,avatar_url}'<>r->>'avatar_url'
    or jsonb_array_length(public.bcr_avatars_v1(array[current_setting('t.player'),current_setting('t.other')])->'items')<>1
    then raise exception 'lecture après dépôt'; end if;
end $$;

-- Invité : voit la photo publiée ; puis le titulaire la retire.
set local role anon;
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $$ begin
  if jsonb_array_length(public.bcr_avatars_v1(array[current_setting('t.player')])->'items')<>1
    then raise exception 'invité ne voit pas la photo'; end if;
end $$;
set local role authenticated;
select pg_temp.login(1);
do $$ begin
  -- Deux instructions : une fonction stable ne voit pas l'écriture faite dans la même requête.
  if public.bcr_set_avatar_v1(current_setting('t.player'),true)->>'ok'<>'true' then raise exception 'retrait'; end if;
  if public.bcr_avatars_v1(array[current_setting('t.player')])->'items'<>'[]'::jsonb
    then raise exception 'photo encore servie après retrait'; end if;
end $$;
reset role;
-- Fiche masquée de l'annuaire : sa photo n'est plus servie.
insert into bcr_app.profile_avatars(id_bcr,user_id,version) values(current_setting('t.player'),pg_temp.u(1),1);
insert into bcr_app.player_settings(id_bcr,is_public) values(current_setting('t.player'),false)
  on conflict(id_bcr) do update set is_public=false;
do $$ begin
  if public.bcr_avatars_v1(array[current_setting('t.player')])->'items'<>'[]'::jsonb
    then raise exception 'fiche masquée'; end if;
end $$;
select 'suite 24 réussie' as result;
rollback;
