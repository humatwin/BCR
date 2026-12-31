-- Matchs fictifs par le vrai circuit (reception, integrer). Variables : weeks, players, per (matchs par semaine).
set search_path=pg_catalog,bcr_actif;
insert into bcr_sync.runs(id,src,url) overriding system value values(-1,'ca','fixture');
insert into bcr_sync.tournaments(batch,tid,title,organizer,date_raw,starts_on,ends_on)
 select -1,md5('ev'||i)::uuid,case when i%7=0 then 'Open club' else 'Circuit '||i end,case when i%7=0 then 'Club X' else 'Badminton Québec' end,'t',date '2025-09-01'+i*7,date '2025-09-03'+i*7 from generate_series(1,:weeks) i;
insert into registre(id_bcr,nom,cle_interne) select 'BCR-'||md5('p'||i)::uuid,'Joueur '||i,'member|QC'||(60000+i) from generate_series(1,:players) i;
create or replace function public.gen(p_seed text,ev int,k int,p_players int) returns void language plpgsql set search_path=pg_catalog,bcr_actif as $$
declare h bigint; ids int[]; lab text; cnt int; g jsonb; w boolean; base int;
begin
 h:=abs(hashtextextended(p_seed||ev||'-'||k,0)); lab:=(array['SMA','SMB','SDA','DMA','DDA','MXA','SMC','SDB'])[1+h%8]; cnt:=case when lab like 'S%' then 2 else 4 end;
 base:=(h/6)%(p_players-60);
 if lab like 'MX%' then
  select array_agg(x order by rn,x%2) into ids from (select x,row_number() over(partition by x%2 order by md5(h::text||x)) rn from generate_series(base+1,base+60) x) q where rn<=2;
 else
  select array_agg(x order by o) into ids from (select x,md5(h::text||x) o from generate_series(base+1,base+60) x where x%2=case when lab ~ '^(SM|DM)' then 1 else 0 end order by 2 limit cnt) q;
 end if;
 -- Beaucoup de tableaux différents (set bcr.tableaux='beaucoup') : comme sur les vraies données, environ 1 250 noms.
 if current_setting('bcr.tableaux',true)='beaucoup' then lab:=left(lab,2)||' U'||(11+2*((h/10)%5))||' - '||((h/50)%50); end if;
 w:=(h/1000)%3>0; g:=case when w then case when h%5=0 then '[[21,18],[17,21],[21,15]]' else '[[21,15],[21,17]]' end else '[[18,21],[19,21]]' end::jsonb;
 insert into reception(source,tournoi,jour,ref,discipline,joueurs,manches) values('Tournamentsoftware',md5('ev'||ev)::uuid,date '2025-09-01'+ev*7+(h%3)::int,p_seed||k,lab,
  (select jsonb_agg('BCR-'||md5('p'||x)::uuid order by n) from unnest(ids) with ordinality a(x,n)),g);
end $$;
create or replace function public.observe() returns void language sql set search_path=pg_catalog as $$
 insert into bcr_actif.observations(tid,j,ref,version,detail,etat)
 select tournoi,jour,ref,'1',jsonb_build_object('tableau',discipline,'score',manches,'gagnant',vainqueur,'special',false,
  'membres',(select jsonb_agg(split_part(cle_interne,'|',2) order by pos)
    from jsonb_array_elements_text(joueurs) with ordinality j(id,pos) join bcr_actif.registre on id=id_bcr)),'intégré'
 from bcr_actif.resultats r
 where not exists(select from bcr_actif.observations o where (o.tid,o.j,o.ref)=(r.tournoi,r.jour,r.ref)) $$;
select count(public.gen('a',ev,k,:players)) from generate_series(1,:weeks) ev, generate_series(1,:per) k;
select public.observe();
