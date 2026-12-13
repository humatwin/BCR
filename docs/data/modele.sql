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
