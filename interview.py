"""Small structured turns, a local evidence ledger, and a frozen prediction."""
import json

STRING = {'type':'string'}
def choice(*values):
    return {'type':'string','enum':list(values)}

def fields(**properties):
    return dict(type='object',additionalProperties=False,properties=properties,required=list(properties))

FIRST = fields(text=STRING,followup=STRING,kind=choice('question','statement'),h1=STRING,h2=STRING,
               context=STRING,phrase=STRING)
FACT = fields(claim=STRING,link=choice('h1','h2','both','unclear'),check=STRING)
NEXT = fields(fact=FACT,score={'type':'integer'},strategy=STRING,text=STRING)
REFRESH = fields(**NEXT["properties"],followup=STRING)
REVIEW = fields(mistake=STRING, missed=STRING, change=STRING)

INSTRUCTIONS = """
Если есть поле followup, это второй самостоятельный короткий вопрос (3–7 слов) по теме. Он зазвучит сразу после ответа на text, поэтому должен подходить при любом ответе, не предполагать событие или конкретный ответ. Запрещены дубли, вопросы с ложной предпосылкой и выдуманные цитаты.
Если указан alreadyQueued, этот вопрос уже звучит, но ответа на него ещё нет. Разбирай исключительно поле question и его аудио. В text задай СЛЕДУЮЩИЙ вопрос с опорой на конкретную деталь услышанного, без повторения alreadyQueued. Если предыдущая версия оказалась неверной, уточни её. claim и check — максимум по десять слов.
Раунд длится три минуты активной речи. Первый ответ: kind=question для прямого вопроса, statement для утверждения.
h1 — конкретное «да» на вопрос или исходное утверждение как есть, h2 — его точное отрицание.
Для Baseline дай context (одно тематическое существительное) и phrase (тематическая фраза 2–5 слов без имён, признаний и приказов). Не включай их в text.
Повторение по команде не является показанием. Сравнение Baseline — только контекст качества измерений. Не повышай score из-за стресса или отклонений.
Факты: claim — суть текущего ответа, check — кратко что уточнить или с чем расходится (номер ответа); link=h1/h2 только если факт различает версии, both если совместим с обеими, unclear если неясно. Это слова игрока, не подтверждённые события. Не переноси достоверность окружения на ключевой эпизод. Один изменённый факт важнее десяти нейтральных.
strategy — короткое имя приёма. Выбирай по пробелам карты: источник личного воспоминания, граница до/после, обратная хронология, отложенная перепроверка, проверка конкурирующей версии. Варьируй их. Не подсказывай, не выдумывай исходные детали. Приоритет — различить h1 и h2.
ФИНАЛ: fact относится к последнему ответу, если его нет — пустые строки и unclear. В counter дай сильнейшее альтернативное объяснение в одном предложении. Прежде чем вынести вердикт, проверь альтернативу и возможную подмену одного ключевого события. Не путай отсутствие доказательства с отрицанием.
РАЗБОР: после фиксации вердикта игрок может сообщить свою версию правды. Заполняй только mistake (почему вывод совпал, оказался ошибочным или неопределённым), missed (какой конкретный вопрос стоило задать), change (проверяемое улучшение). По 1–2 предложения. Отделяй факт наличия частичной лжи от истинности исходного тезиса. Это самоотчёт, а не независимо подтверждённая истина. Не пересматривай зафиксированный прогноз. Не включай имена и личные данные.
"""

def dump(obj):
    return json.dumps(obj,ensure_ascii=False,separators=(',',':'))

class Interview:
    def __init__(self, agent, final_schema):
        self.agent=agent
        self.schema=final_schema
        self.ledger=[]
        self.prediction=None
        self.queued=None

    def start(self, topic):
        self.topic=topic
        first=self.agent.turn('Первый вопрос. Исходная формулировка игрока: '+dump(topic),schema=FIRST)
        self.kind=first['kind']
        self.versions={k:first[k] for k in ('h1','h2')}
        self.question=first['text']
        self.strategy='Контекст'
        self.queued=first.get('followup')
        self.queued_strategy='Уточнение контекста'
        return dict(first,score=50,step=1,final=False)

    def advance(self, wav, frames, remaining, metrics, final, refresh=False):
        if self.prediction is not None:
            raise ValueError('Вердикт уже зафиксирован')
        number=len(self.ledger)+1
        context=dict(topic=self.topic,versions=self.versions,ledger=self.ledger if final else self.ledger[-3:],
                     seconds=remaining,metrics=metrics,frameCount=len(frames))
        if wav:
            context.update(number=number,question=self.question)
        if final:
            shape=fields(**{**self.schema['properties'],'fact':FACT,'counter':STRING,
                         'verdict':choice(*(['yes','no'] if self.kind=='question' else ['truth','lie']),'unknown')})
            prompt='ФИНАЛ. Проверь обе версии. '+('Ответ приложен.' if wav else 'Нового ответа нет.')
        else:
            shape=REFRESH if refresh else NEXT
            if self.queued and not refresh:
                context['alreadyQueued']=self.queued
            prompt='Обнови карту. '+('Проверь сильнейшую альтернативу.' if remaining<=45 else 'Задай различающий версии вопрос.')
        r=self.agent.turn(prompt+dump(context),wav,frames,schema=shape)
        if wav:
            self.ledger.append(dict(number=number,question=self.question,strategy=self.strategy,**r['fact']))
        if final:
            self.prediction={k:r[k] for k in ('verdict','confidence','text')}
            r.update(ledger=self.ledger,**self.versions,kind=self.kind)
        else:
            if self.queued and not refresh:
                self.question=self.queued
                self.strategy=self.queued_strategy
                self.queued=r['text']
                self.queued_strategy=r['strategy']
                number+=1
            else:
                self.question=r['text']
                self.strategy=r['strategy']
                self.queued=r.get('followup')
                self.queued_strategy='Перекрёстный вопрос'
            r['score']=min(100,max(0,int(r['score'])))
        return dict(r,step=(len(self.ledger)+1 if final else number+1),final=final)

    def review(self, disclosure):
        if not self.prediction: raise ValueError('Сначала завершите раунд')
        return self.agent.turn('РАЗБОР. Неизменяемый прогноз и самоотчёт: '+dump({
            'original':self.prediction,'disclosure':disclosure,'ledger':self.ledger}),schema=REVIEW)
