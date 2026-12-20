-- Retrait de 34 : plus aucun moment fort diffusable (retour à « select false » de 20).
-- Refusé dès qu'un administrateur a attesté des droits, pour ne pas effacer cette trace.
lock table bcr_app.highlights in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.highlights where rights_verified_by is not null)
  then raise exception 'Attestations présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_admin_highlight_publish_v1(uuid,boolean);
create or replace function bcr_app.highlight_consented(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$ select false $$;
alter table bcr_app.highlights drop column rights_verified_at, drop column rights_verified_by;
