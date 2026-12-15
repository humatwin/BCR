-- Contrôler puis retirer uniquement les fixtures reconnaissables du test 10.
begin;
do $$ begin
  if (select count(*) from auth.users where (id='ee900010-0000-4000-8000-000000000001'::uuid and email='race-bcr-a@example.invalid')
     or (id='ee900010-0000-4000-8000-000000000002'::uuid and email='race-bcr-b@example.invalid'))<>2
     or not exists(select from bcr_actif.registre where id_bcr='BCR-ee900010-0000-4000-8000-000000000005'
       and cle_interne='member|ZZ0000000099' and nom='Test Concurrence')
  then raise exception 'Fixtures absentes ou différentes'; end if;
end $$;
select set_config('bcr.winners',(select count(*)::text from bcr_app.player_claims
  where id_bcr='BCR-ee900010-0000-4000-8000-000000000005' and status='linked'),true);
delete from bcr_app.player_claims where id_bcr='BCR-ee900010-0000-4000-8000-000000000005'
  and user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid) and status='linked';
delete from bcr_actif.registre where id_bcr='BCR-ee900010-0000-4000-8000-000000000005' and cle_interne='member|ZZ0000000099';
delete from bcr_app.profile_limits where user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid);
delete from bcr_app.user_roles where user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid) and role='athlete';
delete from bcr_app.account_settings where user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid);
delete from bcr_app.users where user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid);
delete from auth.sessions where id in ('ee900010-0000-4000-8000-000000000003'::uuid,'ee900010-0000-4000-8000-000000000004'::uuid) and user_id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid);
delete from auth.users where id in ('ee900010-0000-4000-8000-000000000001'::uuid,'ee900010-0000-4000-8000-000000000002'::uuid) and email in ('race-bcr-a@example.invalid','race-bcr-b@example.invalid');
select current_setting('bcr.winners')::int winners, (select count(*) from bcr_app.player_claims) remaining_claims;
commit;
