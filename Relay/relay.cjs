'use strict'
const fs=require('node:fs'),crypto=require('node:crypto'),h2=require('node:http2'),https=require('node:https')
const root='/etc/f50notify/', file='/var/lib/f50notify/subscriptions.json'
const conf=JSON.parse(fs.readFileSync(root+'provider.json')),pem=fs.readFileSync(root+'provider.p8')
const db=fs.existsSync(file)?JSON.parse(fs.readFileSync(file)):{}
const write=()=>{fs.writeFileSync(file+'.next',JSON.stringify(db),{mode:0o600});fs.renameSync(file+'.next',file)}
const sha=s=>crypto.createHash('sha256').update(s).digest('hex')
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url')
let stamp=0,authorization=''
function jwt(){
 const now=Math.floor(Date.now()/1000)
 if(now-stamp<2400)return authorization
 const base=enc({alg:'ES256',kid:conf.kid})+'.'+enc({iss:conf.team,iat:now})
 const sig=crypto.sign('sha256',Buffer.from(base),{key:pem,dsaEncoding:'ieee-p1363'})
 stamp=now
 return authorization='bearer '+base+'.'+sig.toString('base64url')
}
function payload(test,preview){
 const clean=(s,n)=>typeof s==='string'?Array.from(s.replace(/[\x00-\x1f\x7f]/g,' ').trim()).slice(0,n).join(''):''
 const text=test?'':clean(preview?.body,140)
 const sender=text&&clean(preview?.sender,36)
 const msg={kind:test?'status':'sms',screen:'sms',aps:{alert:{
   title:sender?'F50 · '+sender:'F50 随行',
   body:test==='boot'?'F50 已重启，短信检测已恢复':test?'推送已连通':text||'F50 Pro 收到新短信'
 },sound:'default','thread-id':'sms'}}
 if(text && /^\d{1,24}$/.test(preview.id) && typeof preview.date==='string' && preview.date.length<=40)
   msg.messageID=preview.id+'-'+preview.date
 return msg
}
function notify(token,test,preview) {
 return new Promise(resolve=>{
 const session=h2.connect('https://api.push.apple.com')
 let complete=false
 const done=(code,reason)=>{if(complete)return;complete=true;clearTimeout(timer);session.destroy();resolve({code,reason})}
 const timer=setTimeout(()=>done(504,'timeout'),10000)
 session.on('error',()=>done(502,'connection'))
 session.on('connect',()=>{
 try {
 const req=session.request({':path':'/3/device/'+token,':method':'POST',authorization:jwt(),'apns-topic':conf.topic,'apns-push-type':'alert','apns-priority':'10','apns-expiration':String(Math.floor(Date.now()/1000)+300),'apns-collapse-id':test?'check':'sms'})
 let status=0,s=''
 req.setEncoding('utf8')
 req.on('response',h=>{status=h[':status']})
 req.on('error',()=>done(502,'transport'))
 req.on('data',chunk=>{s+=chunk})
 req.on('end',()=>{let reason='';try{reason=JSON.parse(s).reason}catch{}done(status,reason)})
 req.end(JSON.stringify(payload(test,preview)))
 } catch {done(500,'configuration')}
 })
 })
}
if(process.argv[2]==='check') {
 notify(crypto.randomBytes(32).toString('hex'),true).then(({code,reason})=>console.log(code,reason))
} else {
const rates=new Map()
setInterval(()=>rates.clear(),60000).unref()
const valid=v=>typeof v==='string' && /^[a-f0-9]{64}$/.test(v)
const server=https.createServer({key:fs.readFileSync(root+'relay.key'),cert:fs.readFileSync(root+'relay.pem'),minVersion:'TLSv1.2',requestTimeout:12000,maxHeaderSize:8192},async(req,res)=>{
 const end=(code)=>{if(["/register","/disable","/test","/boot"].includes(req.url))console.log("status",req.url,code);res.writeHead(code,{'cache-control':'no-store'});res.end()}
 try{
 if(req.url==='/health'&&req.method==='GET')return end(204)
 if(req.method!=='POST'||!['/register','/disable','/event','/test','/boot'].includes(req.url))return end(404)
 const ip=req.socket.remoteAddress
 if(rates.size>4000||(rates.get(ip)||0)>=30)return end(429)
 rates.set(ip,1+(rates.get(ip)||0))
 const chunks=[]
 let size=0
 for await(const p of req){size+=p.length;if(size>2048)return end(413);chunks.push(p)}
 const x=JSON.parse(Buffer.concat(chunks).toString('utf8'))
 if(!valid(x.key))return end(400)
 const id=sha(x.key)
 if(req.url==='/register'){
 if(typeof x.token!=="string"||!/^(?:[0-9a-f]{2}){16,512}$/.test(x.token)||!valid(x.event)||x.key===x.event)return end(400)
 if(!db[id]&&Object.keys(db).length>=64)return end(429)
 db[id]={token:x.token,event:sha(x.event),last:db[id]?.last||0}
 write();return end(204)
 }
 if(req.url==='/disable'){if(db[id]){delete db[id];write()}return end(204)}
 if(Object.keys(x).some(k=>k!=='key' && !(req.url==='/event' && k==='preview')))return end(400)
 const test=req.url==='/test'
 const found=test?id:Object.keys(db).find(k=>db[k].event===id)
 const item=db[found]
 if(!item)return end(403)
 if(Date.now()-item.last<5000)return end(429)
 item.last=Date.now()
 const result=await notify(item.token,req.url==='/boot'?'boot':test,x.preview)
 if(result.code===410 && db[found]===item){delete db[found];write()}
 end(result.code===200?204:502)
 }catch{end(400)}
})
server.on('tlsClientError',err=>console.log('tls-failure',String(err.code||'unknown').replace(/[^A-Z_]/g,'').slice(0,50)))
server.listen(28443,'0.0.0.0')
}
