import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const url=Deno.env.get("SUPABASE_URL")!;
const serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const expected="6ee342307bac0783957a5aa8fb6090afe56f6ba004cb5a5383971b95b5acddc4";
const enc=new TextEncoder();
const b64=(bytes:Uint8Array)=>btoa(String.fromCharCode(...bytes)).replace(/=/g,"").replace(/\+/g,"-").replace(/\//g,"_");
const pemBytes=(pem:string)=>Uint8Array.from(atob(pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g,"")),(c)=>c.charCodeAt(0));
async function validCronSecret(value:string){
 const digest=await crypto.subtle.digest("SHA-256",enc.encode(value));
 const actual=Array.from(new Uint8Array(digest)).map(x=>x.toString(16).padStart(2,"0")).join("");
 let mismatch=actual.length^expected.length;
 for(let i=0;i<Math.min(actual.length,expected.length);i++) mismatch|=actual.charCodeAt(i)^expected.charCodeAt(i);
 return mismatch===0;
}
async function fcmAccessToken(account:Record<string,string>){
 const now=Math.floor(Date.now()/1000);
 const header=b64(enc.encode(JSON.stringify({alg:"RS256",typ:"JWT"})));
 const claims=b64(enc.encode(JSON.stringify({iss:account.client_email,scope:"https://www.googleapis.com/auth/firebase.messaging",aud:"https://oauth2.googleapis.com/token",iat:now,exp:now+3600})));
 const key=await crypto.subtle.importKey("pkcs8",pemBytes(account.private_key),{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["sign"]);
 const signature=await crypto.subtle.sign("RSASSA-PKCS1-v1_5",key,enc.encode(header+"."+claims));
 const assertion=header+"."+claims+"."+b64(new Uint8Array(signature));
 const response=await fetch("https://oauth2.googleapis.com/token",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion})});
 const data=await response.json().catch(()=>({}));
 if(!response.ok||!data.access_token) throw new Error("FCM OAuth token request failed.");
 return data.access_token as string;
}
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST") return Response.json({error:"Method not allowed"},{status:405});
 const supplied=req.headers.get("x-connectly-notification-secret")??"";
 if(!await validCronSecret(supplied)) return Response.json({error:"Unauthorized"},{status:401});
 if(!url||!serviceKey) return Response.json({error:"Worker configuration is incomplete"},{status:503});
 const rawAccount=Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
 if(!rawAccount) return Response.json({success:false,configured:false,queued:true,message:"FCM_SERVICE_ACCOUNT_JSON is not configured; queued notifications will be retained."});
 let account:Record<string,string>;
 try{account=JSON.parse(rawAccount);}catch{return Response.json({error:"FCM service account JSON is invalid."},{status:503});}
 const admin=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
 let bearer:string;
 try{bearer=await fcmAccessToken(account);}catch(e){return Response.json({error:String(e)},{status:503});}
 const {data:batch,error}=await admin.rpc("connectly_claim_message_notification_batch",{p_limit:100});
 if(error) return Response.json({error:"Could not claim notification batch."},{status:500});
 let sent=0,failed=0,noDevices=0;
 for(const item of (batch??[]) as Record<string,any>[]){
  try{
   const {data:devices,error:deviceError}=await admin.from("connectly_push_devices").select("id,token,platform").eq("user_id",item.recipient_id);
   if(deviceError) throw new Error("Could not load recipient devices.");
   if(!devices?.length){noDevices++;await admin.rpc("connectly_finish_message_notification",{p_id:item.id,p_success:true,p_error:null});continue;}
   const payloadData:Record<string,string>={type:"connectly_message",notification_id:String(item.id),message_id:String(item.message_id),scope_type:String(item.scope_type)};
   for(const [key,value] of Object.entries(item.payload??{})){if(value!==null&&value!==undefined)payloadData[key]=String(value);}
   let title=String(item.title),body=String(item.body);
   if(item.payload?.story_reply===true){body="Replied to your story";}
   if(item.scope_type==="group"||item.scope_type==="community"){
    title="Connectly";
    body=body.toLowerCase().includes("mentioned")?"You were mentioned":body.toLowerCase().includes("replied")?"Someone replied to you":"New message";
   }
   let success=false;const errors:string[]=[];
   for(const device of devices){
    const response=await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,{
     method:"POST",headers:{Authorization:"Bearer "+bearer,"Content-Type":"application/json"},
     body:JSON.stringify({message:{
      token:device.token,
      notification:{title,body},
      data:payloadData,
      android:{priority:"HIGH",ttl:"604800s",notification:{channel_id:"connectly_messages",sound:"default"}},
      apns:{headers:{"apns-priority":"10","apns-push-type":"alert","apns-expiration":String(Math.floor(Date.now()/1000)+604800)},payload:{aps:{sound:"default","thread-id":String(item.conversation_id??item.group_id??item.community_id??"connectly")}}}
     }})
    });
    if(response.ok){success=true;continue;}
    const detail=await response.json().catch(()=>({}));
    const code=detail?.error?.details?.[0]?.errorCode??detail?.error?.status??String(response.status);
    errors.push(String(code));
    if(code==="UNREGISTERED") await admin.from("connectly_push_devices").delete().eq("id",device.id);
   }
   if(success){sent++;await admin.rpc("connectly_finish_message_notification",{p_id:item.id,p_success:true,p_error:null});}
   else {failed++;await admin.rpc("connectly_finish_message_notification",{p_id:item.id,p_success:false,p_error:errors.join(", ").slice(0,900)||"FCM delivery failed"});}
  }catch(e){failed++;await admin.rpc("connectly_finish_message_notification",{p_id:item.id,p_success:false,p_error:String(e).slice(0,900)});}
 }
 return Response.json({success:failed===0,sent,failed,noDevices,claimed:(batch??[]).length});
});
