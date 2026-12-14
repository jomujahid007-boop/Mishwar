export const ORDER_STATUS = Object.freeze({
  PLACED: "PLACED", ACCEPTED: "ACCEPTED", PREPARING: "PREPARING",
  READY: "READY", ASSIGNED: "ASSIGNED", PICKED_UP: "PICKED_UP",
  ON_THE_WAY: "ON_THE_WAY", DELIVERED: "DELIVERED",
  REJECTED: "REJECTED", CANCELLED: "CANCELLED", EXPIRED: "EXPIRED",
});

const NEXT = Object.freeze({
  PLACED: ["ACCEPTED", "REJECTED", "CANCELLED", "EXPIRED"],
  ACCEPTED: ["PREPARING", "CANCELLED"],
  PREPARING: ["READY", "CANCELLED"],
  READY: ["ASSIGNED", "CANCELLED"],
  ASSIGNED: ["PICKED_UP", "CANCELLED"],
  PICKED_UP: ["ON_THE_WAY"],
  ON_THE_WAY: ["DELIVERED"],
  DELIVERED: [], REJECTED: [], CANCELLED: [], EXPIRED: [],
});

export function canTransition(current, next, { paymentVerified = false, handoverVerified = false } = {}) {
  if (!Object.hasOwn(NEXT, current) || !NEXT[current].includes(next)) return false;
  if (current === "PLACED" && next === "ACCEPTED" && !paymentVerified) return false;
  if (current === "ON_THE_WAY" && next === "DELIVERED" && !handoverVerified) return false;
  return true;
}

export function assertTransition(current, next, guards = {}) {
  if (!canTransition(current, next, guards)) {
    throw new Error("ORDER_TRANSITION_NOT_ALLOWED");
  }
  return { from: current, to: next };
}

export function isTerminal(status) {
  return ["DELIVERED", "REJECTED", "CANCELLED", "EXPIRED"].includes(status);
}
