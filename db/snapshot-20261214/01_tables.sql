-- Schema archive 2026-12-14. Already deployed. Never replay on production.
BEGIN;
CREATE SCHEMA bcr_actif;
REVOKE ALL ON SCHEMA bcr_actif FROM PUBLIC,anon,authenticated;
CREATE TABLE bcr_actif.bilan (
  jour date NOT NULL,
  lecture timestamp with time zone NOT NULL,
  profils bigint NOT NULL,
  participations bigint NOT NULL,
  dernier_match date
);

CREATE TABLE bcr_actif.exemple (
  h character varying
);

CREATE TABLE bcr_actif.frequences (
  flux text NOT NULL,
  min_s integer,
  max_s integer,
  etat text NOT NULL
);

CREATE TABLE bcr_actif.journees (
  tid uuid NOT NULL,
  j date NOT NULL,
  prochaine timestamp with time zone DEFAULT now(),
  lu timestamp with time zone,
  etat text,
  empreinte text,
  n integer,
  erreurs integer DEFAULT 0
);

CREATE TABLE bcr_actif.lot (
  id_bcr text NOT NULL,
  nom text NOT NULL,
  profil jsonb NOT NULL,
  activites jsonb NOT NULL
);

CREATE TABLE bcr_actif.observations (
  tid uuid NOT NULL,
  j date NOT NULL,
  ref text NOT NULL,
  version text NOT NULL,
  detail jsonb,
  etat text,
  recu timestamp with time zone DEFAULT now()
);

CREATE TABLE bcr_actif.participations (
  tournoi uuid NOT NULL,
  jour date NOT NULL,
  rencontre text NOT NULL,
  cote text NOT NULL,
  place smallint NOT NULL,
  id_bcr text NOT NULL,
  nom text NOT NULL,
  cle_locale text NOT NULL,
  membre_propose text,
  methode text NOT NULL,
  nature text NOT NULL
);

CREATE TABLE bcr_actif.reception (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  recu timestamp with time zone DEFAULT now(),
  source text NOT NULL,
  tournoi uuid NOT NULL,
  jour date NOT NULL,
  ref text NOT NULL,
  discipline text NOT NULL,
  joueurs jsonb NOT NULL,
  manches jsonb NOT NULL,
  etat text DEFAULT 'attente'::text NOT NULL,
  motif text
);

CREATE TABLE bcr_actif.registre (
  id_bcr text DEFAULT ('BCR-'::text || (gen_random_uuid())::text) NOT NULL,
  nom text NOT NULL,
  cle_interne text NOT NULL
);

CREATE TABLE bcr_actif.resultats (
  tournoi uuid NOT NULL,
  ref text NOT NULL,
  jour date NOT NULL,
  discipline text NOT NULL,
  joueurs jsonb NOT NULL,
  manches jsonb NOT NULL,
  vainqueur text NOT NULL,
  reception bigint
);

CREATE TABLE bcr_actif.scores_lot1 (
  tournoi uuid NOT NULL,
  jour date NOT NULL,
  rencontre text NOT NULL,
  fiche jsonb NOT NULL
);

ALTER TABLE bcr_actif.bilan ADD CONSTRAINT bilan_pkey PRIMARY KEY (jour);

ALTER TABLE bcr_actif.frequences ADD CONSTRAINT frequences_pkey PRIMARY KEY (flux);

ALTER TABLE bcr_actif.journees ADD CONSTRAINT journees_pkey PRIMARY KEY (tid, j);

ALTER TABLE bcr_actif.lot ADD CONSTRAINT lot_pkey PRIMARY KEY (id_bcr);

ALTER TABLE bcr_actif.observations ADD CONSTRAINT observations_pkey PRIMARY KEY (tid, j, ref, version);

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_cote_check CHECK ((cote = ANY (ARRAY['A'::text, 'B'::text])));

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_nature_check CHECK ((nature = ANY (ARRAY['résultat'::text, 'abandon'::text, 'manche unique à revoir'::text])));

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_pkey PRIMARY KEY (tournoi, jour, rencontre, cote, place);

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_place_check CHECK (((place >= 1) AND (place <= 2)));

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_tournoi_jour_rencontre_id_bcr_key UNIQUE (tournoi, jour, rencontre, id_bcr);

ALTER TABLE bcr_actif.reception ADD CONSTRAINT reception_pkey PRIMARY KEY (id);

ALTER TABLE bcr_actif.registre ADD CONSTRAINT registre_cle_interne_key UNIQUE (cle_interne);

ALTER TABLE bcr_actif.registre ADD CONSTRAINT registre_id_bcr_check CHECK ((id_bcr ~~ 'BCR-%'::text));

ALTER TABLE bcr_actif.registre ADD CONSTRAINT registre_pkey PRIMARY KEY (id_bcr);

ALTER TABLE bcr_actif.resultats ADD CONSTRAINT resultats_pkey PRIMARY KEY (tournoi, ref);

ALTER TABLE bcr_actif.resultats ADD CONSTRAINT resultats_reception_key UNIQUE (reception);

ALTER TABLE bcr_actif.scores_lot1 ADD CONSTRAINT scores_lot1_pkey PRIMARY KEY (tournoi, jour, rencontre);

ALTER TABLE bcr_actif.participations ADD CONSTRAINT participations_id_bcr_fkey FOREIGN KEY (id_bcr) REFERENCES bcr_actif.registre(id_bcr);

ALTER TABLE bcr_actif.resultats ADD CONSTRAINT resultats_reception_fkey FOREIGN KEY (reception) REFERENCES bcr_actif.reception(id) DEFERRABLE INITIALLY DEFERRED;

CREATE INDEX activite_bcr ON bcr_actif.participations USING btree (id_bcr, jour);

CREATE INDEX lien_bcr ON bcr_actif.participations USING btree (cle_locale);

ALTER TABLE bcr_actif.bilan ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.exemple ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.frequences ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.journees ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.lot ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.observations ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.participations ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.reception ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.registre ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.resultats ENABLE ROW LEVEL SECURITY;

ALTER TABLE bcr_actif.scores_lot1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA bcr_actif FROM PUBLIC,anon,authenticated;
COMMIT;
