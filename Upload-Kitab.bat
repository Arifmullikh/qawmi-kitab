@echo off
setlocal
rem Marker below separates the launcher from Python.
set "KITAB_UPLOADER=%~f0"
set "KITAB_PY="
py -3 -c "import sys" >nul 2>&1 && set "KITAB_PY=py -3"
if not defined KITAB_PY python -c "import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)" >nul 2>&1 && set "KITAB_PY=python"
if not defined KITAB_PY goto missing
%KITAB_PY% -X utf8 -c "import os; p=os.environ['KITAB_UPLOADER']; s=open(p,encoding='utf-8').read(); exec(compile(s.split(chr(10)+chr(35)+'BEGIN PYTHON'+chr(10),1)[1],p,'exec'))"
if errorlevel 1 pause
exit /b
:missing
echo Python 3 is required. Install Python from https://www.python.org/downloads/
pause
exit /b 1
#BEGIN PYTHON
#!/usr/bin/env python3
# Open the kitab uploader on this computer.
import http.client, json, os, re, secrets, shutil, subprocess, sys, threading, urllib.error, urllib.parse, urllib.request, uuid, webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

REPO = "Arifmullikh/qawmi-kitab"
TOKEN = None
SECRET = "/" + secrets.token_hex(16) + "/"
HTML = r'''<!doctype html>
<html lang="bn">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>কিতাব আপলোড</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f5f3ec;color:#24342d;font-family:"Noto Sans Bengali","Segoe UI",sans-serif}
main{max-width:720px;margin:40px auto;padding:0 20px 40px}h1{font-size:30px;margin:0 0 8px}
p{line-height:1.7}.muted{color:#58635d}label{display:block;font-weight:600;margin:26px 0 8px}
select,button{font:inherit;border-radius:8px;padding:12px 16px;border:1px solid #b9c3bb;background:white;color:inherit}
select{width:100%}button{cursor:pointer;background:#174f3e;color:white;border-color:#174f3e}button:disabled,select:disabled{opacity:.55;cursor:default}
#drop{margin-top:24px;border:2px dashed #78988a;border-radius:12px;background:#fff;padding:55px 20px;text-align:center}
#drop.over{background:#e6f0e9;border-color:#174f3e}#drop p{font-size:20px;margin:0 0 18px}
ul{list-style:none;padding:0;margin:24px 0}li{display:flex;justify-content:space-between;gap:18px;padding:14px 0;border-bottom:1px solid #d8dcd3;overflow-wrap:anywhere}
li span:last-child{text-align:right;color:#526057}.error{color:#a52c24!important}
</style>
</head>
<body><main>
<h1>কিতাব আপলোড</h1>
<div class="muted">PDF-এর ফাইলের নামটিই অ্যাপে কিতাবের নাম হিসেবে দেখাবে।</div>
<label for="jamat">কোন জামাতে যোগ করবেন</label>
<select id="jamat"><option value="">জামাতের তালিকা আসছে...</option></select>
<section id="drop"><p>এখানে এক বা একাধিক PDF টেনে এনে ছাড়ুন</p><button id="choose" disabled>PDF বেছে নিন</button><input id="files" type="file" accept=".pdf,application/pdf" multiple hidden></section>
<ul id="list"></ul><div id="status" role="status"></div>
<p class="muted">কাজ শেষ হলে এই পেজ এবং কালো উইন্ডোটি বন্ধ করে দিন।</p>
</main>
<script>
const base=location.pathname;
const sel=document.getElementById('jamat'), drop=document.getElementById('drop'), choose=document.getElementById('choose');
const input=document.getElementById('files'), list=document.getElementById('list'), status=document.getElementById('status');
let busy=false;
async function request(path,options={}) {
 const r=await fetch(base+path,options); const data=await r.json();
 if(!r.ok) throw new Error(data.error||'কাজটি হয়নি।'); return data;
}
async function load(){
 try{
  const data=await request('jamats'); sel.replaceChildren(new Option('জামাত বেছে নিন',''));
  for(const j of data.jamats) sel.add(new Option(j.name,j.tag));
  choose.disabled=true;
 }catch(e){sel.replaceChildren(new Option('তালিকা আনা যায়নি',''));status.textContent=e.message;}
}
sel.onchange=()=>{choose.disabled=!sel.value||busy;};
choose.onclick=()=>input.click();
input.onchange=()=>{upload(Array.from(input.files));input.value='';};
window.addEventListener('dragover',e=>e.preventDefault());
window.addEventListener('drop',e=>e.preventDefault());
drop.addEventListener('dragover',e=>{e.preventDefault();drop.classList.add('over');});
drop.addEventListener('dragleave',()=>drop.classList.remove('over'));
drop.addEventListener('drop',e=>{e.preventDefault();drop.classList.remove('over');upload(Array.from(e.dataTransfer.files));});
window.addEventListener('beforeunload',e=>{if(busy){e.preventDefault();e.returnValue='';}});
async function upload(files){
 if(!files.length)return;
 if(busy){status.textContent='আগের আপলোড শেষ হওয়া পর্যন্ত অপেক্ষা করুন।';return;}
 if(!sel.value){status.textContent='আগে জামাত বেছে নিন, তারপর PDF দিন।';return;}
 busy=true;sel.disabled=true;choose.disabled=true;list.replaceChildren();
 const tag=sel.value;let uploaded=0;
 try{
  for(const f of files){
   const li=document.createElement('li'),name=document.createElement('span'),state=document.createElement('span');
   name.textContent=f.name.replace(/\.pdf$/i,'');state.textContent='আপলোড হচ্ছে...';li.append(name,state);list.append(li);
   try{
    if(!/\.pdf$/i.test(f.name))throw new Error('শুধু PDF ফাইল দিন।');
    if(f.size===0||f.size>=2147483648)throw new Error('ফাইলটি খালি অথবা ২ GB বা তার বেশি।');
    const result=await request('upload',{method:'POST',headers:{'Content-Type':'application/octet-stream','X-Jamat':encodeURIComponent(tag),'X-File-Name':encodeURIComponent(f.name)},body:f});
    state.textContent=result.duplicate?'এই নামে কিতাব আগে থেকেই আছে, বাদ দেওয়া হয়েছে':'আপলোড হয়েছে';
    if(!result.duplicate)uploaded++;
   }catch(e){state.textContent=e.message;state.className='error';}
  }
  if(uploaded){
   status.textContent='অ্যাপের তালিকা আপডেট হচ্ছে...';
   try{await request('finish',{method:'POST'});status.textContent='আপলোড শেষ। সাধারণত কয়েক মিনিটের মধ্যে অ্যাপে দেখা যাবে।';}
   catch(e){status.textContent='কিতাব আপলোড হয়েছে। অ্যাপের তালিকা সাথে সাথে আপডেট করা যায়নি; GitHub পরে নিজে থেকে আপডেট করবে।';}
  }else{status.textContent='নতুন কোনো কিতাব আপলোড হয়নি।';}
 }finally{busy=false;sel.disabled=false;choose.disabled=!sel.value;}
}
load();
<\/script>
</body></html>'''

def token():
    global TOKEN
    if TOKEN: return TOKEN
    if shutil.which("git"):
        env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
        p = subprocess.run(["git", "credential", "fill"], input="protocol=https\nhost=github.com\n\n",
                           text=True, encoding="utf-8", capture_output=True, env=env)
        for line in p.stdout.splitlines():
            if line.startswith("password="):
                TOKEN = line.split("=", 1)[1]
    if not TOKEN and shutil.which("gh"):
        p = subprocess.run(["gh", "auth", "token"], text=True, capture_output=True)
        if p.returncode == 0: TOKEN = p.stdout.strip()
    if not TOKEN:
        raise ValueError("GitHub লগইন পাওয়া যায়নি। GitHub-এ লগইন করে আবার চেষ্টা করুন।")
    return TOKEN

def headers(auth=False):
    h = {"User-Agent": "qawmi-kitab-uploader", "Accept": "application/vnd.github+json"}
    if auth: h["Authorization"] = "Bearer " + token()
    return h

def api(url, auth=False, data=None):
    h = headers(auth)
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=h)
    with urllib.request.urlopen(req, timeout=120) as r:
        b = r.read()
        return json.loads(b) if b else None

def pages(path, auth=False):
    out = []
    for page in range(1, 100):
        items = api(f"https://api.github.com/repos/{REPO}/{path}?per_page=100&page={page}", auth)
        out.extend(items)
        if len(items) < 100: break
    return out

def raw(name):
    return api(f"https://raw.githubusercontent.com/Arifmullikh/qawmi-kitab/main/{name}")

def title(name):
    return re.sub(r"\.pdf$", "", name, flags=re.I)

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass

    def reply(self, code, data, html=False):
        body = data.encode("utf-8") if html else json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ("text/html" if html else "application/json") + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def handle_request(self):
        global TOKEN
        try:
            host = f"127.0.0.1:{self.server.server_port}"
            origin = self.headers.get("Origin")
            if self.headers.get("Host") != host or not self.path.startswith(SECRET) or (origin and origin != "http://" + host):
                self.reply(403, {"error": "Forbidden"}); return
            route = self.path[len(SECRET):]
            if self.command == "GET" and route == "":
                self.reply(200, HTML, True)
            elif self.command == "GET" and route == "jamats":
                releases = [r for r in pages("releases") if not r["draft"]]
                jam = raw("jamats.json")["jamats"]
                by_tag = {r["tag_name"]: r for r in releases}
                result = [{"tag": j["tag"], "name": j["name_bn"]} for j in jam if j["tag"] in by_tag]
                known = {j["tag"] for j in jam}
                result += [{"tag": r["tag_name"], "name": r["name"] or r["tag_name"]} for r in releases if r["tag_name"] not in known]
                self.reply(200, {"jamats": result})
            elif self.command == "POST" and route == "upload":
                tag = urllib.parse.unquote(self.headers.get("X-Jamat", ""))
                name = urllib.parse.unquote(self.headers.get("X-File-Name", ""))
                size = int(self.headers.get("Content-Length", "0"))
                if not name.lower().endswith(".pdf") or len(name) <= 4:
                    raise ValueError("শুধু PDF ফাইল দিন।")
                if size <= 0 or size >= 2 ** 31:
                    raise ValueError("ফাইলটি খালি অথবা ২ GB বা তার বেশি।")
                endpoint = "releases/tags/" + urllib.parse.quote(tag, safe="")
                release = api(f"https://api.github.com/repos/{REPO}/{endpoint}", True)
                if release["draft"]:
                    raise ValueError("এই জামাতটি এখনো প্রকাশ করা হয়নি।")
                assets = pages(f'releases/{release["id"]}/assets', True)
                catalog = raw("catalog.json")
                old = {p["name"]: b["title"] for j in catalog["jamats"] if j["tag"] == release["tag_name"]
                       for b in j["books"] for p in b["parts"]}
                for a in assets:
                    existing = title(a["label"]) if a.get("label") else old.get(a["name"], title(a["name"]))
                    if existing == title(name):
                        self.reply(200, {"duplicate": True}); return
                if len(assets) >= 1000:
                    raise ValueError("এই জামাতে আর ফাইল রাখার জায়গা নেই (সর্বোচ্চ ১০০০)।")
                query = urllib.parse.urlencode({"name": "kitab-" + uuid.uuid4().hex + ".pdf", "label": name})
                conn = http.client.HTTPSConnection("uploads.github.com", timeout=120)
                try:
                    conn.putrequest("POST", f'/repos/{REPO}/releases/{release["id"]}/assets?{query}')
                    for k, v in headers(True).items(): conn.putheader(k, v)
                    conn.putheader("Content-Type", "application/pdf")
                    conn.putheader("Content-Length", str(size))
                    conn.endheaders()
                    remaining = size
                    while remaining:
                        chunk = self.rfile.read(min(256 * 1024, remaining))
                        if not chunk: raise ValueError("আপলোড মাঝপথে বন্ধ হয়েছে।")
                        conn.send(chunk)
                        remaining -= len(chunk)
                    response = conn.getresponse()
                    data = response.read()
                    if response.status != 201:
                        raise ValueError(f"GitHub-এ আপলোড হয়নি ({response.status})।")
                    saved = json.loads(data)
                finally:
                    conn.close()
                if saved.get("state") != "uploaded" or saved.get("label") != name:
                    raise ValueError("GitHub-এ কিতাবের নাম ঠিকভাবে সংরক্ষিত হয়নি। রিলিজটি দেখে নিন।")
                self.reply(200, {"duplicate": False, "title": title(name)})
            elif self.command == "POST" and route == "finish":
                api(f"https://api.github.com/repos/{REPO}/actions/workflows/catalog.yml/dispatches", True, {"ref": "main"})
                self.reply(200, {"ok": True})
            else:
                self.reply(404, {"error": "Not found"})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as e:
            if isinstance(e, urllib.error.HTTPError):
                if e.code in (401, 403):
                    TOKEN = None
                    msg = f"GitHub অনুমতি দেয়নি ({e.code})। Arifmullikh অ্যাকাউন্টে লগইন আছে কি না দেখুন।"
                else:
                    msg = f"GitHub-এ কাজটি হয়নি ({e.code})।"
            else:
                msg = str(e)
            try: self.reply(400, {"error": msg})
            except OSError: pass

    do_GET = handle_request
    do_POST = handle_request

def main():
    server = HTTPServer(("127.0.0.1", 0), Handler)
    url = f"http://127.0.0.1:{server.server_port}{SECRET}"
    print(url, flush=True)
    print("Close this window to stop the uploader.", flush=True)
    webbrowser.open(url)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()

main()
