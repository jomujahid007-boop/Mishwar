export const DELIVERY_BANDS = Object.freeze([
  { maxKm: 3, fee: 10000, courierPercent: 40 },
  { maxKm: 5, fee: 15000, courierPercent: 40 },
  { maxKm: 8, fee: 22000, courierPercent: 50 },
  { maxKm: 12, fee: 27000, courierPercent: 50 },
  { maxKm: 15, fee: 32000, courierPercent: 60 },
]);

export function roadDistanceKm(straightLineKm, roadFactor = 1.3) {
  if (!Number.isFinite(straightLineKm) || straightLineKm < 0) throw new RangeError("Invalid straight-line distance");
  if (!Number.isFinite(roadFactor) || roadFactor <= 0) throw new RangeError("Invalid road factor");
  return Math.round(straightLineKm * roadFactor * 10) / 10;
}

export function quoteDelivery(distanceKm) {
  if (!Number.isFinite(distanceKm) || distanceKm < 0) throw new RangeError("Invalid distance");
  const distance = Math.round(distanceKm * 10) / 10;
  let band = DELIVERY_BANDS.find((item) => distance <= item.maxKm);
  let fee;
  let courierPercent;
  if (band) {
    fee = band.fee;
    courierPercent = band.courierPercent;
  } else {
    fee = 32000 + Math.ceil(distance - 15) * 3000;
    courierPercent = 60;
  }
  const courierShare = Math.floor((fee * courierPercent) / 100);
  return Object.freeze({
    distanceKm: distance,
    deliveryFeeSdg: fee,
    courierPercent,
    platformPercent: 100 - courierPercent,
    courierShareSdg: courierShare,
    platformShareSdg: fee - courierShare,
  });
}
