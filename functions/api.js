'use strict';
const {randomBytes} = require('node:crypto');
const {Timestamp} = require('firebase-admin/firestore');

function requireThat(ok, status = 400) {
  if (!ok) throw Object.assign(new Error('Request rejected'), {status});
}
function field(value, max=64) {
  requireThat(typeof value === 'string' && value.trim() && value.length <= max);
  return value.trim();
}
function key(value) {
  requireThat(typeof value === 'string' && /^[a-zA-Z0-9_-]{12,128}$/.test(value));
  return value;
}
function position({lat,lon}) {
  requireThat(Number.isFinite(lat) && Number.isFinite(lon) && Math.abs(lat)<=90 && Math.abs(lon)<=180);
  return {lat,lon};
}
const secret = () => randomBytes(24).toString('base64url');
const ttl = seconds => Timestamp.fromMillis(seconds*1000);

function createApi(db,send,clock=()=>Math.floor(Date.now()/1000)){
  return async function call(route,user,data){
    const now=clock();
    const uid=user?.uid;
    const col=name=>db.collection(name);
    const doc=(name,id)=>col(name).doc(id);
    const list=async query=>(await query.get()).docs.map(d=>({id:d.id,...d.data()}));
    if(route==='watch'){
      const t=(await doc('trips',key(data.token)).get()).data();
      requireThat(t && t.expires>now,404);
      const {destination,due,status,seen,lat,lon}=t;
      return {destination,due,status,seen,lat,lon};
    }
    requireThat(uid && user.email_verified && user.email,403);
    const profile=doc('profiles',uid);
    const name=user.name?.trim().slice(0,60)||'Guardian member';
    const email=user.email.toLowerCase();
    const refs=profile.collection('circle');
    const limit=async (type,interval)=>{
      const ref=profile.collection('limits').doc(type);
      await db.runTransaction(async tx=>{
        const previous=(await tx.get(ref)).get('time');
        requireThat(!previous||now-previous>=interval,429);
        tx.set(ref,{time:now});
      });
    };
    switch(route){
      case 'profile':
        await profile.set({name,updated:now},{merge:true});
        return {name};
      case 'device':
        await db.runTransaction(async tx=>{
          const registration=key(data.registration);
          const current=(await tx.get(profile)).get('registration');
          if(data.refresh===true||data.device===null)requireThat(current===registration,403);
          tx.set(profile,{registration:data.device===null?null:registration,
            device:data.device===null?null:field(data.device,4096)},{merge:true});
        });
        return {};
      case 'invite': {
        const to=field(data.email,254).toLowerCase();
        requireThat(to!==email && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(to));
        await limit('invite',5);
        const code=secret();
        await doc('invites',code).create({owner:uid,name,email,to,expires:now+86400,deleteAt:ttl(now+86400)});
        return {code};
      }
      case 'accept': {
        const invite=doc('invites',key(data.code));
        await db.runTransaction(async tx=>{
          const i=(await tx.get(invite)).data();
          requireThat(i && i.to===email && i.owner!==uid && i.expires>now,403);
          const edge=doc('profiles',i.owner).collection('circle').doc(uid);
          tx.set(edge,{name,email,selected:false});
          tx.set(profile.collection('following').doc(i.owner),{name:i.name,email:i.email});
          tx.delete(invite);
        });
        return {};
      }
      case 'circle':
        return {contacts:await list(refs),following:await list(profile.collection('following'))};
      case 'select': {
        const ref=refs.doc(key(data.id));
        requireThat(typeof data.selected==='boolean' && (await ref.get()).exists);
        await ref.update({selected:data.selected});
        return {};
      }
      case 'remove': {
        const other=key(data.id);
        const owner=data.leave?other:uid,recipient=data.leave?uid:other;
        const batch=db.batch();
        batch.delete(doc('profiles',owner).collection('circle').doc(recipient));
        batch.delete(doc('profiles',recipient).collection('following').doc(owner));
        await batch.commit();
        return {};
      }
      case 'sos': {
        requireThat(Array.isArray(data.ids)&&data.ids.length>0&&data.ids.length<=20);
        const ids=[...new Set(data.ids.map(key))];
        const point=data.lat==null?{}:position(data);
        const edges=await db.getAll(...ids.map(id=>refs.doc(id)));
        const people=edges.filter(e=>e.get('selected')===true).map(e=>e.id);
        requireThat(people.length,403);
        await limit('sos',10);
        const batch=db.batch();
        const id=secret();
        const alert={name,email,created:now,...point,deleteAt:ttl(now+3600)};
        for(const person of people) batch.create(doc('profiles',person).collection('inbox').doc(id),alert);
        await batch.commit();
        const devices=await db.getAll(...people.map(person=>doc('profiles',person)));
        const results=await Promise.allSettled(devices.map(async d=>{
          const token=d.get('device');
          if(!token)return false;
          await send({token,notification:{title:'Guardian • SOS',body:'A trusted contact needs help. Open Guardian to check.'},
              data:{type:'sos',alert:id},android:{priority:'high',ttl:300000},
              apns:{headers:{'apns-expiration':String(now+300)}}});
          return true;
        }));
        return {inboxes:people.length,queued:results.filter(r=>r.value===true).length};
      }
      case 'inbox':
        return {items:await list(profile.collection('inbox').where('created','>',now-3600).orderBy('created','desc').limit(30))};
      case 'start': {
        const minutes=data.minutes;
        requireThat(Number.isInteger(minutes)&&minutes>=1&&minutes<=360);
        const destination=field(data.destination);
        await limit('start',3);
        const token=secret(),writer=secret(),due=now+minutes*60;
        await doc('trips',token).create({uid,writer,destination,due,expires:due+1800,
          deleteAt:ttl(due+1800),status:'active',lat:null,lon:null,seen:null});
        return {token,writer,due};
      }
      case 'update':
      case 'finish': {
        const ref=doc('trips',key(data.token));
        await db.runTransaction(async tx=>{
          const t=(await tx.get(ref)).data();
          requireThat(t && t.uid===uid && t.writer===data.writer && t.status==='active' && now<t.expires,403);
          if(route==='update'){
            tx.update(ref,{...position(data),seen:now});
          }else{
            requireThat(['arrived','stopped'].includes(data.status));
            tx.update(ref,{status:data.status,lat:null,lon:null,seen:null,expires:now+900,deleteAt:ttl(now+900)});
          }
        });
        return {};
      }
      case 'report':
        requireThat(['Poor lighting','Road hazard','Harassment','Flooding'].includes(data.category));
        await limit('report',30);
        await col('reports').add({area:field(data.area),category:data.category,created:now,deleteAt:ttl(now+86400)});
        return {};
      case 'feed':
        return {items:await list(col('reports').where('created','>',now-86400).orderBy('created','desc').limit(50))};
      default: requireThat(false,404);
    }
  };
}
module.exports={createApi};
