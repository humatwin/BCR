import test from 'node:test'
import assert from 'node:assert/strict'
import { setImmediate as tick } from 'node:timers/promises'
import { measureHandler } from './performance.mjs'

const env={ BCR_SUPABASE_URL:'https://fixture.example.invalid', BCR_METRICS_SAMPLE_RATE:'1',
  BCR_ANALYTICS_SECRET:'sb_secret_fixture' }
function probe(overrides={}) {
  const calls=[],logs=[]
  let clock=10
  const options={
    feature:'media', env, now:()=>clock+=21.5, log:v=>logs.push(v),
    transport:async (url,req)=>{
      calls.push({url,body:JSON.parse(req.body)})
      return Response.json({ok:true})
    }, ...overrides
  }
  return { calls,logs,wrap:fn=>measureHandler(fn,options) }
}
test('aucun coût réseau par défaut, refus des dimensions et secrets invalides',()=>{
  const handler=()=>new Response()
  assert.equal(probe({env:{}}).wrap(handler),handler)
  assert.throws(()=>probe({feature:'/private/user/42'}).wrap(handler))
  assert.throws(()=>probe({env:{...env,BCR_METRICS_SAMPLE_RATE:'2'}}).wrap(handler))
  assert.throws(()=>probe({env:{...env,BCR_ANALYTICS_SECRET:''}}).wrap(handler))
})
test('aucun corps, chemin ou jeton utilisateur dans les mesures',async()=>{
  const { wrap,calls }=probe()
  const request=new Request('https://test.example.invalid/private?id=123',{headers:{authorization:'Bearer user'}})
  for (const status of [200,403,500]) {
    const response=new Response('private',{status})
    assert.equal(await wrap(()=>response)(request),response)
    assert.deepEqual(calls.at(-1),{url:env.BCR_SUPABASE_URL+'/rest/v1/rpc/bcr_track_event_v1',
      body:{p_event:'performance',p_feature:'media',p_ms:22,p_failed:status>=500}})
  }
})
test('exception conservée et comptée',async()=>{
  const { wrap,calls }=probe()
  const handler=wrap(()=>{throw new Error('panne métier')})
  await assert.rejects(handler(),/panne métier/)
  assert.equal(calls[0].body.p_failed,true)
})
test('panne du collecteur sans effet sur le service ni contenu sensible',async()=>{
  const { wrap,logs }=probe({transport:async()=>{throw new Error('private')}})
  assert.equal((await wrap(()=>new Response())()).status,200)
  await tick()
  assert.deepEqual(logs,[{event:'bcr.analytics.sample_failed',feature:'media'}])
})
test('échantillonnage et plafond de quatre mesures simultanées',async()=>{
  const {wrap,calls}=probe({env:{...env,BCR_METRICS_SAMPLE_RATE:'0.1'},random:()=>0.9})
  await wrap(()=>new Response())()
  assert.equal(calls.length,0)
  let sent=0,finish
  const answer=new Promise(resolve=>{finish=resolve})
  const limited=probe({transport:async()=>{sent++;await answer;return Response.json({ok:true})}})
  const handler=limited.wrap(()=>new Response())
  for(let i=0;i<8;i++) await handler()
  assert.equal(sent,4)
  finish()
  await tick()
  await handler()
  assert.equal(sent,5)
})
