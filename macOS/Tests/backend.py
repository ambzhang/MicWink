"""Loopback-only contract fixture. No credentials, recordings, or external networking."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import base64,json,re,sys
class Fixture(BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def do_POST(self):
  try:
   p=self.path; body=self.rfile.read(int(self.headers['Content-Length']))
   assert self.headers.get('X-Test-Key')=='fixture', 'fixture auth missing'
   if p=='/speech':
    assert self.headers['Content-Type'].startswith('multipart/form-data') and b'name="clip"' in body and b'RIFF' in body and b'name="engine"' in body
    out={'result':{'text':'会议决定周五提交说明。'}}
   elif p=='/speech-json':
    assert base64.b64decode(json.loads(body)['payload']['bytes']).startswith(b'RIFF')
    out={'result':{'text':'连接测试'}}
   elif p=='/model':
    prompt=json.loads(body)['messages'][0]['content'];match=re.search(r'LINK-[A-Z0-9]+',prompt)
    if '根据人工校正重新生成' in prompt:
     name = '王珉' if '王珉' in prompt else '王敏'
     assert '6 | '+name+'确认提交说明。' in prompt and '8 | - 周五提交说明。' in prompt
     result=json.dumps([{'line':8,'from':'周五提交说明','to':name+'确认提交说明'}],ensure_ascii=False)
     out={'choices':[{'message':{'content':result}}]}
    else:
     if not match:
      assert '不列负责人' in prompt and '周五提交说明' in prompt, 'expected minutes prompt and transcript'
     out={'choices':[{'message':{'content':match.group() if match else '# 项目交付安排\n标签：交付、文档\n团队确定本周的交付日期。\n\n## [00:00] 交付说明\n周五提交说明。\n### 行动项\n- 周五提交说明。'}}]}
   else: self.send_error(503);return
   data=json.dumps(out).encode();self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data)
  except Exception as exc:self.send_error(422,str(exc))
if __name__=='__main__':
 server=ThreadingHTTPServer(('127.0.0.1',0),Fixture);Path(sys.argv[1]).write_text(str(server.server_port));server.serve_forever()
