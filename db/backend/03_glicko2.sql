-- BCR Glicko-2 v1. Glickman (2022), https://www.glicko.net/glicko/glicko2.pdf
-- Weekly periods. No rounding until presentation. All functions are owner-only.
create table bcr_stats.ratings_v1 (
 player text not null references bcr_actif.registre(id_bcr),
 pool text not null check(pool in ('singles','doubles')),
 period_start date not null, rating double precision not null,
 rd double precision not null check(rd>0 and rd<=350),
 sigma double precision not null check(sigma>0 and sigma<'Infinity'::float8),
 played int not null check(played>0), total int not null check(total>=played),
 primary key(player,pool,period_start),
 check(rating > '-Infinity'::float8 and rating < 'Infinity'::float8)
);
alter table bcr_stats.ratings_v1 enable row level security;
revoke all on bcr_stats.ratings_v1 from public,anon,authenticated;
create index seats_week on bcr_stats.seats_v1((date_trunc('week',jour::timestamp)::date));

create function bcr_stats.vol_objective_v1(x float8,a float8,base float8,d2 float8)
returns float8 language sql immutable strict parallel safe as $$
 select exp(x)*(d2-base-exp(x))/(2*(base+exp(x))^2) - (x-a)/0.25
$$;

-- tau = 0.5. Fail the entire publication if the root is not bracketed or converged.
create function bcr_stats.volatility_v1(phi float8,sigma float8,v float8,delta float8)
returns float8 language plpgsql immutable strict parallel safe
set search_path=pg_catalog,bcr_stats as $$
declare
 base float8:=phi^2+v; d2 float8:=delta^2; a float8:=ln(sigma^2);
 lo float8:=a; hi float8; mid float8; fl float8; fh float8; fm float8;
begin
 if d2>base then hi:=ln(d2-base);
 else
  for k in 1..100 loop
   hi:=a-0.5*k;
   exit when vol_objective_v1(hi,a,base,d2)>=0;
  end loop;
 end if;
 fl:=vol_objective_v1(lo,a,base,d2);
 fh:=vol_objective_v1(hi,a,base,d2);
 if fl*fh>0 then raise exception 'volatility root not bracketed'; end if;
 for k in 1..100 loop
  if abs(hi-lo)<=1e-6 or fl=0 then return exp(lo/2); end if;
  if fh=0 then return exp(hi/2); end if;
  mid:=lo+(lo-hi)*fl/(fh-fl);
  fm:=vol_objective_v1(mid,a,base,d2);
  if fm*fh<=0 then lo:=hi; fl:=fh; else fl:=fl/2; end if;
  hi:=mid; fh:=fm;
 end loop;
 raise exception 'volatility did not converge';
end $$;

create function bcr_stats.idle_rd_v1(rd float8,sigma float8,weeks int)
returns float8 language sql immutable strict parallel safe as $$
 select least(350::float8,sqrt(rd^2+greatest(0,weeks)*(173.7178*sigma)^2))
$$;

-- One observation per match per player. For doubles, equivalent opponent strength
-- is both opponents minus the partner, with the three independent variances added.
create function bcr_stats.period_v1(r float8,dev float8,vol float8,
 opponent_r float8[],opponent_rd float8[],wins boolean[])
returns table(new_r float8,new_rd float8,new_vol float8)
language plpgsql immutable strict parallel safe set search_path=pg_catalog,bcr_stats as $$
declare
 scale constant float8:=173.7178; phi float8:=dev/scale;
 g float8; e float8; info float8:=0; residual float8:=0; next_phi float8;
begin
 if cardinality(wins)=0 or cardinality(wins)<>cardinality(opponent_r)
    or cardinality(wins)<>cardinality(opponent_rd) then raise exception 'invalid period'; end if;
 for i in 1..cardinality(wins) loop
  g:=1/sqrt(1+3*(opponent_rd[i]/scale)^2/pi()^2);
  e:=1/(1+exp(g*(opponent_r[i]-r)/scale));
  info:=info+g^2*e*(1-e);
  residual:=residual+g*(wins[i]::int-e);
 end loop;
 if info is null or info<=0 then raise exception 'invalid rating inputs'; end if;
 new_vol:=volatility_v1(phi,vol,1/info,residual/info);
 next_phi:=1/sqrt(1/(phi^2+new_vol^2)+info);
 new_r:=r+scale*next_phi^2*residual;
 new_rd:=least(350::float8,scale*next_phi);
 return next;
end $$;

-- Replace the complete history inside the same transaction as the seat refresh.
-- Late corrections or removals therefore affect every subsequent rating period.
alter function bcr_stats.refresh_v1() rename to refresh_seats_v1;
create function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; matches bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 matches:=refresh_seats_v1();
 analyze seats_v1;
 delete from ratings_v1;
 for wk in select distinct date_trunc('week',jour::timestamp)::date from seats_v1 order by 1 loop
  with games as materialized (
   select *,case when partner is null then 'singles' else 'doubles' end pool
   from seats_v1 where date_trunc('week',jour::timestamp)::date=wk
  ), prior as materialized (
   select a.player,a.pool,coalesce(h.rating,1500) r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct player,pool from games) a
   left join lateral (
    select * from ratings_v1 h where (h.player,h.pool)=(a.player,a.pool)
     and h.period_start<wk order by h.period_start desc limit 1
   ) h on true
  ), opponents as (
   select m.*,o.r+coalesce(op.r-part.r,0) opp_r,
      sqrt(o.dev^2+coalesce(op.dev^2+part.dev^2,0)) opp_dev
   from games m
   join prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join prior part on (part.player,part.pool)=(m.partner,m.pool)
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  insert into ratings_v1
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
 if (select coalesce(sum(played),0) from ratings_v1)<>(select count(*) from seats_v1)
 then raise exception 'incomplete rating coverage'; end if;
 return matches;
end $$;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;
