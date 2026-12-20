-- Migration 26 : tournois des deux prochaines semaines. Tourne sur le staging rempli, sans réseau :
-- une page de recherche reconstituée (même balisage que tournamentsoftware), tout est annulé.
begin;
set local statement_timeout='30s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;

-- Un bloc de résultat de recherche, au balisage du site.
create function pg_temp.block(id uuid,title text,place text,d1 date,d2 date) returns text language sql as $$
  select format('<div class="media__wrapper"><a href="/sport/tournament?id=%s" class="media__img"></a>'
    '<h4 class="media__title"><a href="/sport/tournament?id=%s" title="%s" class="media__link" >x</a></h4>'
    '<svg class="icon-marker nav-link__prefix"></svg>        <span class="nav-link__value">%s</span>'
    '<span class="nav-link__value"><time datetime="%s 00:00">a</time> to <time datetime="%s 23:59">b</time></span></div>',
    id,id,title,place,d1,d2) $$;

create temp table ids as select gen_random_uuid() soon,gen_random_uuid() far,gen_random_uuid() other,
  (now() at time zone 'America/Toronto')::date today;
create temp table run(id bigint);
with x as (insert into bcr_sync.runs(src,url,state)
  values('ts','https://badmintoncanada.tournamentsoftware.com/find/tournament','pending') returning id)
insert into run select id from x;

-- Lecteur : trois tournois rangés dans le lot, un doublon ignoré.
select pg_temp.check_ok(bcr_sync.upcoming_apply((select id from run),
  (select pg_temp.block(soon,'ABC 9 - Essai Xyrandel 2026 - Yonex','Badminton Qu&#233;bec | Montréal',today+3,today+4)
        ||pg_temp.block(far,'ABC 10 - Essai Xyrandel lointain - Yonex','Badminton Québec | Laval',today+40,today+41)
        ||pg_temp.block(other,'Essai Xyrandel de club','Club essai | Québec',today+5,today+5)
        ||pg_temp.block(soon,'ABC 9 - Essai Xyrandel 2026 - Yonex','Badminton Québec | Montréal',today+3,today+4)
   from ids))=4,'quatre blocs lus');
select pg_temp.check_ok((select count(*) from bcr_sync.tournaments where batch=(select id from run))=3,'trois tournois gardés');
select pg_temp.check_ok((select organizer='Badminton Québec' and city='Montréal' and starts_on=(select today+3 from ids)
  from bcr_sync.tournaments where batch=(select id from run) and tid=(select soon from ids)),'organisateur, ville et dates');
do $$ begin
  perform bcr_sync.upcoming_apply(-1,'');
  raise exception 'lot inconnu accepté';
exception when others then if sqlerrm<>'lot inconnu' then raise; end if; end $$;
do $$ begin
  perform bcr_sync.upcoming_refresh(0);
  raise exception 'p_days 0 accepté';
exception when others then if sqlerrm not like 'p_days%' then raise; end if; end $$;

-- Liste de l'app (invité).
update bcr_sync.runs set state='published',version_id=id where id=(select id from run);
grant select on ids to anon;
set local role anon;
create function pg_temp.ids(p_scope text,q text default null) returns text[] language sql as $$
  select array(select i->>'id' from jsonb_array_elements(public.bcr_find_events_v3(q,p_scope,50,0)->'items') i) $$;
select pg_temp.check_ok((select soon::text=any(pg_temp.ids('main','xyrandel')) from ids),'tournoi ABC à venir dans Principaux');
select pg_temp.check_ok((select other::text=any(pg_temp.ids('other','xyrandel')) and not soon::text=any(pg_temp.ids('other','xyrandel')) from ids),
  'tournoi de club à venir dans Autres');
select pg_temp.check_ok((select not far::text=any(pg_temp.ids('all','xyrandel')) from ids),'au-delà de 14 jours : absent');
select pg_temp.check_ok(public.bcr_find_events_v3(null,'main',5,0)->>'horizon_days'='14','horizon annoncé');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_events_v3(null,'all',50,0)->'items') i
  where (i->>'starts_on')::date>(select today+14 from ids)),'rien au-delà de l''horizon sur le staging');
-- Ordre de v2 conservé : les plus récents d'abord, donc les tournois à venir en tête.
select pg_temp.check_ok(not exists(
  select from (select (i->>'starts_on')::date s,lag((i->>'starts_on')::date) over(order by n) prev
    from jsonb_array_elements(public.bcr_find_events_v3(null,'all',50,0)->'items') with ordinality x(i,n)
    where i->>'relation' is null) z where s>prev),'dates décroissantes');
reset role;
-- Sans privilège pour les comptes de l'app.
select pg_temp.check_ok(not has_function_privilege('anon','bcr_sync.upcoming_refresh(int)','execute')
  and not has_function_privilege('authenticated','bcr_sync.upcoming_apply(bigint,text)','execute'),'lecture réservée au serveur');
rollback;
