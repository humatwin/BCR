-- Suite 42 • Classements des doubles et du mixte par paires.
-- À jouer sur le staging rempli, dans une transaction annulée, juste après la migration 42 :
--   begin;
--   select bcr_stats.refresh_rankings_v1();                       -- règles de 17, même jour
--   create temp table before_ranks on commit drop as select * from bcr_stats.rankings_v1;
--   \i db/backend/42_pair_rankings.sql
--   \i db/tests/42_pair_rankings.sql
--   rollback;
-- Sans before_ranks, la comparaison du simple et du Général avec 17 est sautée.
-- Ne crée ni compte ni fiche ; ne lit que des comptes et des agrégats.
set local statement_timeout='300s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec 42 : %',label; end if;
end $$;

-- 1. Forme des listes.
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1 where board in ('MD','WD','XD') and partner is null),
  'double et mixte : toujours une paire');
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1 where board in ('MS','WS','OM','OW') and partner is not null),
  'simple et Général : jamais de paire');
select pg_temp.check_ok(exists(select from bcr_stats.rankings_v1 where board='MD')
  and exists(select from bcr_stats.rankings_v1 where board='XD'),'listes MD et XD non vides');
select pg_temp.check_ok(not exists(select from bcr_stats.rankings_v1 where partner is not null and player>=partner collate "C"),
  'ordre canonique de la paire');
select pg_temp.check_ok(not exists(
  select from (select board,scope,area,age,count(*) n,max(rank) m,min(rank) a from bcr_stats.rankings_v1 group by 1,2,3,4) x
  where n<>m or a<>1),'rangs continus de 1 à n');

-- 2. Chaque paire classée respecte les règles (liste canadienne toutes catégories).
create temp table t_cur on commit drop as
  select distinct on(player,pool) player,pool,rating,rd,total,period_start
  from bcr_stats.ratings_v2 v where period_start<=(select as_of from bcr_stats.rankings_state_v1)
  order by player,pool,period_start desc;
create temp table t_pairs on commit drop as
  select r.*,bcr_stats.board_pool_v1(r.board) pool from bcr_stats.rankings_v1 r
  where r.partner is not null and r.scope='canada' and r.age='';
select pg_temp.check_ok(not exists(
  select from t_pairs p
  join t_cur a on a.player=p.player and a.pool=p.pool
  join t_cur b on b.player=p.partner and b.pool=p.pool
  where a.total<15 or b.total<15
    or not bcr_stats.ranking_active_v1(a.period_start,(select as_of from bcr_stats.rankings_state_v1))
    or not bcr_stats.ranking_active_v1(b.period_start,(select as_of from bcr_stats.rankings_state_v1))
    or abs(p.rating-(a.rating+b.rating)/2)>1e-9 or abs(p.rd-sqrt(a.rd^2+b.rd^2)/2)>1e-9)
  and (select count(*) from t_pairs p join t_cur a on a.player=p.player and a.pool=p.pool
       join t_cur b on b.player=p.partner and b.pool=p.pool)=(select count(*) from t_pairs),
  'deux partenaires établis et actifs, cote = moyenne, incertitude combinée');
select pg_temp.check_ok(not exists(
  select from t_pairs p join bcr_stats.ranking_players_v1 a on a.player=p.player
  join bcr_stats.ranking_players_v1 b on b.player=p.partner
  where (p.board='MD' and (a.gender,b.gender)<>('men','men')) or (p.board='WD' and (a.gender,b.gender)<>('women','women'))),
  'double messieurs et dames : même sexe');
select pg_temp.check_ok(not exists(
  select from t_pairs p where not exists(select from bcr_app.directory d where d.id_bcr=p.player)
    or not exists(select from bcr_app.directory d where d.id_bcr=p.partner)),'deux fiches publiques');
select pg_temp.check_ok(not exists(
  select from t_pairs p
  where p.matches<>(select sum(matches) from bcr_stats.ranking_pairs_v1 x
      where (x.pool,x.player,x.partner)=(p.pool,p.player,p.partner) and x.week<=(select as_of from bcr_stats.rankings_state_v1))
    or p.last_week<>(select max(week) from bcr_stats.ranking_pairs_v1 x
      where (x.pool,x.player,x.partner)=(p.pool,p.player,p.partner) and x.week<=(select as_of from bcr_stats.rankings_state_v1))
    or not bcr_stats.ranking_active_v1(p.last_week,(select as_of from bcr_stats.rankings_state_v1))),
  'matchs ensemble et dernière semaine ensemble, moins de 12 mois');
-- Toute paire admissible est classée (aucune paire perdue).
select pg_temp.check_ok((select count(*) from t_pairs)=(
  select count(*) from (select pool,player,partner,max(week) lw from bcr_stats.ranking_pairs_v1
      where week<=(select as_of from bcr_stats.rankings_state_v1) group by 1,2,3) t
  join t_cur a on a.player=t.player and a.pool=t.pool and a.total>=15
    and bcr_stats.ranking_active_v1(a.period_start,(select as_of from bcr_stats.rankings_state_v1))
  join t_cur b on b.player=t.partner and b.pool=t.pool and b.total>=15
    and bcr_stats.ranking_active_v1(b.period_start,(select as_of from bcr_stats.rankings_state_v1))
  join bcr_stats.ranking_players_v1 ga on ga.player=t.player join bcr_stats.ranking_players_v1 gb on gb.player=t.partner
  where bcr_stats.ranking_active_v1(t.lw,(select as_of from bcr_stats.rankings_state_v1))
    and exists(select from bcr_app.directory d where d.id_bcr=t.player)
    and exists(select from bcr_app.directory d where d.id_bcr=t.partner)
    and (t.pool='mixed' or (ga.gender=gb.gender and ga.gender is not null))),'toutes les paires admissibles sont classées');
-- Ordre : cote décroissante.
select pg_temp.check_ok(not exists(
  select from bcr_stats.rankings_v1 a join bcr_stats.rankings_v1 b
    on (a.board,a.scope,a.area,a.age)=(b.board,b.scope,b.area,b.age) and b.rank=a.rank+1
  where b.rating>a.rating),'ordre par cote');

-- 3. Province et âge d'une paire.
select pg_temp.check_ok(not exists(
  select from bcr_stats.rankings_v1 r where r.partner is not null and r.scope='province'
    and r.area not in (select province from bcr_stats.ranking_players_v1 where player in (r.player,r.partner) and province is not null)),
  'province : celle de l''un des partenaires');
select pg_temp.check_ok(not exists(
  select from t_pairs p join bcr_stats.ranking_players_v1 a on a.player=p.player join bcr_stats.ranking_players_v1 b on b.player=p.partner
  where (a.province is not null and not exists(select from bcr_stats.rankings_v1 r where (r.board,r.scope,r.area,r.age,r.player,r.partner)
           =(p.board,'province',a.province,'',p.player,p.partner)))
     or (b.province is not null and not exists(select from bcr_stats.rankings_v1 r where (r.board,r.scope,r.area,r.age,r.player,r.partner)
           =(p.board,'province',b.province,'',p.player,p.partner)))),
  'province : la paire figure chez chacun des partenaires');
create temp table t_ages on commit drop as
  select distinct s.player,l.age from bcr_stats.seats_v1 s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,jsonb_array_length(roster)/2 per_side from bcr_stats.seats_v1) x) l
    on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.jour between ((select as_of from bcr_stats.rankings_state_v1)-interval '12 months')::date
    and (select as_of from bcr_stats.rankings_state_v1) and l.age ~ '^[UO][0-9]{1,2}$';
select pg_temp.check_ok(not exists(
  select from bcr_stats.rankings_v1 r where r.partner is not null and r.age<>''
    and not (exists(select from t_ages a where a.player=r.player and a.age=r.age)
         and exists(select from t_ages a where a.player=r.partner and a.age=r.age))),
  'âge : les deux partenaires dans la catégorie');
select pg_temp.check_ok(not exists(
  select from t_pairs p join t_ages a on a.player=p.player join t_ages b on b.player=p.partner and b.age=a.age
  where not exists(select from bcr_stats.rankings_v1 r where (r.board,r.scope,r.area,r.age,r.player,r.partner)
    =(p.board,'canada','',a.age,p.player,p.partner))),'âge : paire présente dans chaque catégorie commune');

-- 4. Simple et Général identiques à 17 (même jour), quand l'état d'avant est fourni.
do $$ begin
 if to_regclass('pg_temp.before_ranks') is not null then
   perform pg_temp.check_ok(not exists(
     (select board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week from pg_temp.before_ranks
       where board in ('MS','WS','OM','OW')
      except select board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week from bcr_stats.rankings_v1
       where board in ('MS','WS','OM','OW'))
     union all
     (select board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week from bcr_stats.rankings_v1
       where board in ('MS','WS','OM','OW')
      except select board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week from pg_temp.before_ranks
       where board in ('MS','WS','OM','OW'))),'simple et Général inchangés');
 end if;
end $$;

-- 5. Rejeu : même résultat.
create temp table t_first on commit drop as select * from bcr_stats.rankings_v1;
select bcr_stats.refresh_rankings_v1();
select pg_temp.check_ok(not exists((select * from t_first except select * from bcr_stats.rankings_v1)
  union all (select * from bcr_stats.rankings_v1 except select * from t_first)),'rejeu identique');

-- 6. Contraintes : un joueur seul en double, une paire en simple, un ordre inversé, deux fois la même entrée.
do $$
declare p record;
begin
 select * into p from bcr_stats.rankings_v1 where board='MD' and scope='canada' and age='' order by rank limit 1;
 begin
   insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,rating,rd,matches,last_week)
     values('MD','canada','','',100000,p.player,1,1,20,p.last_week);
   raise exception 'joueur seul accepté';
 exception when check_violation then null; end;
 begin
   insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,partner,rating,rd,matches,last_week)
     values('MS','canada','','',100000,p.player,p.partner,1,1,20,p.last_week);
   raise exception 'paire en simple acceptée';
 exception when check_violation then null; end;
 begin
   insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,partner,rating,rd,matches,last_week)
     values('MD','canada','','',100000,p.partner,p.player,1,1,20,p.last_week);
   raise exception 'ordre inversé accepté';
 exception when check_violation then null; end;
 begin
   insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,partner,rating,rd,matches,last_week)
     values('MD','canada','','',100000,p.player,p.partner,1,1,20,p.last_week);
   raise exception 'doublon accepté';
 exception when unique_violation then null; end;
end $$;

-- 7. Lecture publique (invité).
set local role anon;
select pg_temp.check_ok((select (j->>'ok')::boolean and j->>'entry'='pair' and (j->'rules'->>'pair_min_matches_each')::int=15
   and jsonb_array_length(j->'items')=10
   and not exists(select from jsonb_array_elements(j->'items') i where i->>'kind'<>'pair'
     or jsonb_array_length(i->'players')<>2 or i->>'name' not like '% / %' or i->>'id_bcr'<>i->'players'->0->>'id_bcr'
     or i->'division'<>'null'::jsonb or i->'players'->0->>'name' collate "C">i->'players'->1->>'name' collate "C"
     or jsonb_typeof(i->'players'->0->'rating')<>'number')
  from public.bcr_rankings_v1('XD','canada',null,null,10,0,null) j),'liste mixte : paires');
select pg_temp.check_ok((select (j->>'ok')::boolean and j->>'entry'='player' and (j->'rules'->'pair_rating') is null
   and not exists(select from jsonb_array_elements(j->'items') i where i->>'kind'<>'player' or coalesce(i->'players','null'::jsonb)<>'null'::jsonb)
  from public.bcr_rankings_v1('MS','canada',null,null,5,0,null) j),'simple : joueurs');
select pg_temp.check_ok((select (j->>'ok')::boolean and j->>'entry'='pair' from public.bcr_ranking_filters_v1('MD') j),'filtres');
reset role;

-- « Ma position » d'un joueur classé en paire : partenaire nommé, discipline classée.
do $$
declare p record; j jsonb;
begin
 select * into p from bcr_stats.rankings_v1 where board='XD' and scope='canada' and age='' order by rank limit 1;
 j:=public.bcr_ranking_position_v1(p.partner);
 perform pg_temp.check_ok(exists(select from jsonb_array_elements(j->'positions') x
   where x->>'board'='XD' and x->>'scope'='canada' and x->>'age' is null and (x->>'rank')::int=p.rank
     and x->'partner'->>'id_bcr'=p.player),'position : partenaire nommé');
 perform pg_temp.check_ok(exists(select from jsonb_array_elements(j->'pools') x where x->>'pool'='mixed' and x->>'state'='ranked'),
   'position : mixte classé');
end $$;
-- Joueur établi sans paire classée.
do $$
declare who text; j jsonb;
begin
 select c.player into who from t_cur c join bcr_stats.ranking_players_v1 g using(player)
 where c.pool='mixed' and c.total>=15 and bcr_stats.ranking_active_v1(c.period_start,(select as_of from bcr_stats.rankings_state_v1))
   and exists(select from bcr_app.directory d where d.id_bcr=c.player)
   and not exists(select from bcr_stats.rankings_v1 r where r.board='XD' and c.player in (r.player,r.partner))
 limit 1;
 if who is not null then
   j:=public.bcr_ranking_position_v1(who);
   perform pg_temp.check_ok(exists(select from jsonb_array_elements(j->'pools') x where x->>'pool'='mixed' and x->>'state'='no_ranked_pair'),
     'position : no_ranked_pair');
 end if;
end $$;

-- 8. Jalons du partenaire : idempotents.
select bcr_stats.refresh_partner_milestones_v1();
select pg_temp.check_ok(bcr_stats.refresh_partner_milestones_v1()=0,'jalons du partenaire : rejeu sans ajout');
select pg_temp.check_ok(not exists(
  select from bcr_stats.rankings_v1 r where r.partner is not null and r.scope='canada' and r.age='' and r.rank<=100
    and not exists(select from bcr_stats.milestones_v1 m where m.player=r.partner and m.pool=bcr_stats.board_pool_v1(r.board)
      and m.kind='top_100' and m.version='rankings-v1')),'jalon top 100 pour chaque partenaire');

-- 9. Droits.
select pg_temp.check_ok(not has_table_privilege('anon','bcr_stats.ranking_pairs_v1','select')
  and not has_table_privilege('authenticated','bcr_stats.ranking_pairs_v1','select')
  and not has_function_privilege('anon','bcr_app.ranking_member(text,text)','execute')
  and not has_function_privilege('anon','bcr_stats.refresh_partner_milestones_v1()','execute')
  and has_function_privilege('anon','public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz)','execute'),'droits');
select 'bcr_pair_rankings_42 = OK' result;
