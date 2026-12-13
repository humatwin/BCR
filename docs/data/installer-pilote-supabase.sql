begin; create schema bcr_sherbrooke; set local search_path=bcr_sherbrooke,pg_catalog; set local standard_conforming_strings=on;
-- Prototype relationnel BCR. Base vierge uniquement. IDs entiers attribués par le test.
-- Les dates effectives et instants UTC sont au format ISO dans le prototype.
create table source_record (
  id bigint primary key not null, source text not null, scope text not null,
  external_key text not null, url text not null, fingerprint text not null,
  collected_at text not null, parser_version text not null,
  unique(source,scope,external_key,fingerprint,parser_version)
);
create table player (id bigint primary key not null, display_name text not null);
create table player_alias (
  player_id bigint not null references player, label text not null, normalized text not null,
  evidence bigint not null references source_record, primary key(player_id,label,evidence)
);
create index alias_lookup on player_alias(normalized,player_id);
create table identity_link (
  id bigint primary key not null, namespace text not null, external_id text not null,
  player_id bigint not null references player, evidence bigint not null references source_record,
  status text not null check(status in ('candidate','confirmed','revoked','rejected')),
  decided_at text, check(status='candidate' or decided_at is not null)
);
create unique index one_confirmed on identity_link(namespace,external_id) where status='confirmed';
create index links_per_player on identity_link(player_id,status);
create table club (id bigint primary key not null, name text not null);
create table affiliation (
  player_id bigint not null references player, club_id bigint not null references club,
  valid_from text not null, valid_to text, evidence bigint not null references source_record,
  primary key(player_id,club_id,valid_from), check(valid_to is null or valid_to>=valid_from)
);
-- Une composition complète. L'ordre des joueurs à l'écran appartient à la source.
create table subject (
  id bigint primary key not null, size_n integer not null check(size_n in (1,2)),
  p1 bigint not null references player, p2 bigint references player,
  check((size_n=1 and p2 is null) or (size_n=2 and p2 is not null and p1<p2)),
  unique(id,size_n)
);
create unique index single_subject on subject(p1) where p2 is null;
create unique index pair_subject on subject(p1,p2) where p2 is not null;
create index second_member on subject(p2,p1);
create view membership as
  select id as subject_id,p1 as player_id from subject
  union all select id,p2 from subject where p2 is not null;
create table tournament (
  id bigint primary key not null, title text not null, city text, timezone_name text not null,
  starts_on text not null, ends_on text not null, check(starts_on<=ends_on)
);
create table tournament_ref (
  source text not null, external_id text not null, tournament_id bigint not null references tournament,
  title text not null, normalized text not null, evidence bigint not null references source_record,
  primary key(source,external_id)
);
create index tournament_by_name on tournament_ref(normalized,tournament_id);
create index calendar on tournament(city,starts_on,ends_on);
create table event (
  id bigint primary key not null, tournament_id bigint not null references tournament,
  external_id text not null, raw_code text not null, discipline text not null,
  tier text not null, age_group text, size_n integer not null, evidence bigint not null references source_record,
  unique(tournament_id,external_id), unique(id,size_n),
  check((discipline in ('MS','WS') and size_n=1) or (discipline in ('MD','WD','XD') and size_n=2))
);
create table draw (
  id bigint primary key not null, event_id bigint not null references event, external_id text not null,
  label text not null, phase text not null, format_name text not null, capacity integer check(capacity>0),
  evidence bigint not null references source_record, unique(event_id,external_id), unique(id,event_id)
);
create table entry (
  id bigint primary key not null, event_id bigint not null, subject_id bigint not null, size_n integer not null,
  evidence bigint not null references source_record,
  foreign key(event_id,size_n) references event(id,size_n),
  foreign key(subject_id,size_n) references subject(id,size_n),
  unique(event_id,subject_id), unique(id,event_id)
);
create table placement (
  draw_id bigint not null, event_id bigint not null, entry_id bigint not null,
  seed_label text, slot_label text, evidence bigint not null references source_record,
  primary key(draw_id,entry_id), foreign key(draw_id,event_id) references draw(id,event_id),
  foreign key(entry_id,event_id) references entry(id,event_id)
);
create table fixture (
  id bigint primary key not null, draw_id bigint not null references draw,
  stable_key text not null, round_label text not null, unique(draw_id,stable_key), unique(id,draw_id)
);
create table match_version (
  fixture_id bigint not null, revision integer not null check(revision>0), draw_id bigint not null,
  side_a bigint, side_b bigint, court text, scheduled_utc text, order_label text,
  state text not null check(state in ('scheduled','playing','finished','retired','walkover','cancelled')),
  winner text, evidence bigint not null references source_record,
  primary key(fixture_id,revision), foreign key(fixture_id,draw_id) references fixture(id,draw_id),
  foreign key(draw_id,side_a) references placement(draw_id,entry_id),
  foreign key(draw_id,side_b) references placement(draw_id,entry_id),
  check(side_a<>side_b),
  check(state in ('scheduled','cancelled') or (side_a is not null and side_b is not null)),
  check((state in ('finished','retired','walkover') and winner is not null and winner in ('A','B'))
     or (state in ('scheduled','playing','cancelled') and winner is null))
);
create index by_side_a on match_version(side_a,fixture_id,revision);
create index by_side_b on match_version(side_b,fixture_id,revision);
create table game (
  fixture_id bigint not null, revision integer not null, game_no integer not null check(game_no>0),
  score_a integer not null check(score_a>=0), score_b integer not null check(score_b>=0),
  primary key(fixture_id,revision,game_no),
  foreign key(fixture_id,revision) references match_version(fixture_id,revision)
);
-- Rejets sémantiques, vérifiés à la fin d'un lot avant publication.
create view invalid_match as
  select v.fixture_id,v.revision,'shared_player' as reason from match_version v
  join entry a on a.id=v.side_a join entry b on b.id=v.side_b
  join membership x on x.subject_id=a.subject_id join membership y on y.subject_id=b.subject_id
  where x.player_id=y.player_id
  union all
  select v.fixture_id,v.revision,'unexpected_score' from match_version v
  where v.state in ('walkover','scheduled') and exists
  (select 1 from game g where g.fixture_id=v.fixture_id and g.revision=v.revision)
  union all
  select fixture_id,revision,'missing_game' from game group by fixture_id,revision having max(game_no)<>count(*)
  union all
  select v.fixture_id,v.revision,'winner_conflict' from match_version v join game g
  on g.fixture_id=v.fixture_id and g.revision=v.revision where v.state='finished'
  group by v.fixture_id,v.revision,v.winner
  having sum(case when g.score_a=g.score_b then 1 else 0 end)>0 or
  sum(case when (g.score_a>g.score_b and v.winner='A') or (g.score_b>g.score_a and v.winner='B') then 1 else -1 end)<=0;
create view current_match as
  select v.* from match_version v where not exists
    (select 1 from invalid_match i where i.fixture_id=v.fixture_id and i.revision=v.revision)
  and not exists (select 1 from match_version n where n.fixture_id=v.fixture_id and n.revision>v.revision
    and not exists (select 1 from invalid_match i where i.fixture_id=n.fixture_id and i.revision=n.revision));
create table edition (
  id bigint primary key not null, series text not null, period_key text not null, revision integer not null check(revision>0),
  effective_on text not null, evidence bigint not null references source_record,
  kind text not null check(kind in ('ABC','CAN')), unique(id,kind), unique(kind,series,period_key,revision)
);
create table abc_row (
  edition_id bigint not null references edition, player_id bigint not null references player,
  class_label text not null, club_raw text, nts integer, cote_s numeric, ntd integer, cote_d numeric,
  ntm integer, cote_dx numeric, nt23 integer, cote23 numeric, rg23 integer check(rg23>0),
  kind text not null default 'ABC' check(kind='ABC'), foreign key(edition_id,kind) references edition(id,kind),
  primary key(edition_id,player_id,class_label)
);
create index abc_lookup on abc_row(edition_id,class_label,rg23,player_id);
create table national_row (
  edition_id bigint not null references edition, discipline text not null, subject_id bigint not null,
  size_n integer not null, published_rank integer not null check(published_rank>0), points numeric not null,
  tournaments_count integer check(tournaments_count>=0),
  kind text not null default 'CAN' check(kind='CAN'), foreign key(edition_id,kind) references edition(id,kind),
  primary key(edition_id,discipline,subject_id),
  foreign key(subject_id,size_n) references subject(id,size_n),
  check((discipline in ('MS','WS') and size_n=1) or (discipline in ('MD','WD','XD') and size_n=2))
);
create index national_lookup on national_row(edition_id,discipline,published_rank,subject_id);


create table pilot_summary(
  evidence bigint primary key references source_record,
  tournament_id bigint not null references tournament,
  reported_events integer not null, reported_draws integer not null,
  reported_entries integer not null, reported_players integer not null
);
create table pilot_counts(
  evidence bigint not null references pilot_summary, event_id bigint not null references event,
  draw_count integer not null, entry_count integer not null, primary key(evidence,event_id)
);
create view pilot_changes as
 select e.raw_code, a.entry_count as entries_a,b.entry_count as entries_b
 from pilot_counts a join pilot_counts b on b.event_id=a.event_id
 join event e on e.id=a.event_id where a.evidence=1 and b.evidence=2 and a.entry_count<>b.entry_count;
create view pilot_search as
 select t.city,t.title,e.raw_code,e.discipline,e.tier,d.label,d.format_name,d.phase,d.capacity
 from tournament t join event e on e.tournament_id=t.id join draw d on d.event_id=e.id;

insert into source_record values(1,'TS','events','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','8617db66bcb9a644b431ce0c14b70c7c1f340cbb8cfa94efff13ebe8299c7371','2026-12-13','pilot-1') on conflict do nothing;
insert into source_record values(2,'TS','events','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','cfe1dded7581c96691d254a39a2b88cf61a4c231a7bd64e851500c4b7501c696','2026-12-13','pilot-1') on conflict do nothing;
insert into source_record values(3,'TS','draws','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','45de3650930c814889d1e4788879471f3c7cb4d9b152e29050c068ee3d26ebc9','2026-12-13','pilot-1') on conflict do nothing;
insert into tournament values(1,'ABC 1 - Sherbrooke 2026 - Yonex','Sherbrooke','America/Toronto','2026-09-12','2026-09-13') on conflict do nothing;
insert into tournament_ref values('TS','51c05b7a-e9c0-4bf3-8cae-603eaf68474c',1,'ABC 1 - Sherbrooke 2026 - Yonex','abc 1 - sherbrooke 2026 - yonex',2) on conflict do nothing;
insert into event values(1,1,'label:DDA','DDA','WD','A',null,2,1) on conflict do nothing;
insert into event values(2,1,'label:DDB','DDB','WD','B',null,2,1) on conflict do nothing;
insert into event values(3,1,'label:DDC','DDC','WD','C',null,2,1) on conflict do nothing;
insert into event values(4,1,'label:DMA','DMA','MD','A',null,2,1) on conflict do nothing;
insert into event values(5,1,'label:DMB','DMB','MD','B',null,2,1) on conflict do nothing;
insert into event values(6,1,'label:DMC','DMC','MD','C',null,2,1) on conflict do nothing;
insert into event values(7,1,'label:MXA','MXA','XD','A',null,2,1) on conflict do nothing;
insert into event values(8,1,'label:MXB','MXB','XD','B',null,2,1) on conflict do nothing;
insert into event values(9,1,'label:MXC','MXC','XD','C',null,2,1) on conflict do nothing;
insert into event values(10,1,'label:SDA','SDA','WS','A',null,1,1) on conflict do nothing;
insert into event values(11,1,'label:SDB','SDB','WS','B',null,1,1) on conflict do nothing;
insert into event values(12,1,'label:SDC','SDC','WS','C',null,1,1) on conflict do nothing;
insert into event values(13,1,'label:SMA','SMA','MS','A',null,1,1) on conflict do nothing;
insert into event values(14,1,'label:SMB','SMB','MS','B',null,1,1) on conflict do nothing;
insert into event values(15,1,'label:SMC','SMC','MS','C',null,1,1) on conflict do nothing;
insert into pilot_summary values(1,1,15,121,274,270) on conflict do nothing;
insert into pilot_counts values(1,13,16,47) on conflict do nothing;
insert into pilot_counts values(1,10,9,24) on conflict do nothing;
insert into pilot_counts values(1,4,9,26) on conflict do nothing;
insert into pilot_counts values(1,1,5,15) on conflict do nothing;
insert into pilot_counts values(1,7,1,39) on conflict do nothing;
insert into pilot_counts values(1,14,16,45) on conflict do nothing;
insert into pilot_counts values(1,11,5,15) on conflict do nothing;
insert into pilot_counts values(1,5,8,21) on conflict do nothing;
insert into pilot_counts values(1,2,4,10) on conflict do nothing;
insert into pilot_counts values(1,8,1,29) on conflict do nothing;
insert into pilot_counts values(1,15,20,58) on conflict do nothing;
insert into pilot_counts values(1,12,10,29) on conflict do nothing;
insert into pilot_counts values(1,6,11,32) on conflict do nothing;
insert into pilot_counts values(1,3,5,15) on conflict do nothing;
insert into pilot_counts values(1,9,1,46) on conflict do nothing;
insert into pilot_summary values(2,1,15,121,274,269) on conflict do nothing;
insert into pilot_counts values(2,13,16,47) on conflict do nothing;
insert into pilot_counts values(2,10,9,24) on conflict do nothing;
insert into pilot_counts values(2,4,9,26) on conflict do nothing;
insert into pilot_counts values(2,1,5,15) on conflict do nothing;
insert into pilot_counts values(2,7,1,39) on conflict do nothing;
insert into pilot_counts values(2,14,16,45) on conflict do nothing;
insert into pilot_counts values(2,11,5,15) on conflict do nothing;
insert into pilot_counts values(2,5,8,21) on conflict do nothing;
insert into pilot_counts values(2,2,4,10) on conflict do nothing;
insert into pilot_counts values(2,8,1,29) on conflict do nothing;
insert into pilot_counts values(2,15,20,58) on conflict do nothing;
insert into pilot_counts values(2,12,10,29) on conflict do nothing;
insert into pilot_counts values(2,6,11,31) on conflict do nothing;
insert into pilot_counts values(2,3,5,15) on conflict do nothing;
insert into pilot_counts values(2,9,1,46) on conflict do nothing;
insert into draw values(1,1,'label:DDA','DDA','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(2,1,'label:DDA - Groupe A','DDA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(3,1,'label:DDA - Groupe B','DDA - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(4,1,'label:DDA - Groupe C','DDA - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(5,1,'label:DDA - Groupe D','DDA - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(6,2,'label:DDB','DDB','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(7,2,'label:DDB - Groupe A','DDB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(8,2,'label:DDB - Groupe B','DDB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(9,2,'label:DDB - Groupe C','DDB - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(10,3,'label:DDC','DDC','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(11,3,'label:DDC - Groupe A','DDC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(12,3,'label:DDC - Groupe B','DDC - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(13,3,'label:DDC - Groupe C','DDC - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(14,3,'label:DDC - Groupe D','DDC - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(15,4,'label:DMA','DMA','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(16,4,'label:DMA - Groupe A','DMA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(17,4,'label:DMA - Groupe B','DMA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(18,4,'label:DMA - Groupe C','DMA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(19,4,'label:DMA - Groupe D','DMA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(20,4,'label:DMA - Groupe E','DMA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(21,4,'label:DMA - Groupe F','DMA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(22,4,'label:DMA - Groupe G','DMA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(23,4,'label:DMA - Groupe H','DMA - Groupe H','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(24,5,'label:DMB','DMB','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(25,5,'label:DMB - Groupe A','DMB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(26,5,'label:DMB - Groupe B','DMB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(27,5,'label:DMB - Groupe C','DMB - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(28,5,'label:DMB - Groupe D','DMB - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(29,5,'label:DMB - Groupe E','DMB - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(30,5,'label:DMB - Groupe F','DMB - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(31,5,'label:DMB - Groupe G','DMB - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(32,6,'label:DMC','DMC','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(33,6,'label:DMC - Groupe A','DMC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(34,6,'label:DMC - Groupe B','DMC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(35,6,'label:DMC - Groupe C','DMC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(36,6,'label:DMC - Groupe D','DMC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(37,6,'label:DMC - Groupe E','DMC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(38,6,'label:DMC - Groupe F','DMC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(39,6,'label:DMC - Groupe G','DMC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(40,6,'label:DMC - Groupe H','DMC - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(41,6,'label:DMC - Groupe I','DMC - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(42,6,'label:DMC - Groupe J','DMC - Groupe J','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(43,7,'label:MXA','MXA','Tableau principal','Elimination',64,3) on conflict do nothing;
insert into draw values(44,8,'label:MXB','MXB','Tableau principal','Elimination',32,3) on conflict do nothing;
insert into draw values(45,9,'label:MXC','MXC','Tableau principal','Elimination',64,3) on conflict do nothing;
insert into draw values(46,10,'label:SDA','SDA','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(47,10,'label:SDA - Groupe A','SDA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(48,10,'label:SDA - Groupe B','SDA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(49,10,'label:SDA - Groupe C','SDA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(50,10,'label:SDA - Groupe D','SDA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(51,10,'label:SDA - Groupe E','SDA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(52,10,'label:SDA - Groupe F','SDA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(53,10,'label:SDA - Groupe G','SDA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(54,10,'label:SDA - Groupe H','SDA - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(55,11,'label:SDB','SDB','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(56,11,'label:SDB - Groupe A','SDB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(57,11,'label:SDB - Groupe B','SDB - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(58,11,'label:SDB - Groupe C','SDB - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(59,11,'label:SDB - Groupe D','SDB - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(60,12,'label:SDC','SDC','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(61,12,'label:SDC - Groupe A','SDC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(62,12,'label:SDC - Groupe B','SDC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(63,12,'label:SDC - Groupe C','SDC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(64,12,'label:SDC - Groupe D','SDC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(65,12,'label:SDC - Groupe E','SDC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(66,12,'label:SDC - Groupe F','SDC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(67,12,'label:SDC - Groupe G','SDC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(68,12,'label:SDC - Groupe H','SDC - Groupe H','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(69,12,'label:SDC - Groupe I','SDC - Groupe I','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(70,13,'label:SMA','SMA','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(71,13,'label:SMA - Groupe A','SMA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(72,13,'label:SMA - Groupe B','SMA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(73,13,'label:SMA - Groupe C','SMA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(74,13,'label:SMA - Groupe D','SMA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(75,13,'label:SMA - Groupe E','SMA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(76,13,'label:SMA - Groupe F','SMA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(77,13,'label:SMA - Groupe G','SMA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(78,13,'label:SMA - Groupe H','SMA - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(79,13,'label:SMA - Groupe I','SMA - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(80,13,'label:SMA - Groupe J','SMA - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(81,13,'label:SMA - Groupe K','SMA - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(82,13,'label:SMA - Groupe L','SMA - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(83,13,'label:SMA - Groupe M','SMA - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(84,13,'label:SMA - Groupe N','SMA - Groupe N','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(85,13,'label:SMA - Groupe O','SMA - Groupe O','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(86,14,'label:SMB','SMB','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(87,14,'label:SMB - Groupe A','SMB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(88,14,'label:SMB - Groupe B','SMB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(89,14,'label:SMB - Groupe C','SMB - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(90,14,'label:SMB - Groupe D','SMB - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(91,14,'label:SMB - Groupe E','SMB - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(92,14,'label:SMB - Groupe F','SMB - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(93,14,'label:SMB - Groupe G','SMB - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(94,14,'label:SMB - Groupe H','SMB - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(95,14,'label:SMB - Groupe I','SMB - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(96,14,'label:SMB - Groupe J','SMB - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(97,14,'label:SMB - Groupe K','SMB - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(98,14,'label:SMB - Groupe L','SMB - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(99,14,'label:SMB - Groupe M','SMB - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(100,14,'label:SMB - Groupe N','SMB - Groupe N','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(101,14,'label:SMB - Groupe O','SMB - Groupe O','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(102,15,'label:SMC','SMC','Playoff','Elimination',64,3) on conflict do nothing;
insert into draw values(103,15,'label:SMC - Groupe A','SMC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(104,15,'label:SMC - Groupe B','SMC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(105,15,'label:SMC - Groupe C','SMC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(106,15,'label:SMC - Groupe D','SMC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(107,15,'label:SMC - Groupe E','SMC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(108,15,'label:SMC - Groupe F','SMC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(109,15,'label:SMC - Groupe G','SMC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(110,15,'label:SMC - Groupe H','SMC - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(111,15,'label:SMC - Groupe I','SMC - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(112,15,'label:SMC - Groupe J','SMC - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(113,15,'label:SMC - Groupe K','SMC - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(114,15,'label:SMC - Groupe L','SMC - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(115,15,'label:SMC - Groupe M','SMC - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(116,15,'label:SMC - Groupe N','SMC - Groupe N','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(117,15,'label:SMC - Groupe O','SMC - Groupe O','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(118,15,'label:SMC - Groupe P','SMC - Groupe P','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(119,15,'label:SMC - Groupe Q','SMC - Groupe Q','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(120,15,'label:SMC - Groupe R','SMC - Groupe R','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(121,15,'label:SMC - Groupe S','SMC - Groupe S','Tableau principal','Round Robin',4,3) on conflict do nothing;
do $$ begin
if (select count(*) from tournament) is distinct from 1 then raise exception 'check 1'; end if;
if (select count(*) from event) is distinct from 15 then raise exception 'check 2'; end if;
if (select count(*) from draw) is distinct from 121 then raise exception 'check 3'; end if;
if (select count(*) from source_record) is distinct from 3 then raise exception 'check 4'; end if;
if (select count(*) from pilot_summary) is distinct from 2 then raise exception 'check 5'; end if;
if (select count(*) from pilot_counts) is distinct from 30 then raise exception 'check 6'; end if;
if (select sum(entry_count) from pilot_counts where evidence=1) is distinct from 451 then raise exception 'check 7'; end if;
if (select sum(entry_count) from pilot_counts where evidence=2) is distinct from 450 then raise exception 'check 8'; end if;
if (select reported_players from pilot_summary where evidence=1) is distinct from 270 then raise exception 'check 9'; end if;
if (select reported_players from pilot_summary where evidence=2) is distinct from 269 then raise exception 'check 10'; end if;
if (select count(*) from pilot_changes) is distinct from 1 then raise exception 'check 11'; end if;
if (select count(*) from pilot_changes where raw_code='DMC' and entries_a=32 and entries_b=31) is distinct from 1 then raise exception 'check 12'; end if;
if (select count(*) from pilot_search where city='Sherbrooke' and discipline='MD' and tier='C') is distinct from 11 then raise exception 'check 13'; end if;
if (select count(*) from pilot_counts c where c.draw_count<>(select count(*) from draw d where d.event_id=c.event_id)) is distinct from 0 then raise exception 'check 14'; end if;
if (select count(*) from player) is distinct from 0 then raise exception 'check 15'; end if;
end; $$;
insert into source_record values(1,'TS','events','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','8617db66bcb9a644b431ce0c14b70c7c1f340cbb8cfa94efff13ebe8299c7371','2026-12-13','pilot-1') on conflict do nothing;
insert into source_record values(2,'TS','events','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','cfe1dded7581c96691d254a39a2b88cf61a4c231a7bd64e851500c4b7501c696','2026-12-13','pilot-1') on conflict do nothing;
insert into source_record values(3,'TS','draws','51c05b7a-e9c0-4bf3-8cae-603eaf68474c','https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c','45de3650930c814889d1e4788879471f3c7cb4d9b152e29050c068ee3d26ebc9','2026-12-13','pilot-1') on conflict do nothing;
insert into tournament values(1,'ABC 1 - Sherbrooke 2026 - Yonex','Sherbrooke','America/Toronto','2026-09-12','2026-09-13') on conflict do nothing;
insert into tournament_ref values('TS','51c05b7a-e9c0-4bf3-8cae-603eaf68474c',1,'ABC 1 - Sherbrooke 2026 - Yonex','abc 1 - sherbrooke 2026 - yonex',2) on conflict do nothing;
insert into event values(1,1,'label:DDA','DDA','WD','A',null,2,1) on conflict do nothing;
insert into event values(2,1,'label:DDB','DDB','WD','B',null,2,1) on conflict do nothing;
insert into event values(3,1,'label:DDC','DDC','WD','C',null,2,1) on conflict do nothing;
insert into event values(4,1,'label:DMA','DMA','MD','A',null,2,1) on conflict do nothing;
insert into event values(5,1,'label:DMB','DMB','MD','B',null,2,1) on conflict do nothing;
insert into event values(6,1,'label:DMC','DMC','MD','C',null,2,1) on conflict do nothing;
insert into event values(7,1,'label:MXA','MXA','XD','A',null,2,1) on conflict do nothing;
insert into event values(8,1,'label:MXB','MXB','XD','B',null,2,1) on conflict do nothing;
insert into event values(9,1,'label:MXC','MXC','XD','C',null,2,1) on conflict do nothing;
insert into event values(10,1,'label:SDA','SDA','WS','A',null,1,1) on conflict do nothing;
insert into event values(11,1,'label:SDB','SDB','WS','B',null,1,1) on conflict do nothing;
insert into event values(12,1,'label:SDC','SDC','WS','C',null,1,1) on conflict do nothing;
insert into event values(13,1,'label:SMA','SMA','MS','A',null,1,1) on conflict do nothing;
insert into event values(14,1,'label:SMB','SMB','MS','B',null,1,1) on conflict do nothing;
insert into event values(15,1,'label:SMC','SMC','MS','C',null,1,1) on conflict do nothing;
insert into pilot_summary values(1,1,15,121,274,270) on conflict do nothing;
insert into pilot_counts values(1,13,16,47) on conflict do nothing;
insert into pilot_counts values(1,10,9,24) on conflict do nothing;
insert into pilot_counts values(1,4,9,26) on conflict do nothing;
insert into pilot_counts values(1,1,5,15) on conflict do nothing;
insert into pilot_counts values(1,7,1,39) on conflict do nothing;
insert into pilot_counts values(1,14,16,45) on conflict do nothing;
insert into pilot_counts values(1,11,5,15) on conflict do nothing;
insert into pilot_counts values(1,5,8,21) on conflict do nothing;
insert into pilot_counts values(1,2,4,10) on conflict do nothing;
insert into pilot_counts values(1,8,1,29) on conflict do nothing;
insert into pilot_counts values(1,15,20,58) on conflict do nothing;
insert into pilot_counts values(1,12,10,29) on conflict do nothing;
insert into pilot_counts values(1,6,11,32) on conflict do nothing;
insert into pilot_counts values(1,3,5,15) on conflict do nothing;
insert into pilot_counts values(1,9,1,46) on conflict do nothing;
insert into pilot_summary values(2,1,15,121,274,269) on conflict do nothing;
insert into pilot_counts values(2,13,16,47) on conflict do nothing;
insert into pilot_counts values(2,10,9,24) on conflict do nothing;
insert into pilot_counts values(2,4,9,26) on conflict do nothing;
insert into pilot_counts values(2,1,5,15) on conflict do nothing;
insert into pilot_counts values(2,7,1,39) on conflict do nothing;
insert into pilot_counts values(2,14,16,45) on conflict do nothing;
insert into pilot_counts values(2,11,5,15) on conflict do nothing;
insert into pilot_counts values(2,5,8,21) on conflict do nothing;
insert into pilot_counts values(2,2,4,10) on conflict do nothing;
insert into pilot_counts values(2,8,1,29) on conflict do nothing;
insert into pilot_counts values(2,15,20,58) on conflict do nothing;
insert into pilot_counts values(2,12,10,29) on conflict do nothing;
insert into pilot_counts values(2,6,11,31) on conflict do nothing;
insert into pilot_counts values(2,3,5,15) on conflict do nothing;
insert into pilot_counts values(2,9,1,46) on conflict do nothing;
insert into draw values(1,1,'label:DDA','DDA','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(2,1,'label:DDA - Groupe A','DDA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(3,1,'label:DDA - Groupe B','DDA - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(4,1,'label:DDA - Groupe C','DDA - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(5,1,'label:DDA - Groupe D','DDA - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(6,2,'label:DDB','DDB','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(7,2,'label:DDB - Groupe A','DDB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(8,2,'label:DDB - Groupe B','DDB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(9,2,'label:DDB - Groupe C','DDB - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(10,3,'label:DDC','DDC','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(11,3,'label:DDC - Groupe A','DDC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(12,3,'label:DDC - Groupe B','DDC - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(13,3,'label:DDC - Groupe C','DDC - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(14,3,'label:DDC - Groupe D','DDC - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(15,4,'label:DMA','DMA','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(16,4,'label:DMA - Groupe A','DMA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(17,4,'label:DMA - Groupe B','DMA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(18,4,'label:DMA - Groupe C','DMA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(19,4,'label:DMA - Groupe D','DMA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(20,4,'label:DMA - Groupe E','DMA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(21,4,'label:DMA - Groupe F','DMA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(22,4,'label:DMA - Groupe G','DMA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(23,4,'label:DMA - Groupe H','DMA - Groupe H','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(24,5,'label:DMB','DMB','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(25,5,'label:DMB - Groupe A','DMB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(26,5,'label:DMB - Groupe B','DMB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(27,5,'label:DMB - Groupe C','DMB - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(28,5,'label:DMB - Groupe D','DMB - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(29,5,'label:DMB - Groupe E','DMB - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(30,5,'label:DMB - Groupe F','DMB - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(31,5,'label:DMB - Groupe G','DMB - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(32,6,'label:DMC','DMC','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(33,6,'label:DMC - Groupe A','DMC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(34,6,'label:DMC - Groupe B','DMC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(35,6,'label:DMC - Groupe C','DMC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(36,6,'label:DMC - Groupe D','DMC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(37,6,'label:DMC - Groupe E','DMC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(38,6,'label:DMC - Groupe F','DMC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(39,6,'label:DMC - Groupe G','DMC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(40,6,'label:DMC - Groupe H','DMC - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(41,6,'label:DMC - Groupe I','DMC - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(42,6,'label:DMC - Groupe J','DMC - Groupe J','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(43,7,'label:MXA','MXA','Tableau principal','Elimination',64,3) on conflict do nothing;
insert into draw values(44,8,'label:MXB','MXB','Tableau principal','Elimination',32,3) on conflict do nothing;
insert into draw values(45,9,'label:MXC','MXC','Tableau principal','Elimination',64,3) on conflict do nothing;
insert into draw values(46,10,'label:SDA','SDA','Playoff','Elimination',16,3) on conflict do nothing;
insert into draw values(47,10,'label:SDA - Groupe A','SDA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(48,10,'label:SDA - Groupe B','SDA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(49,10,'label:SDA - Groupe C','SDA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(50,10,'label:SDA - Groupe D','SDA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(51,10,'label:SDA - Groupe E','SDA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(52,10,'label:SDA - Groupe F','SDA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(53,10,'label:SDA - Groupe G','SDA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(54,10,'label:SDA - Groupe H','SDA - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(55,11,'label:SDB','SDB','Playoff','Elimination',8,3) on conflict do nothing;
insert into draw values(56,11,'label:SDB - Groupe A','SDB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(57,11,'label:SDB - Groupe B','SDB - Groupe B','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(58,11,'label:SDB - Groupe C','SDB - Groupe C','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(59,11,'label:SDB - Groupe D','SDB - Groupe D','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(60,12,'label:SDC','SDC','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(61,12,'label:SDC - Groupe A','SDC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(62,12,'label:SDC - Groupe B','SDC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(63,12,'label:SDC - Groupe C','SDC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(64,12,'label:SDC - Groupe D','SDC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(65,12,'label:SDC - Groupe E','SDC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(66,12,'label:SDC - Groupe F','SDC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(67,12,'label:SDC - Groupe G','SDC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(68,12,'label:SDC - Groupe H','SDC - Groupe H','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(69,12,'label:SDC - Groupe I','SDC - Groupe I','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(70,13,'label:SMA','SMA','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(71,13,'label:SMA - Groupe A','SMA - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(72,13,'label:SMA - Groupe B','SMA - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(73,13,'label:SMA - Groupe C','SMA - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(74,13,'label:SMA - Groupe D','SMA - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(75,13,'label:SMA - Groupe E','SMA - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(76,13,'label:SMA - Groupe F','SMA - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(77,13,'label:SMA - Groupe G','SMA - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(78,13,'label:SMA - Groupe H','SMA - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(79,13,'label:SMA - Groupe I','SMA - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(80,13,'label:SMA - Groupe J','SMA - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(81,13,'label:SMA - Groupe K','SMA - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(82,13,'label:SMA - Groupe L','SMA - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(83,13,'label:SMA - Groupe M','SMA - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(84,13,'label:SMA - Groupe N','SMA - Groupe N','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(85,13,'label:SMA - Groupe O','SMA - Groupe O','Tableau principal','Round Robin',4,3) on conflict do nothing;
insert into draw values(86,14,'label:SMB','SMB','Playoff','Elimination',32,3) on conflict do nothing;
insert into draw values(87,14,'label:SMB - Groupe A','SMB - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(88,14,'label:SMB - Groupe B','SMB - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(89,14,'label:SMB - Groupe C','SMB - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(90,14,'label:SMB - Groupe D','SMB - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(91,14,'label:SMB - Groupe E','SMB - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(92,14,'label:SMB - Groupe F','SMB - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(93,14,'label:SMB - Groupe G','SMB - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(94,14,'label:SMB - Groupe H','SMB - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(95,14,'label:SMB - Groupe I','SMB - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(96,14,'label:SMB - Groupe J','SMB - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(97,14,'label:SMB - Groupe K','SMB - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(98,14,'label:SMB - Groupe L','SMB - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(99,14,'label:SMB - Groupe M','SMB - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(100,14,'label:SMB - Groupe N','SMB - Groupe N','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(101,14,'label:SMB - Groupe O','SMB - Groupe O','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(102,15,'label:SMC','SMC','Playoff','Elimination',64,3) on conflict do nothing;
insert into draw values(103,15,'label:SMC - Groupe A','SMC - Groupe A','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(104,15,'label:SMC - Groupe B','SMC - Groupe B','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(105,15,'label:SMC - Groupe C','SMC - Groupe C','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(106,15,'label:SMC - Groupe D','SMC - Groupe D','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(107,15,'label:SMC - Groupe E','SMC - Groupe E','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(108,15,'label:SMC - Groupe F','SMC - Groupe F','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(109,15,'label:SMC - Groupe G','SMC - Groupe G','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(110,15,'label:SMC - Groupe H','SMC - Groupe H','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(111,15,'label:SMC - Groupe I','SMC - Groupe I','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(112,15,'label:SMC - Groupe J','SMC - Groupe J','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(113,15,'label:SMC - Groupe K','SMC - Groupe K','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(114,15,'label:SMC - Groupe L','SMC - Groupe L','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(115,15,'label:SMC - Groupe M','SMC - Groupe M','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(116,15,'label:SMC - Groupe N','SMC - Groupe N','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(117,15,'label:SMC - Groupe O','SMC - Groupe O','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(118,15,'label:SMC - Groupe P','SMC - Groupe P','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(119,15,'label:SMC - Groupe Q','SMC - Groupe Q','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(120,15,'label:SMC - Groupe R','SMC - Groupe R','Tableau principal','Round Robin',3,3) on conflict do nothing;
insert into draw values(121,15,'label:SMC - Groupe S','SMC - Groupe S','Tableau principal','Round Robin',4,3) on conflict do nothing;
do $$ begin
if (select count(*) from tournament) is distinct from 1 then raise exception 'check 1'; end if;
if (select count(*) from event) is distinct from 15 then raise exception 'check 2'; end if;
if (select count(*) from draw) is distinct from 121 then raise exception 'check 3'; end if;
if (select count(*) from source_record) is distinct from 3 then raise exception 'check 4'; end if;
if (select count(*) from pilot_summary) is distinct from 2 then raise exception 'check 5'; end if;
if (select count(*) from pilot_counts) is distinct from 30 then raise exception 'check 6'; end if;
if (select sum(entry_count) from pilot_counts where evidence=1) is distinct from 451 then raise exception 'check 7'; end if;
if (select sum(entry_count) from pilot_counts where evidence=2) is distinct from 450 then raise exception 'check 8'; end if;
if (select reported_players from pilot_summary where evidence=1) is distinct from 270 then raise exception 'check 9'; end if;
if (select reported_players from pilot_summary where evidence=2) is distinct from 269 then raise exception 'check 10'; end if;
if (select count(*) from pilot_changes) is distinct from 1 then raise exception 'check 11'; end if;
if (select count(*) from pilot_changes where raw_code='DMC' and entries_a=32 and entries_b=31) is distinct from 1 then raise exception 'check 12'; end if;
if (select count(*) from pilot_search where city='Sherbrooke' and discipline='MD' and tier='C') is distinct from 11 then raise exception 'check 13'; end if;
if (select count(*) from pilot_counts c where c.draw_count<>(select count(*) from draw d where d.event_id=c.event_id)) is distinct from 0 then raise exception 'check 14'; end if;
if (select count(*) from player) is distinct from 0 then raise exception 'check 15'; end if;
end; $$;
revoke all on schema bcr_sherbrooke from public, anon, authenticated;
revoke all on all tables in schema bcr_sherbrooke from public, anon, authenticated;
do $rls$ declare t record; begin
 for t in select tablename from pg_tables where schemaname='bcr_sherbrooke' loop
 execute format('alter table bcr_sherbrooke.%I enable row level security',t.tablename);
 end loop;
end $rls$;
commit;
select count(*) as verified_draws from bcr_sherbrooke.pilot_search;
