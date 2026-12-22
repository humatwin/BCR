import { plan, readPlan } from './plan.ts'
import { serveWeb } from './web.ts'
const s=(live:boolean)=>({livemode:live,mode:'subscription',client_reference_id:'u',status:'open'})
Deno.test('mode', ()=>{
  readPlan(s(true),'u',0,true); readPlan(s(false),'u',0,false)
  let e=0; try{readPlan(s(false),'u',0,true)}catch{e++}; try{readPlan(s(true),'u',0,false)}catch{e++}
  if(e!==2) throw Error('mode mismatch accepted')
})
Deno.test('media sans service', async ()=>{
  const env:any={base:'https://lzqcugneykyvfzttbjdm.supabase.co',publicKey:'p',secret:'s',stripeKey:'',webhookSecrets:[],
    allowedBases:['https://lzqcugneykyvfzttbjdm.supabase.co'],liveBase:'https://lzqcugneykyvfzttbjdm.supabase.co',publicUrl:'https://bcrapp.ca',origins:[]}
  let called=0
  const h=serveWeb(env,(async()=>{called++;return new Response('{}')}) as any,'')
  const r=await h(new Request('https://x/bcr-web/bcr_media_url_v1',{method:'POST',headers:{origin:'https://bcrapp.ca','content-type':'application/json'},
    body:JSON.stringify({p_media:'00000000-0000-0000-0000-000000000000',p_size:'thumb'})}))
  if(r.status!==503||called) throw Error('service vide doit refuser '+r.status)
  const o=await h(new Request('https://x/bcr-web/bcr_web_gallery_v1',{method:'POST',headers:{origin:'https://evil.com'}}))
  if(o.status!==403) throw Error('origin')
})
// Abonnement Pro et taxes (migration 56) : Stripe et Supabase simulés.
async function start(tax:any){
  let sent:URLSearchParams|undefined, key=''
  const http=(async(_u:string,init:any)=>{sent=init.body;key=init.headers['Idempotency-Key']
    return Response.json({livemode:false,id:'cs_test_abc',url:'https://checkout.stripe.com/c/x'})}) as any
  const call=async(fn:string,p:any)=>fn==='bcr_web_tax_v1'?tax:p.p_checkout?{ok:true}:{ok:true,checkout:null,revision:0}
  const result=await plan({stripeKey:'sk_test_x',publicUrl:'https://bcrapp.ca'} as any,http,call,'u','start')
  return {result,sent,key}
}
Deno.test('abonnement sans taxes : demande inchangée', async ()=>{
  const {sent,key,result}=await start({ok:true,rates:[]})
  if(!result.url||key!=='bcr-monthly-u-0'||sent!.get('line_items[0][price_data][unit_amount]')!=='900') throw Error('demande')
  if([...sent!.keys()].some(k=>k.includes('tax'))) throw Error('taxe envoyée')
})
Deno.test('abonnement taxé : taux ajoutés, prix de 9 $ inchangé, jamais Stripe Tax', async ()=>{
  const {sent}=await start({ok:true,rates:['txr_gst','txr_qst']})
  if(sent!.get('subscription_data[default_tax_rates][0]')!=='txr_gst'||sent!.get('subscription_data[default_tax_rates][1]')!=='txr_qst'
    ||sent!.get('line_items[0][price_data][unit_amount]')!=='900'||[...sent!.keys()].some(k=>k.includes('automatic_tax'))) throw Error('taux')
})
Deno.test('province manquante : aucun appel à Stripe', async ()=>{
  const {sent,result}=await start({ok:false,code:'tax_province_required'})
  if(sent||result.code!=='tax_province_required') throw Error('abonnement sans province')
})
