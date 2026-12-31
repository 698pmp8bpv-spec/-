"""Stands in for the car screen: the same two addresses and the same proof of the key."""
import hmac,hashlib,json,re,sys
from http.server import *
KEY='abcdefghijkmnpqrstuv'; log=open('out/server.log','a',buffering=1)
class H(BaseHTTPRequestHandler):
    def out(s,b,c=200): s.send_response(c); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        m=re.match(r'/hello\?n=(\w+)$',s.path); s.out(hmac.new(KEY.encode(),('carhome:'+m[1]).encode(),hashlib.sha256).hexdigest().encode() if m else b'',200 if m else 404)
    def do_POST(s):
        o=json.loads(s.rfile.read(int(s.headers['Content-Length']))); ok=o.get('k')==KEY; log.write(f"{o.get('do')} key={ok}\n")
        s.out(json.dumps({'speed':43,'over':False,'km':12.4,'top':96,'avg':50,'limit':120,'la':24.7445,'lo':56.459,'set':{'start_on':True,'auto_on':True,'intro':True,'trail':True},'places':[{'n':'سوق نايف','la':25.271533,'lo':55.305105,'h':False,'d':'130 كم'},{'n':'شناص','la':24.744534,'lo':56.459023,'h':True,'d':'0 متر'}],'auto':{'id':'','n':''},'front':True},ensure_ascii=False).encode() if ok else b'',200 if ok else 403)
    def log_message(s,*a): pass
ThreadingHTTPServer(('0.0.0.0',8088),H).serve_forever()
