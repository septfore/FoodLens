"""Tek sayfalık, anahtar korumalı yönetici moderasyon paneli (`GET /admin`).

Güvenlik ilkeleri:
- HTML yanıtı hiçbir gizli anahtar veya ürün önerisi verisi içermez.
- Yönetici anahtarı yalnızca tarayıcı oturumu boyunca (`sessionStorage`) tutulur
  ve tüm API çağrılarında `X-Admin-Key` başlığıyla gönderilir.
- Kullanıcıdan gelen tüm metin alanları DOM'a yalnızca `textContent` ile yazılır
  (`innerHTML` kullanılmaz — XSS korumalıdır).
"""

from __future__ import annotations

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

router = APIRouter(include_in_schema=False)

_ADMIN_PANEL_HTML = """<!DOCTYPE html>
<html lang="tr">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>FoodWise · Ürün Moderasyon Paneli</title>
  <style>
    :root {
      --bg: #f4f7f6;
      --surface: #ffffff;
      --surface-soft: #f8faf9;
      --border: #dce5e2;
      --text: #142622;
      --muted: #5a6f6a;
      --primary: #0f766e;
      --primary-dark: #115e59;
      --primary-soft: #e6f4f1;
      --ok-bg: #e6f4ea;
      --ok-text: #137333;
      --warn-bg: #fef3c7;
      --warn-text: #92400e;
      --danger: #dc2626;
      --danger-soft: #fee2e2;
      --danger-text: #991b1b;
      --radius: 14px;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.45;
    }
    .topbar {
      position: sticky;
      top: 0;
      z-index: 20;
      background: var(--surface);
      border-bottom: 1px solid var(--border);
      padding: 12px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
    }
    .brand {
      display: flex;
      align-items: center;
      gap: 10px;
      font-weight: 700;
      font-size: 16px;
    }
    .brand-dot {
      width: 11px;
      height: 11px;
      border-radius: 999px;
      background: var(--primary);
      display: inline-block;
    }
    .top-actions {
      display: flex;
      align-items: center;
      gap: 8px;
    }
    .container {
      max-width: 920px;
      margin: 20px auto 48px;
      padding: 0 14px;
    }
    .card {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: var(--radius);
      padding: 16px;
      margin-bottom: 14px;
      box-shadow: 0 1px 3px rgba(15, 35, 30, 0.04);
    }
    .login-card {
      max-width: 440px;
      margin: 48px auto;
      padding: 24px;
    }
    h1, h2, h3 { margin: 0 0 8px; }
    h2 { font-size: 18px; }
    .muted { color: var(--muted); font-size: 13px; }
    input[type="password"], input[type="text"] {
      width: 100%;
      padding: 11px 12px;
      border: 1px solid var(--border);
      border-radius: 10px;
      font-size: 14px;
      background: #fff;
      color: var(--text);
      outline: none;
    }
    input:focus { border-color: var(--primary); box-shadow: 0 0 0 3px rgba(15,118,110,0.12); }
    .btn {
      border: none;
      border-radius: 10px;
      padding: 10px 14px;
      font-size: 14px;
      font-weight: 600;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      transition: opacity 0.15s, background 0.15s;
    }
    .btn:disabled { opacity: 0.55; cursor: not-allowed; }
    .btn-primary { background: var(--primary); color: #fff; }
    .btn-primary:hover:not(:disabled) { background: var(--primary-dark); }
    .btn-approve { background: #15803d; color: #fff; }
    .btn-approve:hover:not(:disabled) { background: #166534; }
    .btn-reject { background: var(--danger-soft); color: var(--danger-text); border: 1px solid #fecaca; }
    .btn-reject:hover:not(:disabled) { background: #fecaca; }
    .btn-ghost { background: var(--surface-soft); color: var(--text); border: 1px solid var(--border); }
    .btn-ghost:hover:not(:disabled) { background: #ebf0ee; }
    .tabs {
      display: flex;
      gap: 8px;
      flex-wrap: wrap;
      margin-bottom: 14px;
    }
    .tab {
      background: var(--surface);
      border: 1px solid var(--border);
      color: var(--muted);
      border-radius: 999px;
      padding: 8px 14px;
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
    }
    .tab.active {
      background: var(--primary);
      border-color: var(--primary);
      color: #fff;
    }
    .pill-row {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
      margin: 8px 0;
    }
    .pill {
      display: inline-flex;
      align-items: center;
      padding: 3px 9px;
      border-radius: 999px;
      font-size: 12px;
      font-weight: 600;
      background: var(--surface-soft);
      border: 1px solid var(--border);
      color: var(--text);
    }
    .pill-ok { background: var(--ok-bg); border-color: #bbf7d0; color: var(--ok-text); }
    .pill-warn { background: var(--warn-bg); border-color: #fde68a; color: var(--warn-text); }
    .pill-danger { background: var(--danger-soft); border-color: #fecaca; color: var(--danger-text); }
    .pill-primary { background: var(--primary-soft); border-color: #b7e4dc; color: var(--primary-dark); }
    .sub-header {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      gap: 10px;
      flex-wrap: wrap;
    }
    .sub-title { font-size: 17px; font-weight: 700; margin: 0; }
    .section-box {
      background: var(--surface-soft);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 10px 12px;
      margin-top: 10px;
      font-size: 13px;
    }
    .section-label {
      font-size: 11px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--muted);
      margin-bottom: 5px;
    }
    .nut-grid {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 8px;
      margin-top: 6px;
    }
    @media (max-width: 600px) {
      .nut-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }
    .nut-cell {
      background: #fff;
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 6px 8px;
    }
    .nut-cell .k { font-size: 11px; color: var(--muted); }
    .nut-cell .v { font-size: 13px; font-weight: 700; }
    .warning-list {
      margin: 6px 0 0;
      padding-left: 18px;
      color: var(--warn-text);
      font-size: 13px;
    }
    .action-bar {
      margin-top: 14px;
      padding-top: 12px;
      border-top: 1px solid var(--border);
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .action-buttons {
      display: flex;
      gap: 10px;
      flex-wrap: wrap;
    }
    .action-buttons .btn { flex: 1 1 160px; }
    .error-banner {
      background: var(--danger-soft);
      color: var(--danger-text);
      border: 1px solid #fecaca;
      border-radius: 10px;
      padding: 10px 12px;
      font-size: 13px;
      margin-top: 12px;
    }
    .empty-box {
      text-align: center;
      padding: 36px 16px;
      color: var(--muted);
    }
    .toast {
      position: fixed;
      bottom: 20px;
      right: 20px;
      left: 20px;
      max-width: 480px;
      margin: 0 auto;
      background: #142622;
      color: #fff;
      padding: 12px 16px;
      border-radius: 12px;
      font-size: 14px;
      box-shadow: 0 8px 24px rgba(0, 0, 0, 0.2);
      z-index: 50;
      display: none;
    }
    .hidden { display: none !important; }
  </style>
</head>
<body>
  <header class="topbar">
    <div class="brand">
      <span class="brand-dot"></span>
      <span>FoodWise · Moderasyon Paneli</span>
    </div>
    <div id="topActions" class="top-actions hidden">
      <button id="refreshBtn" class="btn btn-ghost" type="button">Yenile</button>
      <button id="logoutBtn" class="btn btn-ghost" type="button">Çıkış</button>
    </div>
  </header>

  <main class="container">
    <!-- Giriş Kartı -->
    <section id="loginSection" class="card login-card">
      <h2>Yönetici Girişi</h2>
      <p class="muted">
        Devam etmek için <code>backend/.env</code> içindeki <code>ADMIN_API_KEY</code>
        değerini girin. Anahtar yalnızca bu tarayıcı sekmesinde geçici tutulur.
      </p>
      <form id="loginForm" style="margin-top: 14px; display: flex; flex-direction: column; gap: 10px;">
        <input
          id="adminKeyInput"
          type="password"
          autocomplete="off"
          placeholder="ADMIN_API_KEY değeri (başında ADMIN_API_KEY= olmadan)"
          required
        />
        <button id="loginBtn" class="btn btn-primary" type="submit">Panele Gir</button>
      </form>
      <div id="loginError" class="error-banner hidden"></div>
    </section>

    <!-- Panel İçeriği -->
    <section id="panelSection" class="hidden">
      <div class="tabs" role="tablist">
        <button class="tab active" data-status="pending" type="button">Bekleyenler</button>
        <button class="tab" data-status="approved" type="button">Onaylananlar</button>
        <button class="tab" data-status="rejected" type="button">Reddedilenler</button>
      </div>
      <div id="summaryLine" class="muted" style="margin-bottom: 10px;"></div>
      <div id="panelError" class="error-banner hidden"></div>
      <div id="listContainer"></div>
    </section>
  </main>

  <div id="toast" class="toast" role="status"></div>

  <script>
    (function () {
      const STORAGE_KEY = "foodwise_admin_session_key";
      let adminKey = sessionStorage.getItem(STORAGE_KEY) || "";
      let activeStatus = "pending";

      const loginSection = document.getElementById("loginSection");
      const panelSection = document.getElementById("panelSection");
      const topActions = document.getElementById("topActions");
      const loginForm = document.getElementById("loginForm");
      const adminKeyInput = document.getElementById("adminKeyInput");
      const loginBtn = document.getElementById("loginBtn");
      const loginError = document.getElementById("loginError");
      const panelError = document.getElementById("panelError");
      const summaryLine = document.getElementById("summaryLine");
      const listContainer = document.getElementById("listContainer");
      const refreshBtn = document.getElementById("refreshBtn");
      const logoutBtn = document.getElementById("logoutBtn");
      const toastEl = document.getElementById("toast");
      const tabButtons = Array.from(document.querySelectorAll(".tab"));

      let toastTimer = null;
      function showToast(msg) {
        toastEl.textContent = msg;
        toastEl.style.display = "block";
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => { toastEl.style.display = "none"; }, 3500);
      }

      function setLoggedIn(isLoggedIn) {
        loginSection.classList.toggle("hidden", isLoggedIn);
        panelSection.classList.toggle("hidden", !isLoggedIn);
        topActions.classList.toggle("hidden", !isLoggedIn);
      }

      function el(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined && text !== null) node.textContent = String(text);
        return node;
      }

      function formatDate(iso) {
        if (!iso) return "—";
        const d = new Date(iso);
        if (Number.isNaN(d.getTime())) return iso;
        return d.toLocaleString("tr-TR", {
          day: "2-digit", month: "2-digit", year: "numeric",
          hour: "2-digit", minute: "2-digit"
        });
      }

      function fmtNum(v, unit) {
        if (v === null || v === undefined) return "—";
        return unit ? `${v} ${unit}` : String(v);
      }

      async function apiFetch(path, options) {
        const opts = Object.assign({}, options || {});
        opts.headers = Object.assign({
          "X-Admin-Key": adminKey,
          "Accept": "application/json"
        }, opts.headers || {});
        const resp = await fetch(path, opts);
        let data = null;
        try { data = await resp.json(); } catch (_) {}
        return { ok: resp.ok, status: resp.status, data };
      }

      async function loadSubmissions() {
        panelError.classList.add("hidden");
        listContainer.textContent = "";
        summaryLine.textContent = "Yükleniyor...";

        const res = await apiFetch(`/v1/admin/submissions?status=${encodeURIComponent(activeStatus)}&limit=100`);
        if (!res.ok) {
          const msg = (res.data && res.data.error && res.data.error.message) || `İstek başarısız (HTTP ${res.status}).`;
          if (res.status === 403 || res.status === 503) {
            adminKey = "";
            sessionStorage.removeItem(STORAGE_KEY);
            setLoggedIn(false);
            loginError.textContent = msg;
            loginError.classList.remove("hidden");
            return false;
          }
          panelError.textContent = msg;
          panelError.classList.remove("hidden");
          summaryLine.textContent = "";
          return false;
        }

        const items = (res.data && Array.isArray(res.data.submissions)) ? res.data.submissions : [];
        const statusNames = {
          pending: "onay bekleyen",
          approved: "onaylanmış",
          rejected: "reddedilmiş"
        };
        summaryLine.textContent = `Toplam ${items.length} ${statusNames[activeStatus] || activeStatus} öneri listeleniyor.`;

        if (items.length === 0) {
          const emptyCard = el("div", "card empty-box");
          emptyCard.appendChild(el("div", "", `Bu sekmede (${statusNames[activeStatus] || activeStatus}) kayıt bulunmuyor.`));
          listContainer.appendChild(emptyCard);
          return true;
        }

        items.forEach(item => listContainer.appendChild(renderSubmissionCard(item)));
        return true;
      }

      function renderSubmissionCard(sub) {
        const payload = sub.payload || {};
        const pre = sub.precheck || {};
        const card = el("article", "card");

        // Üst başlık
        const header = el("div", "sub-header");
        const titleWrap = el("div");
        titleWrap.appendChild(el("h3", "sub-title", payload.name || "İsimsiz Ürün"));
        const metaParts = [];
        if (payload.brand) metaParts.push(payload.brand);
        metaParts.push(`Barkod: ${sub.barcode}`);
        if (payload.quantity_value && payload.quantity_unit) {
          metaParts.push(`${payload.quantity_value} ${payload.quantity_unit}`);
        }
        titleWrap.appendChild(el("div", "muted", metaParts.join(" · ")));
        header.appendChild(titleWrap);

        const recBadge = pre.recommendation === "ready_for_review"
          ? el("span", "pill pill-ok", "✓ İncelemeye Hazır")
          : el("span", "pill pill-warn", "⚠ Dikkat Gerektirir");
        header.appendChild(recBadge);
        card.appendChild(header);

        // Bilgi rozetleri
        const pills = el("div", "pill-row");
        if (payload.category_tag) pills.appendChild(el("span", "pill", `Kategori: ${payload.category_tag}`));
        if (payload.product_group_key) pills.appendChild(el("span", "pill pill-primary", `Marka Grubu: ${payload.product_group_key}`));
        pills.appendChild(el("span", "pill", `${pre.additive_count || 0} katkı (E-kod)`));
        pills.appendChild(el("span", "pill", `Gönderim: ${formatDate(sub.submitted_at)}`));
        if (pre.existing_in_catalog) {
          pills.appendChild(el("span", "pill pill-warn", `Katalogda mevcut (${pre.existing_source || "-"})`));
        }
        card.appendChild(pills);

        // Ön-kontrol uyarıları ve alerjen önizlemesi
        const hasWarnings = Array.isArray(pre.warnings_tr) && pre.warnings_tr.length > 0;
        const hasUnknown = Array.isArray(pre.unknown_ingredients) && pre.unknown_ingredients.length > 0;
        const hasAllergens = Array.isArray(pre.detected_allergens) && pre.detected_allergens.length > 0;
        const hasAi = pre.ai_status === "used" && (pre.ai_summary_tr || (pre.ai_flags && pre.ai_flags.length));

        if (hasWarnings || hasUnknown || hasAllergens || hasAi) {
          const preBox = el("div", "section-box");
          preBox.appendChild(el("div", "section-label", "Otomatik Ön-Kontrol Raporu"));

          if (hasAllergens) {
            const aRow = el("div", "pill-row");
            pre.detected_allergens.forEach(a => aRow.appendChild(el("span", "pill pill-danger", a)));
            preBox.appendChild(aRow);
          }

          if (hasUnknown) {
            const uRow = el("div", "pill-row");
            pre.unknown_ingredients.forEach(u => uRow.appendChild(el("span", "pill pill-warn", `Tanınmayan: ${u}`)));
            preBox.appendChild(uRow);
          }

          if (hasWarnings) {
            const ul = el("ul", "warning-list");
            pre.warnings_tr.forEach(w => ul.appendChild(el("li", "", w)));
            preBox.appendChild(ul);
          }

          if (hasAi) {
            const aiDiv = el("div", "", "");
            aiDiv.style.marginTop = "8px";
            aiDiv.appendChild(el("strong", "", "Gemini Ön-Kontrol: "));
            aiDiv.appendChild(document.createTextNode(pre.ai_summary_tr || ""));
            preBox.appendChild(aiDiv);
            if (Array.isArray(pre.ai_flags) && pre.ai_flags.length > 0) {
              const fRow = el("div", "pill-row");
              pre.ai_flags.forEach(f => fRow.appendChild(el("span", "pill pill-warn", f)));
              preBox.appendChild(fRow);
            }
          }
          card.appendChild(preBox);
        }

        // İçindekiler metni
        const ingBox = el("div", "section-box");
        ingBox.appendChild(el("div", "section-label", "İçindekiler Metni"));
        ingBox.appendChild(el("div", "", payload.ingredients_text || "—"));
        card.appendChild(ingBox);

        // Besin değerleri tablosu
        const unitLabel = payload.quantity_unit === "ml" ? "100 ml" : "100 g";
        const nutBox = el("div", "section-box");
        nutBox.appendChild(el("div", "section-label", `Besin Değerleri (${unitLabel} başına)`));
        const grid = el("div", "nut-grid");
        const nutItems = [
          ["Enerji", fmtNum(payload.energy_kcal, "kcal")],
          ["Yağ", fmtNum(payload.fat_g, "g")],
          ["Doymuş Yağ", fmtNum(payload.saturated_fat_g, "g")],
          ["Karbonhidrat", fmtNum(payload.carbohydrates_g, "g")],
          ["Şeker", fmtNum(payload.sugars_g, "g")],
          ["Lif", fmtNum(payload.fiber_g, "g")],
          ["Protein", fmtNum(payload.protein_g, "g")],
          ["Tuz", fmtNum(payload.salt_g, "g")],
        ];
        nutItems.forEach(([k, v]) => {
          const cell = el("div", "nut-cell");
          cell.appendChild(el("div", "k", k));
          cell.appendChild(el("div", "v", v));
          grid.appendChild(cell);
        });
        nutBox.appendChild(grid);
        card.appendChild(nutBox);

        // Aksiyon veya sonuç alanı
        const actionBar = el("div", "action-bar");
        if (sub.status === "pending") {
          const noteInput = document.createElement("input");
          noteInput.type = "text";
          noteInput.placeholder = "İnceleme notu (isteğe bağlı — ör. Ambalaj doğrulandı / Besin değeri hatalı)";
          actionBar.appendChild(noteInput);

          const btnRow = el("div", "action-buttons");
          const approveBtn = el("button", "btn btn-approve", "✓ Onayla ve Kataloğa Ekle");
          approveBtn.type = "button";
          const rejectBtn = el("button", "btn btn-reject", "✕ Reddet");
          rejectBtn.type = "button";

          async function handleReview(action) {
            approveBtn.disabled = true;
            rejectBtn.disabled = true;
            const res = await apiFetch(
              `/v1/admin/submissions/${encodeURIComponent(sub.id)}/${action}`,
              {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ reviewer_note: noteInput.value.trim() || null })
              }
            );
            if (!res.ok) {
              const msg = (res.data && res.data.error && res.data.error.message) || `İşlem başarısız (HTTP ${res.status}).`;
              showToast(msg);
              approveBtn.disabled = false;
              rejectBtn.disabled = false;
              return;
            }
            showToast((res.data && res.data.message_tr) || "İşlem tamamlandı.");
            await loadSubmissions();
          }

          approveBtn.addEventListener("click", () => handleReview("approve"));
          rejectBtn.addEventListener("click", () => handleReview("reject"));

          btnRow.appendChild(approveBtn);
          btnRow.appendChild(rejectBtn);
          actionBar.appendChild(btnRow);
        } else {
          const statusPill = sub.status === "approved"
            ? el("span", "pill pill-ok", "Onaylandı · Ortak Kataloğa Eklendi")
            : el("span", "pill pill-danger", "Reddedildi");
          const infoRow = el("div", "pill-row");
          infoRow.appendChild(statusPill);
          if (sub.reviewed_at) {
            infoRow.appendChild(el("span", "pill", `Karar: ${formatDate(sub.reviewed_at)}`));
          }
          actionBar.appendChild(infoRow);
          if (sub.reviewer_note) {
            actionBar.appendChild(el("div", "muted", `Not: ${sub.reviewer_note}`));
          }
        }
        card.appendChild(actionBar);
        return card;
      }

      loginForm.addEventListener("submit", async (e) => {
        e.preventDefault();
        loginError.classList.add("hidden");
        const raw = adminKeyInput.value.trim();
        // Kullanıcı yanlışlıkla "ADMIN_API_KEY=..." yapıştırırsa otomatik temizle
        adminKey = raw.startsWith("ADMIN_API_KEY=") ? raw.slice("ADMIN_API_KEY=".length).trim() : raw;
        if (!adminKey) return;

        loginBtn.disabled = true;
        sessionStorage.setItem(STORAGE_KEY, adminKey);
        setLoggedIn(true);
        const ok = await loadSubmissions();
        loginBtn.disabled = false;
        if (ok) {
          adminKeyInput.value = "";
        }
      });

      tabButtons.forEach(btn => {
        btn.addEventListener("click", () => {
          activeStatus = btn.dataset.status || "pending";
          tabButtons.forEach(b => b.classList.toggle("active", b === btn));
          loadSubmissions();
        });
      });

      refreshBtn.addEventListener("click", () => loadSubmissions());
      logoutBtn.addEventListener("click", () => {
        adminKey = "";
        sessionStorage.removeItem(STORAGE_KEY);
        listContainer.textContent = "";
        setLoggedIn(false);
      });

      if (adminKey) {
        setLoggedIn(true);
        loadSubmissions();
      } else {
        setLoggedIn(false);
      }
    })();
  </script>
</body>
</html>
"""


@router.get("/admin", response_class=HTMLResponse)
async def admin_moderation_panel() -> HTMLResponse:
    """Tarayıcı üzerinden çalışan tek sayfalık moderasyon panelini sunar."""
    return HTMLResponse(content=_ADMIN_PANEL_HTML)
