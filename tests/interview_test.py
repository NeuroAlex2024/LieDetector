import unittest
from interview import Interview
from agent import FINAL_SCHEMA


class Fake:
    def turn(self, prompt, *args, schema):
        if 'h1' in schema['properties']:
            return dict(text='Где?', kind='statement', h1='А', h2='Б',context='Поле', phrase='Я помню')
        if 'missed' in schema['properties']:
            return dict(mistake='разбор', missed='вопрос', change='идея')
        return dict(text='Ответ', strategy='Источник', score=70, confidence=77,
                    verdict='truth', fact=dict(claim='деталь',link='both',check='уточнить'))


class Tests(unittest.TestCase):
    def setUp(self):
        self.game = Interview(Fake(),FINAL_SCHEMA)
        self.game.start('Тест')

    def test_freeze(self):
        self.game.advance(b'1',[],140,{},False)
        result=self.game.advance(b'2',[],4,{},True)
        self.assertEqual([x['number'] for x in result['ledger']],[1,2])
        before=self.game.prediction.copy()
        self.game.review(dict(actual=False,mode='partial',answers=[2]))
        self.assertEqual(before,self.game.prediction)
        with self.assertRaises(ValueError):
            self.game.advance(b'3',[],0,{},True)

    def test_timeout_without_new_answer(self):
        with self.assertRaises(ValueError):
            self.game.review({})
        self.game.advance(b'1',[],100,{},False)
        result=self.game.advance(b'',[],0,{},True)
        self.assertEqual(len(result['ledger']),1)

class PipelineTests(unittest.TestCase):
    def test_prefetch_and_flush(self):
        class Model(Fake):
            index=0
            def turn(self, prompt, *args, schema):
                r=super().turn(prompt,*args,schema=schema)
                self.index+=1
                r['text']=f'prompt{self.index}'
                if 'followup' in schema['properties']:
                    r['followup']=f'spare{self.index}'
                return r
        game=Interview(Model(),FINAL_SCHEMA)
        game.start('Тест')
        self.assertEqual(game.advance(b'a',[],150,{},False)['step'],3)
        self.assertEqual(game.advance(b'b',[],135,{},False)['step'],4)
        self.assertEqual(game.advance(b'c',[],106,{},False,refresh=True)['step'],4)
        self.assertEqual(game.advance(b'd',[],78,{},False)['step'],6)
        result=game.advance(b'e',[],3,{},True)
        self.assertEqual([x['question'] for x in result['ledger']],
                         ['prompt1','spare1','prompt2','prompt4','spare4'])

if __name__=='__main__':
    unittest.main()
