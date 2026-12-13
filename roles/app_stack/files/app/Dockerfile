FROM python:3.12-slim
WORKDIR /app
RUN pip install --no-cache-dir flask==3.0.3 psycopg2-binary==2.9.9 waitress==3.0.0
COPY app.py .
ENV PYTHONUNBUFFERED=1
# Single process as PID 1: an OOM kill restarts the whole container.
CMD ["waitress-serve", "--threads=32", "--listen=0.0.0.0:8000", "--channel-timeout=30", "app:app"]
