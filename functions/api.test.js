const test=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createApi}=require('./api');
const {randomUUID}=require('node:crypto');
const user=name=>({name,email:name+'@example.test',email_verified:true,uid:randomUUID()});
test('Verified accounts, invitations, SOS, journeys and reports', async t=>{
  assert.match(process.env.FIRESTORE_EMULATOR_HOST||'',/^(127\.0\.0\.1|localhost):\d+$/);
  const app=initializeApp({projectId:'demo-guardian'});
  const db=getFirestore(app);
  t.after(async()=>{await db.terminate();await deleteApp(app);});
  let now=100000;
  const pushes=[];
  const api=createApi(db,async msg=>pushes.push(msg),()=>now);
  const a=user('alex'),b=user('sam'),c=user('other');
  const rejected=(route,u,d,status=403)=>assert.rejects(api(route,u,d),{status});
  await t.test('reject anonymous and unverified users',async()=>{
    await rejected('feed',null,{});
    await rejected('profile',{...a,email_verified:false},{});
    await api('profile',a,{});
  });
  await t.test('one-time code expires, is email-bound and defaults off',async()=>{
    const invite=await api('invite',a,{email:b.email});
    await rejected('accept',c,invite);
    await api('accept',b,invite);
    await rejected('accept',b,invite);
    now+=6; const old=await api("invite",a,{email:c.email});now+=86401;await rejected("accept",c,old);
    await rejected('sos',a,{ids:[b.uid]});
    await api('select',a,{id:b.uid,selected:true});
    await api('device',b,{device:'fake-device',registration:'test-registration'});
  });
  await t.test('only selected devices, no coordinates in push, revocation',async()=>{
    await rejected('device',b,{registration:'previous-registration',refresh:true,device:'stale-device'});
    const alert={ids:[b.uid,c.uid],lat:25,lon:68};
    assert.deepEqual(await api('sos',a,alert),{inboxes:1,queued:1});
    assert.equal(pushes[0].token,'fake-device');
    assert.equal(pushes[0].data.lat,undefined);
    assert.equal((await api('inbox',b,{})).items[0].lon,68);
    await rejected('sos',a,alert,429);
    await api('remove',b,{id:a.uid,leave:true});
    now+=15;
    await rejected('sos',a,alert);
  });
  await t.test('viewer can read, only owner can write or end',async()=>{
    const keys=await api('start',a,{destination:'Lab',minutes:5});
    await rejected('update',b,{...keys,lat:1,lon:2});
    await api('update',a,{...keys,lat:1,lon:2});
    const view=await api('watch',null,keys);
    assert.equal(view.lat,1);assert.equal(view.writer,undefined);
    await api('finish',a,{...keys,status:'arrived'});
    assert.equal((await api('watch',null,keys)).lat,null);
    await rejected('update',a,{...keys,lat:1,lon:2});
    now+=901;await rejected('watch',null,keys,404);
  });
  await t.test('reports and private inbox expire',async()=>{
    await api('report',a,{area:'Campus',category:'Flooding'});
    assert.equal((await api('feed',b,{})).items[0].area,'Campus');
    now+=86401;
    assert.equal((await api('feed',b,{})).items.length,0);
    assert.equal((await api('inbox',b,{})).items.length,0);
  });
});
