// Courriel d'alerte. Tout ce qui vient d'un message d'erreur est échappé avant d'entrer dans le HTML.
export type Incident = { incident_id: number, phase: 'open' | 'close', scope: string, severity: string, title: string,
  impact: string, action: string, details: [string, string][], occurrences: number, opened_at: string, closed_at: string | null }

const ADMIN = 'https://bcr.makebettertrade.workers.dev/pannes'
const esc = (v: unknown) => String(v).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`)

export function duration(from: string, to: string): string {
  const min = Math.max(1, Math.round((new Date(to).getTime() - new Date(from).getTime()) / 60000))
  if (min < 60) return `${min} min`
  const h = Math.floor(min / 60)
  return h < 48 ? `${h} h ${String(min % 60).padStart(2, '0')}` : `${Math.round(h / 24)} jours`
}

export function mail(i: Incident, label: string, clock: (d: Date) => string) {
  const closed = i.phase === 'close' && i.closed_at !== null
  const state = closed ? 'Panne réglée' : i.scope === 'test' ? 'Essai' : i.severity === 'critical' ? 'Panne importante' : 'Avertissement'
  const color = closed ? '#1f8a4c' : i.severity === 'critical' ? '#c8161b' : '#a86f00'
  const rows: [string, string][] = [['Début', clock(new Date(i.opened_at))]]
  if (closed) rows.push(['Fin', clock(new Date(i.closed_at!))], ['Durée', duration(i.opened_at, i.closed_at!)])
  if (i.occurrences > 1) rows.push([i.scope === 'app' ? 'Nombre d\'erreurs' : 'Contrôles en panne', String(i.occurrences)])
  rows.push(...i.details, ['Numéro de la panne', String(i.incident_id)])
  const parts: [string, string][] = closed ? [] : [['Conséquence', i.impact], ['Quoi faire', i.action]]
  const subject = `${label}${state} BCR : ${i.title}`.replace(/\s+/g, ' ').slice(0, 200)
  const text = [`${state} : ${i.title}`, ...parts.map(([k, v]) => `${k} : ${v}`), '', 'Détails',
    ...rows.map(([k, v]) => `${k} : ${v}`), '', `Voir toutes les pannes : ${ADMIN}`].join('\n')
  const html = `<!doctype html><html lang="fr"><body style="margin:0;background:#f3f4f6;font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;color:#15171a">
<div style="max-width:620px;margin:0 auto;padding:24px 16px"><div style="background:#fff;border-radius:12px;border-top:6px solid ${color};padding:24px">
<p style="margin:0 0 6px;font-size:14px;font-weight:700;color:${color}">${esc(label + state)}</p>
<h1 style="margin:0 0 16px;font-size:21px;line-height:1.3">${esc(i.title)}</h1>
${parts.map(([k, v]) => `<p style="margin:0 0 12px;font-size:15px;line-height:1.5"><b>${esc(k)}</b><br>${esc(v)}</p>`).join('\n')}
<h2 style="margin:20px 0 8px;font-size:16px">Détails</h2>
<table role="presentation" style="width:100%;border-collapse:collapse;font-size:14px;line-height:1.45">${rows.map(([k, v]) =>
    `<tr><td style="padding:8px 12px 8px 0;border-top:1px solid #e5e7eb;color:#5b626b;vertical-align:top;width:36%">${esc(k)}</td><td style="padding:8px 0;border-top:1px solid #e5e7eb;vertical-align:top;word-break:break-word;white-space:pre-wrap">${esc(v)}</td></tr>`).join('')}</table>
<p style="margin:24px 0 0"><a href="${ADMIN}" style="display:inline-block;background:#c8161b;color:#fff;text-decoration:none;font-weight:600;padding:11px 18px;border-radius:8px">Voir les pannes dans le site admin</a></p>
</div></div></body></html>`
  return { subject, html, text }
}
