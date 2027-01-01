import { describe, expect, it } from 'vitest';
import { countDecimals } from './decimals';

describe('countDecimals', () => {
  it.each([
    [0.005, 3],
    [0.01, 2],
    [84.7, 1],
    [91, 0],
  ])('of %d gives %d', (value, expected) => {
    expect(countDecimals(value)).toBe(expected);
  });
});
