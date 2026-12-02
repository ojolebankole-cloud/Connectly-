import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";
const url=Deno.env.get("SUPABASE_URL")!;
const anon=Deno.env.get("SUPABASE_ANON_KEY")!;
const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return Response.json({error:"Method not allowed"},{status:405});
 const auth=(req.headers.get("Authorization")??"").replace(/^Bearer\s+/i,"").trim();
 if(!auth)return Response.json({error:"Sign in required"},{status:401});
 const userClient=createClient(url,anon,{global:{headers:{Authorization:"Bearer "+auth}},auth:{persistSession:false,autoRefreshToken:false}});
 const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data:{user},error:userError}=await userClient.auth.getUser(auth);
 if(userError||!user)return Response.json({error:"Invalid session"},{status:401});
 const body=await req.json().catch(()=>({}));
 const token=typeof body.token==="string"?body.token.trim():"";
 const platform=body.platform;
 if(token.length<32||token.length>4096||!["android","ios"].includes(platform))return Response.json({error:"Invalid device registration"},{status:400});
 if(body.remove===true){
  const {error}=await admin.from("connectly_push_devices").delete().eq("user_id",user.id).eq("token",token);
  if(error)return Response.json({error:"Could not unregister device"},{status:500});
  return Response.json({registered:false});
 }
 const {data:restricted,error:restrictionError}=await userClient.rpc("connectly_get_account_restriction");
 if(restrictionError)return Response.json({error:"Could not verify account status"},{status:503});
 if(restricted?.restricted===true)return Response.json({error:"This account is restricted from messaging"},{status:403});
 const {error}=await admin.from("connectly_push_devices").upsert({user_id:user.id,platform,token,updated_at:new Date().toISOString()},{onConflict:"token"});
 if(error)return Response.json({error:"Could not register this device"},{status:500});
 return Response.json({registered:true});
});
