-- Suite 61 : rapprocher() ne refait rien sans nouveauté. Transaction annulée, fiches et match fictifs.
-- Demande au moins un match en attente et un tournoi en cours dans les 14 derniers jours.
begin;
set local statement_timeout='55s';
select pg_advisory_xact_lock(63982571);
-- Passage de 5 minutes simulé. `complet` : la réponse d'un passage complet, sinon {"inchange":true}.
create function pg_temp.passe(complet boolean,cas text) returns jsonb language plpgsql as $$
declare r jsonb; begin
  -- Table de travail supprimée à chaque commit : ici, tout se passe dans une seule transaction.
  drop table if exists pg_temp.bcr_choices_01;
  r:=bcr_actif.rapprocher();
  if (r ? 'inchange')=complet or r='{}'::jsonb or r ? 'busy' then raise exception '% : %',cas,r; end if;
  return r;
end $$;
do $$
declare r jsonb; avant text; t0 timestamptz; ms numeric; ev uuid; d date; aujourdhui date:=(now() at time zone 'America/Toronto')::date;
begin
  if has_table_privilege('anon','bcr_actif.rapprochement_etat','select')
    or has_table_privilege('authenticated','bcr_actif.rapprochement_etat','select')
    or has_function_privilege('anon','bcr_actif.rapprocher_empreinte()','execute')
    or has_function_privilege('authenticated','bcr_actif.rapprocher()','execute') then raise exception 'droits'; end if;
  delete from bcr_actif.rapprochement_etat;

  -- Un passage complet, répété tant qu'il change quelque chose ; ensuite plus rien à refaire.
  r:=pg_temp.passe(true,'premier passage');
  for i in 1..5 loop exit when (r->>'traites')::int=0; r:=pg_temp.passe(true,'suite d''un changement'); end loop;
  t0:=clock_timestamp(); perform pg_temp.passe(false,'sans nouveauté'); ms:=extract(epoch from clock_timestamp()-t0)*1000;
  if ms>1000 then raise exception 'passage sans nouveauté trop lent : % ms',ms; end if;
  -- Le passage évité n'aurait rien changé : un passage complet forcé ne traite rien.
  avant:=bcr_actif.rapprocher_empreinte();
  delete from bcr_actif.rapprochement_etat;
  r:=pg_temp.passe(true,'forcé');
  if (r->>'traites')::int<>0 or bcr_actif.rapprocher_empreinte()<>avant then raise exception 'le passage évité aurait changé : %',r; end if;

  -- Filet de sécurité d'une heure, puis changement de jour.
  update bcr_actif.rapprochement_etat set complet_le=now()-interval '61 minutes';
  perform pg_temp.passe(true,'une heure'); perform pg_temp.passe(false,'après une heure');
  if split_part(avant,'/',1)<>current_date::text or split_part(avant,'/',2)<>aujourdhui::text then raise exception 'dates absentes'; end if;

  -- Nouveau match en attente, identifiable : traité au passage suivant, deux fiches créées, puis repos.
  select tid,greatest(starts_on,current_date-13) into ev,d from bcr_sync.tournaments t
    where starts_on<=least(current_date,aujourdhui) and ends_on>=current_date-13
      and not exists(select from bcr_actif.participations p where p.tournoi=t.tid and p.jour=greatest(t.starts_on,current_date-13) and p.rencontre like 'lot1-%')
    order by starts_on desc,batch desc limit 1;
  if ev is null then raise exception 'aucun tournoi récent pour le test'; end if;
  insert into bcr_actif.observations(tid,j,ref,version,detail,etat) values(ev,d,'test-61','v1',
    '{"noms":["Zyxwa Essaisoixante","Zyxwb Essaisoixante"],"membres":["ZZ610000001","ZZ610000002"],"tableau":"MS Test 61","score":[[21,10],[21,12]]}',
    'identités à rapprocher');
  r:=pg_temp.passe(true,'nouveau match');
  if r->>'traites'<>'1' or r->>'profils'<>'2' then raise exception 'match non traité : %',r; end if;
  if (select etat from bcr_actif.observations where ref='test-61')<>'intégré' then raise exception 'état du match'; end if;
  perform pg_temp.passe(true,'après un match traité'); perform pg_temp.passe(false,'repos');

  -- Chaque autre donnée lue relance un passage complet.
  update bcr_actif.registre set nom=nom||' B' where cle_interne='member|ZZ610000001';
  perform pg_temp.passe(true,'nom d''une fiche'); perform pg_temp.passe(false,'repos fiche');
  update bcr_sync.abc set full_name=full_name||' B' where (batch,member_no)=(select batch,member_no from bcr_sync.current_abc order by member_no limit 1);
  if found then perform pg_temp.passe(true,'liste ABC'); perform pg_temp.passe(false,'repos ABC'); end if;
  insert into bcr_actif.observations(tid,j,ref,version,detail,etat) values(ev,d,'test-61b','v1','{"noms":["Seul Essai"],"membres":["610000003"]}','identités à rapprocher');
  perform pg_temp.passe(true,'match non identifiable'); perform pg_temp.passe(false,'repos match');
  -- Une autre version bloque ce match : rien à traiter, donc rien à relancer.
  insert into bcr_actif.observations(tid,j,ref,version,detail,etat) values(ev,d,'test-61b','v2','{}','statut spécial');
  perform pg_temp.passe(false,'version bloquante');
  raise notice 'passage sans nouveauté : % ms',round(ms,1);
  perform set_config('t.ms',round(ms,1)::text,true);
end $$;
select 'suite 61 réussie' as result,current_setting('t.ms') ms_sans_nouveaute;
rollback;
