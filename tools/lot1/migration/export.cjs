const fs=require('node:fs'),assert=require('node:assert/strict'),db=new(require('node:sqlite').DatabaseSync)(process.argv[2],{readOnly:true})
const q=s=>db.prepare(s).all(),ids=new Map(q('select j.*,cle_interne from joueurs_actifs j join registre_bcr using(id_bcr) order by j.id_bcr').map(r=>[r.id_bcr,[r.id_bcr,r.nom_exemple,JSON.stringify(r),[]]]))
let n=0
for(let r of q('select * from liens_actifs where id_bcr is not null order by date,id_tournoi,ligne,cote,position')){
const {id_bcr,id_tournoi,date,ligne,cote,position,nom,cle_locale,membre_propose,methode,nature}=r
ids.get(id_bcr)[3].push([id_tournoi,date,ligne,cote,position,nom,cle_locale,membre_propose,methode,nature]);n++}
const csv=rows=>rows.map(row=>row.map(x=>'"'+String(x??'').replaceAll('"','""')+'"').join(',')).join('\n')
let profiles=q('select * from joueurs_actifs order by matchs_observes desc,id_bcr')
assert.equal(fs.readFileSync(process.argv[3],'utf8').trimEnd(),csv([Object.keys(profiles[0]),...profiles.map(Object.values)]))
let rows=[...ids.values()].map(([id,nom,p,a])=>[id,nom,p,JSON.stringify(a)])
fs.writeFileSync(__dirname+'/lot.csv','id_bcr,nom,profil,activites\n'+csv(rows)+'\n')
console.log(ids.size,n)
