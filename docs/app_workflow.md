# BiConcept app workflow

BiConcept opens on a PIN lock. The keypad digits shuffle each time. The screen shows a hint letter; enter the matching PIN.

| Hint | PIN | Opens |
|---|---|---|
| A | 2201 | Staff studio (`/app`) |
| B | 2701 | Staff studio (`/app`) |
| V | 1997 | Staff studio (`/app`) |

Every unlock is staff (super admin) in the studio. Client and vendor portals are not used.

```
PIN lock (/pin)  →  Staff studio /app
```

---

## 1. Staff studio (`/app`)

Staff land in the estimate CRM. Sidebar (desktop) or bottom nav (compact):

**Home → Estimates → Clients → Realty → Calendar → Rates** (Settings sits next to the MS agent button)

The agent panel sits on the right (desktop) or as a sheet (compact). It can search the rate card, create or edit quotations, and update clients.

Cloud sync starts with the studio. Clients, estimates, catalog overlay, and company prefs write to Appwrite using the signed-in session.

### 1.1 Home

Dashboard of estimate counts and status. Jump to Estimates (optionally filtered), Calendar, or **Real estate CRM**.

### 1.1b Real estate CRM

Nav **Realty** (also Home or Settings). Add a project (name, type, city, location, details, amenities). Open it and add inventory units (apartment, villa, plot, office, …) with type, status, area, price, and notes.

### 1.2 New estimate (5 steps)

Estimates tab **+** (or from a client):

1. **Project** — client, project, date, carpet area, estimate type.
2. **Areas** — rooms / zones from the rate card (or add one).
3. **Types** — work types (flooring, HVAC, …). At least one required.
4. **Scopes** — line items and quantities. Typical scopes pre-fill if none are picked.
5. **Terms** — terms and conditions.

**Build quotation** opens the editor.

### 1.3 Quotation editor

Left header: estimate logo (Settings upload, else `biconcept_logo.png`), address, phone. Right: client / project / type.

Each line:

| Field | Role |
|---|---|
| S.No / scope / description | What is being priced |
| Picture | Optional item photo (`portfolio_images`) |
| Unit, unit rate, qty | Inputs |
| Price | Unit rate × qty (read-only) |
| Discount % | 0–100 |
| Net price | Price after discount (GST and totals use this) |

Save statuses: Drafted → Completed → Finalized.

Also: catalog fill, confirm quantities, terms, payment schedule from T&C percentages, PDF / Excel export (browser download on web).

### 1.4 Clients

CRM list. Add a client, open their quotations, start an estimate for that client. Syncs to Appwrite `clients`. On an Android phone, Settings → **Client caller ID** can show a popup with the client name when they call. Unknown numbers stay silent.

### 1.5 Calendar

Follow-ups and dates tied to estimates and clients.

### 1.6 Rates

Rate card: areas, work types, scopes, suggested rates. Used by new estimates and the agent.

### 1.7 Settings

Organizational defaults saved to the company prefs payload:

- **Client caller ID** (Android): popup only when the caller is a saved client
- Brand name, **estimate logo** (estimates only), address, phone, GST %, HVAC GST %
- Agent / Cloudflare override (production tokens belong in GitHub secrets)
- Updates, theme, cache backup

---

## 2. Staff admin (permission-gated)

From the studio / admin menus. Missing permission → `/403`.

**Lead to job**

1. Staff open **Enquiries** or **Requests**.
2. Convert to a quotation (`/admin/quotations`) or a studio estimate (`/app`).
3. Accepted work becomes a **Project** (milestones, tasks, documents, vendors).

**Buy side**

1. Create **RFQ** → send to vendors → compare quotes → award.
2. Raise **Purchase order**.
3. Vendor submits a **bill** → approval → vendor payment.

**Sell side**

1. Create **Invoice** from the job / quotation.
2. Record **Payment**, credit / debit notes, expenses.
3. GST, TDS, e-invoice, e-way bill, ledgers, audit as needed.

**People**

Settings / **Team members**: invite architect, accountant, vendor, or client.

---

## 3. Data that moves

| What | Where |
|---|---|
| Session | Appwrite Auth |
| Role / users | `users` table + team membership |
| Clients, estimates, company prefs | Appwrite tables; company `payload` JSON holds address, GST, estimate logo file id |
| Catalog overlay | Local cache + Appwrite catalog rows |
| Estimate / portfolio images | `portfolio_images` bucket |

---

## 4. Core happy path

```
Staff /app
     │
New estimate (5 steps)
     │
Quotation editor
(picture, price, discount %, net price)
     │
Save + PDF/Excel
     │
Project  →  Invoice  →  Payment
```
