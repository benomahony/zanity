const { trace } = require("@opentelemetry/api");
const express = require("express");
const tracer = trace.getTracer("orders");
const app = express();
const cache = new Map();

function listOrders(req, res) {
  res.json([]);
}

function order(id) {
  return { id };
}

app.get("/orders", listOrders);
cache.get("recent", () => load());
cache.put("latest", order);

module.exports = { app, tracer };
