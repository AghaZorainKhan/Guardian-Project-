'use strict';
const {onRequest}=require('firebase-functions/v2/https');
const {initializeApp}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore}=require('firebase-admin/firestore');
const {getMessaging}=require('firebase-admin/messaging');
const {createApi}=require('./api');
initializeApp();
const api=createApi(getFirestore(),message=>getMessaging().send(message));
exports.guardian=onRequest({region:'us-central1',maxInstances:5,timeoutSeconds:30},async(req,res)=>{
  res.set('Cache-Control','private, no-store');
  if(req.method!=='POST'||!req.is('application/json')||!req.body||req.rawBody.length>8192)return res.status(400).json({});
  const route=req.path.replace(/^\/api\//,'');
  let user=null;
  if(route!=='watch'){
    try { user=await getAuth().verifyIdToken((req.get('authorization')||'').replace(/^Bearer /,''),true); }
    catch {return res.status(401).json({});}
  }
  try {res.json(await api(route,user,req.body));}
  catch(error){res.status(error.status||500).json({});}
});
