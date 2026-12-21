-- Migration 50 • Passage de l'app au site BCR Photos sans reconnexion (staging).
-- Demande du propriétaire, 2026-12-21 : « Vendre mes photos » dans l'app ouvre le site déjà connecté.
--
-- Parcours :
--  1. L'app (compte connecté) appelle bcr_web_handoff_v1 : un code aléatoire de 256 bits, valable 2 minutes,
--     utilisable une seule fois. Seule son empreinte SHA-256 est conservée en base.
--  2. L'app ouvre https://bcrapp.ca/photographe#connexion=<code>. Le code est dans le fragment : il n'est
--     envoyé à aucun serveur ni journal Web, et le site l'efface de la barre d'adresse dès l'ouverture.
--  3. Le site envoie le code à la fonction Edge bcr-handoff, qui appelle bcr_web_handoff_redeem_v1 (rôle
--     service uniquement). Le code est supprimé à la lecture : un second essai échoue.
--  4. bcr-handoff génère un lien de connexion Supabase (admin generate_link, aucun courriel envoyé) et ne
--     renvoie au site que son empreinte, que le site échange aussitôt contre une session (verifyOtp).
-- Aucun jeton de session ne transite par un lien.

do $$ begin
  if to_regclass('bcr_app.web_handoffs') is not null then raise exception 'Migration 50 déjà installée' using errcode='55000'; end if;
  if to_regclass('bcr_app.account_settings') is null then raise exception 'Schéma bcr_app requis' using errcode='55000'; end if;
end $$;

create table bcr_app.web_handoffs (
  code_hash bytea primary key check (octet_length(code_hash)=32),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null
);
create index web_handoffs_user on bcr_app.web_handoffs(user_id, created_at);
alter table bcr_app.web_handoffs enable row level security;
revoke all on bcr_app.web_handoffs from public, anon, authenticated;
comment on table bcr_app.web_handoffs is
  'Migration 50 : codes à usage unique (2 min) pour ouvrir le site BCR Photos depuis l''app sans reconnexion. Empreintes seulement.';

-- Appelée par l'app avec la session de l'utilisateur.
create function public.bcr_web_handoff_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare me uuid := auth.uid(); code text;
begin
  if me is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,false) then
    return jsonb_build_object('ok',false,'code','session_required');
  end if;
  if exists(select from bcr_app.account_settings s where s.user_id=me and s.blocked_at is not null) then
    return jsonb_build_object('ok',false,'code','role_denied');
  end if;
  -- Ménage : les codes expirés ne servent plus à rien.
  delete from bcr_app.web_handoffs where expires_at<clock_timestamp();
  -- Au plus 10 codes en 10 minutes par compte.
  if (select count(*) from bcr_app.web_handoffs h where h.user_id=me
      and h.created_at>clock_timestamp()-interval '10 minutes')>=10 then
    return jsonb_build_object('ok',false,'code','rate_limited');
  end if;
  code := encode(extensions.gen_random_bytes(32),'hex');
  insert into bcr_app.web_handoffs(code_hash,user_id,expires_at)
  values (sha256(convert_to(code,'UTF8')), me, clock_timestamp()+interval '2 minutes');
  return jsonb_build_object('ok',true,'code',code,'expires_in',120);
end $$;

-- Appelée par la fonction Edge bcr-handoff (clé serveur) : consomme le code, quel que soit le résultat.
create function public.bcr_web_handoff_redeem_v1(p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare who uuid; mail text;
begin
  if p_code is null or p_code !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  delete from bcr_app.web_handoffs h where h.code_hash=sha256(convert_to(p_code,'UTF8'))
    returning case when h.expires_at>=clock_timestamp() then h.user_id end into who;
  if who is null then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  if exists(select from bcr_app.account_settings s where s.user_id=who and s.blocked_at is not null) then
    return jsonb_build_object('ok',false,'code','role_denied');
  end if;
  select u.email into mail from auth.users u where u.id=who and u.deleted_at is null and not coalesce(u.is_anonymous,false);
  if mail is null or mail='' then return jsonb_build_object('ok',false,'code','handoff_invalid'); end if;
  return jsonb_build_object('ok',true,'user_id',who,'email',mail);
end $$;

revoke all on function public.bcr_web_handoff_v1(), public.bcr_web_handoff_redeem_v1(text) from public, anon, authenticated;
grant execute on function public.bcr_web_handoff_v1() to authenticated;
grant execute on function public.bcr_web_handoff_redeem_v1(text) to service_role;
