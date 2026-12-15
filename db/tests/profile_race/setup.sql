-- Test facultatif de concurrence. Quatre scripts sur un staging jetable vide.
-- Les deux sessions synthétiques doivent être visibles par deux connexions SQL indépendantes.
begin;
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
   or exists(select from auth.sessions) or exists(select from bcr_app.users)
   or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs)
   or exists(select from pg_trigger where tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass,
     'bcr_app.users'::regclass,'bcr_app.user_roles'::regclass,'bcr_app.account_settings'::regclass,
     'bcr_actif.registre'::regclass) and not tgisinternal)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  values('ee900010-0000-4000-8000-000000000001'::uuid,'race-bcr-a@example.invalid',now(),false),('ee900010-0000-4000-8000-000000000002'::uuid,'race-bcr-b@example.invalid',now(),false);
insert into auth.sessions(id,user_id,created_at,updated_at,not_after)
  values('ee900010-0000-4000-8000-000000000003'::uuid,'ee900010-0000-4000-8000-000000000001'::uuid,now(),now(),now()+interval '5 minutes'),
        ('ee900010-0000-4000-8000-000000000004'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid,now(),now(),now()+interval '5 minutes');
insert into bcr_app.users(user_id) values('ee900010-0000-4000-8000-000000000001'::uuid),('ee900010-0000-4000-8000-000000000002'::uuid);
insert into bcr_app.account_settings(user_id,locale,age_band)
  values('ee900010-0000-4000-8000-000000000001'::uuid,'fr','adult'),('ee900010-0000-4000-8000-000000000002'::uuid,'fr','adult');
insert into bcr_app.user_roles(user_id,role) values('ee900010-0000-4000-8000-000000000001'::uuid,'athlete'),('ee900010-0000-4000-8000-000000000002'::uuid,'athlete');
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  values('BCR-ee900010-0000-4000-8000-000000000005','Test Concurrence','member|ZZ0000000099');
select 'ready' as race;
commit;
