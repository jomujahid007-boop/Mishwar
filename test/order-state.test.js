import test from "node:test";
import assert from "node:assert/strict";
import { canTransition, assertTransition, isTerminal } from "../src/domain/order-state.js";

test("payment must be verified before merchant acceptance", () => {
  assert.equal(canTransition("PLACED", "ACCEPTED"), false);
  assert.equal(canTransition("PLACED", "ACCEPTED", { paymentVerified: true }), true);
});
test("delivery requires verified handover", () => {
  assert.equal(canTransition("ON_THE_WAY", "DELIVERED"), false);
  assert.equal(canTransition("ON_THE_WAY", "DELIVERED", { handoverVerified: true }), true);
});
test("only defined state transitions are accepted", () => {
  assert.deepEqual(assertTransition("READY", "ASSIGNED"), { from: "READY", to: "ASSIGNED" });
  assert.throws(() => assertTransition("PLACED", "DELIVERED"), /ORDER_TRANSITION_NOT_ALLOWED/);
});
test("terminal states cannot transition", () => {
  for (const s of ["DELIVERED", "REJECTED", "CANCELLED", "EXPIRED"]) {
    assert.equal(isTerminal(s), true);
    assert.equal(canTransition(s, "PLACED"), false);
  }
});
