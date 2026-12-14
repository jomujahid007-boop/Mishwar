export const COURIER_PERCENT = 35;

export const DELIVERY_BANDS = Object.freeze([
  { maxKm: 3, fee: 10000 },
  { maxKm: 5, fee: 15000 },
  { maxKm: 8, fee: 22000 },
  { maxKm: 12, fee: 27000 },
  { maxKm: 15, fee: 32000 },
]);

export function roadDistanceKm(straightLineKm, roadFactor = 1.3) {
  if (!Number.isFinite(straightLineKm) || straightLineKm < 0) throw new RangeError("Invalid straight-line distance");
  if (!Number.isFinite(roadFactor) || roadFactor <= 0) throw new RangeError("Invalid road factor");
  return Math.round(straightLineKm * roadFactor * 10) / 10;
}

export function quoteDelivery(distanceKm) {
  if (!Number.isFinite(distanceKm) || distanceKm < 0) throw new RangeError("Invalid distance");
  const distance = Math.round(distanceKm * 10) / 10;
  const band = DELIVERY_BANDS.find((item) => distance <= item.maxKm);
  const fee = band ? band.fee : 32000 + Math.ceil(distance - 15) * 3000;
  const courierShare = Math.floor((fee * COURIER_PERCENT) / 100);
  return Object.freeze({
    distanceKm: distance,
    deliveryFeeSdg: fee,
    courierPercent: COURIER_PERCENT,
    platformPercent: 100 - COURIER_PERCENT,
    courierShareSdg: courierShare,
    platformShareSdg: fee - courierShare,
  });
}
