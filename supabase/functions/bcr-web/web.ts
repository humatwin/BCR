import { createHandler, problems, type Env } from './handler.ts'
import { plan } from './plan.ts'
const uuid=(v:unknown)=>typeof v==='string' && /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(v)
const media=new Set(['bcr_media_url_v1','bcr_photo_download_v1','bcr_photo_session_reserve_v1','bcr_media_confirm_v1'])
const connect=new Set(['bcr_stripe_status_v1','bcr_stripe_onboard_v1','bcr_photo_checkout_v1'])
const fail=(code:string,status=400)=>Response.json({ok:false,code},{status})
// service : adresse du service média Cloud Run de ce projet (vide : médias indisponibles, jamais celui d'un autre projet).
export function serveWeb(config:Env,http:typeof fetch,service:string){
  // Le retour se fait sur la même origine pour conserver la session du navigateur.
  const sites=new Map([config.publicUrl,...(config.origins??[])].map(publicUrl=>{
    const env={...config,publicUrl,origins:[publicUrl]}
    return [publicUrl,{env,handler:createHandler(env,{fetch:http,now:Date.now})}] as const
  }))
  async function route(req:Request,env:Env,handler:ReturnType<typeof createHandler>):Promise<Response>{
    if(req.method!=='POST')return fail('invalid_input',405)
    if(!env.allowedBases.includes(env.base))return fail('configuration',503)
    const name=new URL(req.url).pathname.split('/').pop()!
    const auth=req.headers.get('authorization')||''
    const member=/^Bearer eyJ[^\s]+$/i.test(auth)
    if(!member && !['bcr_web_gallery_v1','bcr_media_url_v1'].includes(name))return fail('session_required',401)
    if(Number(req.headers.get('content-length'))>8192)return fail('invalid_input',413)
    const raw=await req.text()
    if(raw.length>8192 || !req.headers.get('content-type')?.startsWith('application/json'))return fail('invalid_input')
    let body
    try{body=JSON.parse(raw)}catch{return fail('invalid_input')}
    if(!body || typeof body!=='object'||Array.isArray(body))return fail('invalid_input')
    // Relais limité aux routes média existantes. Le seul jeton transmis est celui du visiteur.
    if(media.has(name)){
      if(name==='bcr_media_url_v1' && (!uuid(body.p_media)||!['thumb','large'].includes(body.p_size)||body.p_download))return fail('invalid_input')
      if(!/^https:\/\/[a-z0-9.-]+\/$/.test(service))return fail('media_unavailable',503)
      const r=await http(service+name,{method:'POST',headers:{'Content-Type':'application/json',...member && {Authorization:auth}},
        body:raw,redirect:'error'})
      const mime=r.headers.get('content-type')||''
      if(name==='bcr_photo_download_v1' && r.ok && mime.startsWith('image/jpeg'))
        return new Response(r.body,{headers:{'Content-Type':'image/jpeg','Content-Disposition':'attachment; filename="BCR.jpg"'}})
      if(!mime.startsWith('application/json'))return fail('media_unavailable',503)
      return new Response(r.body,{status:r.status,headers:{'Content-Type':'application/json'}})
    }
    const rpc=async(fn:string,args:object,admin=true)=>{
      const key=admin?env.secret:env.publicKey
      const headers=new Headers({apikey:key,'Content-Type':'application/json'})
      if(!admin)headers.set('Authorization',auth)
      else if(key.startsWith('eyJ'))headers.set('Authorization','Bearer '+key)
      const r=await http(env.base+'/rest/v1/rpc/'+fn,{method:'POST',headers,body:JSON.stringify(args),redirect:'error'})
      if(!r.ok)throw Error(r.status===401?'session_required':'rpc')
      return r.json()
    }
    if(name==='bcr_web_gallery_v1'){
      const {p_event=null,p_photo=null,p_offset=0}=body
      if((p_event!==null&&!uuid(p_event))||(p_photo!==null&&!uuid(p_photo))||!Number.isInteger(p_offset)||p_offset<0||p_offset>10000)
        return fail('invalid_input')
      return Response.json(await rpc(name,{p_event,p_photo,p_offset}))
    }
    if(problems(env).length)return fail('configuration',503)
    if(name==='bcr_web_plan_v1'){
      const {action='read'}=body
      if(!['read','start','cancel','resume'].includes(action))return fail('invalid_input')
      const me=await rpc('bcr_stripe_account_v1',{},false)
      if(!me.ok){
        // Une personne qui a perdu son rôle peut toujours arrêter son renouvellement.
        if(!['read','cancel'].includes(action))return Response.json(me,{status:403})
        const user=await http(env.base+'/auth/v1/user',{headers:{apikey:env.publicKey,Authorization:auth}})
        if(!user.ok)return fail('session_required',401)
        me.user_id=(await user.json()).id
      }
      if(!uuid(me.user_id))return fail('session_required',401)
      if(!me.sales_open && ['start','resume'].includes(action))return fail('sales_closed',403)
      const result=await plan(env,http,rpc,me.user_id,action)
      return Response.json(result,{status:result.ok?200:409})
    }
    if(!connect.has(name))return fail('invalid_input',404)
    if(name==='bcr_photo_checkout_v1'){
      if(!uuid(body.p_media))return fail('invalid_input')
      const offer=await rpc('bcr_photo_offer_v1',{p_media:body.p_media},false)
      if(offer.purchased)return fail('already_purchased',409)
      if(offer.own)return fail('own_photo',409)
      if(!offer.for_sale)return fail('not_for_sale',409)
      if(body.price_cents!==offer.price_cents)return fail('price_changed',409)
      const seller=await rpc('bcr_web_seller_v1',{p_media:body.p_media})
      if(!uuid(seller))return fail('not_for_sale',409)
      await plan(env,http,rpc,seller)
    }
    return handler(new Request(req.url,{method:'POST',headers:{'Content-Type':'application/json',Authorization:auth},body:raw}))
  }
  return async(req:Request)=>{
    const origin=req.headers.get('origin')
    const site=sites.get(origin??config.publicUrl)
    if(!site)return fail('origin',403)
    const {env,handler}=site
    const allow=origin===env.publicUrl
    const headers=new Headers({'Cache-Control':'private, no-store','Vary':'Origin','X-Content-Type-Options':'nosniff'})
    if(allow){
      headers.set('Access-Control-Allow-Origin',env.publicUrl)
      headers.set('Access-Control-Allow-Headers','authorization, apikey, content-type, x-client-info')
      headers.set('Access-Control-Allow-Methods','POST, OPTIONS')
    }
    if(req.method==='OPTIONS')return new Response(null,{status:allow?204:403,headers})
    const r=await route(req,env,handler).catch(e=>e.message==='session_required'?fail('session_required',401):fail('payment_unavailable',503))
    for(const k of ['content-type','content-disposition'])if(r.headers.has(k))headers.set(k,r.headers.get(k)!)
    return new Response(r.body,{status:r.status,headers})
  }
}
