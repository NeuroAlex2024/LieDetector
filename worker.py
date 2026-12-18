"""Private, line-delimited JSON channel for the macOS window."""
import base64
import json
import signal
import sys
import app
from agent import Agent, FINAL_SCHEMA
from interview import Interview

interview=None

def clip(phrase, fallback):
    if not phrase.strip() or len(phrase)>48 or len(phrase.split())>6:
        phrase=fallback
    data=app.speak(dict(text=phrase,step=1),True,False)
    return dict(text=phrase,audio=data['audio'])

def dispatch(req):
    global interview
    action=req['action']
    body=base64.b64decode(req['body'])
    if action=='/prepare':
        return {'intro':clip('Повторяйте за мной.','Повторяйте за мной.'),'clips':[clip(p,p) for p in ('Движение','Расстояние','Я помню этот день')]}
    if action=='/start':
        app.reset()
        app.agent=Agent(True)
        interview=Interview(app.agent,FINAL_SCHEMA)
        r=interview.start(body.decode().strip())
        r['clips']=[clip(r['context'],'Память'),clip(r['phrase'],'Я помню детали')]
    elif action in ('/answer','/finish'):
        remaining=req['remaining']
        r=interview.advance(body,req.get('frames',[])[:2],remaining,req.get('metrics',{}),
                            action=='/finish' or remaining<=5,refresh=req.get('refresh',False))
    elif action=='/review':
        return interview.review(json.loads(body))
    else:
        raise ValueError('Неизвестный этап игры')
    if 'followup' in r:
        r['spare']=dict(text=r['followup'],audio=app.speak(dict(text=r['followup'],step=1),True,False)['audio'])
    return app.speak(r,True,r['final'])

def exit_worker(*_):
    raise SystemExit

if __name__=='__main__':
    signal.signal(signal.SIGTERM,exit_worker)
    try:
        app.voice=app.load_voice()
        for line in sys.stdin:
            try: result=dispatch(json.loads(line))
            except Exception as error: result={'error':str(error)[:350]}
            print(json.dumps(result),flush=True)
    finally:
        app.reset()
