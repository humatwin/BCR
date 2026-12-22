-- Retrait de 56 : les rencontres du premier import sortent à nouveau des statistiques.
-- Puis, dans une transaction distincte : select bcr_stats.refresh_v1();
delete from bcr_stats.reviewed_rosters where evidence_ref like 'tournamentsoftware:%(migration 56)';
