const pw=require('/Users/satyendra.kumar/Personal-Projects/cupitor-selects/frontend/vue3/cupitor-frontend/node_modules/playwright'),fs=require('fs')
const [D,out]=process.argv.slice(2)
const icon='data:image/png;base64,'+fs.readFileSync(D+'/out/play-store-512.png').toString('base64')
// Subtitle-style lines behind the text, faint, to hint at videos and reading.
const html=`<html><body style="margin:0">
<div style="width:1024px;height:500px;position:relative;overflow:hidden;font-family:-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;
 background:linear-gradient(135deg,#2e9e6b 0%,#17664a 100%)">
 <div style="position:absolute;right:-60px;top:40px;opacity:.06;color:#fff;font-size:30px;line-height:58px;text-align:right;font-weight:600;transform:rotate(-6deg)">
  hej · hola · bonjour · ciao · hallo<br>tack · gracias · merci · grazie<br>läsa · leer · lire · leggere · lesen<br>titta · mirar · regarder · guardare<br>lyssna · escuchar · écouter · ascoltare<br>tala · hablar · parler · parlare</div>
 <img src="${icon}" style="position:absolute;left:96px;top:110px;width:280px;height:280px;border-radius:62px;box-shadow:0 18px 40px rgba(0,0,0,.28)">
 <div style="position:absolute;left:424px;top:128px;width:570px;color:#fff">
  <div style="font-size:86px;font-weight:800;letter-spacing:-1px;line-height:1">Cupitor</div>
  <div style="font-size:34px;font-weight:600;line-height:1.25;margin-top:22px">Learn a language from what you watch and read</div>
  <div style="margin-top:26px;display:flex;gap:10px;flex-wrap:nowrap">
   ${['Subtitles','Books','Flashcards','Speaking'].map(t=>`<span style="background:#ffd23f;color:#17664a;font-weight:700;font-size:20px;padding:6px 14px;border-radius:22px">${t}</span>`).join('')}
  </div>
 </div>
</div></body></html>`
;(async()=>{const b=await pw.chromium.launch({executablePath:process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH});const p=await b.newPage({viewport:{width:1024,height:500}})
await p.setContent(html);await p.screenshot({path:out,type:'png',omitBackground:false});await b.close()})()
