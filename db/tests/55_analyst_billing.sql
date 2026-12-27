-- Suite 55, en entier, en une transaction annulée. Comptes et reçus fictifs, aucun appel réseau.
begin;
set local statement_timeout='60s';
create temporary table failures(n serial,label text);
create temporary table checks(n serial);
create function pg_temp.ok(good boolean,label text) returns void language plpgsql as $$
begin insert into pg_temp.checks default values;
 if good is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-54-'||i)::uuid $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated',
  'aal','aal1','session_id',pg_temp.u(i+100))::text,true); end $$;
create function pg_temp.w(i int,report uuid default null,source text default null) returns jsonb language plpgsql as $$
begin perform pg_temp.login(i); return public.bcr_analyst_wallet_v1(report,source); end $$;
create function pg_temp.ms(t timestamptz) returns bigint language sql as $$ select (extract(epoch from t)*1000)::bigint $$;
-- Achat signé il y a « signed » minutes ; négatif : signé plus tard.
create function pg_temp.buy(i int,tx text,product text,expires interval,signed int default 10,revoked boolean default false,owner int default null)
returns jsonb language plpgsql as $$
begin return public.bcr_analyst_record_v1(jsonb_build_object('transactionId',tx,'productId',product,
  'appAccountToken',(select token from bcr_app.analyst_accounts where user_id=pg_temp.u(coalesce(owner,i))),
  'purchaseDate',pg_temp.ms(now()-interval '1 day'),'expiresDate',pg_temp.ms(now()+expires),
  'signedDate',pg_temp.ms(now()-make_interval(mins=>signed)),'revoked',revoked,'environment','Sandbox')); end $$;

insert into auth.users(id,email,email_confirmed_at,is_anonymous)
 select pg_temp.u(i),'bcr54-'||i||'@example.invalid',now(),false from generate_series(1,5) i;
insert into auth.sessions(id,user_id,created_at,updated_at) select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,5) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,4) i;
insert into bcr_app.account_settings(user_id,locale,age_band) select pg_temp.u(i),'fr','adult' from generate_series(1,4) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(3),'admin');
insert into bcr_app.analyst_accounts(user_id,exempt_email_hash) values(pg_temp.u(3),bcr_app.mail_key(pg_temp.u(3)));

-- Droits
select pg_temp.ok(not has_function_privilege('authenticated','public.bcr_analyst_record_v1(jsonb)','execute')
 and not has_function_privilege('anon','public.bcr_analyst_record_v1(jsonb)','execute')
 and not has_function_privilege('anon','public.bcr_analyst_wallet_v1(uuid,text)','execute')
 and has_function_privilege('authenticated','public.bcr_analyst_wallet_v1(uuid,text)','execute')
 and has_function_privilege('service_role','public.bcr_analyst_record_v1(jsonb)','execute'),'droits des fonctions');
select pg_temp.ok(not has_table_privilege(r,t,'select,insert,update,delete'),r||' '||t)
 from unnest(array['anon','authenticated','service_role']) r,unnest(array['bcr_app.analyst_receipts','bcr_app.analyst_reports','bcr_app.analyst_settings']) t;
select pg_temp.ok((select bool_and(relrowsecurity) from pg_class where oid in ('bcr_app.analyst_receipts'::regclass,
 'bcr_app.analyst_reports'::regclass,'bcr_app.analyst_settings'::regclass)),'RLS');
select set_config('request.jwt.claims','{}',true);
select pg_temp.ok(public.bcr_analyst_wallet_v1()->>'code'='session_required','sans session');
select pg_temp.ok(pg_temp.w(5)->>'code'='onboarding_required','inscription non finie');
select pg_temp.ok(pg_temp.w(1,null,'credit')->>'code'='invalid_input' and pg_temp.w(1,pg_temp.u(900),'autre')->>'code'='invalid_input','entrées');

-- Essai gratuit, commun avec 32
select pg_temp.ok((x->>'free')::boolean and (x->>'store')::boolean and x->>'credits'='0' and x->>'member'='false'
 and x->'plan'='null' and x->'expires'='null','compte neuf') from pg_temp.w(1) x;
select pg_temp.ok(pg_temp.w(1)->>'token'=pg_temp.w(1)->>'token','jeton stable');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(200),'trial')->>'free'='false','essai débité');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(200),'trial')->>'ok'='true','même rapport rejoué');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(201),'trial')->>'code'='exhausted','essai unique');
select pg_temp.login(1);
select pg_temp.ok(public.bcr_analyst_access_v1(pg_temp.u(1))->>'free'='false','essai vu par 32');

-- Unité : rejeu, débit annoncé, remboursement
select pg_temp.ok(pg_temp.buy(1,'5401','ca.bcrapp.analyst.single',null)->>'ok'='true','unité');
select pg_temp.ok(pg_temp.buy(1,'5401','ca.bcrapp.analyst.single',null)->>'ok'='true' and pg_temp.w(1)->>'credits'='1','rejeu');
select pg_temp.w(2);
select pg_temp.ok(pg_temp.buy(2,'5401','ca.bcrapp.analyst.single',null)->>'code'='conflict' and pg_temp.w(2)->>'credits'='0','reçu d''un autre compte');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(202),'included')->>'code'='exhausted' and pg_temp.w(1,pg_temp.u(202))->>'code'='exhausted'
 and pg_temp.w(1)->>'credits'='1','unité jamais dépensée sans annonce');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(202),'credit')->>'credits'='0','unité dépensée');
select pg_temp.ok(pg_temp.w(1,pg_temp.u(202),'credit')->>'ok'='true' and pg_temp.w(1,pg_temp.u(203),'credit')->>'code'='exhausted','un seul débit');
select pg_temp.buy(1,'5401','ca.bcrapp.analyst.single',null,5);
select pg_temp.ok(pg_temp.w(1)->>'credits'='0','reçu resigné : toujours dépensé');
select pg_temp.buy(1,'5402','ca.bcrapp.analyst.single',null);
select pg_temp.buy(1,'5402','ca.bcrapp.analyst.single',null,5,true);
select pg_temp.buy(1,'5402','ca.bcrapp.analyst.single',null);
select pg_temp.ok(pg_temp.w(1)->>'credits'='0','remboursement gagne sur un rejeu ancien');
select pg_temp.buy(1,'5402','ca.bcrapp.analyst.single',null,1);
select pg_temp.ok(pg_temp.w(1)->>'credits'='1','remboursement annulé');

-- Mensuel : cinq rapports par période, avant l'essai et les unités
select pg_temp.buy(2,'5410','ca.bcrapp.premium.monthly','20 days');
select pg_temp.ok(x->>'plan'='monthly' and x->>'remaining'='5' and x->>'member'='true' and x->>'free'='true'
 and (x->>'expires')::bigint=pg_temp.ms(now()+interval '20 days'),'mensuel') from pg_temp.w(2) x;
select pg_temp.w(2,pg_temp.u(300+i),'included') from generate_series(1,5) i;
select pg_temp.ok(x->>'remaining'='0' and x->>'free'='true','cinq, essai intact') from pg_temp.w(2) x;
select pg_temp.ok(pg_temp.w(2,pg_temp.u(303),'included')->>'ok'='true','rapport déjà livré');
select pg_temp.ok(pg_temp.w(2,pg_temp.u(306),'trial')->>'free'='false','essai après le forfait');
select pg_temp.ok(pg_temp.w(2,pg_temp.u(307),'included')->>'code'='exhausted','sixième refusé');
select pg_temp.buy(2,'5411','ca.bcrapp.premium.monthly','50 days');
select pg_temp.ok(pg_temp.w(2)->>'remaining'='5','renouvellement');
select pg_temp.buy(2,'5412','ca.bcrapp.coach.monthly','30 days');
select pg_temp.w(2,pg_temp.u(400+i),'included') from generate_series(1,8) i;
select pg_temp.ok(pg_temp.w(2)->>'plan'='coach','Coachs / Parents illimité');
select pg_temp.buy(2,'5412','ca.bcrapp.coach.monthly','30 days',1,true);
select pg_temp.ok(x->>'plan'='monthly' and x->>'remaining'='5','coach remboursé, mensuel intact') from pg_temp.w(2) x;
select pg_temp.w(4);
select pg_temp.buy(4,'5420','ca.bcrapp.coach.monthly','-1 minute');
select pg_temp.ok(pg_temp.w(4)->>'member'='false','expiré');

-- Illimité, arrêt des ventes, compte inconnu, reçus invalides
select pg_temp.ok(x->>'unlimited'='true' and x->>'store'='false','exempté') from pg_temp.w(3,pg_temp.u(500),'included') x;
update bcr_app.analyst_settings set selling=false;
select pg_temp.ok(pg_temp.w(2)->>'store'='false' and pg_temp.w(2)->>'member'='true','ventes arrêtées, droits gardés');
select pg_temp.ok(public.bcr_analyst_record_v1(jsonb_build_object('transactionId','1','appAccountToken',gen_random_uuid()))->>'code'='unknown_account','compte inconnu');
do $$ declare bad text; begin
 foreach bad in array array['{"productId":"autre"}','{"transactionId":"x"}','{"environment":"Xcode"}','{"expiresDate":1}','{"revoked":null}'] loop
  begin
   perform public.bcr_analyst_record_v1(jsonb_build_object('transactionId','5499','productId','ca.bcrapp.analyst.single',
    'appAccountToken',(select token from bcr_app.analyst_accounts where user_id=pg_temp.u(4)),'purchaseDate',1000,'signedDate',1000,
    'revoked',false,'environment','Sandbox')||bad::jsonb);
   perform pg_temp.ok(false,'reçu invalide accepté '||bad);
  exception when check_violation or not_null_violation then perform pg_temp.ok(true,bad); end;
 end loop; end $$;

-- Suppression du compte : plus aucune trace, reçu tardif sans effet
select set_config('bcr.token54',(select token::text from bcr_app.analyst_accounts where user_id=pg_temp.u(2)),true);
select pg_temp.login(2);
select pg_temp.ok(public.bcr_account_delete_v1()->>'ok'='true','compte supprimé');
select pg_temp.ok(not exists(select from bcr_app.analyst_receipts where user_id=pg_temp.u(2))
 and not exists(select from bcr_app.analyst_reports where user_id=pg_temp.u(2)),'achats effacés');
select pg_temp.ok(public.bcr_analyst_record_v1(jsonb_build_object('transactionId','5411','appAccountToken',current_setting('bcr.token54')))->>'code'='unknown_account','notification tardive');
do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'Suite 55 ÉCHEC : %',f; end if;
end $$;
select 'OK' as resultat,(select count(*) from pg_temp.checks) controles;
rollback;
