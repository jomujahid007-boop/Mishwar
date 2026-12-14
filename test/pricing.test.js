import test from "node:test";
import assert from "node:assert/strict";
import { roadDistanceKm, quoteDelivery } from "../src/domain/pricing.js";

test("road distance applies 1.3 and rounds to one decimal", () => {
  assert.equal(roadDistanceKm(2.01), 2.6);
});
test("delivery bands and percentage boundaries match the specification", () => {
  assert.deepEqual([3, 3.1, 5, 5.1, 12, 12.1, 15].map(x => {
    const q = quoteDelivery(x); return [q.deliveryFeeSdg, q.courierPercent];
  }), [[10000,40],[15000,40],[15000,40],[22000,50],[27000,50],[32000,60],[32000,60]]);
});
test("distance beyond 15 km rounds each started extra kilometre upward", () => {
  assert.equal(quoteDelivery(15.1).deliveryFeeSdg, 35000);
  assert.equal(quoteDelivery(17).deliveryFeeSdg, 38000);
});
test("split is integer-safe and balances exactly", () => {
  const q = quoteDelivery(8);
  assert.equal(q.courierShareSdg + q.platformShareSdg, q.deliveryFeeSdg);
});
test("rejects negative and non-finite distances", () => {
  assert.throws(() => quoteDelivery(-1), RangeError);
  assert.throws(() => roadDistanceKm(Number.NaN), RangeError);
});
