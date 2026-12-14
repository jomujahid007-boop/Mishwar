import test from "node:test";
import assert from "node:assert/strict";
import { roadDistanceKm, quoteDelivery, COURIER_PERCENT } from "../src/domain/pricing.js";

test("road distance applies 1.3 and rounds to one decimal", () => {
  assert.equal(roadDistanceKm(2.01), 2.6);
});
test("delivery bands match the published SDG fee schedule", () => {
  assert.deepEqual([3, 3.1, 5, 5.1, 8, 8.1, 12, 12.1, 15].map(x => quoteDelivery(x).deliveryFeeSdg),
    [10000, 15000, 15000, 22000, 22000, 27000, 27000, 32000, 32000]);
});
test("driver share is fixed at 35% and platform share at 65% for every distance band", () => {
  assert.equal(COURIER_PERCENT, 35);
  for (const distance of [0, 3, 5.5, 10, 15, 15.1, 25]) {
    const q = quoteDelivery(distance);
    assert.equal(q.courierPercent, 35);
    assert.equal(q.platformPercent, 65);
    assert.equal(q.courierShareSdg, Math.floor((q.deliveryFeeSdg * 35) / 100));
    assert.equal(q.courierShareSdg + q.platformShareSdg, q.deliveryFeeSdg);
  }
});
test("distance beyond 15 km rounds each started extra kilometre upward", () => {
  assert.equal(quoteDelivery(15.1).deliveryFeeSdg, 35000);
  assert.equal(quoteDelivery(17).deliveryFeeSdg, 38000);
});
test("rejects negative and non-finite distances", () => {
  assert.throws(() => quoteDelivery(-1), RangeError);
  assert.throws(() => roadDistanceKm(Number.NaN), RangeError);
});
