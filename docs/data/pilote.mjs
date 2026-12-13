// Base isolée du tournoi pilote. Ne jamais appliquer ces IDs à une base partagée.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
const read=name=>readFileSync(new URL(name,import.meta.url),'utf8');
const a=JSON.parse(read('sherbrooke-2026.json')), b=JSON.parse(read('sherbrooke-b.json'));
const disciplines={SM:'MS',SD:'WS',DM:'MD',DD:'WD',MX:'XD'};
const integer=n=>Number.isSafeInteger(n)&&n>=0;
const key=s=>new URL(s).searchParams.get('id')?.toLowerCase();
function validate(record){
  assert.equal(key(record.source),b.tournament);
  assert.equal(record.rows.length,record.reported.events);
  assert.equal(new Set(record.rows.map(r=>r[0])).size,record.rows.length);
  assert.ok(Object.values(record.reported).every(integer));
  for(const [code,n,c] of record.rows){
    assert.match(code,/^(SM|SD|DM|DD|MX)[ABC]$/);
    assert.ok(integer(n)&&integer(c));
  }
  assert.equal(record.rows.reduce((s,r)=>s+r[1],0),record.reported.draws);
  if(!record.draws)return;
  assert.equal(key(record.draw_source),b.tournament);
  assert.equal(record.draws.length,record.reported.draws);
  assert.equal(new Set(record.draws.map(r=>r[0])).size,record.draws.length);
  for(const [label,size,format,phase,consolation] of record.draws){
    assert.ok(integer(size)&&size>0&&format&&phase);
    assert.equal(consolation,'');
    assert.ok(record.rows.some(([code])=>code===label.split(' - ')[0]));
  }
  for(const [code,count] of record.rows)
    assert.equal(record.draws.filter(r=>r[0].split(' - ')[0]===code).length,count,code);
}
validate(a); validate(b);
assert.deepEqual(a.rows.map(r=>r[0]).sort(),b.rows.map(r=>r[0]).sort());
for(const mutate of [
  r=>r.draws.pop(),
  r=>r.draws[1]=r.draws[0],
  r=>r.draws[1][0]='DMC - Groupe Z',
  r=>r.rows[0][2]=-1,
  r=>r.source='https://example.org/?id=other'
]){
  const bad=structuredClone(b);mutate(bad);assert.throws(()=>validate(bad),assert.AssertionError);
}
const schema=read('modele.sql')+`
create table pilot_summary(
  evidence bigint primary key references source_record,
  tournament_id bigint not null references tournament,
  reported_events integer not null, reported_draws integer not null,
  reported_entries integer not null, reported_players integer not null
);
create table pilot_counts(
  evidence bigint not null references pilot_summary, event_id bigint not null references event,
  draw_count integer not null, entry_count integer not null, primary key(evidence,event_id)
);
create view pilot_changes as
 select e.raw_code, a.entry_count as entries_a,b.entry_count as entries_b
 from pilot_counts a join pilot_counts b on b.event_id=a.event_id
 join event e on e.id=a.event_id where a.evidence=1 and b.evidence=2 and a.entry_count<>b.entry_count;
create view pilot_search as
 select t.city,t.title,e.raw_code,e.discipline,e.tier,d.label,d.format_name,d.phase,d.capacity
 from tournament t join event e on e.tournament_id=t.id join draw d on d.event_id=e.id;
`;
const literal=x=>{
  if(x===null)return "null";
  if(integer(x))return String(x);
  assert.equal(typeof x,'string'); assert.ok(!x.includes('\0'));
  return "'"+x.replaceAll("'","''")+"'";
};
const statements=[];
const add=(table,...values)=>statements.push('insert into '+table+' values('+values.map(literal).join(',')+') on conflict do nothing;');
const hash=v=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
for(const [idx,record] of [a,b].entries())
  add('source_record',idx+1,'TS','events',b.tournament,record.source,hash([record.reported,record.rows]),record.observed_on,'pilot-1');
add('source_record',3,'TS','draws',b.tournament,b.draw_source,hash(b.draws),b.observed_on,'pilot-1');
add('tournament',1,b.title,b.city,b.timezone,b.start,b.end);
add('tournament_ref','TS',b.tournament,1,b.title,b.title.toLowerCase(),2);
const codes=b.rows.map(r=>r[0]).sort();
for(const [i,code] of codes.entries()){
  const discipline=disciplines[code.slice(0,2)];
  add('event',i+1,1,'label:'+code,code,discipline,code[2],null,discipline.endsWith('S')?1:2,1);
}
for(const [idx,record] of [a,b].entries()){
  const r=record.reported;
  add('pilot_summary',idx+1,1,r.events,r.draws,r.entries,r.players);
  for(const [code,n,c] of record.rows)add('pilot_counts',idx+1,codes.indexOf(code)+1,n,c);
}
for(const [idx,[label,size,format,phase]] of [...b.draws].sort(([x],[y])=>x<y?-1:x>y?1:0).entries())
  add('draw',idx+1,codes.indexOf(label.split(' - ')[0])+1,'label:'+label,label,phase,format,size,3);
const batch=statements.join('\n');
const checks=[
 ['select count(*) from tournament',1],['select count(*) from event',15],
 ['select count(*) from draw',121],['select count(*) from source_record',3],
 ['select count(*) from pilot_summary',2],['select count(*) from pilot_counts',30],
 ['select sum(entry_count) from pilot_counts where evidence=1',451],
 ['select sum(entry_count) from pilot_counts where evidence=2',450],
 ['select reported_players from pilot_summary where evidence=1',270],
 ['select reported_players from pilot_summary where evidence=2',269],
 ['select count(*) from pilot_changes',1],
 ["select count(*) from pilot_changes where raw_code='DMC' and entries_a=32 and entries_b=31",1],
 ["select count(*) from pilot_search where city='Sherbrooke' and discipline='MD' and tier='C'",11],
 ['select count(*) from pilot_counts c where c.draw_count<>(select count(*) from draw d where d.event_id=c.event_id)',0],
 ['select count(*) from player',0]
];
if(process.argv.includes('--postgres')){
  const verify=checks.map(([q,n],i)=>"if ("+q+") is distinct from "+n+" then raise exception 'check "+(i+1)+"'; end if;").join('\n');
  console.log("begin; create schema bcr_sherbrooke; set local search_path=bcr_sherbrooke,pg_catalog; set local standard_conforming_strings=on;\n"+schema);
  for(let i=0;i<2;i++)console.log(batch+'\ndo $$ begin\n'+verify+'\nend; $$;');
  console.log("select * from pilot_changes; select count(*) as verified_draws from pilot_search; commit;");
}else{
  const db=new DatabaseSync(':memory:');
  db.exec('pragma foreign_keys=on;'+schema);
  for(let i=0;i<2;i++){
    db.exec('begin;'+batch);
    for(const [q,n] of checks)assert.equal(Object.values(db.prepare(q).get())[0],n,q);
    assert.deepEqual(db.prepare('pragma foreign_key_check').all(),[]);
    db.exec('commit');
  }
  console.log('2 imports, 15 contrôles par passage, 5 relevés invalides rejetés');
  console.table(db.prepare('select * from pilot_changes').all());db.close();
}
