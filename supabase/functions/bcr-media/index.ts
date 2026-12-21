// Service des vidéos (staging et production). Les droits viennent des RPC avec le JWT utilisateur.
// La clé serveur ne sert qu'à écrire, vérifier et signer les objets privés déjà autorisés.
import { ImageMagick, initializeImageMagick, MagickFormat } from "npm:@imagemagick/magick-wasm@0.0.37";

const base = Deno.env.get('SUPABASE_URL')!;
const keys = (name:string) => JSON.parse(Deno.env.get(name) || '{}').default;
const publicKey = keys('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY')!;
const secret = keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const maxVideo = 32 * 1024 * 1024;
const send = (data:object,status=200) => Response.json(data,{status,headers:{'Cache-Control':'private, no-store'}});
const error = (code:string,status=400) => send({ok:false,code},status);
let wasm:Promise<void> | undefined;
async function webp(jpeg:Uint8Array) {
  wasm ??= Deno.readFile(new URL('magick.wasm',import.meta.resolve('npm:@imagemagick/magick-wasm@0.0.37'))).then(initializeImageMagick);
  await wasm;
  return ImageMagick.read(jpeg, img => {
    if(img.width>640 || img.height>640) throw Error('poster');
    img.quality=78;
    return img.write(MagickFormat.WebP, bytes => bytes.slice());
  });
}
function headers(admin:boolean,auth?:string) {
  const key = admin ? secret : publicKey;
  const h=new Headers({'apikey':key,'Content-Type':'application/json'});
  if (auth) h.set('Authorization',auth);
  else if (key.startsWith('eyJ')) h.set('Authorization','Bearer '+key);
  return h;
}
async function rpc(name:string,params:object,auth?:string,admin=false) {
  const r=await fetch(base+'/rest/v1/rpc/'+name,{method:'POST',headers:headers(admin,auth),body:JSON.stringify(params)});
  if (!r.ok) throw Error('rpc:'+name+':'+r.status);
  return await r.json();
}
async function store(path:string, body:Uint8Array|string, type:string, method='POST') {
  const h=headers(true); h.set('Content-Type',type);
  const r=await fetch(base+'/storage/v1/object/'+path,{method,headers:h,body});
  if(!r.ok) throw Error('storage:'+r.status);
  return await r.json();
}
async function remove(clip:string,auth:string) {
  const deleted=await rpc('bcr_admin_video_clip_delete_v1',{p_clip:clip,p_confirm:true},auth);
  if(!deleted.ok) return deleted;
  await store('bcr-clips',JSON.stringify({prefixes:[clip+'/clip.mp4',clip+'/poster.webp']}),'application/json','DELETE');
  return await rpc('bcr_video_clip_purge_v1',{p_clip:clip},undefined,true);
}
// Valider le conteneur MP4 et sa durée à partir de mvhd, sans se fier à une valeur client.
function duration(bytes:Uint8Array):number {
  const v=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
  function find(start:number,end:number,key:number){
    for(let p=start; p+8<=end;){
      // AVFoundation utilise aussi les boîtes ISO BMFF à taille étendue pour mdat.
      const size=v.getUint32(p);
      const header=size===1?16:8;
      if(p+header>end) break;
      const n=size===1?Number(v.getBigUint64(p+8)):(size===0?end-p:size);
      if(!Number.isSafeInteger(n)||n<header||p+n>end) break;
      if(v.getUint32(p+4)===key) return [p+header,p+n];
      p+=n;
    }
    throw Error('mp4');
  }
  if(v.getUint32(4)!==0x66747970) throw Error('ftyp');
  const [a,b]=find(0,v.byteLength,0x6d6f6f76);
  const [p,end]=find(a,b,0x6d766864);
  find(a,b,0x7472616b);
  find(0,v.byteLength,0x6d646174);
  const wide=v.getUint8(p)===1, q=p+(wide?20:12);
  if(q+(wide?12:8)>end) throw Error('mvhd');
  return Math.round(1000*(wide?Number(v.getBigUint64(q+4)):v.getUint32(q+4))/v.getUint32(q));
}
async function upload(req:Request,auth:string,size:number) {
  const event=req.headers.get('x-bcr-event')||'';
  const count=Number(req.headers.get('x-bcr-poster'));
  if(!uuid.test(event)||!Number.isSafeInteger(count)||count<64||count>300000||size<=count||size>maxVideo+count) return error('invalid_input');
  const check=await rpc('bcr_admin_video_recordings_v1',{p_limit:1},auth);
  if(!check.ok) return send(check,403);
  const data=new Uint8Array(await req.arrayBuffer());
  if(data.length!==size || data[0]!==255 || data[1]!==216 || data[count-2]!==255 || data[count-1]!==217) return error('invalid_input');
  const mp4=data.subarray(count);
  let ms;
  try { ms=duration(mp4); } catch { return error('invalid_video'); }
  if(!Number.isSafeInteger(ms)||ms<5000||ms>60000) return error('clip_length');
  const poster=await webp(data.slice(0,count));
  const recording=await rpc('bcr_video_recording_v1',{p_event:event,p_container:'mp4',p_duration_ms:ms},auth);
  if(!recording.ok) return send(recording,400);
  const id=recording.recording_id;
  if(!uuid.test(id)) throw Error('recording');
  let clip:string|undefined;
  let ready=false;
  try {
    const queued=await rpc('bcr_video_clip_v1',{p_recording:id,p_start_ms:0,p_end_ms:ms},auth);
    if(!queued.ok) return send(queued,400);
    if(!uuid.test(queued.clip_id)) throw Error('clip');
    clip=queued.clip_id;
    await store('bcr-clips/'+clip+'/poster.webp',poster,'image/webp');
    await store('bcr-clips/'+clip+'/clip.mp4',mp4,'video/mp4');
    const result=await rpc('bcr_video_ready_v1',{p_clip:clip},undefined,true);
    if(!result.ok) return send(result,400);
    ready=true;
    return send({ok:true,clip_id:clip});
  } finally {
    if(clip && !ready) await remove(clip,auth).catch(()=>console.warn('cleanup_pending'));
    await rpc('bcr_video_recording_close_v1',{p_recording:id},auth).catch(()=>console.warn('close_pending'));
  }
}
async function handle(req:Request):Promise<Response> {
  const name=new URL(req.url).pathname.split('/').pop();
  const size=Number(req.headers.get('content-length'));
  if(!['https://tfhofsevbgrdeypryuqk.supabase.co','https://lzqcugneykyvfzttbjdm.supabase.co'].includes(base)||!publicKey||!secret) return error('configuration',503);
  if(req.method!=='POST'||!Number.isSafeInteger(size)||size<1) return error('invalid_input');
  const auth=req.headers.get('authorization')||'';
  const guest=name==='bcr_highlight_url_v1';
  if(!guest && !/^Bearer eyJ[^\s]+$/i.test(auth)) return error('session_required',401);
  try {
    if(name==='bcr_admin_video_import_v1') return await upload(req,auth,size);
    if(size>2048||!['bcr_highlight_url_v1','bcr_video_url_v1','bcr_admin_video_remove_v1'].includes(name??'')) return error('invalid_input');
    const {p_clip,p_part='clip',p_confirm}=await req.json();
    if(typeof p_clip!=='string'||!uuid.test(p_clip)||!['clip','poster'].includes(p_part)) return error('invalid_input');
    if(name==='bcr_admin_video_remove_v1') {
      if(p_confirm!==true) return error('confirm_deletion');
      return send(await remove(p_clip,auth));
    }
    const result=await rpc(guest?'bcr_highlight_access_v1':'bcr_video_clip_access_v1',{p_clip,p_part},guest?undefined:auth);
    if(!result.ok) return send(result,guest?404:403);
    const path=p_clip+(p_part==='clip'?'/clip.mp4':'/poster.webp');
    if(result.bucket!=='bcr-clips'||result.path!==path||result.ttl!==60) throw Error('path');
    const signed=await store('sign/bcr-clips/'+path,JSON.stringify({expiresIn:60}),'application/json');
    if(!signed.signedURL?.startsWith('/object/sign/bcr-clips/'+path+'?')) throw Error('signature');
    return send({ok:true,url:base+'/storage/v1'+signed.signedURL,expires_in:60});
  } catch(e) {
    const reason=String(e?.message??'');
    if(reason.endsWith(':401')) return error('session_required',401);
    console.warn(/^(rpc:[a-z0-9_]+|storage):[0-9]+$/.test(reason)?reason:'processing_error');
    return error('media_unavailable',503);
  }
}
// Site web admin (navigateur) : CORS limité au site Cloudflare (bcr.makebettertrade.workers.dev), à localhost et aux origines de BCR_ADMIN_ORIGINS (séparées par des virgules),
// plus le serveur de développement local. Les droits restent ceux du JWT, vérifiés par les RPC.
const origins=new Set(['http://localhost:5173','https://bcr.makebettertrade.workers.dev',...(Deno.env.get('BCR_ADMIN_ORIGINS')||'').split(',').map(o=>o.trim())
  .filter(o=>/^https:\/\/[a-z0-9.-]+$/.test(o))]);
function cors(origin:string):Record<string,string>|null {
  if(!origins.has(origin)) return null;
  return {'Access-Control-Allow-Origin':origin,'Vary':'Origin','Access-Control-Allow-Methods':'POST, OPTIONS',
    'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info, x-bcr-event, x-bcr-poster',
    'Access-Control-Max-Age':'600'};
}
Deno.serve(async req=>{
  const allow=cors(req.headers.get('origin')||'');
  if(req.method==='OPTIONS') return new Response(null,{status:allow?204:403,headers:allow??{}});
  const res=await handle(req);
  if(allow) for(const [k,v] of Object.entries(allow)) res.headers.set(k,v);
  return res;
});
