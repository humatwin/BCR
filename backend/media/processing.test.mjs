import test from 'node:test'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import sharp from 'sharp'
import { renderVariants, markLayer, Rejection, WatermarkUnavailable, LIMITS } from './processing.mjs'
import { createMediaService } from './media.mjs'

// Images réelles générées en mémoire. Aucun fichier, aucun réseau.
const grey = { r:128, g:128, b:128 }
const image = (width,height,options={}) => sharp({ create:{ width,height,channels:options.alpha ? 4 : 3,
  background:options.alpha ? { ...grey, alpha:0.5 } : grey } })
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
// Écart type d'une zone : nul sur un aplat gris, positif là où le badge est dessiné.
async function spread(bytes,region) {
  // stats() lit l'entrée : extraire d'abord la zone dans un tampon.
  const zone = await sharp(bytes).extract(region).png().toBuffer()
  const stats = await sharp(zone).stats()
  return Math.max(...stats.channels.slice(0,3).map(c=>c.stdev))
}

test('photo de photographe : redressée, métadonnées retirées, logo en bas à droite, deux tailles',async()=>{
  // 3000×2000 avec orientation EXIF 6 (rotation de 90°), fabricant, modèle et profil ICC.
  const original = await image(3000,2000).withExif({ IFD0:{ Make:'Fabricant', Model:'Modèle', Copyright:'Privé' } })
    .withMetadata({ orientation:6, icc:'p3' }).jpeg().toBuffer()
  const input = await sharp(original).metadata()
  assert.equal(input.orientation,6)
  assert.ok(input.exif && input.icc)
  const { main,thumb } = await renderVariants(original,{ use:'portfolio',mime:'image/jpeg',sha256:sha(original) })
  for (const [bytes,side] of [[main,LIMITS.large],[thumb,LIMITS.thumb]]) {
    const meta = await sharp(bytes).metadata()
    assert.equal(meta.format,'webp')
    assert.equal(meta.height,side)                       // portrait après redressement
    assert.equal(meta.width,Math.round(side*2000/3000))
    assert.equal(meta.exif,undefined)
    assert.equal(meta.xmp,undefined)
    assert.equal(meta.icc,undefined)
    assert.equal(meta.orientation,undefined)
    assert.ok(bytes.length <= LIMITS.maxOutput)
    const corner = Math.round(meta.width*0.3)
    const zone = { left:meta.width-corner,top:meta.height-corner,width:corner,height:corner }
    assert.ok(await spread(bytes,zone) > 5,'logo')
    // Logo rouge (2026-12-21) : sur un fond gris, le rouge domine nettement là où le logo est dessiné.
    const { data } = await sharp(bytes).extract(zone).raw().toBuffer({ resolveWithObject:true })
    let red = 0
    for (let i=0;i<data.length;i+=3) red = Math.max(red,data[i]-data[i+1])
    assert.ok(red > 100,'logo rouge')
    assert.ok(await spread(bytes,{ left:0,top:0,width:corner,height:corner }) < 2,'reste de la photo intact')
  }
})

test('petite image non agrandie, PNG transparent accepté',async()=>{
  const png = await image(600,400,{ alpha:true }).png().toBuffer()
  const { main,thumb } = await renderVariants(png,{ use:'player',mime:'image/png' })
  assert.equal((await sharp(main).metadata()).width,600)
  assert.equal((await sharp(thumb).metadata()).width,480)
})

test('avatar carré et couverture sans badge',async()=>{
  const jpeg = await image(1200,800).jpeg().toBuffer()
  const avatar = await renderVariants(jpeg,{ use:'avatar',mime:'image/jpeg' })
  const meta = await sharp(avatar.main).metadata()
  assert.deepEqual([meta.width,meta.height,meta.format],[512,512,'webp'])
  assert.ok(await spread(avatar.main,{ left:0,top:0,width:512,height:512 }) < 2)
  assert.equal(avatar.thumb,undefined)
  const cover = await renderVariants(jpeg,{ use:'cover',mime:'image/jpeg' })
  assert.deepEqual([(await sharp(cover.main).metadata()).width,(await sharp(cover.main).metadata()).height],[1200,800])
})

test('refus : empreinte, format, fichier illisible ou tronqué, taille, animation',async()=>{
  const jpeg = await image(400,300).jpeg().toBuffer()
  const png = await image(400,300).png().toBuffer()
  const cases = [
    [jpeg,{ mime:'image/jpeg',sha256:'0'.repeat(64) },'hash_mismatch'],
    [png,{ mime:'image/jpeg' },'format_mismatch'],
    [await image(400,300).gif().toBuffer(),{ mime:'image/png' },'format_mismatch'],
    [Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400"/>'),{ mime:'image/png' },'format_mismatch'],
    [Buffer.from('pas une image'),{ mime:'image/jpeg' },'not_an_image'],
    [jpeg.subarray(0,Math.floor(jpeg.length/2)),{ mime:'image/jpeg' },'not_an_image'],
    [await image(99,400).jpeg().toBuffer(),{ mime:'image/jpeg' },'too_small'],
    [await sharp({ create:{ width:7100,height:7100,channels:3,background:grey } }).png({ compressionLevel:1 }).toBuffer(),
      { mime:'image/png' },'too_large'],
    // Deux images différentes : l'encodeur fusionnerait deux images identiques.
    [await sharp([await image(200,200).png().toBuffer(),
      await sharp({ create:{ width:200,height:200,channels:3,background:'red' } }).png().toBuffer()],{ join:{ animated:true } }).webp().toBuffer(),
      { mime:'image/webp' },'animated']
  ]
  for (const [bytes,job,code] of cases) {
    await assert.rejects(renderVariants(bytes,{ use:'portfolio',...job }),
      error => error instanceof Rejection && error.code===code, code)
  }
})

// ---- Service : file de traitement simulée, SDK réel, aucun réseau.
const id='00000000-0000-4000-a000-000000000009'
const env={ BCR_SUPABASE_URL:'https://test.example.invalid', BCR_PUBLISHABLE_KEY:'sb_publishable_fixture',
  BCR_STORAGE_SECRET:'sb_secret_fixture' }
const job = (over={}) => ({ id,use:'portfolio',mime:'image/jpeg',bytes:1,credit:null,attempt:1,sha256:null,
  original:id+'/source',preview:id+'/watermarked',thumb:id+'/thumb',...over })

function worker({ items, original, overrides={}, render }) {
  const calls=[], logs=[]
  let claimed=false
  const transport=async (input,init) => {
    const request=new Request(input,init)
    const url=new URL(request.url), path=url.pathname
    const name=path.split('/').at(-1)
    const raw=Buffer.from(await request.arrayBuffer())
    let body=null
    try { body=JSON.parse(raw.toString('utf8') || '{}') } catch { body={ bytes:raw.length } }
    calls.push({ method:request.method, path, body, key:request.headers.get('apikey') })
    for (const [match,reply] of Object.entries(overrides)) if (path.includes(match)) return reply(request,body)
    if (name==='bcr_media_claim_v1') {
      const result={ ok:true, items:claimed ? [] : items }
      claimed=true
      return Response.json(result)
    }
    if (request.method==='GET' && path.startsWith('/storage/v1/object/bcr-originals/'))
      return new Response(original,{ headers:{ 'content-type':'image/jpeg' } })
    if (request.method==='POST' && path.startsWith('/storage/v1/object/bcr-previews/')) return Response.json({ Key:path })
    if (request.method==='DELETE') return Response.json([])
    return Response.json({ ok:true, state:'ready' })
  }
  const service=createMediaService({ env,transport,log:entry=>logs.push(entry),processInline:false,...(render ? { render } : {}) })
  return { calls,logs,service }
}

test('traitement : téléchargement privé, deux versions déposées puis attestées',async()=>{
  const original = await image(800,600).jpeg().toBuffer()
  const { calls,logs,service } = worker({ items:[job({ sha256:sha(original) })], original })
  assert.deepEqual(await service.process(),{ claimed:1,ready:1,rejected:0,failed:0 })
  const uploads = calls.filter(c=>c.method==='POST' && c.path.includes('/bcr-previews/'))
  assert.deepEqual(uploads.map(c=>c.path),['/storage/v1/object/bcr-previews/'+id+'/watermarked','/storage/v1/object/bcr-previews/'+id+'/thumb'])
  assert.ok(uploads.every(c=>c.key===env.BCR_STORAGE_SECRET && c.body.bytes>0))
  const ready = calls.find(c=>c.path.endsWith('/bcr_media_ready_v1'))
  assert.deepEqual(ready.body,{ p_media:id,p_variant:'watermarked' })
  // L'original n'est jamais réécrit ni copié ailleurs.
  assert.equal(calls.filter(c=>c.path.includes('bcr-originals') && c.method!=='GET').length,0)
  assert.doesNotMatch(JSON.stringify(logs),/00000000|fixture/)
})

test('refus : fichiers retirés avant de signaler la raison',async()=>{
  const { calls,service } = worker({ items:[job()], original:Buffer.from('pas une image') })
  assert.deepEqual(await service.process(),{ claimed:1,ready:0,rejected:1,failed:0 })
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),
    [[id+'/watermarked',id+'/thumb'],[id+'/source']])
  const reject = calls.find(c=>c.path.endsWith('/bcr_media_reject_v1'))
  assert.deepEqual(reject.body,{ p_media:id,p_code:'not_an_image' })
  assert.ok(calls.indexOf(reject) > calls.findLastIndex(c=>c.method==='DELETE'))
})

test('échecs passagers : stockage ou logo indisponible, sans refus ni publication',async()=>{
  const original = await image(800,600).jpeg().toBuffer()
  const scenarios = [
    [{ items:[job()], original, overrides:{ '/object/bcr-originals/':()=>Response.json({ message:'busy' },{ status:503 }) } },'storage_unavailable'],
    [{ items:[job()], original, overrides:{ '/object/bcr-previews/':()=>Response.json({ message:'busy' },{ status:500 }) } },'storage_unavailable']
  ]
  for (const [setup,code] of scenarios) {
    const { calls,service } = worker(setup)
    assert.equal((await service.process()).failed,1)
    assert.deepEqual(calls.find(c=>c.path.endsWith('/bcr_media_fail_v1')).body,{ p_media:id,p_code:code })
    assert.equal(calls.some(c=>/bcr_media_(ready|reject)_v1$/.test(c.path)),false)
  }
  // Logo inutilisable : simulé par injection, jamais de diffusion sans logo.
  const { calls,service } = worker({ items:[job()], original, render:async()=>{ throw new WatermarkUnavailable() } })
  assert.equal((await service.process()).failed,1)
  assert.deepEqual(calls.find(c=>c.path.endsWith('/bcr_media_fail_v1')).body,{ p_media:id,p_code:'watermark_unavailable' })
  assert.equal(calls.some(c=>c.method==='POST' && c.path.includes('/bcr-previews/')),false)
})

test('original absent : refus upload_missing',async()=>{
  const { calls,service } = worker({ items:[job({ use:'avatar',preview:id+'/avatar',thumb:null })], original:Buffer.alloc(0),
    overrides:{ '/object/bcr-originals/':(request)=>request.method==='GET' ?
      Response.json({ statusCode:'404',error:'not_found',message:'Object not found' },{ status:400 }) : Response.json([]) } })
  assert.equal((await service.process()).rejected,1)
  assert.deepEqual(calls.find(c=>c.path.endsWith('/bcr_media_reject_v1')).body,{ p_media:id,p_code:'upload_missing' })
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),[[id+'/avatar'],[id+'/source']])
})

test('tâche incohérente ignorée sans toucher au stockage',async()=>{
  const { calls,service } = worker({ items:[job({ preview:'../autre' }),job({ use:'avatar',thumb:id+'/thumb',preview:id+'/avatar' })],
    original:Buffer.alloc(1) })
  assert.deepEqual(await service.process(),{ claimed:2,ready:0,rejected:0,failed:2 })
  assert.equal(calls.filter(c=>c.path.includes('/storage/')).length,0)
})

test('photo supprimée pendant le traitement : versions retirées, aucune orpheline',async()=>{
  const original = await image(800,600).jpeg().toBuffer()
  const { calls,service } = worker({ items:[job()], original,
    overrides:{ 'bcr_media_ready_v1':()=>Response.json({ ok:false,code:'invalid_input' }),
      'bcr_media_fail_v1':()=>Response.json({ ok:false,code:'role_denied' }) } })
  assert.equal((await service.process()).failed,1)
  assert.deepEqual(calls.filter(c=>c.method==='DELETE').map(c=>c.body.prefixes),[[id+'/watermarked',id+'/thumb']])
  assert.ok(calls.findIndex(c=>c.method==='DELETE') > calls.findIndex(c=>c.path.endsWith('/bcr_media_ready_v1')))
})

// Migration 47 : version achetée sans logo.
test('photo achetée : pleine définition, sans logo, redressée, sans métadonnées',async()=>{
  const { renderClean } = await import('./processing.mjs')
  const original = await image(3000,2000).withExif({ IFD0:{ Make:'Fabricant', Model:'Modèle' } })
    .withMetadata({ orientation:6, icc:'p3' }).jpeg().toBuffer()
  const bytes = await renderClean(original)
  const meta = await sharp(bytes).metadata()
  assert.equal(meta.format,'jpeg')
  assert.deepEqual([meta.width,meta.height],[2000,3000])
  assert.equal(meta.exif,undefined)
  assert.equal(meta.icc,undefined)
  assert.equal(meta.orientation,undefined)
  // Aplat gris intact dans le coin où se trouverait le logo.
  assert.ok(await spread(bytes,{ left:1700,top:2700,width:280,height:280 }) < 2)
})

test('vidéos : logo blanc inchangé, sans couleur',async()=>{
  const { data,info } = await sharp(await markLayer(1280,720)).raw().toBuffer({ resolveWithObject:true })
  assert.equal(info.channels,4)
  let drawn = 0, drift = 0
  for (let i=0;i<data.length;i+=4) if (data[i+3] > 60) {
    drawn++; drift = Math.max(drift,Math.abs(data[i]-data[i+1]),Math.abs(data[i+1]-data[i+2]))
  }
  assert.ok(drawn > 100,'logo présent')
  assert.ok(drift <= 6,'aucune couleur')
})
