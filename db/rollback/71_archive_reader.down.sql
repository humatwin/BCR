-- Retrait de 71. L'archive des matchs (70) reste entière ; la file et la liste des tournois lus sont retirées.
do $$ begin
  if to_regclass('bcr_archive.queue') is null then raise exception '71 n''est pas installée' using errcode='55000'; end if;
  if exists(select from bcr_archive.queue where state='todo') then raise exception 'Lecture en cours : retrait refusé' using errcode='55000'; end if;
end $$;
drop function bcr_archive.duel(text,text);
drop function bcr_archive.profile_matches(text);
drop function bcr_archive.matches_of(int[],int[]);
drop function bcr_archive.profile_people(text);
drop function bcr_archive.step(int,int);
drop function bcr_archive.apply(bigint,int,text);
drop function bcr_archive.plan(date,date);
drop table bcr_archive.queue;
drop table bcr_archive.tournaments;
