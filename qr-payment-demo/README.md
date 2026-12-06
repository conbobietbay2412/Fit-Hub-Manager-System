# QR Payment Demo (Node.js)

## Run

Requires Node.js 18+.

```bash
npm install
cp .env.example .env
npm start
```

Windows PowerShell: `Copy-Item .env.example .env`.

Open http://localhost:3000. Edit `.env` with **your own** BANK_ID, ACCOUNT_NO, ACCOUNT_NAME before generating a real transfer QR. Example account details are placeholders.

## Test without real money

1. Create an order for 15,000 VND.
2. Click **Giả lập đã nhận đúng tiền**.
3. The backend changes status to PAID; the frontend polls every 2 seconds.

## Test a normalized webhook manually

Set a strong `WEBHOOK_SECRET` in `.env` and restart. Create an order and copy its description, then:

```bash
curl -X POST http://localhost:3000/api/webhooks/bank \
  -H 'Content-Type: application/json' \
  -H 'x-webhook-secret: YOUR_SECRET' \
  -d '{"transactionId":"BANK-TEST-001","amount":15000,"description":"DHREPLACE_WITH_12_HEX_CHARS","type":"IN"}'
```

Replace the reference and amount with the actual order values. A duplicate transaction ID or wrong amount will be rejected.

## Real bank payment integration

**Important:** Generating a VietQR image does not notify this app when money arrives. For real automatic confirmation you must integrate an authorized bank transaction provider such as SePay/payOS or a bank API.

The `/api/webhooks/bank` endpoint accepts a **normalized internal schema**, not a provider-native webhook. Build an adapter that:
1. Authenticates the actual provider's webhook using the provider's current documented verification method.
2. Validates incoming transfer, recipient bank account and currency (VND).
3. Maps verified provider fields to `{transactionId, amount, description, type:'IN'}`.
4. Forwards the event securely to the internal endpoint, or invokes the settlement function within the same server.
5. Ensures unique transaction IDs, exact amount, unique order references and durable persistence.

For production: use a real database, transaction locks, HTTPS, an authenticated provider webhook, expiration/reconciliation rules, retry handling and audit logs. Keep `ENABLE_DEMO_PAYMENT=false` on any publicly accessible deployment. The demo binds to localhost intentionally; deploy behind a properly secured reverse proxy only after implementing the production safeguards.
