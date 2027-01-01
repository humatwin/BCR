-- Range dans l'archive les matchs de matchs_fictifs.sql, puis donne aux deux circuits les mêmes références.
create or replace function public.archive_all() returns int language sql set search_path=pg_catalog as $$
 select coalesce(sum(bcr_archive.store_day(tournoi,jour,j)),0)::int from (
  select r.tournoi,r.jour,jsonb_agg(jsonb_build_object('bloc','','tableau',r.discipline,'tour','Tour '||r.ref,'lieu',null,
   'noms',(select jsonb_agg(g.nom order by n) from jsonb_array_elements_text(r.joueurs) with ordinality u(id,n) join bcr_actif.registre g on g.id_bcr=u.id),
   'membres',(select jsonb_agg(substr(g.cle_interne,8) order by n) from jsonb_array_elements_text(r.joueurs) with ordinality u(id,n) join bcr_actif.registre g on g.id_bcr=u.id),
   'score',r.manches,'gagnant',r.vainqueur,'special',false)) j
  from bcr_actif.resultats r group by 1,2) x $$;
-- L'archive ne donne des places qu'aux tournois reconnus : ils le sont tous ici.
update bcr_sync.tournaments set organizer='Badminton Ontario';
select public.archive_all() matchs_archives;
set session_replication_role=replica;
create temporary table refs as select d.tid,d.day,substr(m.detail->>'tour',6) o,m.ref n from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) m;
update bcr_actif.observations x set ref=n from refs where x.tid=refs.tid and x.ref=o;
update bcr_actif.reception x set ref=n from refs where x.tournoi=refs.tid and x.ref=o;
update bcr_actif.participations x set rencontre='off-'||n from refs where x.tournoi=refs.tid and x.rencontre='off-'||o;
update bcr_actif.resultats x set ref=n from refs where x.tournoi=refs.tid and x.ref=o;
reset session_replication_role;
-- Efface du circuit actuel les tournois ou les matchs choisis : il ne reste alors que l'archive.
create or replace function public.archive_only(p_part text default 'tout') returns int language plpgsql set search_path=pg_catalog as $$
declare c int; begin
 set local session_replication_role=replica;
 create temporary table gone on commit drop as select tournoi,ref from bcr_actif.resultats r
  where p_part='tout' or (p_part='moitié' and hashtext(ref)%2=0) or (p_part='tournois' and hashtext(tournoi::text)%2=0);
 delete from bcr_actif.participations x using gone g where x.tournoi=g.tournoi and x.rencontre='off-'||g.ref;
 delete from bcr_actif.reception x using gone g where x.tournoi=g.tournoi and x.ref=g.ref;
 delete from bcr_actif.observations x using gone g where x.tid=g.tournoi and x.ref=g.ref;
 delete from bcr_actif.resultats x using gone g where x.tournoi=g.tournoi and x.ref=g.ref;
 get diagnostics c=row_count; set local session_replication_role=origin; return c;
end $$;
