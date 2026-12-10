FROM python:3.11-slim
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg libgomp1 curl && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir 'numpy<2' 'psycopg[binary]' 'essentia-tensorflow==2.1b6.dev1389'
COPY models.sh .
RUN sh models.sh
COPY worker.py .
CMD ["python","-u","worker.py"]
