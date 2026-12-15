// Instrumentation technique facultative pour un gestionnaire HTTP Node.
// Aucun détail de requête, identifiant ou contenu d'erreur ne quitte le serveur.
const permitted = new Set(['api','auth','media','rankings','stats','profile','matches','photos','tournaments','search'])

export function measureHandler(handle, {
  feature, env = process.env, transport = fetch, random = Math.random,
  now = () => performance.now(), log = entry => console.warn(JSON.stringify(entry))
}) {
  const rate = Number(env.BCR_METRICS_SAMPLE_RATE ?? 0)
  if (rate === 0) return handle
  const key = env.BCR_ANALYTICS_SECRET
  const origin = env.BCR_SUPABASE_URL
  if (!permitted.has(feature) || !(rate > 0 && rate <= 1) ||
      !key?.startsWith('sb_secret_') || !origin || new URL(origin).origin !== origin ||
      new URL(origin).protocol !== 'https:') throw new Error('Configuration de mesure invalide')

  let pending = 0
  async function record(ms, failed) {
    pending++
    try {
      const response = await transport(origin+'/rest/v1/rpc/bcr_track_event_v1', {
        method:'POST', redirect:'error', signal:AbortSignal.timeout(2000),
        headers:{ apikey:key,'content-type':'application/json' },
        body:JSON.stringify({p_event:'performance',p_feature:feature,p_ms:ms,p_failed:failed})
      })
      if (!response.ok || (await response.json()).ok !== true) throw new Error('Mesure refusée')
    } catch {
      log({ event:'bcr.analytics.sample_failed', feature })
    } finally { pending-- }
  }
  // Même échantillonnage pour les succès et erreurs. Aucun retard ou réessai de la requête métier.
  return async function measured(...args) {
    if (pending >= 4 || random() >= rate) return handle(...args)
    const start = now()
    let failed = true
    try {
      const response = await handle(...args)
      failed = response.status >= 500
      return response
    } finally {
      if (pending < 4) {
        const elapsed = Math.min(300000,Math.max(0,Math.round(now()-start)))
        void record(elapsed,failed).catch(() => {})
      }
    }
  }
}
