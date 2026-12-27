-- 65 • Pas de courriel pour une erreur isolée de l'app. Requiert 62. Demande de JN (2026-12-27).
-- La panne reste enregistrée et visible dans le site admin. Seul l'envoi du courriel de début change, et seulement
-- pour les erreurs lues dans les journaux de l'app : contrôles en base, essais publics et essai manuel gardent le leur.
do $$ begin
  if to_regprocedure('bcr_app.incident_apply(text,jsonb)') is null then raise exception '65 exige 62' using errcode='55000'; end if;
end $$;

create or replace function bcr_app.incident_apply(p_scope text,p_findings jsonb) returns void
language plpgsql security definer set search_path=pg_catalog as $$
declare f jsonb; target bigint; moment timestamptz:=clock_timestamp(); event_at timestamptz; known timestamptz; more integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('bcr-incidents',0));
  for f in select * from jsonb_array_elements(p_findings) loop
    event_at:=(f->>'last_event_at')::timestamptz;
    more:=1;
    select incident_id,last_event_at into target,known from bcr_app.incidents
      where key=f->>'key' and (closed_at is null or closed_at>moment-interval '30 minutes')
      order by closed_at desc nulls first limit 1;
    if p_scope='app' then
      -- Les fenêtres de lecture des journaux se chevauchent : seules les erreurs plus récentes comptent.
      if event_at is null then continue; end if;
      if target is null then
        select max(last_event_at) into known from bcr_app.incidents where key=f->>'key';
      end if;
      select count(*) into more from jsonb_array_elements_text(f->'events') e where known is null or e::timestamptz>known;
      if more=0 then continue; end if;
    end if;
    if target is null then
      insert into bcr_app.incidents(key,scope,severity,title,impact,action,details,occurrences,opened_at,last_event_at)
        values(f->>'key',p_scope,f->>'severity',left(f->>'title',200),f->>'impact',f->>'action',f->'details',more,
          coalesce((f->>'first_event_at')::timestamptz,moment),event_at) returning incident_id into target;
      if p_scope<>'app' then insert into bcr_app.incident_mails(incident_id,phase) values(target,'open'); end if;
    else
      update bcr_app.incidents set severity=case when severity='critical' then severity else f->>'severity' end,
        title=left(f->>'title',200),impact=f->>'impact',action=f->>'action',details=f->'details',
        occurrences=occurrences+more,last_seen_at=moment,last_event_at=coalesce(event_at,last_event_at),closed_at=null
        where incident_id=target;
      delete from bcr_app.incident_mails where incident_id=target and phase='close' and sent_at is null;
    end if;
  end loop;
  -- Fermeture : tout de suite pour un contrôle redevenu bon ; après une heure sans nouvelle erreur pour l'app.
  with closed as (
    update bcr_app.incidents i set closed_at=moment where i.scope=p_scope and i.closed_at is null
      and case when p_scope='app' then i.last_seen_at<moment-interval '1 hour'
        else not exists(select from jsonb_array_elements(p_findings) x where x->>'key'=i.key) end
    returning incident_id)
  insert into bcr_app.incident_mails(incident_id,phase,next_at)
    select incident_id,'close',moment+interval '30 minutes' from closed on conflict do nothing;
  -- App : pas de courriel pour une erreur isolée. Il part dès que l'erreur est importante (refus 429, trois erreurs
  -- d'un coup), qu'elle se répète, ou qu'une autre fonction est aussi en erreur pendant ce temps.
  if p_scope='app' then
    insert into bcr_app.incident_mails(incident_id,phase)
      select i.incident_id,'open' from bcr_app.incidents i where i.scope='app' and i.closed_at is null
        and (i.severity='critical' or i.occurrences>1 or exists(select from bcr_app.incidents o
          where o.scope='app' and o.closed_at is null and o.incident_id<>i.incident_id)) on conflict do nothing;
  end if;
end $$;
