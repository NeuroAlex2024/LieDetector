import sys, base64, hashlib, io, json, os, secrets, threading, urllib.request, wave, webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from piper_tts import PiperVoice, SynthesisConfig
from agent import Agent

ROOT = Path(__file__).resolve().parent
os.chdir(ROOT)
TOKEN = secrets.token_hex(24)
lock = threading.Lock()
agent = None
step = 0

def load_voice():
    url = 'https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/ruslan/medium/ru_RU-ruslan-medium.'
    Path('.voices').mkdir(exist_ok=True)
    for ext, digest in [('onnx','0e1ca670683224328d07a6b28d45295dd00de18f50d4b94b62882b8e39681ffa'),
                        ('onnx.json','430d08ebafe33b6d187a7d7918517b9ab410534230d426db94452b32ebb13de1')]:
        path = Path('.voices/ruslan.'+ext)
        def valid(file):
            with file.open('rb') as f:
                return hashlib.file_digest(f,'sha256').hexdigest()==digest
        if not path.exists() or not valid(path):
            print('Загрузка голоса Руслан…',file=sys.stderr,flush=True)
            tmp = path.with_suffix('.part')
            urllib.request.urlretrieve(url+ext,tmp)
            if not valid(tmp):
                raise RuntimeError('Контрольная сумма голоса изменилась. Проверьте версию модели.')
            tmp.replace(path)
    return PiperVoice.load('.voices/ruslan.onnx')

def reset():
    global agent, step
    if agent: agent.close()
    agent, step = None, 0

def play(action, body, timed=False, frames=(), remaining=120, metrics=None):
    global agent, step
    final = False
    signals = json.dumps(metrics or {},ensure_ascii=False)
    if timed and action=='/calibrate':
        phrases=['Опишите в двух предложениях комнату, в которой вы сейчас находитесь.',
                 'Расскажите, как обычно начинается ваше утро.']
        return speak(dict(text=phrases[int(body)],step=0,score=50,final=False),True,False)
    if action=='/stop':
        reset()
        return {}
    if action=='/start':
        reset()
        topic = body.decode().strip()
        if not 1<=len(topic)<=240: raise ValueError('Укажите тему до 240 символов')
        agent = Agent(timed)
        agent.topic = topic
        reply = agent.turn(('Локальные измерения двух нейтральных ответов: '+signals+'. Первый вопрос. Тема игры: ' if timed else 'Вопрос 1 из 3. Тема игры: ')+topic)
    elif timed and action=='/finish' and agent:
        final = True
        reply = agent.turn('ФИНАЛ. Время истекло. Исходная формулировка игрока: '+agent.topic, final=True)
    elif action=='/answer' and agent and (timed or step in (1,2,3)):
        with wave.open(io.BytesIO(body)) as audio:
            if audio.getparams()[:3] != (1,2,24000) or not 6000<=audio.getnframes()<=24000*46:
                raise ValueError('Неверная запись')
        prompt = 'Финал. Озвучь догадку и причину.' if step==3 else f'Задай вопрос {step+1} из 3 по услышанному.'
        final = remaining<=5 if timed else step==3
        if timed:
            prompt = 'ФИНАЛ. Учти последний ответ. Исходная формулировка игрока: '+agent.topic if final else f'Осталось {remaining} секунд. Следующий косвенный вопрос.'
            prompt += f' Ответ №{step}. Кадров: {len(frames)}. Измерения ответа: {signals}.'
        reply = agent.turn(prompt,body,frames,final=final)
    else:
        raise ValueError('Начните новый раунд')
    step += 1
    reply['step'] = step
    reply['final'] = final
    if final: reset()
    return speak(reply,timed,final)

def speak(reply,timed,final):
    spoken = reply['text']
    if timed and final:
        labels = {'yes':'Скорее да','no':'Скорее нет','truth':'Правда', 'lie':'Ложь', 'unknown':'Недостаточно данных'}
        if reply.get('verdict') not in labels:
            reply['verdict']='unknown'
        spoken = f"Допрос окончен. {labels[reply['verdict']]}. {spoken}"
    buf = io.BytesIO()
    with wave.open(buf,'wb') as f:
        config = SynthesisConfig(length_scale=0.78) if timed and not final and reply['step'] else None
        voice.synthesize_wav(spoken,f,config)
    audio = buf.getvalue()
    if timed:
        from sound import interrogator
        audio = interrogator(audio, final)
    reply['audio'] = base64.b64encode(audio).decode()
    return reply

class Handler(BaseHTTPRequestHandler):
    def respond(self, data, mime, status=200):
        self.send_response(status)
        self.send_header('Content-Type',mime)
        self.send_header('Cache-Control','no-store')
        self.send_header('X-Frame-Options','DENY')
        self.send_header('Content-Length',str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.headers.get('Host')!=host or self.path!='/': return self.send_error(404)
        self.respond(Path('index.html').read_bytes().replace(b'__TOKEN__',TOKEN.encode()),'text/html; charset=utf-8')

    def do_POST(self):
        if self.headers.get('Host')!=host or self.headers.get('X-Session')!=TOKEN:
            return self.send_error(403)
        n = int(self.headers.get('Content-Length','0'))
        if not 0<=n<=2300000: return self.send_error(413)
        body = self.rfile.read(n)
        with lock:
            try: result = play(self.path,body)
            except Exception as error:
                reset()
                result = {'error':str(error)[:350]}
        self.respond(json.dumps(result).encode(),'application/json')

if __name__=='__main__':
    voice = load_voice()
    server = ThreadingHTTPServer(('127.0.0.1',0),Handler)
    host = '127.0.0.1:'+str(server.server_port)
    print('Lie Detector → http://'+host+'   Ctrl+C — выход',flush=True)
    if not os.getenv('LD_HEADLESS'): webbrowser.open('http://'+host)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally:
        server.server_close()
        reset()
