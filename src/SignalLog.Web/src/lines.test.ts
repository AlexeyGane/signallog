import type { UTCTimestamp } from 'lightweight-charts';
import { describe, expect, it } from 'vitest';
import { maxBarInstruments } from './contracts/query-parameters-v1';
import { barSeriesSample } from './fixture';
import { describeLines, formatChange, lineColors, toChangePercent, toCommonRange, toLinePoints } from './lines';

const points = (...values: [time: number, value: number][]) =>
  values.map(([time, value]) => ({ time: time as UTCTimestamp, value }));

describe('lineColors', () => {
  it('has a colour for every instrument of a request', () => {
    expect(new Set(lineColors).size).toBe(maxBarInstruments);
  });
});

describe('toLinePoints', () => {
  it('takes the close of a bar at its start', () => {
    expect(toLinePoints(barSeriesSample.series[0].bars)).toEqual(
      points([Date.UTC(2026, 11, 17, 9, 14) / 1000, 38.4], [Date.UTC(2026, 11, 17, 9, 15) / 1000, 38.415]),
    );
  });
});

describe('toCommonRange', () => {
  it('goes from the latest first point to the newest point', () => {
    expect(toCommonRange([points([1, 1], [5, 1]), points([3, 1], [9, 1]), []])).toEqual({ from: 3, to: 9 });
  });

  it('is null without a time in common or without points', () => {
    expect(toCommonRange([points([1, 1], [2, 1]), points([3, 1], [4, 1])])).toBeNull();
    expect(toCommonRange([[], []])).toBeNull();
  });
});

describe('toChangePercent', () => {
  const line = points([10, 50], [20, 40], [30, 44]);

  it('counts from the first to the last point in view', () => {
    expect(toChangePercent(line, null)).toBeCloseTo(-12);
    expect(toChangePercent(line, { from: 15, to: 30 })).toBeCloseTo(10);
    expect(toChangePercent(line, { from: 10, to: 25 })).toBeCloseTo(-20);
    expect(toChangePercent(line, { from: 30, to: 30 })).toBe(0);
  });

  it('is null without a point in view', () => {
    expect(toChangePercent(line, { from: 31, to: 40 })).toBeNull();
    expect(toChangePercent([], null)).toBeNull();
  });
});

describe('formatChange', () => {
  it('writes the sign and two decimals, and no sign for zero', () => {
    expect([0.4249, -1.2, 0, -0.001].map(formatChange)).toEqual(['+0.42%', '-1.20%', '0.00%', '0.00%']);
  });
});

describe('describeLines', () => {
  it('names the bar length and the time that the lines cover', () => {
    const lines = barSeriesSample.series.map((series) => ({ ...series, color: '' }));

    expect(describeLines(lines, '1m')).toBe(
      'Change in percent since the left edge of the chart, from the closes of bars of 1 min, 2026-12-17 09:14 to 09:16 UTC',
    );
    expect(describeLines([], '1m')).toBe('No bars yet: the instruments have no ticks.');
  });
});
