import { createServer } from 'node:http'
import { Readable } from 'node:stream'
import { pathToFileURL } from 'node:url'
import { createMediaService } from './media.mjs'
import { createVideoWorker } from './video.mjs'
import { createAnalystService } from './analyst.mjs'
import { createNotifyWorker } from './notify.mjs'
import { measureHandler } from '../analytics/performance.mjs'

// Adresse d'écoute : locale par défaut (une passerelle HTTPS est alors nécessaire). En conteneur (Cloud Run),
// BCR_MEDIA_HOST=0.0.0.0 et le port fourni par la plateforme (PORT) ; la plateforme assure le HTTPS.
export function listenAddress(env = {}) {
  const port = Number(env.BCR_MEDIA_PORT ?? env.PORT)
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('BCR_MEDIA_PORT invalide')
  const host = env.BCR_MEDIA_HOST ?? '127.0.0.1'
  if (!['127.0.0.1', '0.0.0.0', '::1', '::'].includes(host)) throw new Error('BCR_MEDIA_HOST invalide')
  return { port, host }
}

export function createLocalServer(service, metrics = { env:{} }, analyst = null) {
  // Désactivé par défaut, y compris pour les tests et les serveurs intégrés.
  const handle = measureHandler(request => service.handle(request), { ...metrics, feature:'media' })
  return createServer(async (req,res) => {
    try {
      const request = new Request(new URL(req.url,'http://localhost'), {
        method:req.method, headers:req.headers,
        body:req.method === 'POST' ? Readable.toWeb(req) : undefined, duplex:'half'
      })
      // Achats Analyste (analyst.mjs). Toutes les autres routes restent au service média.
      const response = await (analyst && req.url.startsWith('/analyst/') ? analyst(request) : handle(request))
      res.writeHead(response.status,Object.fromEntries(response.headers))
      res.end(Buffer.from(await response.arrayBuffer()))
    } catch {
      res.writeHead(400,{ 'Content-Type':'application/json','Cache-Control':'no-store' })
      res.end(JSON.stringify({ ok:false, code:'invalid_input' }))
    }
  })
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href &&
    ['notify','notify-cleanup'].includes(process.argv[2])) {
  // Étape 14. Envoi d'un lot de notifications (push Apple, courriel en mode journal) ou purge à 90 jours.
  // Aucune planification activée : chaque commande traite un lot puis s'arrête.
  const worker = createNotifyWorker({ log:entry => console.log(JSON.stringify(entry)) })
  try {
    const result = process.argv[2] === 'notify' ? await worker.run(50) : await worker.cleanup()
    console.log(JSON.stringify({ event:'bcr.'+process.argv[2]+'.batch', ...result }))
    if ((result.errors ?? 0) > 0) process.exitCode = 1
  } finally { worker.close() }
} else if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href &&
    ['clips','sources','clips-cleanup'].includes(process.argv[2])) {
  // Étape 12. À lancer sur la machine qui reçoit les enregistrements (BCR_RECORDINGS_DIR).
  // Aucune planification activée : chaque commande traite un lot puis s'arrête.
  const worker = createVideoWorker({ log:entry => console.log(JSON.stringify(entry)) })
  const command = process.argv[2]
  const result = command === 'clips' ? await worker.process(2)
    : command === 'sources' ? await worker.purgeSources() : await worker.cleanup()
  console.log(JSON.stringify({ event:'bcr.video.'+command+'.batch', ...result }))
  if (result.failed > 0 || (result.attempted ?? 0) !== (result.purged ?? result.deleted ?? result.attempted)) process.exitCode = 1
} else if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const service = createMediaService({ log:entry => console.log(JSON.stringify(entry)) })
  if (process.argv[2] === 'cleanup') {
    const result = await service.cleanup()
    console.log(JSON.stringify({ event:'bcr.media.cleanup.batch', ...result }))
    if (result.attempted !== result.deleted) process.exitCode = 1
  } else if (process.argv[2] === 'process') {
    // Reprise manuelle de la file de traitement (étape 7). En continu : route bcr_media_process_v1 (migration 48).
    const result = await service.process(5)
    console.log(JSON.stringify({ event:'bcr.media.process.batch', ...result }))
    if (result.failed > 0) process.exitCode = 1
  } else {
    const { port, host } = listenAddress(process.env)
    createLocalServer(service,{ env:process.env },createAnalystService()).listen(port,host)
  }
}
