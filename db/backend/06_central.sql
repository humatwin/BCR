-- Étape 1. Schéma privé uniquement. Aucun compte ni profil n'est créé à l'installation.
-- Exécuter cette migration dans une seule transaction.
create schema bcr_app;
revoke all on schema bcr_app from public, anon, authenticated, service_role;

-- L'identifiant Supabase reste la seule identité de connexion. Aucun mot de passe copié.
create table bcr_app.users (
  user_id uuid primary key references auth.users(id) on delete restrict,
  created_at timestamptz not null default clock_timestamp()
);

-- Les textes publiés et les acceptations sont conservés tels quels.
-- Une correction du contrat exige une nouvelle version, jamais un UPDATE.
create table bcr_app.photographer_contracts (
  version text primary key check (length(btrim(version)) between 1 and 80),
  body text not null check (btrim(body) <> ''),
  published_at timestamptz not null default clock_timestamp()
);
create table bcr_app.photographer_acceptances (
  user_id uuid not null references bcr_app.users,
  version text not null references bcr_app.photographer_contracts,
  checked boolean not null check (checked is true),
  accepted_at timestamptz not null default clock_timestamp(),
  primary key (user_id, version)
);
create index acceptances_version on bcr_app.photographer_acceptances(version);

-- Horodatage côté base. Seul un enregistrement explicite de la case cochée est valable.
create function bcr_app.contract_record() returns trigger
language plpgsql set search_path = pg_catalog as $$
begin
  if tg_op <> 'INSERT' then
    raise exception 'Historique contractuel en lecture seule' using errcode='55000';
  end if;
  if tg_table_name = 'photographer_contracts' then
    new.published_at := clock_timestamp();
  else
    new.accepted_at := clock_timestamp();
  end if;
  return new;
end $$;
create trigger preserve_contract before insert or update or delete
on bcr_app.photographer_contracts for each row execute function bcr_app.contract_record();
create trigger preserve_acceptance before insert or update or delete
on bcr_app.photographer_acceptances for each row execute function bcr_app.contract_record();

-- Un visiteur sans compte n'a aucune ligne. Un compte peut cumuler les rôles.
-- La clé étrangère composite empêche de réutiliser l'acceptation d'un autre compte.
create table bcr_app.user_roles (
  user_id uuid not null references bcr_app.users,
  role text not null check (role in ('athlete','parent','coach','photographer','admin')),
  contract_version text,
  granted_at timestamptz not null default clock_timestamp(),
  primary key (user_id,role),
  check ((role='photographer') = (contract_version is not null)),
  foreign key (user_id,contract_version)
    references bcr_app.photographer_acceptances(user_id,version)
);
create index roles_by_role on bcr_app.user_roles(role,user_id);

-- Sans réglage explicite, un profil reste privé dans la nouvelle application.
-- Aucun changement des identifiants historiques, même en cas d'homonymie.
create table bcr_app.player_settings (
  id_bcr text primary key references bcr_actif.registre,
  is_public boolean not null default false
);
create view bcr_app.players with (security_invoker=true) as
select r.id_bcr, r.nom, coalesce(s.is_public,false) as is_public
from bcr_actif.registre r left join bcr_app.player_settings s using(id_bcr);

-- Une vérification validée porte sur un bénéficiaire, un profil et un usage précis.
-- evidence_ref est une référence interne opaque. Aucun justificatif brut ni secret.
create table bcr_app.identity_verifications (
  verification_id uuid primary key default gen_random_uuid(),
  user_id uuid not null references bcr_app.users,
  id_bcr text not null references bcr_actif.registre,
  purpose text not null check (purpose in ('athlete','guardian')),
  method text not null check (method in ('manual','badminton_canada')),
  evidence_ref text not null check (length(btrim(evidence_ref)) between 1 and 255),
  verified_by uuid references bcr_app.users,
  verified_at timestamptz not null default clock_timestamp(),
  check (verified_by is distinct from user_id),
  check (method <> 'manual' or verified_by is not null),
  check (purpose <> 'guardian' or method='manual'),
  unique (verification_id,user_id,id_bcr,purpose)
);
create index proofs_by_player on bcr_app.identity_verifications(id_bcr,user_id);
create index proofs_by_user on bcr_app.identity_verifications(user_id);
create index proofs_by_reviewer on bcr_app.identity_verifications(verified_by);

-- Un compte peut avoir un historique amateur et revendiquer un profil de compétition.
-- Les deux identifiants restent distincts. Aucune fusion ou réattribution automatique.
create table bcr_app.amateur_profiles (
  user_id uuid primary key,
  role text generated always as ('athlete'::text) stored,
  id_bcr text not null unique references bcr_actif.registre,
  foreign key (user_id,role) references bcr_app.user_roles
);
create function bcr_app.check_amateur() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
  if not exists (select from bcr_actif.registre r where r.id_bcr=new.id_bcr
    and r.cle_interne='amateur|'||new.user_id::text) then
    raise exception 'Profil amateur incompatible avec le compte' using errcode='23514';
  end if;
  return new;
end $$;
create trigger amateur_origin before insert or update on bcr_app.amateur_profiles
for each row execute function bcr_app.check_amateur();

create table bcr_app.player_claims (
  claim_id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  id_bcr text not null references bcr_actif.registre,
  role text generated always as ('athlete'::text) stored,
  status text not null default 'pending' check (status in ('pending','approved','rejected','revoked')),
  requested_at timestamptz not null default clock_timestamp(),
  verification_id uuid unique,
  check ((status in ('approved','revoked')) = (verification_id is not null)),
  foreign key (user_id,role) references bcr_app.user_roles,
  foreign key (verification_id,user_id,id_bcr,role)
    references bcr_app.identity_verifications(verification_id,user_id,id_bcr,purpose)
);
create unique index one_owner on bcr_app.player_claims(id_bcr) where status='approved';
create unique index one_competitive_profile on bcr_app.player_claims(user_id) where status='approved';
create unique index one_pending_request on bcr_app.player_claims(user_id,id_bcr) where status='pending';
create index claims_by_profile on bcr_app.player_claims(id_bcr,requested_at desc);
create index claims_by_user on bcr_app.player_claims(user_id,requested_at desc);

-- Le suivi ne confère aucun droit de gestion. Le lien parental a sa propre preuve.
create table bcr_app.favorites (
  user_id uuid not null references bcr_app.users,
  id_bcr text not null references bcr_actif.registre,
  created_at timestamptz not null default clock_timestamp(),
  primary key(user_id,id_bcr)
);
create index favorites_by_player on bcr_app.favorites(id_bcr,user_id);
create table bcr_app.guardians (
  user_id uuid not null,
  id_bcr text not null,
  role text generated always as ('parent'::text) stored,
  purpose text generated always as ('guardian'::text) stored,
  verification_id uuid not null unique,
  primary key(user_id,id_bcr),
  foreign key(user_id,role) references bcr_app.user_roles,
  foreign key(verification_id,user_id,id_bcr,purpose)
    references bcr_app.identity_verifications(verification_id,user_id,id_bcr,purpose)
);
create index guardians_by_player on bcr_app.guardians(id_bcr,user_id);

-- Un club a plusieurs entraîneurs et un entraîneur peut diriger plusieurs clubs.
-- Les adhésions sportives existent même sans compte utilisateur.
create table bcr_app.clubs (
  club_id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200)
);
create table bcr_app.club_coaches (
  club_id uuid not null references bcr_app.clubs,
  user_id uuid not null,
  role text generated always as ('coach'::text) stored,
  verified_by uuid not null references bcr_app.users,
  verified_at timestamptz not null default clock_timestamp(),
  primary key(club_id,user_id),
  foreign key(user_id,role) references bcr_app.user_roles,
  check (verified_by<>user_id)
);
create index coaches_by_user on bcr_app.club_coaches(user_id,club_id);
create index coaches_by_reviewer on bcr_app.club_coaches(verified_by);
create table bcr_app.club_members (
  club_id uuid not null references bcr_app.clubs,
  id_bcr text not null references bcr_actif.registre,
  primary key(club_id,id_bcr)
);
create index clubs_by_player on bcr_app.club_members(id_bcr,club_id);

-- Vérifier le rôle lors de la décision sans lier les preuves passées à un rôle révocable.
create function bcr_app.check_reviewer() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
  if tg_table_name='identity_verifications' then
    if tg_op='UPDATE' then
      raise exception 'Preuve validée non modifiable' using errcode='55000';
    end if;
    if new.purpose='athlete' and exists(
      select from bcr_actif.registre where id_bcr=new.id_bcr and cle_interne like 'amateur|%'
    ) then
      raise exception 'Un profil amateur ne peut pas être revendiqué comme profil officiel' using errcode='23514';
    end if;
  end if;
  if new.verified_by is not null then
    perform from bcr_app.user_roles where user_id=new.verified_by and role='admin' for share;
    if not found then
      raise exception 'Validation administrative requise' using errcode='42501';
    end if;
  end if;
  new.verified_at:=clock_timestamp();
  return new;
end $$;
create trigger review_proof before insert or update on bcr_app.identity_verifications
for each row execute function bcr_app.check_reviewer();
create trigger review_coach before insert or update on bcr_app.club_coaches
for each row execute function bcr_app.check_reviewer();

-- Le favori doit être public ou déjà sous la responsabilité du parent.
-- La vue refait le contrôle à la lecture si la visibilité ou la tutelle change.
create function bcr_app.can_follow(account_id uuid,player_id text) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select from bcr_app.player_settings where id_bcr=player_id and is_public)
 or exists(select from bcr_app.guardians where user_id=account_id and id_bcr=player_id)
$$;
create function bcr_app.check_follow() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
  if not bcr_app.can_follow(new.user_id,new.id_bcr) then
    raise exception 'Profil indisponible' using errcode='42501';
  end if;
  return new;
end $$;
create trigger follow_visible before insert or update on bcr_app.favorites
for each row execute function bcr_app.check_follow();
create view bcr_app.visible_favorites with (security_invoker=true) as
 select user_id,id_bcr,created_at from bcr_app.favorites f
 where bcr_app.can_follow(f.user_id,f.id_bcr);

-- L'événement sportif conserve l’UUID du tournoi source, indépendant des lots du calendrier.
-- Les vues évitent une deuxième copie des matchs et des cotes.
create table bcr_app.events (
  event_id uuid primary key,
  title text not null check (length(btrim(title)) between 1 and 500),
  starts_on date not null,
  ends_on date check (ends_on>=starts_on)
);
create index events_by_date on bcr_app.events(starts_on,event_id);
create view bcr_app.matches with (security_invoker=true) as
 select tournoi as event_id,jour,rencontre,discipline,tour,joueurs,manches,vainqueur,origine
 from bcr_actif.matchs_lies;
create view bcr_app.rating_history with (security_invoker=true) as
 select player as id_bcr,pool,period_start,rating,rd,sigma,played,total,'bcr-glicko2-v1'::text as version
 from bcr_stats.ratings_v1;
create view bcr_app.ratings with (security_invoker=true) as
 select distinct on(id_bcr,pool,version) *
 from bcr_app.rating_history order by id_bcr,pool,version,period_start desc;

-- Métadonnées seulement. Déposer un média ne le publie pas.
-- L'auteur photographe doit avoir le rôle lié à sa propre acceptation.
create table bcr_app.media (
  media_id uuid primary key default gen_random_uuid(),
  author_id uuid not null,
  author_role text not null check (author_role in ('athlete','parent','coach','photographer','admin')),
  contract_version text,
  kind text not null check (kind in ('photo','video','highlight')),
  event_id uuid references bcr_app.events,
  created_at timestamptz not null default clock_timestamp(),
  foreign key (author_id) references bcr_app.users,
  check ((author_role='photographer') = (contract_version is not null)),
  foreign key (author_id,contract_version) references bcr_app.photographer_acceptances(user_id,version),
  unique(media_id,event_id)
);
-- Conserver la version signée au dépôt, y compris après un changement de rôle.
create function bcr_app.stamp_author() returns trigger
language plpgsql set search_path=pg_catalog as $$
declare signed_version text;
begin
  if tg_op='UPDATE' and (old.author_id,old.author_role,old.contract_version)
    is distinct from (new.author_id,new.author_role,new.contract_version) then
    raise exception 'Auteur et contrat non modifiables' using errcode='55000';
  elsif tg_op='INSERT' then
    select contract_version into signed_version from bcr_app.user_roles
    where user_id=new.author_id and role=new.author_role for share;
    if not found then
      raise exception 'Rôle du déposant absent' using errcode='42501';
    end if;
    if new.contract_version is not null and new.contract_version is distinct from signed_version then
      raise exception 'Version du contrat incompatible' using errcode='23514';
    end if;
    new.contract_version:=signed_version;
  end if;
  return new;
end $$;
create trigger media_author before insert or update on bcr_app.media
for each row execute function bcr_app.stamp_author();

create index media_by_author on bcr_app.media(author_id,created_at desc,media_id);
create index media_by_event on bcr_app.media(event_id,created_at desc,media_id);
create table bcr_app.media_players (
  media_id uuid not null references bcr_app.media,
  id_bcr text not null references bcr_actif.registre,
  event_id uuid,
  jour date,
  rencontre text,
  linked_at timestamptz not null default clock_timestamp(),
  primary key(media_id,id_bcr),
  -- Sans match, seul le lien au joueur est requis. Sinon vérifier le tournoi et la place.
  check (num_nonnulls(event_id,jour,rencontre) in (0,3)),
  foreign key(media_id,event_id) references bcr_app.media(media_id,event_id),
  foreign key(event_id,jour,rencontre,id_bcr)
    references bcr_actif.participations(tournoi,jour,rencontre,id_bcr)
);
create index media_by_player on bcr_app.media_players(id_bcr,linked_at desc,media_id);
create index media_by_match on bcr_app.media_players(event_id,jour,rencontre,id_bcr);

-- Refus par défaut, y compris pour les objets créés avec les privilèges Supabase.
do $$
declare t regclass;
begin
  for t in select oid::regclass from pg_class
    where relnamespace='bcr_app'::regnamespace and relkind='r'
  loop
    execute format('alter table %s enable row level security',t);
  end loop;
end $$;
revoke all on all tables in schema bcr_app from public, anon, authenticated, service_role;
revoke all on all functions in schema bcr_app from public, anon, authenticated, service_role;
