import test from "node:test";
import assert from "node:assert/strict";
import { roadDistanceKm, quoteDelivery } from "../src/domain/pricing.js";

test("road distance applies 1.3 and rounds to one decimal", () => {
  assert.equal(roadDistanceKm(2.01), 2.6);
});
test("delivery fees and courier shares match every specified distance boundary", () => {
  const cases = [
    [3, 10000, 40], [3.1, 15000, 40], [5, 15000, 40],
    [5.1, 22000, 50], [8, 22000, 50], [8.1, 27000, 50],
    [12, 27000, 50], [12.1, 32000, 60], [15, 32000, 60],
    [15.1, 35000, 60], [17, 38000, 60],
  ];
  for (const [distance, fee, courierPercent] of cases) {
    const quote = quoteDelivery(distance);
    assert.equal(quote.deliveryFeeSdg, fee, `fee at ${distance} km`);
    assert.equal(quote.courierPercent, courierPercent, `courier share at ${distance} km`);
    assert.equal(quote.platformPercent, 100 - courierPercent);
    assert.equal(quote.courierShareSdg, Math.floor((fee * courierPercent) / 100));
    assert.equal(quote.courierShareSdg + quote.platformShareSdg, fee);
  }
});
test("rejects negative and non-finite distances", () => {
  assert.throws(() => quoteDelivery(-1), RangeError);
  assert.throws(() => roadDistanceKm(Number.NaN), RangeError);
});
