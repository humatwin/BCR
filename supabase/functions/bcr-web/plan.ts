import { STRIPE_VERSION, type Env } from './handler.ts'

type Call = (route: string, params: object) => Promise<any>
export const price = 900
// live : mode de la clé Stripe du projet. Une session ou un abonnement de l'autre mode est refusé.
export function readPlan(session:any, user:string, now:number, live=false) {
  if(session.livemode!==live || session.mode!=='subscription' || session.client_reference_id!==user) throw Error('session')
  const sub=session.subscription, line=sub?.items?.data?.[0], bill=sub?.latest_invoice
  const until=line?.current_period_end ?? sub?.current_period_end
  if(sub && (sub.livemode!==live || sub.metadata?.bcr_user!==user || sub.metadata?.product!=='bcr_photo_monthly'
    || sub.items.data.length!==1 || line?.price?.unit_amount!==price || line.price.currency!=='cad'
    || line.quantity!==1 || line.price.recurring?.interval!=='month' || line.price.recurring.interval_count!==1)) throw Error('plan')
  const active=!!(session.status==='complete' && sub?.status==='active' && bill?.status==='paid' &&
    bill.amount_paid>=price && bill.currency==='cad' && Number.isSafeInteger(until) && until*1000>now)
  return {active, paid_until:active?new Date(until*1000).toISOString():null,
    ending:!!sub?.cancel_at_period_end, manageable:!!sub && !['canceled','incomplete_expired'].includes(sub.status),
    state:sub?.status || session.status}
}

// Une session par photographe. Aucun identifiant de client, prix ou droit accepté du navigateur.
export async function plan(env: Env, http:typeof fetch, call:Call, user:string, action='read'){
  const live=/^(sk|rk)_live_/.test(env.stripeKey)
  async function stripe(path:string, data?:Record<string,string>, key?:string) {
    const r=await http('https://api.stripe.com/v1/'+path,{method:data?'POST':'GET',
      headers:{Authorization:'Bearer '+env.stripeKey,'Stripe-Version':STRIPE_VERSION,
        ...data && {'Content-Type':'application/x-www-form-urlencoded'}, ...key && {'Idempotency-Key':key}},
      body:data?new URLSearchParams(data):undefined, redirect:'error'})
    if(!r.ok)throw Error('stripe')
    return await r.json()
  }
  const row=await call('bcr_web_plan_v1',{p_user:user})
  const save=async(checkout:string,until:string|null)=>{
    const result=await call('bcr_web_plan_v1',{p_user:user,p_checkout:checkout,p_revision:row.revision,p_until:until})
    if(!result.ok)throw Error('retry')
  }
  const summary={ok:true,monthly_cents:price,reduced_percent:6}
  if(row.checkout){
    const s=await stripe('checkout/sessions/'+row.checkout+'?expand[]=subscription.latest_invoice')
    let info=readPlan(s,user,Date.now(),live)
    if(info.manageable && (action==='cancel'||action==='resume')){
      const id=s.subscription.id
      if(!/^sub_[a-zA-Z0-9]+$/.test(id))throw Error('subscription')
      s.subscription=await stripe('subscriptions/'+id,{cancel_at_period_end:String(action==='cancel'),'expand[]':'latest_invoice'})
      info=readPlan(s,user,Date.now(),live)
    }
    if(action!=='start'||info.manageable) {
      if(Date.parse(row.paid_until||'')!==Date.parse(info.paid_until||'') && (row.paid_until||info.paid_until))
        await save(row.checkout,info.paid_until)
      return {...summary,...info}
    }
    if(s.status==='open' && s.url)return {...summary,url:s.url}
    if(s.status!=='expired' && !['canceled','incomplete_expired'].includes(info.state))throw Error('pending')
  }
  if(action!=='start')return {...summary,active:false,manageable:false,state:'none'}
  // Taux manuels de la province du photographe (migration 56) ; liste vide tant que les taxes sont désactivées.
  const tax=await call('bcr_web_tax_v1',{p_user:user})
  if(!tax.ok)return tax
  const rates:string[]=tax.rates
  if(!rates.every(id=>/^txr_[a-zA-Z0-9]+$/.test(id)))throw Error('tax')
  const back=env.publicUrl+'/photographe'
  const session=await stripe('checkout/sessions',{
    mode:'subscription',client_reference_id:user,'payment_method_types[0]':'card',
    'line_items[0][quantity]':'1','line_items[0][price_data][unit_amount]':String(price),
    'line_items[0][price_data][currency]':'cad','line_items[0][price_data][recurring][interval]':'month',
    'line_items[0][price_data][product_data][name]':'BCR Photos · Photographe',
    'subscription_data[metadata][bcr_user]':user,'subscription_data[metadata][product]':'bcr_photo_monthly',
    ...Object.fromEntries(rates.map((id,i)=>[`subscription_data[default_tax_rates][${i}]`,id])),
    success_url:back+'?abonnement=retour',cancel_url:back+'?abonnement=annule'
  },['bcr-monthly',user,row.revision,...rates].join('-'))
  if(session.livemode!==live || !(live?/^cs_live_[a-zA-Z0-9]+$/:/^cs_test_[a-zA-Z0-9]+$/).test(session.id) || !session.url)throw Error('checkout')
  await save(session.id,null)
  return {...summary,url:session.url}
}
