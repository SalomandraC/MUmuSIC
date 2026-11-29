"""Сравнение извлечения намерения на локальной GGUF через Ollama (только стандартная библиотека)."""
import json
import time
import urllib.request

local = urllib.request.build_opener(urllib.request.ProxyHandler({}))
for text, expected in [
    ("Мне грустно, включи что-нибудь весёлое", "happy"),
    ("Хочу чего-то грустного", "melancholy"),
    ("Хочу спокойную музыку", "calm"),
]:
    payload = {"model": "hf.co/taobao-mnn/MNN-Pocket-0.3B-GGUF:Q4_1", "stream": False,
               "messages": [{"role": "system", "content": "Return JSON with the requested music mood: happy, melancholy or calm."},
                            {"role": "user", "content": text}],
               "format": {"type":"object","properties":{"mood":{"type":"string","enum":["happy","melancholy","calm"]}},"required":["mood"]},
               "options":{"temperature":0,"num_predict":32,"num_ctx":1024,"num_gpu":0}}
    start = time.monotonic()
    request = urllib.request.Request("http://127.0.0.1:11434/api/chat",
        data=json.dumps(payload).encode(), headers={"Content-Type":"application/json"})
    with local.open(request, timeout=120) as response:
        result = json.loads(json.load(response)["message"]["content"])["mood"]
    print(text, result, expected, result == expected, round(time.monotonic()-start, 2), flush=True)
