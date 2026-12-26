# FoodWise FastAPI Backend — Google Cloud Run üretim konteyneri
#
# Bu Dockerfile repo kökünden derlenir (`gcloud run deploy foodwise-api --source .`
# veya `docker build -t foodwise-api .`). Böylece hem `backend/app` kodu hem de
# `database/seed/*.csv` doğrulanan sözlük/katalog dosyaları tek pakette yer alır;
# `.dockerignore` ise `mobile/`, `.venv/`, `.env` ve test dosyalarını hariç tutar.

FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PORT=8080 \
    ENVIRONMENT=production \
    PYTHONPATH=/app/backend \
    SEED_DIR=/app/database/seed

WORKDIR /app

# Kök olmayan (non-root) uygulama kullanıcısı
RUN useradd --create-home --shell /usr/sbin/nologin appuser

# Önce yalnızca bağımlılık listesini kopyala (Docker katman önbelleği için)
COPY backend/requirements.txt /app/backend/requirements.txt
RUN pip install --no-cache-dir -r /app/backend/requirements.txt

# Uygulama kodu ve doğrulanan CSV sözlük / katalog verileri
COPY backend/app /app/backend/app
COPY database/seed /app/database/seed

RUN chown -R appuser:appuser /app

USER appuser
WORKDIR /app/backend

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import os, urllib.request; port = os.getenv('PORT', '8080'); urllib.request.urlopen(f'http://127.0.0.1:{port}/v1/health', timeout=3)" || exit 1

# Cloud Run $PORT değişkenini enjekte eder; `exec` ile SIGTERM doğrudan uvicorn'a iletilir
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8080} --proxy-headers --forwarded-allow-ips='*' --workers 1"]
