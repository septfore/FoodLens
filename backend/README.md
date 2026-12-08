# FoodWise Backend (FastAPI)

Flutter uygulamasının konuştuğu tek kapı backend servisi.

## Kurulum (Windows PowerShell)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
```

## Çalıştırma

Emülatörün (`10.0.2.2`) bu sunucuya ulaşabilmesi için `--host 0.0.0.0` ile başlatın:

```powershell
cd backend
.\.venv\Scripts\python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Tarayıcıda kontrol:
- Sağlık ucu: `http://127.0.0.1:8000/v1/health`
- Otomatik API dokümantasyonu (Swagger): `http://127.0.0.1:8000/docs`

## Testleri çalıştırma

```powershell
cd backend
.\.venv\Scripts\python -m pytest -v
```

## Demo ürünleri Supabase'e yükleme (tek seferlik)

```powershell
cd backend
.\.venv\Scripts\python -m scripts.seed_products
```

*(İsteğe bağlı olarak `--fetch-off --per-category 5` eklenerek Open Food Facts Türkiye ürünlerinden hız sınırına uygun ek örnekler çekilebilir.)*
