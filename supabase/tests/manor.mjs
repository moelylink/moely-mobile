// npm install --prefix .dart_tool/manor-db-check @electric-sql/pglite@0.3.16
// node supabase/tests/manor.mjs
import {createRequire} from 'node:module';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const require = createRequire(new URL('../../.dart_tool/manor-db-check/package.json', import.meta.url));
const {PGlite} = require('@electric-sql/pglite');
const db = new PGlite();
const a = randomUUID(), b = randomUUID();
const migrate = file => db.exec(readFileSync(new URL('../migrations/'+file,import.meta.url),'utf8'));
const first = async (sql,args=[]) => (await db.query(sql,args)).rows[0]?.value;
const login = id => db.exec("set role authenticated; set request.user_id = '"+id+"'");
const claim = () => first('select public.claim_starter_skin() as value');
const run = (kind, stamp=null, body={}, id=randomUUID()) =>
  first('select public.apply_manor_action($1,$2,$3,$4) as value',[id,kind,JSON.stringify(body),stamp]);
try {
  await db.exec(`create role authenticated; create role anon; create schema auth;
    create table auth.users(id uuid primary key);
    insert into auth.users values ('${a}'),('${b}');
    create function auth.uid() returns uuid language sql as 'select current_setting(''request.user_id'')::uuid';
    grant usage on schema auth to authenticated;`);
  await migrate('001_create_user_manor.sql');
  await db.exec(`insert into user_manor(user_id,level,feed_stock,collected_stars) values ('${a}',9,100,50)`);
  await migrate('002_manor_actions.sql');
  await login(a);
  const s = await claim();
  assert.equal(s.level,9);
  await assert.rejects(db.exec('update user_manor set level=10'));
  const id = randomUUID();
  const [x,y] = await Promise.all([run('feed',s.updated_at,{},id),run('feed',s.updated_at)]);
  assert.equal(x.status,'ok');
  assert.equal(y.status,'conflict');
  assert.equal((await run('feed',x.state.updated_at)).status,'insufficient');
  assert.equal((await run('resolve',null,{},id)).status,'ok');
  assert.equal((await run('finish_meal',null,{meal:id})).state.exp,10);
  assert.equal((await run('finish_meal',null,{meal:id})).status,'invalid_meal');
  const lost = randomUUID();
  await run('resolve',null,{},lost);
  assert.equal((await run('wheel',s.updated_at,{},lost)).status,'cancelled');
  const key = randomUUID();
  await Promise.all([run('wallpaper',null,{},key),run('wallpaper',null,{},key),run('wallpaper')]);
  assert.equal((await claim()).feed_stock,100);
  assert.equal((await run('study',null,{steps:25})).steps,20);
  for (const [kind,item] of [['daily'],['buy','speed'],['speed'],['buy','double'],['buy','200'],['double_feed'],['buy','gourmet'],['gourmet','fish'],['unlock','salary'],['select_skin','salary'],['gallery'],['wallpaper'],['wheel']]) {
    const prev=await claim();
    const result=await run(kind,prev.updated_at,{item});
    assert.equal(result.status,'ok',kind);
    assert.notEqual(result.state.updated_at,prev.updated_at);
  }
  assert.equal((await run('daily',(await claim()).updated_at)).status,'already_claimed');
  await login(b);
  assert.equal(await first("select count(*)::int as value from user_manor"),0);
  assert.equal((await run('wallpaper')).status,'not_found');
  const [p,q]=await Promise.all([claim(),claim()]);
  assert.deepEqual(p,q);
  assert.equal(p.level,1);
  assert.equal(p.unlocked_skins.length,1);
  assert.equal((await run('wallpaper',null,{},key)).state.feed_stock,250);
  console.log('Manor PostgreSQL integration checks passed');
} finally { await db.close(); }
