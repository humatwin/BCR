import { readPlan } from './plan.ts'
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
