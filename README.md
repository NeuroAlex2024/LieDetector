# Lie Detector 0.6.1 · Сможешь обмануть Astra за три минуты?

- Допрос в духе «Бегущего по лезвию». Руслан задаёт вопросы, Astra сверяет ответы и строит карту фактов.
- Услышал «Повторяйте за мной»? Это Baseline. На красном экране повторяй фразы за диктором.
- **Челлендж** — расскажи реальную историю и соври ровно в одной детали. После вердикта нажми «Раскрыть правду» → «Частично лгал» и посмотри, что пропустила Astra.
- Это игра. Уверенность модели не показывает вероятность лжи.

## Запуск на Mac

- Проверено на Apple Silicon с macOS 26.7.3. Intel не тестировали. Для Windows и Linux нативной версии нет.
- Нужны микрофон, интернет, Xcode Command Line Tools, [Node.js 22+](https://nodejs.org/), [uv](https://docs.astral.sh/uv/getting-started/installation/) и доступ к GPT-6.3 Astra с аудиовводом через Codex. При входе выбери ChatGPT.

```bash
git clone https://github.com/NeuroAlex2024/LieDetector.git
cd LieDetector
npm ci
npx codex login
uv sync --frozen
mkdir -p .voices
bash mac/build.sh
open "Lie detector.app"
```

- При первом запуске загрузится [голос Руслана для Piper](https://huggingface.co/rhasspy/piper-voices/blob/main/ru/ru_RU/ruslan/medium/MODEL_CARD) (~63 МБ). Дальше открывай приложение из папки проекта.
- Играй с согласия участников. Тема, голосовые ответы и до двух кадров на ответ при включённой камере уходят в OpenAI. От Baseline передаются только измерения. Отчёты хранятся на Mac. Расходуются лимиты Codex.

## Вайбкодеры, подключайтесь

- **Эксперимент для первого PR** — попросить игрока пересказать эпизод с конца и сравнить, как часто Astra замечает подмену детали с таким вопросом и без него.
- Нашёл баг? [Открой Issue](https://github.com/NeuroAlex2024/LieDetector/issues/new) с моделью Mac, версией macOS и шагами без личных данных. Есть улучшение? Форкай, проверь на паре раундов и присылай Pull Request.
