const path = require("path");

require("dotenv").config({
  path: path.join(__dirname, ".env"),
});

const express = require("express");
const crypto = require("crypto");

const app = express();
app.use(express.json({ limit: "20kb" }));
app.use(express.static(path.join(__dirname, "public")));

const orders = new Map();
const usedTransactions = new Set();

const PORT = Number(process.env.PORT || 3000);
const BANK_ID = process.env.BANK_ID || "VPB";
const ACCOUNT_NO = process.env.ACCOUNT_NO || "";
const ACCOUNT_NAME = process.env.ACCOUNT_NAME || "";
console.log("Đường dẫn .env:", path.join(__dirname, ".env"));
console.log("Đã đọc số tài khoản:", ACCOUNT_NO.length > 0);
console.log("Đã đọc tên chủ tài khoản:", ACCOUNT_NAME.length > 0);
const SEPAY_WEBHOOK_KEY = process.env.SEPAY_WEBHOOK_KEY || "";

function publicOrder(order) {
  return {
    id: order.id,
    amount: order.amount,
    description: order.description,
    status: order.status,
    paidAt: order.paidAt || null,
    transactionId: order.transactionId || null,
    qrUrl:
      `https://img.vietqr.io/image/${encodeURIComponent(BANK_ID)}` +
      `-${encodeURIComponent(ACCOUNT_NO)}-compact2.png` +
      `?amount=${order.amount}` +
      `&addInfo=${encodeURIComponent(order.description)}` +
      `&accountName=${encodeURIComponent(ACCOUNT_NAME)}`,
  };
}

// Tạo đơn hàng
app.post("/api/orders", (req, res) => {
  const amount = Number(req.body?.amount);

  if (!Number.isSafeInteger(amount) || amount < 1000 || amount > 100000000) {
    return res.status(400).json({
      error: "Số tiền không hợp lệ",
    });
  }

  const id = crypto.randomBytes(6).toString("hex").toUpperCase();

  const order = {
    id,
    amount,
    description: `DH${id}`,
    status: "PENDING",
    createdAt: Date.now(),
  };

  orders.set(id, order);

  res.status(201).json(publicOrder(order));
});

// Kiểm tra trạng thái đơn
app.get("/api/orders/:id", (req, res) => {
  const order = orders.get(req.params.id);

  if (!order) {
    return res.status(404).json({
      error: "Không tìm thấy đơn hàng",
    });
  }

  res.json(publicOrder(order));
});

// So sánh API Key chống timing attack
function verifyApiKey(req) {
  if (!SEPAY_WEBHOOK_KEY || SEPAY_WEBHOOK_KEY.length < 32) {
    return false;
  }

  const header = req.get("authorization") || "";
  const prefix = "Apikey ";

  if (!header.startsWith(prefix)) return false;

  const received = Buffer.from(header.slice(prefix.length));
  const expected = Buffer.from(SEPAY_WEBHOOK_KEY);

  return (
    received.length === expected.length &&
    crypto.timingSafeEqual(received, expected)
  );
}

// Nhận webhook trực tiếp từ SePay
app.post("/api/webhooks/sepay", (req, res) => {
  if (!SEPAY_WEBHOOK_KEY || SEPAY_WEBHOOK_KEY.length < 32 || !ACCOUNT_NO) {
    return res.status(503).json({
      success: false,
      message: "Chưa cấu hình webhook",
    });
  }

  if (!verifyApiKey(req)) {
    return res.status(401).json({
      success: false,
      message: "API Key không hợp lệ",
    });
  }

  const data = req.body || {};

  const transactionId = String(data.id ?? "");
  const amount = data.transferAmount;
  const content = data.content;
  const type = data.transferType;
  const account = String(data.accountNumber ?? "");
  const gateway = String(data.gateway ?? "");

  // Chỉ nhận giao dịch tiền vào đúng tài khoản VPBank
  if (
    type !== "in" ||
    gateway.toUpperCase() !== "VPBANK" ||
    account !== ACCOUNT_NO ||
    !Number.isSafeInteger(amount) ||
    amount <= 0 ||
    !/^[0-9]+$/.test(transactionId) ||
    typeof content !== "string"
  ) {
    return res.status(200).json({
      success: true,
      message: "Giao dịch không phù hợp",
    });
  }

  // Chống xử lý trùng webhook
  if (usedTransactions.has(transactionId)) {
    return res.status(200).json({
      success: true,
      message: "Giao dịch đã xử lý",
    });
  }

  // Tìm mã đơn hàng trong nội dung chuyển khoản
  const match = content
    .toUpperCase()
    .match(/(?:^|[^A-Z0-9])DH([A-F0-9]{12})(?=$|[^A-Z0-9])/);

  if (!match) {
    return res.status(200).json({
      success: true,
      message: "Không có mã đơn hợp lệ",
    });
  }

  const order = orders.get(match[1]);

  if (!order || order.status !== "PENDING") {
    return res.status(200).json({
      success: true,
      message: "Đơn hàng không tồn tại hoặc đã xử lý",
    });
  }

  if (order.amount !== amount) {
    console.log("Sai số tiền:", {
      orderId: order.id,
      expected: order.amount,
      received: amount,
    });

    return res.status(200).json({
      success: true,
      message: "Số tiền không khớp",
    });
  }

  // Xác nhận thanh toán
  usedTransactions.add(transactionId);

  order.status = "PAID";
  order.paidAt = new Date().toISOString();
  order.transactionId = transactionId;

  console.log("THANH TOAN THANH CONG", {
    orderId: order.id,
    amount,
    transactionId,
  });

  return res.status(200).json({
    success: true,
  });
});

// Giữ nút demo trên giao diện nhưng vô hiệu hóa
app.post("/api/demo/pay/:id", (req, res) => {
  res.status(404).json({
    error: "Demo mode disabled",
  });
});

app.listen(PORT, "127.0.0.1", () => {
  console.log(`Server: http://localhost:${PORT}`);
  console.log("SePay webhook: /api/webhooks/sepay");
});
