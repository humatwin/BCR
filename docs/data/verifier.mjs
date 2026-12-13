import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const read = name => readFileSync(new URL(name,import.meta.url),'utf8');
const db = new DatabaseSync(':memory:');
db.exec('pragma foreign_keys=on;'+read('modele.sql'));
console.log('Schéma OK');
const run = (sql,...args)=>db.prepare(sql).run(...args);
const scalar = sql=>Object.values(db.prepare(sql).get())[0];
let checks=0;
function eq(actual,expected){assert.deepEqual(actual,expected); checks++}
function reject(sql,reason){assert.throws(()=>db.exec(sql),reason); checks++}
const fk=/FOREIGN KEY constraint failed/, unique=/UNIQUE constraint failed/, check=/CHECK constraint failed/;
const fixture=JSON.parse(read('sherbrooke-2026.json'));
const source="insert into source_record values(1,'TS','tournament','demo','https://example.org','hash','2026-12-13T12:00:00Z','v1')";
db.exec(source);
reject(source.replace('values(1','values(2'),unique);
db.exec(`
insert into player values(1,'Léa Test'),(2,'Lea Test'),(3,'Sam Test'),(4,'Lou Test');
insert into player_alias values(1,'Léa Test','lea test',1),(2,'Lea Test','lea test',1);
insert into identity_link values(1,'BQ','QC00001',1,1,'confirmed','2026-12-13'),(2,'BQ','QC00001',2,1,'candidate',null);
insert into subject values(1,1,1,null),(2,1,2,null),(3,2,1,2),(4,2,3,4),(5,2,1,3);
insert into tournament values(1,'ABC 1','Sherbrooke','America/Toronto','2026-09-12','2026-09-13');
insert into tournament_ref values('BQ','local',1,'Invitation de Sherbrooke','invitation de sherbrooke',1),
 ('TS','national',1,'ABC 1','abc 1',1);
`);
eq(scalar("select count(*) from player_alias where normalized='lea test'"),2);
eq(scalar('select count(distinct tournament_id) from tournament_ref'),1);
reject("update identity_link set status='confirmed',decided_at='2026-12-13' where id=2",unique);
reject('insert into subject values(6,2,2,1)',check);
reject('insert into subject values(6,2,2,2)',check);
reject('insert into subject values(6,2,1,2)',unique);
reject('insert into subject values(6,2,1,null)',check);
reject('insert into subject values(6,1,77,null)',fk);
// Seuls les codes et nombres par épreuve sont réels. Identifiants, tirages et joueurs sont synthétiques.
const codes={SM:'MS',SD:'WS',DM:'MD',DD:'WD',MX:'XD'};
function ingest(){
  for(const [i,[code,n]] of fixture.rows.entries()){
    const d=codes[code.slice(0,2)];
    run('insert into event values(?,1,?,?,?,?,null,?,1) on conflict(tournament_id,external_id) do nothing',
      i+1,code,code,d,code.slice(2),d.endsWith('S')?1:2);
    for(let j=1;j<=n;j++)run("insert into draw values(?,?,?,?,?,'demo',null,1) on conflict(event_id,external_id) do nothing",
      100*(i+1)+j,i+1,String(j),'Test '+j,j===1?'Playoff':'Groupe');
  }
}
ingest(); ingest();
eq(scalar('select count(*) from event'),15);
eq(scalar('select count(*) from draw'),121);
eq(fixture.rows.reduce((s,r)=>s+r[2],0),451);
eq([fixture.reported.entries,fixture.reported.players],[274,270]);
db.exec(`
insert into entry values(1,3,3,2,1),(2,3,4,2,1),(3,3,5,2,1),(4,1,1,1,1);
insert into placement values(301,3,1,null,null,1),(302,3,1,null,null,1),(301,3,2,null,null,1),(301,3,3,null,null,1);
insert into fixture values(1,301,'final','Finale');
`);
eq(scalar('select count(distinct entry_id) from placement where entry_id=1'),1);
eq(scalar('select count(*) from placement where entry_id=1'),2);
reject('insert into entry values(7,3,3,2,1)',unique);
reject('insert into entry values(7,3,1,1,1)',fk);
reject('insert into placement values(301,3,4,null,null,1)',fk);
function version(n,state,winner,b=2){
 return "insert into match_version values(1,"+n+",301,1,"+b+",'T"+n+"',null,'Followed by','"+state+"',"+(winner?"'"+winner+"'":"null")+",1)";
}
const current=()=>scalar('select revision from current_match where fixture_id=1');
db.exec(version(1,'scheduled')); db.exec(version(2,'scheduled'));
eq(scalar('select court from current_match'),'T2');
reject(version(3,'finished',null),check);
reject(version(3,'finished','A',1),check);
reject(version(3,'playing',null,4),fk);
db.exec(version(3,'finished','A'));
db.exec('insert into game values(1,3,1,15,13),(1,3,2,13,15),(1,3,3,17,15)');
eq(current(),3);
reject('insert into game values(1,3,4,-1,0)',check);
reject('insert into game values(1,3,1,15,13)',unique);
db.exec(version(4,'finished','B'));
db.exec('insert into game values(1,4,1,15,9),(1,4,2,15,10)');
eq(current(),3);
db.exec(version(5,'retired','B'));
db.exec('insert into game values(1,5,1,7,3)');
eq(current(),5);
db.exec(version(6,'walkover','A'));
eq(current(),6);
db.exec('insert into game values(1,6,1,0,0)');
eq(current(),5);
db.exec(version(7,'playing',null,3));
eq(current(),5);
db.exec(version(8,'playing')); db.exec('insert into game values(1,8,2,6,8)');
eq(current(),5);
eq(scalar('select count(*) from invalid_match'),4);
eq(scalar('select count(*) from game where revision=3'),3);
db.exec(`
insert into edition values(1,'Elite','2026-11-02',1,'2026-11-02',1,'ABC'),(2,'National','2026-W50',1,'2026-12-08',1,'CAN');
insert into abc_row(edition_id,player_id,class_label,cote_d,cote_dx) values(1,1,'A fem',500,0),(1,1,'B fem',510,null),(1,2,'B fem',510,null);
insert into national_row(edition_id,discipline,subject_id,size_n,published_rank,points) values(2,'WD',3,2,1,450),(2,'WD',4,2,1,450);
`);
eq(scalar('select count(*) from abc_row where player_id=1'),2);
eq(scalar('select count(*) from abc_row where cote_dx=0'),1);
eq(scalar('select count(*) from national_row where points=450'),2);
reject("insert into abc_row(edition_id,player_id,class_label) values(2,1,'A fem')",fk);
reject("insert into national_row values(2,'WD',1,1,3,300,1,'CAN')",check);
eq(db.prepare('pragma foreign_key_check').all(),[]);
eq(scalar('pragma integrity_check'),'ok');
// Recherche de noms et vérification des chemins de lecture sur données synthétiques.
const normalize=s=>s.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().match(/[\p{L}\p{N}]+/gu)?.sort().join(' ')??'';
eq(normalize('Édouard, Test'),normalize('test edouard'));
eq(normalize('Jean-Nicolas Test'),normalize('Test, Jean Nicolas'));
const aliasSql='select distinct player_id from player_alias where normalized=? order by player_id';
eq(db.prepare(aliasSql).all(normalize('Test, Léa')).map(r=>r.player_id),[1,2]);
db.exec("begin");
for(let i=10;i<10010;i++){
 run('insert into player values(?,?)',i,'Demo '+i);
 run("insert into player_alias values(?,?,?,1)",i,'Demo '+i,normalize('Demo '+i));
}
db.exec("commit; analyze");
eq(db.prepare(aliasSql).all(normalize('Demo 598')).map(r=>r.player_id),[598]);
eq(db.prepare('explain query plan '+aliasSql).all('598 demo').some(row=>/SEARCH .*alias_lookup/.test(row.detail)),true);
eq(scalar('select count(*) from membership where player_id=1'),3);
db.exec("insert into edition values(3,'National','2026-W50',2,'2026-12-08',1,'CAN')");
db.exec("insert into national_row values(3,'WD',3,2,1,460,1,'CAN')");
eq(scalar('select points from national_row where edition_id=2 and subject_id=3'),450);
eq(scalar('select points from national_row where edition_id=3 and subject_id=3'),460);
reject("insert into edition values(4,'National','2026-W50',2,'2026-12-08',1,'CAN')",unique);
eq(db.prepare('pragma foreign_key_check').all(),[]);
eq(scalar('pragma integrity_check'),'ok');
console.log(checks+' contrôles réussis');
db.close();
