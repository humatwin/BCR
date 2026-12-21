import test from 'node:test'
import assert from 'node:assert/strict'
import { Readable, Writable } from 'node:stream'
import { once } from 'node:events'
import { createMediaService, consumeLiveForAnalysis } from './media.mjs'
import { createLocalServer } from './server.mjs'

const id='00000000-0000-4000-a000-000000000008'
const env={ BCR_SUPABASE_URL:'https://test.example.invalid', BCR_PUBLISHABLE_KEY:'sb_publishable_fixture',
  BCR_STORAGE_SECRET:'sb_secret_fixture' }
const preview=id+'/watermarked'
const task={ id, original:id+'/source', preview }

// Le SDK est réel. Toutes les réponses de Supabase sont simulées hors réseau.
function fixture(overrides={}) {
  const calls=[], logs=[]
  const transport=async (input,init) => {
    const request=new Request(input,init)
    const path=new URL(request.url).pathname
    const body=JSON.parse((await request.text()) || '{}')
    calls.push({ path, body, method:request.method, key:request.headers.get('apikey'),
      bearer:request.headers.get('authorization') })
    const name=path.split('/').at(-1)
    if (name in overrides) return overrides[name](body)
    if (name==='bcr_media_upload_v1') return Response.json({ ok:true,media_id:id,bucket:'bcr-originals',path:task.original })
    if (name==='bcr_media_access_v1') return Response.json({ ok:true,path:preview,ttl:60,download:body.p_download ?? false })
    if (path.includes('/object/sign/')) return Response.json({ signedURL:'/object/sign/bcr-previews/'+preview+'?token=fixture' })
    if (name==='bcr_media_delete_v1') return Response.json(body.p_confirm ?
      { ok:true, state:'deleting' } : { ok:false,code:'confirm_deletion' })
    if (name==='bcr_media_cleanup_v1') return Response.json([task])
    if (request.method==='DELETE') return Response.json([])
    if (name==='bcr_media_purge_v1') return Response.json({ ok:true, state:'deleted' })
    return Response.json({ ok:true })
  }
  const service=createMediaService({ env,transport,log:entry=>logs.push(entry) })
  const post=(operation,params,session=true) => service.handle(new Request('http://localhost/bcr_media_'+operation+'_v1',{
    method:'POST',headers:{ 'content-type':'application/json',...(session ? {authorization:'Bearer example-user'}:{}) },
    body:JSON.stringify(params)
  }))
  return { calls, logs, post, service }
}

test('refus sans configuration privée', () => {
  assert.throws(()=>createMediaService({env:{...env,BCR_STORAGE_SECRET:env.BCR_PUBLISHABLE_KEY}}))
  assert.throws(()=>createMediaService({env:{...env,BCR_SUPABASE_URL:'http://invalid'}}))
})
test('serveur HTTP local, aucune clé de service sur la réservation et la confirmation',async t=>{
  const { service,calls }=fixture()
  const server=createLocalServer(service)
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>server.close())
  for (const [operation,data] of [['upload',{p_use:'avatar',p_bytes:123,p_mime:'image/jpeg'}],['confirm',{p_media:id}]]) {
    const response=await fetch('http://127.0.0.1:'+server.address().port+'/bcr_media_'+operation+'_v1',{
      method:'POST',headers:{ 'content-type':'application/json',authorization:'Bearer example-user' },body:JSON.stringify(data)
    })
    assert.equal(response.status,200)
    assert.equal(calls.at(-1).key,env.BCR_PUBLISHABLE_KEY)
    assert.equal(calls.at(-1).bearer,'Bearer example-user')
    assert.deepEqual(calls.at(-1).body,data)
  }
})
test('transfert TUS limité à la réservation et sans jetons intégrés', async()=>{
  const { post }=fixture()
  const data=await (await post('upload',{p_use:'portfolio',p_mime:'image/webp',p_bytes:123,p_sha256:'a'.repeat(64)})).json()
  assert.equal(data.tus.chunkSize,6291456)
  assert.match(data.tus.endpoint,/storage\/v1\/upload\/resumable$/)
  assert.deepEqual(data.tus.metadata,{bucketName:'bcr-originals',objectName:id+'/source',contentType:'image/webp'})
  assert.doesNotMatch(JSON.stringify(data),/example-user|secret|fixture/)
})
test('chemins, rôles et vidéos arbitraires refusés sans appel réseau', async()=>{
  const { calls,post }=fixture()
  for (const data of [{p_media:id,path:'source'},{p_media:'../source'},{p_media:id,p_confirm:'true'}])
    assert.equal((await post('delete',data)).status,400)
  assert.equal((await post('confirm',{p_media:id},false)).status,401)
  assert.equal((await post('upload',{p_use:'avatar',p_mime:'video/mp4',p_bytes:99})).status,400)
  assert.equal((await post('upload',{p_use:'player',p_mime:'image/jpeg',p_bytes:99,p_player:'BCR-'+id,author:'admin'})).status,400)
  assert.equal((await post('url',{p_media:'x'.repeat(3000)})).status,413)
  assert.equal(calls.length,0)
})
test('signature limitée à la photo filigranée avec expiration et sans journal du lien',async()=>{
  const { post,calls,logs }=fixture()
  const response=await post('url',{p_media:id,p_download:true})
  const data=await response.json()
  assert.equal(response.status,200)
  assert.match(response.headers.get('cache-control'),/no-store/)
  assert.equal(data.expires_in,60)
  assert.match(data.url,/watermarked.*download/)
  assert.equal(calls.length,2)
  assert.equal(calls[0].bearer,'Bearer example-user')
  assert.equal(calls[1].key,env.BCR_STORAGE_SECRET)
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-previews/'+preview)
  assert.equal(calls[1].body.expiresIn,60)
  assert.doesNotMatch(JSON.stringify(logs),/example-user|token|fixture|watermarked/)
})
test('aucune signature de secours sur un refus, un original ou une durée excessive',async()=>{
  for (const data of [{ok:false,code:'role_denied'}, {ok:true,path:id+'/source',ttl:60,download:true},
    {ok:true,path:id+'/avatar',ttl:60,download:true},{ok:true,path:preview,ttl:99999,download:true}]) {
    const { post,calls }=fixture({bcr_media_access_v1:()=>Response.json(data)})
    assert.equal((await (await post('url',{p_media:id,p_download:true})).json()).ok,false)
    assert.equal(calls.length,1)
  }
})
test('avertissement puis suppression des deux versions et des métadonnées',async()=>{
  const { post,calls }=fixture()
  assert.equal((await post('delete',{p_media:id})).status,409)
  assert.equal(calls.length,1)
  const result=await post('delete',{p_media:id,p_confirm:true})
  assert.equal((await result.json()).state,'deleted')
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),[[preview],[id+'/source']])
  assert.match(calls.at(-1).path,/bcr_media_purge_v1$/)
})
test('échec du retrait de l’original, aucun faux succès et reprise privée',async()=>{
  let failed=true
  const { post,calls,service }=fixture({'bcr-originals':()=>failed ?
    Response.json({message:'private'},{status:400}) : Response.json([])})
  const result=await post('delete',{p_media:id,p_confirm:true})
  assert.equal(result.status,202)
  assert.equal((await result.json()).code,'cleanup_pending')
  assert.equal(calls.some(c=>c.path.endsWith('/bcr_media_purge_v1')),false)
  failed=false
  assert.deepEqual(await service.cleanup(),{attempted:1,deleted:1})
})
test('une tâche incohérente ne peut supprimer une autre photo',async()=>{
  const { service,calls }=fixture({bcr_media_cleanup_v1:()=>Response.json([{...task,preview:'../other'}])})
  assert.deepEqual(await service.cleanup(),{attempted:1,deleted:0})
  assert.equal(calls.length,1)
})
test('flux interne du live sans stockage, fermeture même en erreur ou annulation',async()=>{
  for (const mode of ['ok','error','abort']) {
    const source=Readable.from([Buffer.alloc(4),Buffer.alloc(6)])
    let bytes=0
    const analyzer=new Writable({write(chunk,encoding,next){
      bytes+=chunk.length
      next(mode==='error' ? new Error('analyse') : undefined)
    }})
    const result=consumeLiveForAnalysis(source,analyzer,mode==='abort' ? AbortSignal.abort() : undefined)
    if (mode==='ok') { await result; assert.equal(bytes,10) }
    else await assert.rejects(result)
    assert.ok(source.destroyed && analyzer.destroyed)
  }
})

test('la mesure facultative du serveur ne contient aucun identifiant de photo',async t=>{
  const { service }=fixture()
  const samples=[]
  const server=createLocalServer(service,{
    env:{ ...env, BCR_ANALYTICS_SECRET:env.BCR_STORAGE_SECRET, BCR_METRICS_SAMPLE_RATE:'1' },
    transport:async (url,options)=>{
      samples.push(JSON.parse(options.body))
      return Response.json({ok:true})
    }
  })
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>server.close())
  const response=await fetch('http://127.0.0.1:'+server.address().port+'/bcr_media_confirm_v1',{
    method:'POST',headers:{ 'content-type':'application/json',authorization:'Bearer example-user' },
    body:JSON.stringify({p_media:id})
  })
  assert.equal(response.status,200)
  assert.equal(samples.length,1)
  assert.equal(samples[0].p_feature,'media')
  assert.equal(samples[0].p_failed,false)
  assert.doesNotMatch(JSON.stringify(samples),/example-user|fixture|00000000/)
})

test('couverture réservée, affichable sans option de téléchargement et supprimable',async()=>{
  const cover=id+'/cover'
  const { post,calls }=fixture({
    bcr_media_access_v1:body=>Response.json({ok:true,path:cover,ttl:60,download:body.p_download ?? false}),
    bcr_media_cleanup_v1:()=>Response.json([{...task,preview:cover}])
  })
  assert.equal((await post('upload',{p_use:'cover',p_bytes:123,p_mime:'image/jpeg'})).status,200)
  assert.equal((await post('upload',{p_use:'cover',p_player:'BCR-'+id,p_bytes:123,p_mime:'image/jpeg'})).status,400)
  const view=await post('url',{p_media:id})
  assert.equal(view.status,200)
  assert.equal(calls.at(-1).path,'/storage/v1/object/sign/bcr-previews/'+cover)
  assert.equal((await post('url',{p_media:id,p_download:true})).status,503)
  assert.equal((await post('delete',{p_media:id,p_confirm:true})).status,200)
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),[[cover],[id+'/source']])
})

test('empreinte obligatoire pour le photographe et doublon signalé en 409',async()=>{
  const { calls,post }=fixture({ bcr_media_upload_v1:()=>Response.json({ ok:false,code:'duplicate_photo',media_id:id,
    message:{ fr:'Tu as déjà déposé cette photo.',en:'You already uploaded this photo.' } }) })
  assert.equal((await post('upload',{p_use:'portfolio',p_mime:'image/jpeg',p_bytes:9})).status,400)
  assert.equal((await post('upload',{p_use:'player',p_mime:'image/jpeg',p_bytes:9,p_player:'BCR-'+id,p_sha256:'A'.repeat(64)})).status,400)
  assert.equal((await post('upload',{p_use:'avatar',p_mime:'image/jpeg',p_bytes:9,p_sha256:'z'})).status,400)
  assert.equal(calls.length,0)
  const response=await post('upload',{p_use:'player',p_mime:'image/jpeg',p_bytes:9,p_player:'BCR-'+id,p_sha256:'b'.repeat(64)})
  assert.equal(response.status,409)
  assert.deepEqual(await response.json(),{ ok:false,code:'duplicate_photo',media_id:id,
    message:{ fr:'Tu as déjà déposé cette photo.',en:'You already uploaded this photo.' } })
  assert.equal(calls.at(-1).body.p_sha256,'b'.repeat(64))
})

test('étape 7 : vignette affichable, jamais téléchargeable, chemin contrôlé',async()=>{
  const thumb=id+'/thumb'
  const { post,calls }=fixture({ bcr_media_access_v1:body=>Response.json({ ok:true,
    path:body.p_size==='thumb' ? thumb : preview,ttl:60,download:body.p_download ?? false }) })
  const view=await post('url',{p_media:id,p_size:'thumb'})
  assert.equal(view.status,200)
  assert.equal(calls.at(-1).path,'/storage/v1/object/sign/bcr-previews/'+thumb)
  assert.equal((await post('url',{p_media:id,p_size:'thumb',p_download:true})).status,400)
  assert.equal((await post('url',{p_media:id,p_size:'original'})).status,400)
  // Une réponse incohérente de la base ne fait signer ni l'original ni une autre taille.
  const { post:other,calls:seen }=fixture({ bcr_media_access_v1:()=>Response.json({ ok:true,path:preview,ttl:60,download:false }) })
  assert.equal((await other('url',{p_media:id,p_size:'thumb'})).status,503)
  assert.equal(seen.length,1)
})
test('étape 7 : la suppression retire aussi la vignette',async()=>{
  const { post,calls }=fixture({ bcr_media_cleanup_v1:()=>Response.json([{ ...task,thumb:id+'/thumb' }]) })
  assert.equal((await post('delete',{p_media:id,p_confirm:true})).status,200)
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),[[preview,id+'/thumb'],[id+'/source']])
  const { service }=fixture({ bcr_media_cleanup_v1:()=>Response.json([{ ...task,preview:id+'/avatar',thumb:id+'/thumb' }]) })
  assert.deepEqual(await service.cleanup(),{ attempted:1,deleted:0 })
})
test('étape 7 : la confirmation lance le traitement après la réponse',async()=>{
  const { post,calls,service }=fixture({
    bcr_media_confirm_v1:()=>Response.json({ ok:true,state:'uploaded' }),
    bcr_media_claim_v1:()=>Response.json({ ok:true,items:[] })
  })
  const response=await post('confirm',{p_media:id})
  assert.deepEqual(await response.json(),{ ok:true,state:'uploaded' })
  await service.idle()
  const claim=calls.find(c=>c.path.endsWith('/bcr_media_claim_v1'))
  assert.equal(claim.key,env.BCR_STORAGE_SECRET)
})

test('invité : consultation d’une photo publiée, jamais de téléchargement ni d’autre route',async()=>{
  const { post,calls }=fixture({ bcr_media_public_v1:body=>Response.json({ ok:true,
    path:body.p_size==='thumb' ? id+'/thumb' : preview,ttl:60,download:false }) })
  const view=await post('url',{p_media:id,p_size:'thumb'},false)
  assert.equal(view.status,200)
  assert.equal(calls[0].path,'/rest/v1/rpc/bcr_media_public_v1')
  assert.equal(calls[0].bearer,'Bearer '+env.BCR_PUBLISHABLE_KEY)
  assert.deepEqual(calls[0].body,{p_media:id,p_size:'thumb'})
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-previews/'+id+'/thumb')
  assert.equal((await post('url',{p_media:id},false)).status,200)
  assert.equal(calls.at(-1).path,'/storage/v1/object/sign/bcr-previews/'+preview)
  const before=calls.length
  assert.equal((await post('url',{p_media:id,p_download:true},false)).status,401)
  for (const op of ['upload','confirm','delete']) assert.equal((await post(op,{p_media:id},false)).status,401)
  assert.equal(calls.length,before)
})
test('invité : plafond global par minute',async()=>{
  const calls=[]
  const service=createMediaService({ env:{ ...env,BCR_GUEST_URLS_PER_MINUTE:'2' },transport:async (input,init)=>{
    const path=new URL(new Request(input,init).url).pathname
    calls.push(path)
    return path.includes('/object/sign/') ? Response.json({ signedURL:'/object/sign/bcr-previews/'+preview+'?token=x' })
      : Response.json({ ok:true,path:preview,ttl:60,download:false })
  } })
  const guest=()=>service.handle(new Request('http://localhost/bcr_media_url_v1',{ method:'POST',
    headers:{ 'content-type':'application/json' },body:JSON.stringify({ p_media:id }) }))
  assert.deepEqual([(await guest()).status,(await guest()).status,(await guest()).status],[200,200,429])
})

// Étape 12 : aperçu d'un extrait vidéo, administrateur seul, lien court sur bcr-clips.
test('aperçu d’un extrait vidéo signé pour l’administrateur seulement',async()=>{
  const clip='00000000-0000-4000-a000-000000000012'
  const incoherent='00000000-0000-4000-a000-000000000099'
  const handle=async (params,session=true)=>{
    const { service,calls }=fixture({
      bcr_video_clip_access_v1:body=>Response.json(body.p_clip===clip ?
        { ok:true,bucket:'bcr-clips',path:clip+(body.p_part==='poster' ? '/poster.webp' : '/clip.mp4'),ttl:60 } :
        body.p_clip===incoherent ? { ok:true,bucket:'bcr-clips',path:clip+'/clip.mp4',ttl:60 } :
        { ok:false,code:'role_denied' })
    })
    const response=await service.handle(new Request('http://localhost/bcr_video_url_v1',{ method:'POST',
      headers:{ 'content-type':'application/json',...(session ? { authorization:'Bearer example-admin' } : {}) },
      body:JSON.stringify(params) }))
    return { response,calls }
  }
  let { response,calls }=await handle({ p_clip:clip })
  assert.equal(response.status,200)
  assert.equal(calls[0].path,'/rest/v1/rpc/bcr_video_clip_access_v1')
  assert.equal(calls[0].bearer,'Bearer example-admin')
  assert.equal(calls[0].key,env.BCR_PUBLISHABLE_KEY)
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-clips/'+clip+'/clip.mp4')
  assert.equal(calls[1].body.expiresIn,60)
  ;({ response,calls }=await handle({ p_clip:clip,p_part:'poster' }))
  assert.equal(response.status,200)
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-clips/'+clip+'/poster.webp')
  // Refus de la base, chemin incohérent, invité, partie ou identifiant invalide : aucune signature.
  for (const [params,session,status] of [[{ p_clip:'00000000-0000-4000-a000-000000000013' },true,403],
    [{ p_clip:incoherent },true,503],[{ p_clip:clip },false,401],
    [{ p_clip:clip,p_part:'source' },true,400],[{ p_clip:'pas-un-uuid' },true,400]]) {
    ;({ response,calls }=await handle(params,session))
    assert.equal(response.status,status,JSON.stringify(params))
    assert.ok(!calls.some(x=>x.path.includes('/object/sign/')),'aucune signature '+JSON.stringify(params))
  }
})

// Étape 13 : lien d'un moment fort diffusable, invités compris, même conteneur bcr-clips.
test('moment fort : lien signé pour un invité ou une session, refusé sinon',async()=>{
  const clip='00000000-0000-4000-a000-000000000013'
  const hidden='00000000-0000-4000-a000-000000000014'
  const incoherent='00000000-0000-4000-a000-000000000099'
  const handle=async (params,session=false)=>{
    const { service,calls }=fixture({
      bcr_highlight_access_v1:body=>Response.json(body.p_clip===clip ?
        { ok:true,bucket:'bcr-clips',path:clip+(body.p_part==='poster' ? '/poster.webp' : '/clip.mp4'),ttl:60 } :
        body.p_clip===incoherent ? { ok:true,bucket:'bcr-originals',path:incoherent+'/clip.mp4',ttl:60 } :
        { ok:false,code:'highlight_unavailable',message:{ fr:'Moment fort introuvable.',en:'Highlight not found.' } })
    })
    const response=await service.handle(new Request('http://localhost/bcr_highlight_url_v1',{ method:'POST',
      headers:{ 'content-type':'application/json',...(session ? { authorization:'Bearer example-user' } : {}) },
      body:JSON.stringify(params) }))
    return { response,calls }
  }
  let { response,calls }=await handle({ p_clip:clip })
  assert.equal(response.status,200)
  const body=await response.json()
  assert.equal(body.ok,true)
  assert.equal(body.expires_in,60)
  assert.equal(calls[0].path,'/rest/v1/rpc/bcr_highlight_access_v1')
  assert.equal(calls[0].bearer,'Bearer '+env.BCR_PUBLISHABLE_KEY)
  assert.deepEqual(calls[0].body,{ p_clip:clip })
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-clips/'+clip+'/clip.mp4')
  ;({ response,calls }=await handle({ p_clip:clip,p_part:'poster' },true))
  assert.equal(response.status,200)
  assert.equal(calls[0].bearer,'Bearer example-user')
  assert.equal(calls[1].path,'/storage/v1/object/sign/bcr-clips/'+clip+'/poster.webp')
  for (const [params,status] of [[{ p_clip:hidden },404],[{ p_clip:incoherent },503],
    [{ p_clip:clip,p_part:'source' },400],[{ p_clip:'pas-un-uuid' },400],[{ p_clip:clip,p_download:true },400]]) {
    ;({ response,calls }=await handle(params))
    assert.equal(response.status,status,JSON.stringify(params))
    assert.ok(!calls.some(x=>x.path.includes('/object/sign/')),'aucune signature '+JSON.stringify(params))
  }
  // L'aperçu administrateur de l'étape 12 reste fermé aux invités.
  const { service }=fixture()
  const admin=await service.handle(new Request('http://localhost/bcr_video_url_v1',{ method:'POST',
    headers:{ 'content-type':'application/json' },body:JSON.stringify({ p_clip:clip }) }))
  assert.equal(admin.status,401)
})
test('moment fort : plafond invité partagé avec les photos',async()=>{
  const clip='00000000-0000-4000-a000-000000000013'
  const service=createMediaService({ env:{ ...env,BCR_GUEST_URLS_PER_MINUTE:'2' },transport:async (input,init)=>{
    const path=new URL(new Request(input,init).url).pathname
    return path.includes('/object/sign/') ? Response.json({ signedURL:'/object/sign/bcr-clips/'+clip+'/clip.mp4?token=x' })
      : path.endsWith('bcr_highlight_access_v1') ? Response.json({ ok:true,bucket:'bcr-clips',path:clip+'/clip.mp4',ttl:60 })
      : Response.json({ ok:true,path:preview,ttl:60,download:false })
  } })
  const call=(route,params)=>service.handle(new Request('http://localhost/'+route,{ method:'POST',
    headers:{ 'content-type':'application/json' },body:JSON.stringify(params) }))
  assert.deepEqual([(await call('bcr_highlight_url_v1',{ p_clip:clip })).status,
    (await call('bcr_media_url_v1',{ p_media:id })).status,
    (await call('bcr_highlight_url_v1',{ p_clip:clip })).status],[200,200,429])
})

// Étape 16 : réservation en lot d'une séance de dépôt.
const session='00000000-0000-4000-b000-000000000016'
const second='00000000-0000-4000-a000-000000000009'
const batchItem=(i,extra={})=>({ mime:'image/jpeg', bytes:1000+i, sha256:String(i%10).repeat(64), ...extra })
function batchFixture(reply) {
  const f=fixture({ bcr_photo_session_reserve_v1:body=>Response.json(reply(body)) })
  f.postBatch=(params,withSession=true)=>f.service.handle(new Request('http://localhost/bcr_photo_session_reserve_v1',{
    method:'POST',headers:{ 'content-type':'application/json',...(withSession ? {authorization:'Bearer example-user'}:{}) },
    body:JSON.stringify(params)
  }))
  return f
}
test('étape 16 : lot réservé avec un transfert TUS par photo et les refus élément par élément',async()=>{
  const { calls,postBatch }=batchFixture(()=>({ ok:true, session_id:session, items:[
    { index:0, ok:true, media_id:id, bucket:'bcr-originals', path:id+'/source', expires_at:'2026-12-17T04:00:00Z' },
    { index:1, ok:false, code:'duplicate_photo', media_id:id, message:{ fr:'x', en:'x' } },
    { index:2, ok:true, media_id:second, bucket:'bcr-originals', path:second+'/source', expires_at:'2026-12-17T04:00:00Z' }] }))
  const params={ p_session:session, p_items:[batchItem(1),batchItem(1),batchItem(2,{ mime:'image/png' })] }
  const response=await postBatch(params)
  assert.equal(response.status,200)
  const data=await response.json()
  assert.equal(data.session_id,session)
  assert.deepEqual(data.items[0].tus.metadata,{ bucketName:'bcr-originals', objectName:id+'/source', contentType:'image/jpeg' })
  assert.equal(data.items[1].code,'duplicate_photo')
  assert.equal(data.items[1].tus,undefined)
  assert.equal(data.items[2].tus.metadata.contentType,'image/png')
  assert.deepEqual(calls.at(-1).body,params)
  assert.equal(calls.at(-1).key,env.BCR_PUBLISHABLE_KEY)
  assert.equal(calls.at(-1).bearer,'Bearer example-user')
  assert.doesNotMatch(JSON.stringify(data),/example-user|secret|fixture/)
})
test('étape 16 : lot invalide refusé sans appel réseau',async()=>{
  const { calls,postBatch }=batchFixture(()=>({ ok:true }))
  const twenty=Array.from({ length:21 },(_,i)=>batchItem(i))
  for (const params of [{ p_session:'x', p_items:[batchItem(1)] },{ p_session:session, p_items:[] },
      { p_session:session, p_items:twenty },{ p_session:session, p_items:[batchItem(1,{ use:'avatar' })] },
      { p_session:session, p_items:[batchItem(1,{ mime:'video/mp4' })] },{ p_session:session, p_items:[batchItem(1,{ sha256:'A'.repeat(64) })] },
      { p_session:session, p_items:[batchItem(1,{ bytes:'10' })] },{ p_session:session, p_items:[batchItem(1)], p_use:'player' }])
    assert.equal((await postBatch(params)).status,400)
  assert.equal((await postBatch({ p_session:session, p_items:[batchItem(1)] },false)).status,401)
  assert.equal(calls.length,0)
})
test('étape 16 : un lot de 20 tient dans le corps, une réponse incohérente est rejetée',async()=>{
  const items=Array.from({ length:20 },(_,i)=>batchItem(i))
  const ok=batchFixture(body=>({ ok:true, session_id:session, items:body.p_items.map((_,index)=>({ index, ok:false, code:'storage_quota' })) }))
  const good=await ok.postBatch({ p_session:session, p_items:items })
  assert.equal(good.status,200)
  assert.equal((await good.json()).items.length,20)
  for (const reply of [
    ()=>({ ok:true, session_id:second, items:[{ index:0, ok:false }] }),
    ()=>({ ok:true, session_id:session, items:[] }),
    ()=>({ ok:true, session_id:session, items:[{ index:0, ok:true, media_id:id, bucket:'bcr-previews', path:id+'/source' }] }),
    ()=>({ ok:true, session_id:session, items:[{ index:0, ok:true, media_id:id, bucket:'bcr-originals', path:second+'/source' }] })]) {
    const bad=batchFixture(reply)
    assert.equal((await bad.postBatch({ p_session:session, p_items:[batchItem(1)] })).status,503)
  }
  const unknown=batchFixture(()=>({ ok:false, code:'session_unavailable', message:{ fr:'x', en:'x' } }))
  assert.equal((await unknown.postBatch({ p_session:session, p_items:[batchItem(1)] })).status,404)
})

// Migration 47 : téléchargement d'une photo achetée.
test('photo achetée : fichier JPEG rendu depuis l’original, jamais de lien signé',async()=>{
  let rendered
  const calls=[]
  const transport=async (input,init) => {
    const request=new Request(input,init)
    const path=new URL(request.url).pathname
    calls.push({ path, bearer:request.headers.get('authorization'), key:request.headers.get('apikey') })
    if (path.endsWith('/bcr_photo_download_v1')) return Response.json({ ok:true,path:id+'/source',mime:'image/jpeg',filename:'x' })
    if (path.endsWith('/object/bcr-originals/'+id+'/source')) return new Response(new Uint8Array([1,2,3]))
    return Response.json({ ok:false })
  }
  const service=createMediaService({ env,transport,clean:async bytes => { rendered=bytes; return Buffer.from('JPEG') } })
  const r=await service.handle(new Request('http://localhost/bcr_photo_download_v1',{ method:'POST',
    headers:{ 'content-type':'application/json',authorization:'Bearer example-user' },body:JSON.stringify({ p_media:id }) }))
  assert.equal(r.status,200)
  assert.equal(r.headers.get('content-type'),'image/jpeg')
  assert.equal(r.headers.get('content-disposition'),'attachment; filename="bcr-00000000.jpg"')
  assert.equal(Buffer.from(await r.arrayBuffer()).toString(),'JPEG')
  assert.deepEqual([...rendered],[1,2,3])
  assert.equal(calls[0].bearer,'Bearer example-user')
  assert.equal(calls[0].key,env.BCR_PUBLISHABLE_KEY)
  assert.equal(calls.some(c=>c.path.includes('/object/sign/')),false)
})
test('photo non achetée, invité ou réponse incohérente : aucun fichier',async()=>{
  const make=reply => createMediaService({ env, transport:async (input,init) => {
    const path=new URL(new Request(input,init).url).pathname
    if (path.endsWith('/bcr_photo_download_v1')) return Response.json(reply)
    throw new Error('Aucun accès Storage attendu')
  }, clean:async () => { throw new Error('Aucun rendu attendu') } })
  const ask=(service,session=true,body={ p_media:id }) => service.handle(new Request('http://localhost/bcr_photo_download_v1',{
    method:'POST',headers:{ 'content-type':'application/json',...(session ? {authorization:'Bearer example-user'}:{}) },body:JSON.stringify(body) }))
  const denied=await ask(make({ ok:false,code:'purchase_required',message:{ fr:'a',en:'b' } }))
  assert.equal(denied.status,402)
  assert.equal((await denied.json()).code,'purchase_required')
  assert.equal((await ask(make({ ok:true }),false)).status,401)
  assert.equal((await ask(make({ ok:true,path:'autre/source',mime:'image/jpeg' }))).status,503)
  assert.equal((await ask(make({ ok:true }),true,{ p_media:id,p_download:true })).status,400)
})

test('adresse d’écoute : locale par défaut, 0.0.0.0 et PORT en conteneur, refus des valeurs inconnues', async () => {
  const { listenAddress } = await import('./server.mjs')
  assert.deepEqual(listenAddress({ BCR_MEDIA_PORT: '8787' }), { port: 8787, host: '127.0.0.1' })
  assert.deepEqual(listenAddress({ PORT: '8080', BCR_MEDIA_HOST: '0.0.0.0' }), { port: 8080, host: '0.0.0.0' })
  assert.throws(() => listenAddress({}), /BCR_MEDIA_PORT/)
  assert.throws(() => listenAddress({ PORT: '8080', BCR_MEDIA_HOST: 'example.com' }), /BCR_MEDIA_HOST/)
})

test('migration 48 : réveil du traitement sans session, une passe à la fois, espacé', async()=>{
  const { service,calls,logs }=fixture({ bcr_media_claim_v1:()=>Response.json({ ok:true,items:[] }) })
  const kick=(method='POST') => service.handle(new Request('http://localhost/bcr_media_process_v1',{ method }))
  const first=await kick()
  assert.equal(first.status,200)
  assert.deepEqual(await first.json(),{ ok:true })
  const claim=calls.find(c=>c.path.endsWith('/bcr_media_claim_v1'))
  assert.equal(claim.key,env.BCR_STORAGE_SECRET)
  assert.equal(claim.body.p_limit,3)
  // Un second réveil immédiat est refusé sans nouvel appel à la base.
  const before=calls.length
  assert.equal((await kick()).status,429)
  assert.equal(calls.length,before)
  assert.equal((await kick('GET')).status,405)
  assert.ok(logs.every(l=>!JSON.stringify(l).includes('items')))
})
test('migration 48 : sur Cloud Run, la confirmation ne lance pas de traitement en arrière-plan', async()=>{
  const calls=[]
  const transport=async (input,init)=>{
    const path=new URL(new Request(input,init).url).pathname
    calls.push(path)
    return Response.json(path.endsWith('bcr_media_confirm_v1') ? { ok:true,state:'uploaded' } : { ok:true,items:[] })
  }
  const service=createMediaService({ env:{ ...env,K_SERVICE:'bcr-media' },transport })
  const response=await service.handle(new Request('http://localhost/bcr_media_confirm_v1',{ method:'POST',
    headers:{ 'content-type':'application/json',authorization:'Bearer example-user' },body:JSON.stringify({ p_media:id }) }))
  assert.equal(response.status,200)
  await service.idle()
  assert.ok(!calls.some(p=>p.endsWith('bcr_media_claim_v1')))
})
test('CORS : origines HTTPS listées seulement, aucune par défaut', async()=>{
  const site='https://photos.bcrapp.ca'
  const make=extra => createMediaService({ env:{ ...env,...extra },transport:async()=>Response.json({ ok:true }) })
  const preflight=(service,origin) => service.handle(new Request('http://localhost/bcr_photo_download_v1',
    { method:'OPTIONS',headers:{ origin } }))
  assert.equal((await preflight(make({}),site)).status,403)
  const service=make({ BCR_MEDIA_ORIGINS:site+', http://insecure.example, *' })
  const ok=await preflight(service,site)
  assert.equal(ok.status,204)
  assert.equal(ok.headers.get('access-control-allow-origin'),site)
  assert.equal((await preflight(service,'http://insecure.example')).status,403)
  const refused=await service.handle(new Request('http://localhost/bcr_photo_download_v1',{ method:'POST',
    headers:{ origin:site,'content-type':'application/json' },body:'{}' }))
  assert.equal(refused.status,401)
  assert.equal(refused.headers.get('access-control-allow-origin'),site)
  const other=await service.handle(new Request('http://localhost/bcr_photo_download_v1',{ method:'POST',
    headers:{ origin:'https://evil.example','content-type':'application/json' },body:'{}' }))
  assert.equal(other.headers.get('access-control-allow-origin'),null)
})
test('migration 50 : invité muni de sa clé, sans session, fichier rendu ; refus sinon',async()=>{
  const key='a'.repeat(64)
  const calls=[]
  let reply={ ok:true,path:id+'/source',mime:'image/jpeg',filename:'x' }
  const transport=async (input,init) => {
    const request=new Request(input,init)
    const path=new URL(request.url).pathname
    const body=await request.text()
    calls.push({ path, bearer:request.headers.get('authorization'), body })
    if (path.endsWith('/bcr_photo_guest_download_v1')) return Response.json(reply)
    if (path.endsWith('/object/bcr-originals/'+id+'/source')) return new Response(new Uint8Array([1,2,3]))
    return Response.json({ ok:false })
  }
  const service=createMediaService({ env,transport,clean:async () => Buffer.from('JPEG') })
  const ask=(body,headers={}) => service.handle(new Request('http://localhost/bcr_photo_guest_download_v1',{ method:'POST',
    headers:{ 'content-type':'application/json',...headers },body:JSON.stringify(body) }))
  const ok=await ask({ p_media:id,p_key:key })
  assert.equal(ok.status,200)
  assert.equal(ok.headers.get('content-disposition'),'attachment; filename="bcr-00000000.jpg"')
  // La base reçoit la clé avec la seule clé publiable (rôle anon), jamais la clé serveur.
  const rpc=calls.find(c=>c.path.endsWith('/bcr_photo_guest_download_v1'))
  assert.deepEqual(JSON.parse(rpc.body),{ p_media:id,p_key:key })
  assert.notEqual(rpc.bearer,'Bearer '+env.BCR_STORAGE_SECRET)
  const before=calls.length
  assert.equal((await ask({ p_media:id,p_key:'ABC' })).status,400)
  assert.equal((await ask({ p_media:id })).status,400)
  assert.equal((await ask({ p_media:id,p_key:key,p_download:true })).status,400)
  assert.equal((await ask({ p_media:id,p_key:key },{ authorization:'Basic x' })).status,401)
  assert.equal(calls.length,before)
  reply={ ok:false,code:'purchase_required',message:{ fr:'a',en:'b' } }
  assert.equal((await ask({ p_media:id,p_key:key })).status,402)
  reply={ ok:false,code:'rate_limited',message:{ fr:'a',en:'b' } }
  assert.equal((await ask({ p_media:id,p_key:key })).status,429)
})
