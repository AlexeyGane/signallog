import { maxBarInstruments } from './contracts/query-parameters-v1';
import { formatAge, formatPrice, type PriceRow } from './prices';
import { SourceBadge } from './SourceBadge';

/** The props of the price table. */
export interface PriceTableProps {
  readonly rows: readonly PriceRow[];
  readonly now: Date;
  /** The instruments on the open chart; none without a chart. */
  readonly chartInstrumentIds: readonly string[];
  /** Opens the chart of the instrument alone. */
  readonly onSelect: (instrumentId: string) => void;
  /** Adds the instrument to the chart, or takes it off. */
  readonly onToggle: (instrumentId: string) => void;
}

/**
 * The latest prices: instrument, price type, price, source and age. A click on an instrument opens its chart; the
 * checkbox of an instrument adds it to the chart, which compares two or more.
 */
export function PriceTable({ rows, now, chartInstrumentIds, onSelect, onToggle }: PriceTableProps) {
  return (
    <table className="prices">
      <thead>
        <tr>
          <th scope="col">Compare</th>
          <th scope="col">Instrument</th>
          <th scope="col">Type</th>
          <th scope="col">Price</th>
          <th scope="col">Source</th>
          <th scope="col">Age</th>
        </tr>
      </thead>
      <tbody>
        {rows.map(({ key, price }) => {
          const selected = chartInstrumentIds.includes(price.instrumentId);
          return (
            <tr
              key={key}
              className={selected ? 'selected' : undefined}
              onClick={() => {
                onSelect(price.instrumentId);
              }}
            >
              {/* The click on the checkbox is not a click on the row. Bars are made of last trades, so only they have one */}
              <td
                onClick={(event) => {
                  event.stopPropagation();
                }}
              >
                {price.priceType === 'LAST' && (
                  <input
                    type="checkbox"
                    aria-label={`Compare ${price.instrumentId}`}
                    checked={selected}
                    disabled={!selected && chartInstrumentIds.length >= maxBarInstruments}
                    onChange={() => {
                      onToggle(price.instrumentId);
                    }}
                  />
                )}
              </td>
              <td>
                {/* The button makes the row reachable by keyboard; the click on the row is for the mouse */}
                <button type="button" className="instrument" aria-pressed={selected}>
                  {price.instrumentId}
                </button>
              </td>
              <td>{price.priceType}</td>
              <td className="number">{formatPrice(price)}</td>
              <td>
                <SourceBadge kind={price.sourceKind} />
              </td>
              <td className="number">
                <time dateTime={price.eventTimeUtc} title={price.eventTimeUtc}>
                  {formatAge(price.eventTimeUtc, now)}
                </time>
              </td>
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}
