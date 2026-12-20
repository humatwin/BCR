-- 32 • Offre analyste (analyse de partie par IA, payante) : contrôle d'accès et rapport d'essai gratuit. Aucun appel IA ni paiement.
-- Appliquée sur BCR-staging le 2026-12-17 (version 20261217033720, nom « bcr_analyst_access_v1 »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 55223d1cf5e7b5abad9eab628c29e20f).
-- ---- SQL appliqué ----
-- Une ligne privée par compte. Aucun nom de joueur, média, pointage ou rapport.
create table bcr_app.analyst_accounts (
    user_id uuid primary key references bcr_app.users(user_id) on delete cascade,
    trial_report uuid,
    exempt_email_hash bytea check (exempt_email_hash is null or octet_length(exempt_email_hash)=32)
);
alter table bcr_app.analyst_accounts enable row level security;
revoke all on bcr_app.analyst_accounts from public,anon,authenticated,service_role;

create function bcr_app.analyst_unlimited(account uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
    select exists(select from bcr_app.analyst_accounts a where a.user_id=account
      and a.exempt_email_hash is not null and a.exempt_email_hash=bcr_app.mail_key(account)
      and 'admin'=any(bcr_app.enabled_roles(account)));
$$;
revoke all on function bcr_app.analyst_unlimited(uuid) from public,anon,authenticated,service_role;

-- L'UUID attendu prévient la consommation sur un autre compte lors d'une reconnexion.
-- Sans rapport, lecture seule. Un nouvel essai du même rapport est toujours gratuit.
create function public.bcr_analyst_access_v1(p_expected_user uuid, p_report uuid default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
    account uuid := bcr_app.session_user_id();
    used uuid;
    unlimited boolean;
begin
    if account is null or account is distinct from p_expected_user then
        return bcr_app.auth_error('session_required');
    end if;
    if not exists(select from bcr_app.account_settings where user_id=account and blocked_at is null) then
        return bcr_app.auth_error('onboarding_required');
    end if;
    unlimited := bcr_app.analyst_unlimited(account);
    if p_report is not null and not unlimited then
        insert into bcr_app.analyst_accounts(user_id,trial_report) values(account,p_report)
        on conflict(user_id) do update set trial_report=excluded.trial_report
          where bcr_app.analyst_accounts.trial_report is null;
    end if;
    select trial_report into used from bcr_app.analyst_accounts where user_id=account;
    return jsonb_build_object('ok',true,'unlimited',unlimited,'free',used is null,
        'allowed',unlimited or used is null or coalesce(used=p_report,false));
end $$;
revoke all on function public.bcr_analyst_access_v1(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.bcr_analyst_access_v1(uuid,uuid) to authenticated;
