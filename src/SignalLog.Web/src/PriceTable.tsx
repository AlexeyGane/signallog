import { formatAge, formatPrice, type PriceRow } from './prices';
import { SourceBadge } from './SourceBadge';

/** The props of the price table. */
export interface PriceTableProps {
  readonly rows: readonly PriceRow[];
  readonly now: Date;
  /** The instrument whose chart is open, or null. */
  readonly selectedInstrumentId: string | null;
  readonly onSelect: (instrumentId: string) => void;
}

/** The latest prices: instrument, price type, price, source and age. A click on an instrument opens its chart. */
export function PriceTable({ rows, now, selectedInstrumentId, onSelect }: PriceTableProps) {
  return (
    <table className="prices">
      <thead>
        <tr>
          <th scope="col">Instrument</th>
          <th scope="col">Type</th>
          <th scope="col">Price</th>
          <th scope="col">Source</th>
          <th scope="col">Age</th>
        </tr>
      </thead>
      <tbody>
        {rows.map(({ key, price }) => {
          const selected = price.instrumentId === selectedInstrumentId;
          return (
            <tr
              key={key}
              className={selected ? 'selected' : undefined}
              onClick={() => {
                onSelect(price.instrumentId);
              }}
            >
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
