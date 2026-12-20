-- En entier, en une transaction annulée. Compte administrateur fictif, annonce fictive, rien ne reste.
begin;
create temporary table r(k text primary key,v jsonb); grant all on r to anon,authenticated;
insert into auth.users(id,email,email_confirmed_at,is_anonymous) values(md5('bcr-33-1')::uuid,'bcr33-1@example.invalid',now(),false);
insert into auth.sessions(id,user_id,created_at,updated_at) values(md5('bcr-33-s')::uuid,md5('bcr-33-1')::uuid,now(),now());
insert into bcr_app.users(user_id) values(md5('bcr-33-1')::uuid);
insert into bcr_app.account_settings(user_id,locale,age_band) values(md5('bcr-33-1')::uuid,'fr','adult');
insert into bcr_app.user_roles values(md5('bcr-33-1')::uuid,'admin');
select set_config('request.jwt.claims',jsonb_build_object('sub',md5('bcr-33-1')::uuid,'role','authenticated','session_id',md5('bcr-33-s')::uuid)::text,true);
set local role authenticated;
insert into r select 'jpg', to_jsonb(replace(encode(decode('ffd8ff'||repeat('00',70)||'ffd9','hex'),'base64'),chr(10),''));
insert into r select 'bad', public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','x','photo_jpeg',encode(decode(repeat('00',80),'hex'),'base64')));
insert into r select 'b64', public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','x','photo_jpeg','%%%'));
insert into r select 'save', public.bcr_admin_announcement_save_v1(jsonb_build_object('title_fr','Photo','starts_at','2026-01-01T00:00:00Z','photo_jpeg',(select v#>>'{}' from r where k='jpg')));
insert into r select 'draft_admin', public.bcr_announcement_photo_v1((select (v->'announcement'->>'photo_id')::uuid from r where k='save'));
select set_config('request.jwt.claims','{"role":"anon"}',true);
set local role anon;
insert into r select 'draft_anon', public.bcr_announcement_photo_v1((select (v->'announcement'->>'photo_id')::uuid from r where k='save'));
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',md5('bcr-33-1')::uuid,'role','authenticated','session_id',md5('bcr-33-s')::uuid)::text,true);
set local role authenticated;
insert into r select 'pub', public.bcr_admin_announcement_state_v1((select (v->'announcement'->>'id')::uuid from r where k='save'),1,'publish');
select set_config('request.jwt.claims','{"role":"anon"}',true);
set local role anon;
insert into r select 'live_anon', public.bcr_announcement_photo_v1((select (v->'announcement'->>'photo_id')::uuid from r where k='save'));
reset role;
do $$ declare f text; begin
  select string_agg(label,' | ') into f from (values
    ((select v->>'field' from r where k='bad')='photo_jpeg','pas un JPEG'),
    ((select v->>'field' from r where k='b64')='photo_jpeg','base64 invalide'),
    ((select v->'announcement'->>'photo_id' from r where k='save') is not null
      and not (select v->'announcement' ? 'photo_jpeg' from r where k='save'),'référence sans image'),
    ((select v->>'ok' from r where k='draft_admin')='true','brouillon : admin'),
    ((select v->>'code' from r where k='draft_anon')='not_found','brouillon : invité refusé'),
    ((select v->>'jpeg' from r where k='live_anon')=(select v#>>'{}' from r where k='jpg'),'en ligne : invité, image identique'),
    (not exists(select from bcr_app.announcement_log where snapshot ? 'photo_jpeg'),'journal sans image')
  ) t(ok,label) where ok is not true;
  if f is not null then raise exception 'Échecs : %',f; end if;
end $$;
select 'Suite 33 réussie' as resultat;
rollback;
